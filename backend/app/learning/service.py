from datetime import UTC, date, datetime, time, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import UUID, uuid4, uuid5

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection

from app.focus import ledger
from app.identity.errors import Failure
from app.identity.service import Actor, IdentityService
from app.learning import contracts as dto
from app.learning import memory_store as memory
from app.learning.grading import (
    BLANK_CHECKER,
    GRAPH_CHECKER,
    INDEXED_CHECKERS,
    INK_CHECKERS,
    complete_draft,
    evaluate,
    partial_marks,
    response_label,
    valid_blanks,
    valid_indexed_response,
)
from app.learning.interactive import ink_paths, plot_points
from app.learning.playback import choice_feedback, question_at, saved_answer
from app.practice_sets.player import can_play, exam_for_item, exam_running
from app.tasks.audio import ITEM_VOICES, stored_clip

PUBLIC_ITEM = """
    v.id, v.item_id, v.version, v.kind, v.language, v.subject,
    v.prompt, v.choices, v.source_kind, v.source_reference
"""
EFFECTIVE_OUTCOME = memory.EFFECTIVE_OUTCOME
EFFECTIVE_REVISION = memory.EFFECTIVE_REVISION
PRACTICE_FORMAT = """
    m.unit, COALESCE(s.voice_options, speech.voices, '[]'::jsonb) AS voices,
    COALESCE(ak.details->>'practice_format',m.answer_format,b.answer_format,CASE WHEN s.deck = 'dictation' THEN 'dictation'
        WHEN speech.voices IS NOT NULL THEN 'dictation'
        WHEN ak.checker_version = 'math:fraction:1' THEN 'fraction'
        WHEN split_part(ak.checker_version,':',1) = 'exercise' THEN split_part(ak.checker_version,':',2)
        WHEN v.kind = 'short_text' THEN 'text' ELSE v.kind END) AS answer_format,
    ak.details->'interaction' AS interaction
"""


def report_bounds(
    now: datetime, period: dto.ReportPeriod, on_date: date | None
) -> tuple[datetime, datetime]:
    today = now.astimezone(ledger.FAMILY_ZONE).date()
    selected = on_date or today
    if selected > today:
        raise Failure.INVALID_REQUEST.error()
    try:
        if period == "week":
            start = selected - timedelta(days=selected.weekday())
            end = start + timedelta(days=7)
        elif period == "month":
            start = selected.replace(day=1)
            end = (start + timedelta(days=32)).replace(day=1)
        else:
            start, end = selected, selected + timedelta(days=1)
        return (
            datetime.combine(start, time.min, ledger.FAMILY_ZONE).astimezone(UTC),
            datetime.combine(end, time.min, ledger.FAMILY_ZONE).astimezone(UTC),
        )
    except OverflowError:
        raise Failure.INVALID_REQUEST.error() from None


async def _first(
    connection: AsyncConnection, statement: str, params: dict[str, Any]
) -> dict[str, Any] | None:
    result = (await connection.execute(text(statement), params)).mappings().first()
    return dict(result) if result is not None else None


def _exam_receipt(attempt: dto.AttemptView) -> dto.AttemptView:
    return attempt.model_copy(
        update={
            "outcome": "unassessed",
            "review_status": "provisional",
            "ai_suggestion": None,
            "ai_criteria": [],
            "earned_marks": None,
            "recognition_text": None,
            "recognition_confidence": None,
            "feedback": None,
        }
    )


def _attempt(
    row: dict[str, Any], revision: int = 0, outcome: dto.Outcome | None = None
) -> dto.AttemptView:
    return dto.AttemptView.model_validate(
        {
            **row,
            "revision": revision,
            "outcome": outcome if revision else row["outcome"],
            "review_status": "corrected" if revision else row["review_status"],
        }
    )


def _public_item(row: dict[str, Any]) -> dict[str, Any]:
    return {
        **row,
        "subject": row["subject"],
        "source": {"kind": row["source_kind"], "reference": row["source_reference"]},
    }


def _localized_item(row: dict[str, Any], language: str) -> dict[str, Any]:
    public = _public_item(row)
    if language == "zh-HK" and row["prompt_zh"]:
        public.update(
            language=language,
            prompt=row["prompt_zh"],
            choices=row["choices_zh"] or row["choices"],
        )
    return public


