from datetime import timedelta
from math import ceil
from uuid import uuid5

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.identity.errors import Failure
from app.learning.contracts import ExerciseView, ReviewItemView
from app.learning.grading import complete_draft
from app.learning.memory_store import EFFECTIVE_OUTCOME, EFFECTIVE_REVISION, effective_marks
from app.learning.playback import question_at, saved_answer
from app.practice_sets import contracts as dto
from app.tasks.audio import ITEM_VOICES


async def can_play(db, scope, *, practice=None, item=None, version=None) -> bool:
    return bool(
        await db.scalar(
            text("""
            SELECT 1 FROM task_assignments a JOIN household_tasks t ON (t.household_id,t.id)=(a.household_id,a.task_id)
            JOIN practice_sets p ON p.id=a.practice_id
            WHERE a.household_id=:household AND a.child_id=:child AND a.removed_at IS NULL
              AND t.enabled AND t.deleted_at IS NULL
              AND (CAST(:practice AS uuid) IS NULL OR (p.id=:practice AND p.version=:version))
              AND (CAST(:item AS uuid) IS NULL OR EXISTS (
                SELECT 1 FROM practice_set_items i WHERE i.set_id=p.id AND i.item_version_id=:item
              ))
            LIMIT 1
        """),
            {
                **scope,
                "practice": practice,
                "item": item,
                "version": version,
            },
        )
    )


async def exam_for_item(db, scope, item, round=None):
    return await row(
        db,
        """
        SELECT s.id,r.deadline,r.finished_at FROM practice_sets s
        JOIN practice_set_items i ON i.set_id=s.id
        LEFT JOIN LATERAL (
          SELECT deadline,finished_at FROM practice_exam_runs
          WHERE set_id=s.id AND (CAST(:round AS integer) IS NULL OR round=:round)
          ORDER BY round DESC LIMIT 1
        ) r ON true
        WHERE i.item_version_id=:item AND s.household_id=:household AND s.child_id=:child
          AND s.exam_minutes IS NOT NULL
    """,
        **scope,
        item=item,
        round=round,
    )


def exam_running(exam, now) -> bool:
    return bool(
        exam and exam["deadline"] and exam["finished_at"] is None and now < exam["deadline"]
    )


async def active_exam(db, scope, now):
    return await db.scalar(
        text("""
        SELECT s.id FROM practice_exam_runs r JOIN practice_sets s ON s.id=r.set_id
        JOIN task_assignments a ON a.practice_id=s.id
        JOIN household_tasks t ON a.task_id=t.id
        WHERE s.household_id=:household AND s.child_id=:child
          AND r.finished_at IS NULL AND r.deadline>:now
          AND a.removed_at IS NULL AND t.enabled AND t.deleted_at IS NULL
        LIMIT 1
    """),
        {**scope, "now": now},
    )


async def exam_run(db, scope, practice, minutes, now, action, finalize):
    if (active := await active_exam(db, scope, now)) is not None and active != practice:
        raise Failure.EXAM_IN_PROGRESS.error()
    run = await row(
        db,
        """
        SELECT round,deadline,finished_at,flagged FROM practice_exam_runs
        WHERE set_id=:set ORDER BY round DESC LIMIT 1
        """,
        set=practice,
    )
    if action and (run is None or run["round"] != action.round):
        if run and action.action == "retake" and run["round"] == action.round + 1:
            return dict(run)
        raise Failure.VERSION_CONFLICT.error()
    if (
        run
        and run["finished_at"] is None
        and (now >= run["deadline"] or (action and action.action == "submit"))
    ):
        await finalize(db, scope, practice, run, now)
        finished_at = min(now, run["deadline"])
        await execute(
            db,
            """UPDATE practice_exam_runs SET finished_at=:finished
               WHERE set_id=:set AND round=:round""",
            set=practice,
            round=run["round"],
            finished=finished_at,
        )
        run = {**run, "finished_at": finished_at}
    if run is None or (action and action.action == "retake"):
        if exam_running(run, now):
            raise Failure.EXAM_IN_PROGRESS.error()
        round = run["round"] + 1 if run else 1
        run = await row(
            db,
            """INSERT INTO practice_exam_runs(set_id,round,started_at,deadline)
               VALUES (:set,:round,:now,:deadline) RETURNING round,deadline,finished_at,flagged""",
            set=practice,
            round=round,
            now=now,
            deadline=now + timedelta(minutes=minutes),
        )
        if round > 1:
            await execute(
                db,
                "UPDATE task_assignments SET completed_at=NULL WHERE practice_id=:set",
                set=practice,
            )
        await execute(
            db,
            """UPDATE tutor_turns SET status='suppressed',owner=NULL,lease_until=NULL
               WHERE child_id=:child AND status='pending'""",
            **scope,
        )
        return dict(run)
    run = dict(run)
    if action and action.action in {"flag", "unflag"} and exam_running(run, now):
        flags = set(run["flagged"])
        if action.action == "flag":
            flags.add(action.position)
        else:
            flags.discard(action.position)
        run["flagged"] = sorted(flags)
        await execute(
            db,
            "UPDATE practice_exam_runs SET flagged=:flags WHERE set_id=:set AND round=:round",
            set=practice,
            round=run["round"],
            flags=run["flagged"],
        )
    return run


async def exam_view(db, scope, practice, now, run, items):
    finished = not exam_running(run, now)
    marks, pending = None, 0
    if finished:
        scores = await row(
            db,
            f"""
            SELECT coalesce(sum({effective_marks("i.marks")}),0) AS earned,
                   coalesce(sum(i.marks) FILTER (WHERE {EFFECTIVE_OUTCOME}='unassessed'),0) AS pending
            FROM learning_attempts a
            JOIN learning_exercises e ON e.id=a.exercise_id
            JOIN practice_set_items i ON i.item_version_id=a.item_version_id
            {EFFECTIVE_REVISION}
            WHERE i.set_id=:set AND a.household_id=:household AND a.child_id=:child
              AND a.attempt_kind='exam' AND e.exam_round=:round
        """,
            **scope,
            set=practice,
            round=run["round"],
        )
        marks, pending = scores["earned"], scores["pending"]
    return dto.ExamProgress(
        deadline=run["deadline"],
        seconds_left=0 if finished else ceil((run["deadline"] - now).total_seconds()),
        finished=finished,
        marks=marks,
        pending_marks=pending,
        round=run["round"],
        flagged=run["flagged"],
        answered=[i for i, item in enumerate(items, 1) if item["done"] or complete_draft(item)],
        max_marks=await db.scalar(
            text("SELECT coalesce(sum(marks),0) FROM practice_set_items WHERE set_id=:set"),
            {"set": practice},
        ),
    )