class LearningService:
    def __init__(self, identity: IdentityService):
        self.identity = identity
        self.engine = identity.engine
        self.clock = identity.clock

    async def subjects(self) -> list[dto.SubjectView]:
        async with self.engine.connect() as connection:
            rows = await connection.execute(text("SELECT code, name FROM subjects ORDER BY code"))
            return [dto.SubjectView.model_validate(row) for row in rows.mappings()]

    async def items(self, actor: Actor, after: UUID | None, limit: int) -> list[dto.ItemView]:
        async with self.engine.connect() as connection:
            rows = await connection.execute(
                text(f"""
                    SELECT {PUBLIC_ITEM} FROM item_versions v
                    WHERE (CAST(:after AS uuid) IS NULL OR v.id > :after)
                        AND v.source_kind NOT IN ('tutor','authored','synthetic')
                        AND NOT EXISTS (SELECT 1 FROM math_items m WHERE m.item_version_id = v.id)
                        AND NOT EXISTS (SELECT 1 FROM subject_practice_items c WHERE c.item_version_id = v.id)
                        AND NOT EXISTS (
                            SELECT 1 FROM item_versions later
                            WHERE later.item_id = v.item_id AND later.version > v.version
                        )
                    ORDER BY v.id LIMIT :limit
                """),
                {
                    "after": after,
                    "limit": limit,
                },
            )
            return [dto.ItemView.model_validate(_public_item(dict(row))) for row in rows.mappings()]

    async def math_practice(
        self,
        actor: Actor,
        child_id: UUID,
        language: dto.PracticeLanguage,
        position: int | None = None,
    ) -> dto.MathPracticeView:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        async with self.engine.connect() as connection:
            child = await self.identity.scoped_child(connection, actor, child_id)
            rows = (
                (
                    await connection.execute(
                        text(f"""
                    SELECT {PUBLIC_ITEM}, m.answer_format, m.unit, m.prompt_zh, a.id IS NOT NULL AS done
                    FROM math_items m JOIN item_versions v ON v.id = m.item_version_id
                    LEFT JOIN learning_exercises e ON e.item_version_id = v.id
                        AND e.household_id = :household AND e.child_id = :child
                        AND e.review_due_at IS NULL
                        AND e.dictation_round IS NULL
                    LEFT JOIN learning_attempts a ON a.exercise_id = e.id
                    WHERE m.band = :band AND v.source_kind <> 'synthetic' ORDER BY m.position
                """),
                        {
                            "household": actor.household_id,
                            "child": child_id,
                            "band": (child["grade"] + 1) // 2,
                        },
                    )
                )
                .mappings()
                .all()
            )
            position, next_item = question_at(rows, position)
            item = None
            if next_item is not None:
                public = _public_item(dict(next_item))
                public["language"] = language
                if language == "zh-HK":
                    public["prompt"] = next_item["prompt_zh"]
                item = dto.MathItemView.model_validate(public)
            return dto.MathPracticeView(
                item=item,
                completed=sum(row["done"] for row in rows),
                total=len(rows),
                position=position,
            )

    async def _write_scope(
        self, connection: AsyncConnection, actor: Actor, child_id: UUID
    ) -> dict[str, UUID]:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        await self.identity.scoped_child(connection, actor, child_id, lock=True)
        return {"household": actor.household_id, "child": child_id}

    async def subject_practice(
        self,
        actor: Actor,
        child_id: UUID,
        deck: dto.SubjectDeck,
        language: dto.PracticeLanguage,
        position: int | None = None,
    ) -> dto.SubjectPracticeView:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        async with self.engine.connect() as connection:
            await self.identity.scoped_child(connection, actor, child_id)
            result = await connection.execute(
                text(f"""
                WITH current_round AS (
                    SELECT max(number) AS number FROM dictation_rounds
                    WHERE household_id = :household AND child_id = :child AND :deck = 'dictation'
                )
                SELECT {PUBLIC_ITEM}, c.deck, c.prompt_zh, c.choices_zh, c.voice_options,
                       current_round.number AS dictation_round,
                       k.hint <> '' AS has_hint, jsonb_array_length(c.steps_en) > 0 AS has_solution,
                       a.id IS NOT NULL AS done
                FROM subject_practice_items c JOIN item_versions v ON v.id = c.item_version_id
                JOIN item_answer_keys k ON k.item_version_id = v.id
                CROSS JOIN current_round
                LEFT JOIN learning_exercises e ON e.item_version_id = v.id
                    AND e.household_id = :household AND e.child_id = :child
                    AND e.review_due_at IS NULL AND e.dictation_round IS NOT DISTINCT FROM current_round.number
                LEFT JOIN learning_attempts a ON a.exercise_id = e.id
                WHERE c.deck = :deck AND v.source_kind <> 'synthetic' ORDER BY c.position
            """),
                {"household": actor.household_id, "child": child_id, "deck": deck},
            )
            rows = result.mappings().all()
            position, current = question_at(rows, position)
            item = None
            if current is not None:
                public = _public_item(dict(current))
                if language == "zh-HK" and current["prompt_zh"]:
                    public.update(
                        language="zh-HK",
                        prompt=current["prompt_zh"],
                        choices=current["choices_zh"] or current["choices"],
                    )
                answer_format = "choice" if current["kind"] == "choice" else "text"
                if deck == "dictation":
                    answer_format = "dictation"
                item = dto.SubjectItemView.model_validate(
                    {
                        **public,
                        "answer_format": answer_format,
                        "voices": current["voice_options"],
                    }
                )
            return dto.SubjectPracticeView(
                item=item,
                completed=sum(row["done"] for row in rows),
                total=len(rows),
                position=position,
                dictation_round=rows[0]["dictation_round"] if rows else None,
            )

    async def start_dictation_round(self, actor: Actor, child_id: UUID, number: int) -> None:
        async with self.engine.begin() as connection:
            scope = await self._write_scope(connection, actor, child_id)
            current = await connection.scalar(
                text("""
                    SELECT max(number) FROM dictation_rounds
                    WHERE household_id = :household AND child_id = :child
                """),
                scope,
            )
            if current is not None and number <= current:
                # An exact round number is a stable, idempotent restart request.
                return
            if number != (current or 0) + 1:
                raise Failure.VERSION_CONFLICT.error()
            counts = await _first(
                connection,
                """
                SELECT count(*) AS total, count(a.id) AS completed
                FROM subject_practice_items c JOIN item_versions v ON v.id=c.item_version_id
                LEFT JOIN learning_exercises e ON e.item_version_id = c.item_version_id
                    AND e.household_id = :household AND e.child_id = :child
                    AND e.review_due_at IS NULL AND e.dictation_round IS NOT DISTINCT FROM CAST(:current AS integer)
                LEFT JOIN learning_attempts a ON a.exercise_id = e.id
                WHERE c.deck = 'dictation' AND v.source_kind <> 'synthetic'
                """,
                {**scope, "current": current},
            )
            if not counts["total"] or counts["completed"] != counts["total"]:
                raise Failure.VERSION_CONFLICT.error()
            await connection.execute(
                text("""
                    INSERT INTO dictation_rounds (household_id, child_id, number, started_at)
                    VALUES (:household, :child, :number, :now)
                """),
                {**scope, "number": number, "now": self.clock.now()},
            )

    async def practice_audio(
        self, actor: Actor, child_id: UUID, exercise_id: UUID, voice: dto.AudioVoice
    ) -> Path | bytes:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        async with self.engine.connect() as connection:
            await self.identity.scoped_child(connection, actor, child_id)
            saved = await _first(
                connection,
                """
                SELECT c.audio, c.voice_options, e.item_version_id, e.review_due_at, e.exam_round
                FROM learning_exercises e
                LEFT JOIN subject_practice_items c ON c.item_version_id = e.item_version_id
                WHERE e.household_id = :household AND e.child_id = :child AND e.id = :exercise
            """,
                {"household": actor.household_id, "child": child_id, "exercise": exercise_id},
            )
            if saved is None:
                raise Failure.NOT_FOUND.error()
            if saved["audio"]:
                return self._audio_path(saved, voice)
            scope = {"household": actor.household_id, "child": child_id}
            item = saved["item_version_id"]
            now = self.clock.now()
            if not await can_play(connection, scope, item=item):
                raise Failure.NOT_FOUND.error()
            exam = await exam_for_item(connection, scope, item, saved["exam_round"])
            if exam is not None and (
                not exam_running(exam, now)
                or await _first(
                    connection,
                    "SELECT 1 FROM learning_attempts WHERE exercise_id=:id",
                    {"id": exercise_id},
                )
            ):
                raise Failure.NOT_FOUND.error()
            return await stored_clip(connection, item, voice)

    async def evidence_audio(
        self, actor: Actor, child_id: UUID, attempt_id: UUID, voice: dto.AudioVoice
    ) -> Path | bytes:
        async with self.engine.connect() as db:
            await self.identity.scoped_child(db, actor, child_id)
            saved = await _first(
                db,
                """
                SELECT s.audio, s.voice_options, a.item_version_id FROM learning_attempts a
                LEFT JOIN subject_practice_items s ON s.item_version_id = a.item_version_id
                WHERE a.id = :attempt AND a.child_id = :child AND a.household_id = :household
                """,
                {"attempt": attempt_id, "child": child_id, "household": actor.household_id},
            )
            if saved is None:
                raise Failure.NOT_FOUND.error()
            if saved["audio"]:
                return self._audio_path(saved, voice)
            return await stored_clip(db, saved["item_version_id"], voice)

    @staticmethod
    def _audio_path(row: dict[str, Any] | None, voice: dto.AudioVoice) -> Path:
        if row is None or voice not in row["voice_options"]:
            raise Failure.NOT_FOUND.error()
        path = Path(__file__).with_name("audio") / f"{row['audio']}-{voice}.wav"
        if not path.is_file():
            raise Failure.NOT_FOUND.error()
        return path

    async def open_exercise(
        self,
        actor: Actor,
        child_id: UUID,
        version_id: UUID,
        key: UUID,
        dictation_round: int | None = None,
    ) -> dto.ExerciseView:
        async with self.engine.begin() as connection:
            params = {
                **await self._write_scope(connection, actor, child_id),
                "version": version_id,
                "key": key,
                "round": dictation_round,
            }
            if await connection.scalar(
                text("""
                SELECT 1 FROM review_open_requests
                WHERE household_id = :household AND child_id = :child AND request_key = :key
            """),
                params,
            ):
                raise Failure.REQUEST_CONFLICT.error()
            prior = await _first(
                connection,
                """
                SELECT item_version_id, review_due_at, dictation_round FROM learning_exercises
                WHERE household_id = :household AND child_id = :child AND open_key = :key
                """,
                params,
            )
            if prior is not None and (
                prior["item_version_id"] != version_id
                or prior["review_due_at"] is not None
                or prior["dictation_round"] != dictation_round
            ):
                raise Failure.REQUEST_CONFLICT.error()
            await connection.execute(
                text("""
                    INSERT INTO learning_exercises (id, household_id, child_id, item_version_id, open_key, dictation_round)
                    SELECT :id, :household, :child, v.id, :key, CAST(:round AS integer) FROM item_versions v
                    LEFT JOIN math_items m ON m.item_version_id = v.id
                    WHERE v.id = :version AND v.source_kind NOT IN ('tutor','authored','synthetic') AND (m.band IS NULL OR m.band = (
                        SELECT (grade + 1) / 2 FROM children WHERE household_id = :household AND id = :child
                    ))
                    AND (CAST(:round AS integer) IS NULL OR EXISTS (
                        SELECT 1 FROM subject_practice_items c
                        JOIN dictation_rounds r ON r.household_id = :household AND r.child_id = :child
                        WHERE c.item_version_id = v.id AND c.deck = 'dictation' AND r.number = :round
                    ))
                    ON CONFLICT DO NOTHING
                """),
                {**params, "id": uuid4()},
            )
            row = await _first(
                connection,
                f"""
                SELECT e.id, e.item_version_id, e.hinted_at IS NOT NULL AS assisted, a.id IS NOT NULL AS submitted,
                       e.draft_response,
                       a.response,a.response_mode,a.attempt_kind,{EFFECTIVE_OUTCOME} AS outcome
                FROM learning_exercises e JOIN item_versions v ON v.id=e.item_version_id
                LEFT JOIN learning_attempts a ON a.exercise_id = e.id
                {EFFECTIVE_REVISION}
                WHERE e.household_id = :household AND e.child_id = :child
                    AND e.item_version_id = :version AND e.review_due_at IS NULL
                    AND v.source_kind NOT IN ('tutor','authored','synthetic')
                    AND e.dictation_round IS NOT DISTINCT FROM CAST(:round AS integer)
                """,
                params,
            )
            if row is None:
                raise Failure.NOT_FOUND.error()
            return dto.ExerciseView.model_validate({**row, "answer": saved_answer(row)})

    async def progress_activity(
        self, actor: Actor, child_id: UUID, period: dto.ReportPeriod, on_date: date | None = None
    ) -> dto.ProgressActivity:
        async with self.engine.connect() as db:
            await self.identity.scoped_child(db, actor, child_id)
            now = self.clock.now()
            local_day = now.astimezone(ledger.FAMILY_ZONE).date()
            start, end = report_bounds(now, period, on_date)
            scope = {"household": actor.household_id, "child": child_id, "now": now}
            rows = await db.execute(
                text(f"""
                    WITH answers AS (
                      SELECT v.subject, timezone('Asia/Hong_Kong', a.submitted_at)::date AS day,
                       skill.id AS skill_id, skill.label,
                       {EFFECTIVE_OUTCOME} AS outcome,
                       a.fresh AND a.attempt_kind='independent' AND a.response_mode='typed'
                       AND (a.review_status='verified' OR revision.revision IS NOT NULL) AS eligible
                      FROM learning_attempts a JOIN item_versions v ON v.id=a.item_version_id
                      LEFT JOIN practice_set_items pi ON pi.item_version_id=v.id
                      LEFT JOIN exercise_skills skill ON skill.id=pi.primary_skill_id
                        AND skill.household_id=a.household_id AND skill.subject=v.subject
                      {EFFECTIVE_REVISION}
                      WHERE a.household_id=:household AND a.child_id=:child
                        AND a.submitted_at >= :start AND a.submitted_at < :end
                        AND a.submitted_at <= :now
                    )
                    SELECT subject, day, skill_id, label, count(*) AS answers,
                      count(*) FILTER (WHERE eligible AND outcome <> 'unassessed') AS independent,
                      count(*) FILTER (WHERE eligible AND outcome = 'correct') AS correct
                    FROM answers
                    GROUP BY GROUPING SETS ((subject), (day), (subject, skill_id, label))
                    HAVING GROUPING(skill_id)=1 OR
                      (skill_id IS NOT NULL AND count(*) FILTER (WHERE eligible AND outcome <> 'unassessed') > 0)
                    ORDER BY subject, day, label, skill_id
                """),
                {**scope, "start": start, "end": end},
            )
            due_by_subject = {}
            if now < end:
                due = await db.execute(
                    text(f"""
                    SELECT v.subject, count(*)
                    FROM review_cards c JOIN item_versions v ON v.id=c.item_version_id
                    WHERE {memory.DUE_CARD} GROUP BY v.subject ORDER BY v.subject
                """),
                    scope,
                )
                due_by_subject = {subject: count for subject, count in due}
            activity = rows.mappings().all()
            daily = {row["day"]: row for row in activity if row["day"] is not None}
            start_day = start.astimezone(ledger.FAMILY_ZONE).date()
            last_day = min(local_day, end.astimezone(ledger.FAMILY_ZONE).date() - timedelta(days=1))
            days = [start_day + timedelta(days=i) for i in range((last_day - start_day).days + 1)]
            return dto.ProgressActivity(
                due_count=sum(due_by_subject.values()),
                due_by_subject=due_by_subject,
                subjects=[
                    dto.SubjectActivity.model_validate(row)
                    for row in activity
                    if row["subject"] is not None and row["skill_id"] is None
                ],
                skills=[
                    dto.SkillActivity.model_validate(row)
                    for row in activity
                    if row["skill_id"] is not None
                ]
                if actor.role == "parent"
                else [],
                daily_answers={day: daily[day]["answers"] if day in daily else 0 for day in days},
                daily_accuracy={
                    day: dto.DailyAccuracy.model_validate(row)
                    for day, row in daily.items()
                    if row["independent"] > 0
                },
                usage=await ledger.usage(db, child_id, now, start=start, end=end)
                if actor.role == "parent"
                else None,
            )

    async def review_queue(self, actor: Actor, child_id: UUID) -> dto.ReviewQueueView:
        async with self.engine.connect() as connection:
            await self.identity.scoped_child(connection, actor, child_id)
            scope = {"household": actor.household_id, "child": child_id}
            return await memory.review_queue(connection, scope, self.clock.now())

    async def due_review_questions(self, actor, child_id, subject, language):
        async with self.engine.connect() as db:
            await self.identity.scoped_child(db, actor, child_id)
            rows = await db.execute(
                text(f"""
                SELECT {PUBLIC_ITEM}, {PRACTICE_FORMAT},
                    COALESCE(m.prompt_zh,s.prompt_zh,b.prompt_zh) AS prompt_zh,
                    COALESCE(s.choices_zh,b.choices_zh) AS choices_zh,
                    p.questions->(i.position-1)->>'format' AS question_type
                FROM review_cards c JOIN item_versions v ON v.id=c.item_version_id
                JOIN item_answer_keys ak ON ak.item_version_id=v.id
                LEFT JOIN math_items m ON m.item_version_id=v.id
                LEFT JOIN subject_practice_items s ON s.item_version_id=v.id
                LEFT JOIN tutor_bank b ON b.item_version_id=v.id
                LEFT JOIN practice_set_items i ON i.item_version_id=v.id
                LEFT JOIN practice_sets p ON p.id=i.set_id
                {ITEM_VOICES}
                WHERE v.subject=:subject AND {memory.DUE_CARD}
                ORDER BY c.due_at,c.item_version_id
            """),
                {
                    "household": actor.household_id,
                    "child": child_id,
                    "subject": subject,
                    "now": self.clock.now(),
                },
            )
            questions = []
            for row in rows.mappings():
                public = _localized_item(dict(row), language)
                questions.append(
                    dto.ReviewItemView.model_validate(
                        {**public, "has_hint": False, "has_solution": False}
                    )
                )
            return questions

    async def due_review_audio(self, actor, child_id, item, voice):
        async with self.engine.connect() as db:
            await self.identity.scoped_child(db, actor, child_id)
            saved = await _first(
                db,
                f"""
                SELECT s.audio,s.voice_options FROM review_cards c
                LEFT JOIN subject_practice_items s ON s.item_version_id=c.item_version_id
                WHERE c.item_version_id=:item AND {memory.DUE_CARD}
                """,
                {
                    "household": actor.household_id,
                    "child": child_id,
                    "item": item,
                    "now": self.clock.now(),
                },
            )
            if saved is None:
                raise Failure.NOT_FOUND.error()
            if saved["audio"]:
                return self._audio_path(saved, voice)
            return await stored_clip(db, item, voice)

    async def open_review(
        self, actor: Actor, child_id: UUID, key: UUID, language: dto.PracticeLanguage
    ) -> dto.RecallPracticeView:
        async with self.engine.begin() as connection:
            scope = await self._write_scope(connection, actor, child_id)
            params = {**scope, "key": key, "now": self.clock.now()}
            exercise = await connection.scalar(
                text("""
                SELECT exercise_id FROM review_open_requests
                WHERE household_id = :household AND child_id = :child AND request_key = :key
            """),
                params,
            )
            if exercise is None and await connection.scalar(
                text("""
                SELECT 1 FROM learning_exercises
                WHERE household_id = :household AND child_id = :child AND open_key = :key
                  AND review_due_at IS NULL
            """),
                params,
            ):
                raise Failure.REQUEST_CONFLICT.error()
            if exercise is None:
                card = await _first(
                    connection,
                    f"""
                    SELECT c.item_version_id, c.due_at, {memory.LEARNING_DAY} AS review_day
                    FROM review_cards c WHERE {memory.DUE_CARD}
                    ORDER BY c.due_at, c.item_version_id LIMIT 1
                """,
                    params,
                )
                if card is None:
                    return dto.RecallPracticeView()
                slot = {**params, **card}
                exercise = await connection.scalar(
                    text("""
                    SELECT id FROM learning_exercises WHERE household_id = :household AND child_id = :child
                        AND item_version_id = :item_version_id AND review_due_at = :due_at AND review_day = :review_day
                """),
                    slot,
                )
                if exercise is None:
                    exercise = uuid4()
                    await connection.execute(
                        text("""
                        INSERT INTO learning_exercises (
                            id, household_id, child_id, item_version_id, open_key, review_due_at, review_day
                        ) VALUES (:id, :household, :child, :item_version_id, :key, :due_at, :review_day)
                    """),
                        {**slot, "id": exercise},
                    )
                await connection.execute(
                    text("""
                    INSERT INTO review_open_requests
                        (household_id, child_id, request_key, exercise_id, item_version_id)
                    VALUES (:household, :child, :key, :exercise, :item_version_id)
                """),
                    {**slot, "exercise": exercise},
                )
            return await self._review_question(connection, params, exercise, language)

    async def open_reviews(self, actor, child_id, language):
        async with self.engine.begin() as connection:
            scope = await self._write_scope(connection, actor, child_id)
            params = {**scope, "now": self.clock.now()}
            cards = (
                (
                    await connection.execute(
                        text(f"""
                    SELECT c.item_version_id, c.due_at, {memory.LEARNING_DAY} AS review_day,
                           e.id AS exercise
                    FROM review_cards c LEFT JOIN learning_exercises e
                      ON (e.household_id,e.child_id,e.item_version_id,e.review_due_at,e.review_day)
                       = (c.household_id,c.child_id,c.item_version_id,c.due_at,{memory.LEARNING_DAY})
                    WHERE {memory.DUE_CARD} ORDER BY c.due_at, c.item_version_id
                """),
                        params,
                    )
                )
                .mappings()
                .all()
            )
            result = []
            for card in cards:
                exercise = card["exercise"] or uuid4()
                if card["exercise"] is None:
                    await connection.execute(
                        text("""
                        INSERT INTO learning_exercises
                            (id, household_id, child_id, item_version_id, open_key, review_due_at, review_day)
                        VALUES (:exercise,:household,:child,:item_version_id,:exercise,:due_at,:review_day)
                        """),
                        {**params, **card, "exercise": exercise},
                    )
                result.append(await self._review_question(connection, params, exercise, language))
            return result

    async def submit_reviews(self, actor, child_id, key, answers):
        if len({answer.exercise_id for answer in answers}) != len(answers):
            raise Failure.INVALID_REQUEST.error()
        async with self.engine.begin() as connection:
            scope = await self._write_scope(connection, actor, child_id)
            receipts = []
            for answer in answers:
                params = {
                    **scope,
                    "exercise": answer.exercise_id,
                    "key": uuid5(key, str(answer.exercise_id)),
                }
                receipts.append(
                    await self.record_attempt(
                        connection,
                        actor,
                        child_id,
                        params,
                        answer.response,
                        answer.response_mode,
                        refresh_memory=False,
                        review_only=True,
                    )
                )
            await memory.refresh_cards(connection, scope)
            return receipts

    async def _review_question(self, connection, params, exercise, language):
        row = await _first(
            connection,
            f"""
            SELECT {PUBLIC_ITEM}, e.id AS exercise_id, e.hinted_at IS NOT NULL AS assisted,
                   a.id IS NOT NULL AS submitted, e.draft_response,ak.details->>'question_type' AS question_type,
                   COALESCE(m.prompt_zh, s.prompt_zh, b.prompt_zh) AS prompt_zh,
                   COALESCE(s.choices_zh, b.choices_zh) AS choices_zh, {PRACTICE_FORMAT},
                   ak.hint <> '' AS has_hint,
                   ak.details ? 'explanation' AS has_explanation,
                   (v.source_kind='authored' OR
                    jsonb_array_length(COALESCE(m.steps_en, s.steps_en, b.steps_en, '[]'::jsonb)) > 0) AS has_solution
            FROM learning_exercises e JOIN item_versions v ON v.id = e.item_version_id
            JOIN item_answer_keys ak ON ak.item_version_id = v.id
            LEFT JOIN learning_attempts a ON a.exercise_id = e.id
            LEFT JOIN math_items m ON m.item_version_id = v.id
            LEFT JOIN subject_practice_items s ON s.item_version_id = v.id
            LEFT JOIN tutor_bank b ON b.item_version_id = v.id
            {ITEM_VOICES}
            WHERE e.id = :exercise AND e.household_id = :household AND e.child_id = :child
              AND {memory.review_access("e.item_version_id")}
        """,
            {**params, "exercise": exercise},
        )
        if row is None:
            raise Failure.NOT_FOUND.error()
        return dto.RecallPracticeView(
            item=dto.ReviewItemView.model_validate(_localized_item(row, language)),
            exercise=dto.ExerciseView(
                id=row["exercise_id"],
                item_version_id=row["id"],
                assisted=row["assisted"],
                submitted=row["submitted"],
                draft_response=row.get("draft_response"),
            ),
        )

    async def _exercise(
        self, connection: AsyncConnection, params: dict[str, UUID], *, tutor: bool = False
    ) -> dict[str, Any]:
        row = await _first(
            connection,
            f"""
            SELECT e.item_version_id, e.hinted_at, e.review_due_at, e.review_day, e.dictation_round, e.exam_round,
                   v.item_id, v.kind, v.source_kind, v.choices, v.prompt,
                   k.accepted_answer, k.hint, k.checker_version,k.details,i.marks AS max_marks,
                   k.details->>'explanation' AS explanation,
                   p.questions->(i.position-1)->>'format' AS question_type,
                   COALESCE(m.hint_zh, c.hint_zh) AS hint_zh, COALESCE(c.variants,k.details->'variants') AS variants,
                   CASE WHEN speech.voices IS NOT NULL THEN 'dictation' ELSE c.deck END AS deck,
                   c.audio IS NOT NULL OR speech.voices IS NOT NULL AS audio
            FROM learning_exercises e
            JOIN item_versions v ON v.id = e.item_version_id
            JOIN item_answer_keys k ON v.id = k.item_version_id
            LEFT JOIN practice_set_items i ON i.item_version_id=v.id
            LEFT JOIN practice_sets p ON p.id=i.set_id
            LEFT JOIN math_items m ON m.item_version_id = v.id
            LEFT JOIN subject_practice_items c ON c.item_version_id = v.id
            {ITEM_VOICES}
            WHERE e.household_id = :household AND e.child_id = :child AND e.id = :exercise
                    AND (:tutor OR v.source_kind <> 'tutor' OR e.review_due_at IS NOT NULL)
            """,
            {**params, "tutor": tutor},
        )
        if row is None:
            raise Failure.NOT_FOUND.error()
        return row

    async def hint(
        self,
        actor: Actor,
        child_id: UUID,
        exercise_id: UUID,
        language: dto.PracticeLanguage = "en",
        level: int = 1,
    ) -> dto.HintView:
        async with self.engine.begin() as connection:
            params = {
                **await self._write_scope(connection, actor, child_id),
                "exercise": exercise_id,
            }
            exercise = await self._exercise(connection, params)
            if not exercise["hint"] or await exam_for_item(
                connection, params, exercise["item_version_id"]
            ):
                raise Failure.NOT_FOUND.error()
            hints = [
                (exercise["hint_zh"] if language == "zh-HK" else None) or exercise["hint"],
                *exercise["details"].get("more_hints", []),
            ]
            if level > len(hints):
                raise Failure.NOT_FOUND.error()
            if (
                exercise["source_kind"] == "authored"
                and exercise["review_due_at"] is None
                and not await can_play(
                    connection,
                    params,
                    item=exercise["item_version_id"],
                )
            ):
                raise Failure.NOT_FOUND.error()
            if exercise["hinted_at"] is None:
                if await _first(
                    connection,
                    "SELECT id FROM learning_attempts WHERE exercise_id = :exercise",
                    params,
                ):
                    raise Failure.ATTEMPT_CLOSED.error()
                await connection.execute(
                    text("""
                        UPDATE learning_exercises SET hinted_at = :now
                        WHERE household_id = :household AND child_id = :child AND id = :exercise
                    """),
                    {**params, "now": self.clock.now()},
                )
            return dto.HintView(text=hints[level - 1], has_more=level < len(hints))

    async def solution(
        self, actor: Actor, child_id: UUID, exercise_id: UUID, language: dto.PracticeLanguage
    ) -> dto.SolutionView:
        async with self.engine.begin() as connection:
            params = {
                **await self._write_scope(connection, actor, child_id),
                "exercise": exercise_id,
            }
            exercise = await self._exercise(connection, params)
            exam = await exam_for_item(connection, params, exercise["item_version_id"])
            if exam_running(exam, self.clock.now()):
                raise Failure.NOT_FOUND.error()
            row = await _first(
                connection,
                f"""
                SELECT COALESCE(m.steps_en, c.steps_en) AS steps_en,
                       COALESCE(m.steps_zh, c.steps_zh) AS steps_zh, ak.details
                FROM learning_exercises e
                JOIN learning_attempts a ON a.exercise_id = e.id
                JOIN item_versions v ON v.id=e.item_version_id
                JOIN item_answer_keys ak ON ak.item_version_id=v.id
                LEFT JOIN math_items m ON m.item_version_id = e.item_version_id
                LEFT JOIN subject_practice_items c ON c.item_version_id = e.item_version_id
                WHERE e.household_id = :household AND e.child_id = :child AND e.id = :exercise
                    AND a.response_mode <> 'audio_skip'
                    AND {memory.review_access("e.item_version_id")}
            """,
                params,
            )
            if row is None:
                raise Failure.NOT_FOUND.error()
            steps = (row["steps_zh"] if language == "zh-HK" else None) or row["steps_en"]
            if not steps and exercise["source_kind"] == "authored":
                key = response_label(
                    exercise["checker_version"], exercise["accepted_answer"], exercise["choices"]
                )
                steps = [key, *row["details"].get("rubric", [])]
                if explanation := row["details"].get("explanation"):
                    steps.append(explanation)
            if not steps:
                raise Failure.NOT_FOUND.error()
            return dto.SolutionView(steps=steps)

    async def submit(
        self,
        actor: Actor,
        child_id: UUID,
        exercise_id: UUID,
        key: UUID,
        answer: str,
        response_mode: dto.ResponseMode = "typed",
    ) -> dto.AttemptView:
        async with self.engine.begin() as connection:
            params = {
                **await self._write_scope(connection, actor, child_id),
                "exercise": exercise_id,
                "key": key,
            }
            return await self.record_attempt(
                connection, actor, child_id, params, answer, response_mode
            )

    async def save_answer_draft(self, actor, child_id, exercise_id, answer):
        async with self.engine.begin() as db:
            scope = await self._write_scope(db, actor, child_id)
            params = {**scope, "exercise": exercise_id}
            exercise = await self._exercise(db, params)
            item = exercise["item_version_id"]
            if len(answer) > 500 and exercise["checker_version"] != BLANK_CHECKER:
                raise Failure.INVALID_REQUEST.error()
            if exercise["source_kind"] == "authored" and not await can_play(db, scope, item=item):
                raise Failure.NOT_FOUND.error()
            exam = await exam_for_item(db, scope, item, exercise["exam_round"])
            if exam is not None and not exam_running(exam, self.clock.now()):
                raise Failure.EXAM_TIME_ENDED.error()
            await ledger.execute(
                db,
                """UPDATE learning_exercises SET draft_response=:answer
                   WHERE id=:exercise AND NOT EXISTS (
                     SELECT 1 FROM learning_attempts WHERE exercise_id=:exercise
                   )""",
                **params,
                answer=answer or None,
            )

    async def finalize_exam_answers(self, db, scope, actor, practice, run, now):
        drafts = await ledger.execute(
            db,
            """SELECT e.id,e.draft_response,k.checker_version,k.accepted_answer,v.prompt,v.choices,
                      k.details->'interaction' AS interaction FROM learning_exercises e
               JOIN practice_set_items i ON i.item_version_id=e.item_version_id
               JOIN item_versions v ON v.id=i.item_version_id
               JOIN item_answer_keys k ON k.item_version_id=v.id
               WHERE i.set_id=:practice AND e.household_id=:household AND e.child_id=:child
                 AND e.exam_round=:round AND e.draft_response IS NOT NULL
                 AND NOT EXISTS (SELECT 1 FROM learning_attempts a WHERE a.exercise_id=e.id)""",
            **scope,
            practice=practice,
            round=run["round"],
        )
        recorded = []
        for draft in drafts.mappings():
            if not complete_draft(draft):
                continue
            exercise = draft["id"]
            result = await self.record_attempt(
                db,
                actor,
                scope["child"],
                {**scope, "exercise": exercise, "key": uuid5(exercise, "exam-draft")},
                draft["draft_response"],
                exam_finalize_at=min(now, run["deadline"]),
            )
            recorded.append((result.id, result.checker_version))
        await ledger.execute(
            db,
            """UPDATE learning_exercises e SET draft_response=NULL FROM practice_set_items i
               WHERE i.item_version_id=e.item_version_id AND i.set_id=:practice
                 AND e.household_id=:household AND e.child_id=:child AND e.exam_round=:round
                 AND e.draft_response IS NOT NULL""",
            **scope,
            practice=practice,
            round=run["round"],
        )
        return recorded

    async def record_attempt(
        self,
        connection: AsyncConnection,
        actor: Actor,
        child_id: UUID,
        params: dict[str, UUID],
        answer: str,
        response_mode: dto.ResponseMode = "typed",
        *,
        tutor: bool = False,
        refresh_memory: bool = True,
        review_only: bool = False,
        exam_finalize_at: datetime | None = None,
    ) -> dto.AttemptView:
        """Record an answer in the caller's transaction, after the child is locked."""
        exercise = await self._exercise(connection, params, tutor=tutor)
        if len(answer) > 500 and exercise["checker_version"] != BLANK_CHECKER:
            raise Failure.INVALID_REQUEST.error()
        exam = None
        if exercise["source_kind"] == "authored":
            exam = await exam_for_item(
                connection, params, exercise["item_version_id"], exercise["exam_round"]
            )
        if review_only and (exam is not None or exercise["review_due_at"] is None):
            raise Failure.INVALID_REQUEST.error()
        is_assignment = exercise["source_kind"] == "authored" and exercise["review_due_at"] is None
        prior = await _first(
            connection,
            """
            SELECT id, exercise_id, item_version_id, response, response_mode, checker_version, attempt_kind, fresh,
                   outcome, review_status, submitted_at,earned_marks
            FROM learning_attempts
            WHERE household_id = :household AND child_id = :child AND request_key = :key
            """,
            params,
        )
        if prior:
            if (prior["exercise_id"], prior["response"], prior["response_mode"]) != (
                params["exercise"],
                answer,
                response_mode,
            ):
                raise Failure.REQUEST_CONFLICT.error()
            receipt = _attempt({**prior, "dictation_round": exercise["dictation_round"]})
            if exam is not None:
                return _exam_receipt(receipt)
            if is_assignment and await can_play(
                connection, params, item=exercise["item_version_id"]
            ):
                receipt.feedback = choice_feedback(exercise, receipt.outcome)
            return receipt
        if await _first(
            connection, "SELECT id FROM learning_attempts WHERE exercise_id = :exercise", params
        ):
            raise Failure.ATTEMPT_CLOSED.error()
        is_recall = exercise["review_due_at"] is not None
        if is_assignment and not await can_play(
            connection, params, item=exercise["item_version_id"]
        ):
            raise Failure.NOT_FOUND.error()
        if (
            exam is not None
            and exam_finalize_at is None
            and not exam_running(exam, self.clock.now())
        ):
            raise Failure.EXAM_TIME_ENDED.error()
        is_repeat = exercise["dictation_round"] is not None
        if is_recall and not await connection.scalar(
            text(f"""
            SELECT EXISTS (
                SELECT 1 FROM review_cards c WHERE household_id = :household AND child_id = :child
                  AND item_version_id = :item AND due_at = :due AND due_at <= :now
                  AND {memory.review_access("c.item_version_id")}
                  AND CAST(:day AS date) = {memory.LEARNING_DAY}
            )
        """),
            {
                **params,
                "item": exercise["item_version_id"],
                "due": exercise["review_due_at"],
                "now": self.clock.now(),
                "day": exercise["review_day"],
            },
        ):
            raise Failure.ATTEMPT_CLOSED.error()
        history = await _first(
            connection,
            """
            SELECT COALESCE(bool_or(e.hinted_at IS NOT NULL), false) AS helped,
                   COALESCE(bool_or(a.id IS NOT NULL), false) AS answered
            FROM learning_exercises e
            JOIN item_versions v ON v.id = e.item_version_id
            LEFT JOIN learning_attempts a ON a.exercise_id = e.id
            WHERE e.household_id = :household AND e.child_id = :child
                AND e.id <> :exercise AND v.item_id = :item
            """,
            {**params, "item": exercise["item_id"]},
        )
        earned = None
        maximum = exercise["max_marks"]
        if response_mode != "typed":
            if exam is not None or not (
                response_mode == "paper"
                and exercise["deck"] == "dictation"
                and answer == "written_on_paper"
                or response_mode == "audio_skip"
                and exercise["audio"]
                and answer == "audio_unavailable"
            ):
                raise Failure.INVALID_REQUEST.error()
            outcome, review = "unassessed", "needs_review"
        else:
            checker = exercise["checker_version"]
            if (
                checker == BLANK_CHECKER
                and not valid_blanks(answer, exercise["accepted_answer"])
                or checker in INK_CHECKERS
                and not ink_paths(answer)
                or checker == GRAPH_CHECKER
                and not plot_points(answer, exercise["details"].get("interaction", {}).get("grid"))
            ):
                raise Failure.INVALID_REQUEST.error()
            if exercise["checker_version"] in INDEXED_CHECKERS and not valid_indexed_response(
                exercise["checker_version"],
                answer,
                exercise["prompt"],
                exercise["choices"],
            ):
                raise Failure.INVALID_REQUEST.error()
            outcome, review = evaluate(
                exercise["kind"],
                exercise["accepted_answer"],
                answer,
                exercise["checker_version"],
                tuple(exercise["variants"] or ()),
            )
            if exercise["question_type"] == "short_answer" and outcome == "incorrect":
                outcome, review = "unassessed", "needs_review"
            if maximum is not None and outcome in ("correct", "incorrect"):
                earned = Decimal(maximum if outcome == "correct" else 0)
                details = exercise["details"]
                if outcome == "incorrect" and details.get("partial_credit"):
                    earned = partial_marks(
                        exercise["checker_version"],
                        exercise["accepted_answer"],
                        answer,
                        maximum,
                        details.get("part_marks"),
                    )
                    if earned:
                        outcome = "partial"
        attempt_kind = (
            "exam"
            if exam is not None
            else "assisted"
            if exercise["hinted_at"] or (not (is_recall or is_repeat) and history["helped"])
            else "independent"
        )
        row = await _first(
            connection,
            """
            INSERT INTO learning_attempts (
                id, household_id, child_id, exercise_id, item_version_id, request_key, response, response_mode,
                attempt_kind, fresh, outcome, review_status, checker_version, submitted_at,earned_marks
            ) VALUES (
                :id, :household, :child, :exercise, :version, :key, :answer, :mode,
                :kind, :fresh, :outcome, :review, :checker, :submitted,:earned
            )
            RETURNING id, exercise_id, item_version_id, response, response_mode, checker_version,
                      attempt_kind, fresh, outcome, review_status, submitted_at,earned_marks
            """,
            {
                **params,
                "id": uuid4(),
                "version": exercise["item_version_id"],
                "answer": answer,
                "mode": response_mode,
                "kind": attempt_kind,
                "fresh": not (is_recall or is_repeat or history["helped"] or history["answered"]),
                "outcome": outcome,
                "review": review,
                "checker": exercise["checker_version"],
                "submitted": exam_finalize_at or self.clock.now(),
                "earned": earned,
            },
        )
        await ledger.execute(
            connection,
            "UPDATE learning_exercises SET draft_response=NULL WHERE id=:exercise",
            **params,
        )
        if exam is None and refresh_memory:
            await memory.refresh_cards(
                connection, {"household": actor.household_id, "child": child_id}
            )
        receipt = _attempt({**row, "dictation_round": exercise["dictation_round"]})
        if exam is not None:
            return _exam_receipt(receipt)
        if is_assignment:
            receipt.feedback = choice_feedback(exercise, receipt.outcome)
        return receipt

    async def attempts(
        self, actor: Actor, child_id: UUID, after: UUID | None, limit: int
    ) -> list[dto.AttemptView]:
        async with self.engine.connect() as connection:
            await self.identity.scoped_child(connection, actor, child_id)
            rows = await connection.execute(
                text(f"""
                    SELECT a.id, a.exercise_id, a.item_version_id, a.response, a.response_mode, a.checker_version,
                           a.attempt_kind, a.fresh, a.submitted_at, e.dictation_round,
                           {EFFECTIVE_OUTCOME} AS outcome, COALESCE(revision.revision, 0) AS revision,
                           CASE WHEN revision.revision IS NULL THEN ai.outcome END AS ai_suggestion,
                           CASE WHEN revision.revision IS NULL THEN ai.criteria END AS ai_criteria,
                           ai.transcript AS recognition_text,ai.confidence AS recognition_confidence,
                           {memory.effective_marks("pi.marks")} AS earned_marks,
                           CASE WHEN revision.revision IS NULL THEN a.review_status ELSE 'corrected' END AS review_status,
                           EXISTS (
                             SELECT 1 FROM practice_set_items i JOIN practice_exam_runs r ON r.set_id=i.set_id
                             WHERE i.item_version_id=a.item_version_id AND r.finished_at IS NULL AND r.deadline>:now
                           ) AS exam_locked
                    FROM learning_attempts a
                    JOIN learning_exercises e ON e.id = a.exercise_id
                    LEFT JOIN practice_set_items pi ON pi.item_version_id=a.item_version_id
                    LEFT JOIN exercise_ai_assessments ai ON ai.attempt_id = a.id
                    {EFFECTIVE_REVISION}
                    WHERE a.household_id = :household AND a.child_id = :child
                        AND (CAST(:after AS uuid) IS NULL OR a.id > :after)
                    ORDER BY a.id LIMIT :limit
                """),
                {
                    "household": actor.household_id,
                    "child": child_id,
                    "after": after,
                    "limit": limit,
                    "now": self.clock.now(),
                },
            )
            return [
                _exam_receipt(dto.AttemptView.model_validate(item))
                if actor.role == "child" and item["exam_locked"]
                else dto.AttemptView.model_validate(item)
                for item in rows.mappings()
            ]

    async def evidence(
        self,
        actor: Actor,
        child_id: UUID,
        before: UUID | None,
        limit: int,
        language: dto.PracticeLanguage,
        *,
        group: str | None = None,
        independent: bool = False,
        period: dto.ReportPeriod | None = None,
        on_date: date | None = None,
        subject: str | None = None,
        outcome: dto.Outcome | None = None,
    ) -> list[dto.EvidenceEntry]:
        async with self.engine.connect() as db:
            await self.identity.scoped_child(db, actor, child_id)
            now = self.clock.now()
            start, end = (
                report_bounds(now, period or "today", on_date)
                if period or on_date
                else (None, None)
            )
            params = {
                "start": start,
                "end": end,
                "now": now,
                "household": actor.household_id,
                "child": child_id,
                "before": before,
                "limit": limit,
                "group": group,
                "subject": subject,
                "outcome": outcome,
                "independent": independent,
            }
            result = await db.execute(
                text(f"""
                WITH evidence AS (
                SELECT a.*, e.dictation_round, {EFFECTIVE_OUTCOME} AS effective_outcome,
                    {memory.effective_marks("task_group.marks")} AS effective_marks,
                    task_group.marks AS max_marks,ai.criteria AS ai_criteria,
                    ai.transcript AS recognition_text,ai.confidence AS recognition_confidence,
                    skill.label AS primary_skill, recall.review_attempts, recall.last_reviewed_at,
                    cards.due_at AS next_review_at,
                    CASE WHEN revision.revision IS NULL THEN ai.outcome END AS ai_suggestion,
                    COALESCE(revision.revision,0) AS revision, revision.reason AS correction_reason,
                    v.version AS item_version,v.source_reference,v.subject,v.language,
                    task_group.id AS task_id, task_group.title AS task_title,
                    task_group.question_type, task_group.primary_skill_id,
                    a.outcome AS original_outcome, {PRACTICE_FORMAT},
                    v.prompt AS question, v.kind, v.choices, coalesce(s.prompt_zh,m.prompt_zh,b.prompt_zh) AS prompt_zh,
                    coalesce(s.choices_zh,b.choices_zh) AS choices_zh, coalesce(m.steps_en,s.steps_en,b.steps_en) AS steps_en,
                    coalesce(m.steps_zh,s.steps_zh,b.steps_zh) AS steps_zh, ak.details, ak.accepted_answer,
                    ak.details->>'explanation' AS explanation
                FROM learning_attempts a JOIN learning_exercises e ON e.id=a.exercise_id
                JOIN item_versions v ON v.id=a.item_version_id
                JOIN item_answer_keys ak ON ak.item_version_id=v.id
                LEFT JOIN LATERAL (
                    SELECT p.id,p.title,p.questions->(pi.position-1)->>'format' AS question_type,
                           pi.primary_skill_id,pi.marks
                    FROM practice_set_items pi JOIN practice_sets p ON p.id=pi.set_id
                    WHERE pi.item_version_id=v.id AND p.household_id=a.household_id AND p.child_id=a.child_id
                    LIMIT 1
                ) task_group ON true
                LEFT JOIN exercise_skills skill ON skill.id=task_group.primary_skill_id AND skill.household_id=a.household_id
                LEFT JOIN review_cards cards ON (cards.household_id,cards.child_id,cards.item_version_id)
                    =(a.household_id,a.child_id,a.item_version_id)
                LEFT JOIN LATERAL (
                    SELECT count(*) AS review_attempts,max(recalled.submitted_at) AS last_reviewed_at
                    FROM learning_exercises re JOIN learning_attempts recalled ON recalled.exercise_id=re.id
                    WHERE (re.household_id,re.child_id,re.item_version_id)=(a.household_id,a.child_id,a.item_version_id)
                      AND re.review_due_at IS NOT NULL
                ) recall ON true
                LEFT JOIN subject_practice_items s ON s.item_version_id=v.id
                LEFT JOIN math_items m ON m.item_version_id=v.id
                LEFT JOIN tutor_bank b ON b.item_version_id=v.id
                LEFT JOIN exercise_ai_assessments ai ON ai.attempt_id=a.id
                {ITEM_VOICES}
                {EFFECTIVE_REVISION}
                WHERE a.household_id=:household AND a.child_id=:child
                  AND (CAST(:start AS timestamptz) IS NULL OR
                       (a.submitted_at >= :start AND a.submitted_at < :end AND a.submitted_at <= :now))
                ), scoped AS (
                    SELECT * FROM evidence a
                    WHERE (CAST(:subject AS text) IS NULL OR a.subject=:subject)
                      AND (CAST(:group AS text) IS NULL OR COALESCE(CAST(a.task_id AS text),'subject:'||a.subject)=:group
                        OR 'skill:'||CAST(a.primary_skill_id AS text)=:group)
                      AND (NOT :independent OR (a.fresh AND a.attempt_kind='independent' AND a.response_mode='typed'
                        AND a.effective_outcome <> 'unassessed' AND (a.revision>0 OR a.review_status='verified')))
                ), counted AS (
                    SELECT scoped.*,
                        count(*) OVER report_group AS task_answers,
                        count(*) FILTER (WHERE effective_outcome='correct') OVER report_group AS task_correct,
                        count(*) FILTER (WHERE effective_outcome='incorrect') OVER report_group AS task_wrong
                    FROM scoped
                    WINDOW report_group AS (PARTITION BY subject, CASE WHEN :independent THEN NULL ELSE task_id END)
                )
                SELECT * FROM counted a
                WHERE (CAST(:outcome AS text) IS NULL OR a.effective_outcome=:outcome)
                  AND (CAST(:before AS uuid) IS NULL OR (a.submitted_at,a.id)<(
                    SELECT b.submitted_at,b.id FROM learning_attempts b
                    WHERE b.id=:before AND b.child_id=:child AND b.household_id=:household))
                ORDER BY a.submitted_at DESC,a.id DESC LIMIT :limit
            """),
                params,
            )
            entries = []
            for raw in result.mappings():
                item = dict(raw)
                if language == "zh-HK" and item["prompt_zh"]:
                    item["question"] = item["prompt_zh"]
                    item["choices"] = item["choices_zh"] or item["choices"]
                translated_steps = item["steps_zh"] if language == "zh-HK" else None
                item["solution_steps"] = translated_steps or item["steps_en"] or []
                if item["answer_format"] in {
                    "long_answer",
                    "drawing",
                    "handwriting",
                    "spoken_answer",
                }:
                    item["solution_steps"] = [
                        item["accepted_answer"],
                        *item["details"].get("rubric", []),
                    ]
                if explanation := item["details"].get("explanation"):
                    item["solution_steps"].append(explanation)
                item["outcome"] = item["effective_outcome"]
                item["earned_marks"] = item["effective_marks"]
                if item["outcome"] == item["original_outcome"] and item["response_mode"] == "typed":
                    item["feedback"] = choice_feedback(item, item["outcome"])
                if item["revision"]:
                    item["review_status"] = "corrected"
                item["answer_label"] = response_label(
                    item["checker_version"], item["response"], item["choices"]
                )
                entries.append(dto.EvidenceEntry.model_validate(item))
            return entries

    async def correct(
        self, actor: Actor, attempt_id: UUID, change: dto.AssessmentChange, key: UUID
    ) -> dto.AttemptView:
        params = {"household": actor.household_id, "attempt": attempt_id}
        async with self.engine.begin() as connection:
            attempt = await _first(
                connection,
                """
                SELECT a.id, a.child_id, a.exercise_id, a.item_version_id, a.response, a.response_mode,
                       a.checker_version, a.attempt_kind, a.fresh, a.outcome, a.review_status,
                       a.submitted_at, e.dictation_round,pi.marks AS maximum
                FROM learning_attempts a JOIN learning_exercises e ON e.id = a.exercise_id
                LEFT JOIN practice_set_items pi ON pi.item_version_id=a.item_version_id
                WHERE a.household_id = :household AND a.id = :attempt
                """,
                params,
            )
            if attempt is None:
                raise Failure.NOT_FOUND.error()
            await self.identity.scoped_child(connection, actor, attempt["child_id"], lock=True)
            maximum = attempt["maximum"]
            marks = Decimal(str(change.earned_marks)) if change.earned_marks is not None else None
            if marks is not None and (
                maximum is None or change.outcome != "partial" or not 0 < marks < maximum
            ):
                raise Failure.INVALID_REQUEST.error()
            score = (
                marks
                if change.outcome == "partial"
                else (
                    maximum
                    if change.outcome == "correct"
                    else 0
                    if change.outcome == "incorrect" and maximum is not None
                    else None
                )
            )
            prior = await _first(
                connection,
                """
                SELECT revision, outcome, reason, parent_id,earned_marks FROM assessment_revisions
                WHERE household_id = :household AND attempt_id = :attempt AND request_key = :key
                """,
                {**params, "key": key},
            )
            revision = change.expected_revision + 1
            if prior:
                if (
                    prior["revision"],
                    prior["outcome"],
                    prior["reason"],
                    prior["parent_id"],
                    prior["earned_marks"],
                ) != (
                    revision,
                    change.outcome,
                    change.reason,
                    actor.id,
                    marks,
                ):
                    raise Failure.REQUEST_CONFLICT.error()
                return _attempt({**attempt, "earned_marks": score}, revision, change.outcome)
            latest = await connection.scalar(
                text("""
                    SELECT COALESCE(max(revision), 0) FROM assessment_revisions
                    WHERE household_id = :household AND attempt_id = :attempt
                """),
                params,
            )
            if latest != change.expected_revision:
                raise Failure.VERSION_CONFLICT.error()
            await connection.execute(
                text("""
                    INSERT INTO assessment_revisions (
                        attempt_id, revision, household_id, parent_id, request_key, outcome, reason, created_at,earned_marks
                    ) VALUES (:attempt, :revision, :household, :parent, :key, :outcome, :reason, :created,:marks)
                """),
                {
                    **params,
                    "revision": revision,
                    "parent": actor.id,
                    "key": key,
                    "outcome": change.outcome,
                    "reason": change.reason,
                    "created": self.clock.now(),
                    "marks": marks,
                },
            )
            await memory.refresh_cards(
                connection, {"household": actor.household_id, "child": attempt["child_id"]}
            )
            return _attempt({**attempt, "earned_marks": score}, revision, change.outcome)