async def next_question(
    db, scope, practice, version, now, position=None, *, action=None, finalize
) -> dto.AssignedPractice:
    if not await can_play(db, scope, practice=practice, version=version):
        raise Failure.NOT_FOUND.error()
    minutes = await db.scalar(
        text("SELECT exam_minutes FROM practice_sets WHERE id=:id"), {"id": practice}
    )
    if action and minutes is None:
        raise Failure.INVALID_REQUEST.error()
    run = await exam_run(db, scope, practice, minutes, now, action, finalize) if minutes else None
    round = run["round"] if run else 1
    result = await execute(
        db,
        f"""
        SELECT v.id,v.item_id,v.version,v.kind,v.language,v.prompt,
               v.choices,v.source_kind,v.source_reference,k.checker_version,k.hint <> '' AS has_hint,
               k.details ? 'explanation' AS has_explanation,
               CASE WHEN revision.outcome IS NULL OR revision.outcome = a.outcome
                    THEN k.accepted_answer END AS accepted_answer,
               k.details->>'explanation' AS explanation,
               v.subject,
               p.questions->(i.position-1)->>'format' AS question_type,
               p.questions->(i.position-1)->'section' AS section,i.marks,
               k.details->'interaction' AS interaction,
               link.snapshot->>'instructions' AS instructions,
               e.id AS exercise_id, e.hinted_at IS NOT NULL AS assisted,e.draft_response,
               a.id IS NOT NULL AS done, a.id IS NOT NULL AS submitted,
               a.response,a.response_mode,a.attempt_kind,{EFFECTIVE_OUTCOME} AS outcome,
               {effective_marks("i.marks")} AS earned_marks,
               CASE WHEN revision.revision IS NULL THEN ai.outcome END AS ai_suggestion,
               CASE WHEN revision.revision IS NULL THEN ai.criteria END AS ai_criteria,
               ai.transcript AS recognition_text,ai.confidence AS recognition_confidence,
               coalesce(speech.voices,'[]'::jsonb) AS voices
        FROM practice_set_items i JOIN item_versions v ON v.id=i.item_version_id
        JOIN practice_sets p ON p.id=i.set_id
        JOIN task_assignments link ON link.practice_id=p.id
        JOIN item_answer_keys k ON k.item_version_id=v.id
        LEFT JOIN learning_exercises e ON e.item_version_id=i.item_version_id
          AND e.household_id=:household AND e.child_id=:child
          AND e.review_due_at IS NULL AND e.dictation_round IS NULL AND e.exam_round=:round
        LEFT JOIN learning_attempts a ON a.exercise_id=e.id
        LEFT JOIN exercise_ai_assessments ai ON ai.attempt_id=a.id
        {EFFECTIVE_REVISION}
        {ITEM_VOICES}
        WHERE i.set_id=:practice ORDER BY i.position
        """,
        **scope,
        practice=practice,
        round=round,
    )
    items = result.mappings().all()
    progress = dto.AssignedPractice(
        completed=sum(item["done"] for item in items),
        total=len(items),
        instructions=items[0]["instructions"] or "" if items else "",
    )
    selected, current = question_at(items, position)
    if run:
        progress.exam = await exam_view(db, scope, practice, now, run, items)
        if progress.exam.finished:
            await complete_assignment(db, scope, practice, now)
            if position is None and not (action and action.action == "paper"):
                return progress
        elif current is None:
            selected, current = question_at(items, progress.total)
    finished = progress.exam is not None and progress.exam.finished
    if action and action.action == "paper":
        progress.paper_questions = [
            await paper_question(db, scope, item, i, minutes, finished, round)
            for i, item in enumerate(items, 1)
        ]
        return progress
    if current is None:
        await complete_assignment(db, scope, practice, now)
        return progress
    question = await paper_question(db, scope, current, selected, minutes, finished, round)
    return progress.model_copy(update=dict(question))


async def paper_question(db, scope, current, selected, minutes, finished, round):
    question = dto.PaperQuestion(
        position=selected, section=current["section"], marks=current["marks"]
    )
    exercise = current["exercise_id"]
    if exercise is None and not finished:
        key = f"assigned:{current['id']}"
        exercise = uuid5(scope["child"], key if round == 1 else f"{key}:{round}")
        await execute(
            db,
            """
            INSERT INTO learning_exercises (id,household_id,child_id,item_version_id,open_key,exam_round)
            VALUES (:id,:household,:child,:item,:key,:round) ON CONFLICT (id) DO NOTHING
            """,
            **scope,
            id=exercise,
            item=current["id"],
            key=uuid5(exercise, "open"),
            round=round,
        )
    if exercise is not None:
        question.exercise = ExerciseView(
            id=exercise,
            item_version_id=current["id"],
            assisted=current["assisted"],
            submitted=current["done"],
            answer=saved_answer(current, reveal=minutes is None or finished, include_feedback=True),
            draft_response=current["draft_response"] if not finished else None,
        )
    checker = current["checker_version"]
    question.item = ReviewItemView.model_validate(
        {
            **current,
            "source": {"kind": current["source_kind"], "reference": current["source_reference"]},
            "answer_format": (
                "fraction"
                if checker == "math:fraction:1"
                else "matching"
                if current["question_type"] == "label_diagram"
                else "multiple_choice"
                if current["question_type"] == "select_text"
                else "choice"
                if current["question_type"] == "listening"
                else checker.split(":")[1]
                if checker.startswith("exercise:")
                else "dictation"
                if current["voices"]
                else "text"
                if current["kind"] == "short_text"
                else current["kind"]
            ),
            "unit": None,
            "has_hint": minutes is None and current["has_hint"],
            "has_solution": minutes is None or (finished and current["done"]),
        }
    )
    return question


async def complete_assignment(db, scope, practice, now):
    await execute(
        db,
        """
        UPDATE task_assignments SET completed_at=:now
        WHERE household_id=:household AND child_id=:child AND practice_id=:practice
          AND completed_at IS NULL
    """,
        **scope,
        practice=practice,
        now=now,
    )
