import asyncio
import json
from collections import Counter
from datetime import timedelta
from hashlib import sha256
from time import monotonic
from uuid import uuid5

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.identity.errors import Failure, IdentityError
from app.practice_sets import rules, skills
from app.practice_sets.provider import BATCH_SIZE, draft_logger, exercise_instructions
from app.practice_sets.service import _publish_item
from app.tasks import adaptive_spelling, audio
from app.tasks import contracts as dto
from app.tasks.exercise_drafts import exercise_brief, generate
from app.tutor.external import EvaluationError

TASK_VISIBLE = """(
    :owner OR t.reviewed OR t.created_by=:parent
)"""
TASK_EDITABLE = """(
    :owner OR (t.created_by=:parent AND NOT EXISTS (
        SELECT 1 FROM task_assignments a WHERE (a.household_id,a.task_id)=(t.household_id,t.id)
            AND a.removed_at IS NULL AND NOT (a.child_id=ANY(CAST(:children AS uuid[])))
    ))
)"""


def payload(body):
    return body.model_dump(
        mode="json",
        exclude={
            "id",
            "audio_ready",
            "audio_total",
            "audio_issues",
            "audio_clips",
            "reviewed",
            "enabled",
            "version",
        },
    )


def task_view(record):
    view = dto.TaskView(
        **record["body"],
        id=record["id"],
        version=record["version"],
        enabled=record["enabled"],
        reviewed=record["reviewed"],
        audio_ready=record.get("audio_ready", 0),
        audio_issues=record.get("audio_issues", []),
        audio_clips=record.get("audio_clips", []),
    )
    return view.model_copy(update={"audio_total": 2 * len(view.spoken_words())})


def library_task_view(record):
    task = task_view(record)
    return dto.LibraryTask(
        **task.model_dump(),
        can_edit=record["can_edit"],
        assigned_child_ids=record["assigned_child_ids"],
        minimum_grade=max(
            (rules.calculation_grade(q.calculation) for q in task.questions if q.calculation),
            default=1,
        ),
    )


def assignment_view(record):
    snapshot = record["snapshot"]
    # Moving an assignment keeps its published questions, even after a library edit.
    minimum_grade = max(
        (
            rules.calculation_grade(dto.practice.Calculation.model_validate(q["calculation"]))
            for q in snapshot.get("questions", [])
            if q.get("calculation")
        ),
        default=1,
    )
    return dto.Assignment.model_validate({**snapshot, **record, "minimum_grade": minimum_grade})


async def owned_task(db, actor, task, *, lock=False):
    result = await row(
        db,
        f"SELECT t.*,a.audio_ready,a.audio_issues,a.audio_clips,{TASK_EDITABLE} AS can_edit FROM household_tasks t "
        + audio.AUDIO_STATUS
        + " WHERE t.household_id=:household AND t.id=:task AND t.deleted_at IS NULL"
        + f" AND {TASK_VISIBLE}"
        + (" FOR UPDATE OF t" if lock else ""),
        household=actor.household_id,
        task=task,
        parent=actor.id,
        owner=actor.is_family_owner,
        children=actor.child_filter,
    )
    if result is None:
        raise Failure.NOT_FOUND.error()
    return result


async def editable_task(db, actor, task):
    await owned_task(db, actor, task, lock=True)
    # Re-read the assignment scope after acquiring the same task lock used to assign.
    result = await owned_task(db, actor, task)
    if not result["can_edit"]:
        raise Failure.FAMILY_OWNER_REQUIRED.error()
    return result


async def active_assignment(db, actor, child, assignment):
    record = await row(
        db,
        """
        SELECT a.* FROM task_assignments a JOIN household_tasks t ON (t.household_id,t.id)=(a.household_id,a.task_id)
        WHERE a.household_id=:household AND a.child_id=:child AND a.id=:id
          AND t.enabled AND t.deleted_at IS NULL AND a.removed_at IS NULL
        FOR SHARE OF a,t
    """,
        household=actor.household_id,
        child=child,
        id=assignment,
    )
    if record is None:
        raise Failure.NOT_FOUND.error()
    return record


def validate_questions(body, grade=None):
    if not rules.text_allowed(body.title):
        raise Failure.PRACTICE_INVALID_QUESTIONS.error()
    for question in body.sentences:
        fields = [question.prompt, question.answer, *question.choices, *question.variants]
        if any(not rules.text_allowed(value) or "\x00" in value for value in fields):
            raise Failure.PRACTICE_INVALID_QUESTIONS.error()
        if rules.ANSWER_LABEL.search(question.prompt):
            raise Failure.PRACTICE_ANSWER_REVEALED.error()
    if body.kind == "practice" and not body.english_pack:
        try:
            rules.validate(
                body.questions, body.subject, grade or body.grade or 6, (), tuple(body.passages)
            )
        except rules.AnswerRevealed:
            raise Failure.PRACTICE_ANSWER_REVEALED.error() from None
        except ValueError:
            raise Failure.PRACTICE_INVALID_QUESTIONS.error() from None


async def put_task(db, actor, task, body, now, *, reviewed=True):
    validate_questions(body)
    if reviewed:
        body = await skills.save_labels(db, actor.household_id, body)
    inserted = await row(
        db,
        """
        INSERT INTO household_tasks(id,household_id,title,subject,kind,body,enabled,reviewed,created_at,created_by)
        VALUES (:id,:household,:title,:subject,:kind,CAST(:body AS jsonb),:enabled,:reviewed,:now,:parent)
        ON CONFLICT (id) DO NOTHING RETURNING *
    """,
        id=task,
        parent=actor.id,
        household=actor.household_id,
        title=body.title,
        subject=body.subject,
        kind=body.kind,
        body=json.dumps(payload(body)),
        enabled=body.enabled,
        now=now,
        reviewed=reviewed,
    )
    if inserted:
        if reviewed:
            await audio.enqueue(db, actor.household_id, task_view(inserted))
            await adaptive_spelling.enqueue(db, task_view(inserted))
        return task_view(await owned_task(db, actor, task))
    saved = await owned_task(db, actor, task)
    if not actor.is_family_owner and saved["created_by"] != actor.id:
        raise Failure.REQUEST_CONFLICT.error()
    if (
        payload(dto.TaskInput.model_validate(saved["body"])) != payload(body)
        or saved["enabled"] != body.enabled
    ):
        raise Failure.REQUEST_CONFLICT.error()
    return task_view(saved)


async def edit_task(db, actor, task, body):
    saved = await editable_task(db, actor, task)
    if saved["kind"] != body.kind or (saved["body"].get("script") and not body.script):
        raise Failure.INVALID_REQUEST.error()
    body = await skills.save_labels(db, actor.household_id, body)
    same = payload(dto.TaskInput.model_validate(saved["body"])) == payload(body)
    refresh_audio = (
        same
        and body.enabled
        and body.version == saved["version"]
        and await audio.needs_punctuation_audio(db, task, body)
    )
    if (
        same
        and not refresh_audio
        and saved["reviewed"]
        and saved["enabled"] == body.enabled
        and body.version in (saved["version"], saved["version"] - 1)
    ):
        return task_view(saved)
    if saved["version"] != body.version:
        raise Failure.VERSION_CONFLICT.error()
    validate_questions(body)
    updated = await row(
        db,
        """
        UPDATE household_tasks SET title=:title,subject=:subject,body=CAST(:body AS jsonb),enabled=:enabled,reviewed=true,
          version=version+:bump WHERE id=:task RETURNING *
    """,
        task=task,
        title=body.title,
        subject=body.subject,
        body=json.dumps(payload(body)),
        enabled=body.enabled,
        bump=int(not same or refresh_audio),
    )
    await audio.enqueue(db, actor.household_id, task_view(updated))
    await adaptive_spelling.enqueue(db, task_view(updated))
    return task_view(await owned_task(db, actor, task))


async def assign_task(db, identity, actor, task, body):
    # Lock children in stable order before the task. Learning routes use the same child lock.
    profiles = [
        await identity.scoped_child(db, actor, child, lock=True)
        for child in sorted(set(body.children))
    ]
    record = await owned_task(db, actor, task, lock=True)
    spec = task_view(record)
    if not spec.enabled or not spec.reviewed or spec.version != body.version:
        raise Failure.VERSION_CONFLICT.error()
    if spec.audio_ready != spec.audio_total:
        raise Failure.DICTATION_AUDIO_REQUIRED.error()
    now = identity.clock.now()
    return [
        await _assign_version(db, actor, task, spec, profile, now, body.due_on)
        for profile in profiles
    ]


async def _assign_version(db, actor, task, spec, profile, now, due_on):
    if not profile["enabled"]:
        raise Failure.CHILD_DISABLED.error()
    child = profile["id"]
    validate_questions(spec, profile["grade"])
    assignment = uuid5(task, f"{child}:{spec.version}")
    scope = dict(household=actor.household_id, child=child, task=task, id=assignment, now=now)
    await execute(
        db,
        """
        UPDATE task_assignments SET removed_at=:now
        WHERE household_id=:household AND child_id=:child AND task_id=:task AND id<>:id AND removed_at IS NULL
    """,
        **scope,
    )
    existing = await row(db, "SELECT * FROM task_assignments WHERE id=:id", id=assignment)
    practice = None
    if spec.kind == "practice" and not spec.english_pack and existing is None:
        practice = uuid5(assignment, "graded-practice")
        published = await row(
            db,
            """
            INSERT INTO practice_sets(id,household_id,child_id,subject,language,title,questions,
                version,created_at,approved_at,exam_minutes)
            VALUES (:practice,:household,:child,:subject,:language,:title,CAST(:questions AS jsonb),
                1,:now,:now,:minutes) RETURNING *
        """,
            **scope,
            practice=practice,
            subject=spec.subject,
            language=spec.language,
            title=spec.title,
            questions=json.dumps(payload(spec)["questions"]),
            minutes=spec.exam_minutes,
        )
        passages = {passage.id: passage.text for passage in spec.passages}
        for position, question in enumerate(spec.questions, start=1):
            await _publish_item(
                db,
                published,
                question,
                position,
                passages.get(question.passage_id),
                shuffle=spec.shuffle_options,
            )
    saved = await row(
        db,
        """
        INSERT INTO task_assignments(id,household_id,child_id,task_id,task_version,snapshot,practice_id,assigned_at,due_on)
        VALUES (:id,:household,:child,:task,:version,CAST(:snapshot AS jsonb),:practice,:now,:due)
        ON CONFLICT (id) DO UPDATE SET removed_at=NULL,due_on=EXCLUDED.due_on RETURNING *
    """,
        **scope,
        version=spec.version,
        snapshot=json.dumps(payload(spec)),
        practice=practice,
        due=due_on,
    )
    return assignment_view({**saved, "voices": await audio.voices_for(db, saved)})


async def edit_assignment(db, identity, actor, task, assignment, body):
    scope = dict(household=actor.household_id, task=task, id=assignment)
    query = """SELECT * FROM task_assignments
        WHERE household_id=:household AND task_id=:task AND id=:id AND removed_at IS NULL"""
    original = await row(db, query, **scope)
    if original is None:
        raise Failure.NOT_FOUND.error()
    children = {
        child: await identity.scoped_child(db, actor, child, lock=True)
        for child in sorted({original["child_id"], body.child_id})
    }
    template = await owned_task(db, actor, task, lock=True)
    original = await row(db, query + " FOR UPDATE", **scope)
    if original is None:
        raise Failure.NOT_FOUND.error()
    if body.child_id == original["child_id"]:
        saved = await row(
            db,
            """
            UPDATE task_assignments SET due_on=:due WHERE id=:id RETURNING *
        """,
            id=assignment,
            due=body.due_on,
        )
        return assignment_view({**saved, "voices": await audio.voices_for(db, saved)})

    existing = await row(
        db,
        """
        SELECT id FROM task_assignments WHERE household_id=:household AND task_id=:task
          AND child_id=:child AND removed_at IS NULL
    """,
        **scope,
        child=body.child_id,
    )
    if existing is not None or not template["enabled"]:
        raise Failure.VERSION_CONFLICT.error()
    spec = dto.TaskInput.model_validate(
        {
            **original["snapshot"],
            "version": original["task_version"],
        }
    )
    now = identity.clock.now()
    result = await _assign_version(db, actor, task, spec, children[body.child_id], now, body.due_on)
    await execute(
        db,
        """
        UPDATE task_assignments SET removed_at=:now WHERE id=:id
    """,
        id=assignment,
        now=now,
    )
    return result


async def draft_aliases(db, household, body, attachments):
    aliases = await db.scalars(
        text("SELECT alias FROM children WHERE household_id=:household"), {"household": household}
    )
    names = list(aliases)
    if (
        (body.avoid_question and not rules.brief_allowed(body.avoid_question, names))
        or not rules.brief_allowed(body.prompt, names, allow_references=bool(attachments))
        or any(
            mime == "text/plain" and not rules.brief_allowed(data.decode("utf-8-sig"), names)
            for mime, data in attachments
        )
    ):
        raise Failure.PRACTICE_BRIEF_PRIVATE.error()
    return names


async def draft_task(identity, actor, key, body, provider, slots, *, request_id, attachments=()):
    remaining = Counter(body.counts)
    if body.words:
        remaining.subtract({"dictation": len(body.words)})
    remaining = +remaining
    model_needed = bool(remaining) or (body.question_count or 0) > sum(body.counts.values())
    if provider is None and model_needed:
        raise Failure.PRACTICE_AI_UNAVAILABLE.error()
    if attachments and not model_needed:
        raise Failure.INVALID_REQUEST.error()
    if not actor.is_family_owner:
        key = uuid5(actor.id, str(key))
    scope = {"household": actor.household_id, "key": key}
    extra = {
        name
        for name in ("question_count", "guidance", "shuffle_options")
        if not getattr(body, name)
    }
    brief = body.model_dump_json(exclude=extra)
    if attachments:
        brief += json.dumps([(mime, sha256(data).hexdigest()) for mime, data in attachments])
    fingerprint = identity.turn_request_tag(key, brief)
    total = body.question_count or sum(body.counts.values())
    if total > BATCH_SIZE:
        timeout = 165
    elif attachments:
        timeout = 115
    else:
        timeout = 82
    now = identity.clock.now()
    async with identity.engine.begin() as db:
        await execute(db, "SELECT id FROM households WHERE id=:household FOR UPDATE", **scope)
        prior = await row(
            db,
            "SELECT * FROM household_drafts WHERE household_id=:household AND request_key=:key",
            **scope,
        )
        if prior:
            if prior["fingerprint"] != fingerprint:
                raise Failure.REQUEST_CONFLICT.error()
            if prior["task_id"]:
                return task_view(await owned_task(db, actor, prior["task_id"]))
            if prior["lease_until"] > now:
                raise Failure.PRACTICE_DRAFT_BUSY.error()
        names = await draft_aliases(db, actor.household_id, body, attachments)
        candidates = (
            await skills.shortlist(db, actor.household_id, body, names) if model_needed else ()
        )
        lease = now + timedelta(seconds=timeout + 10)
        await execute(
            db,
            """
            INSERT INTO household_drafts(household_id,request_key,fingerprint,reserved_at,lease_until)
            VALUES (:household,:key,:fingerprint,:now,:lease)
            ON CONFLICT (household_id,request_key) DO UPDATE SET reserved_at=EXCLUDED.reserved_at,
                lease_until=EXCLUDED.lease_until
        """,
            **scope,
            fingerprint=fingerprint,
            now=now,
            lease=lease,
        )
    started = monotonic()
    draft_logger.info(
        "exercise_draft_started request_id=%s counts=%s requested_total=%s attachments=%s attachment_bytes=%d timeout_seconds=%d",
        request_id,
        body.counts,
        total or None,
        dict(Counter(mime for mime, _ in attachments)),
        sum(len(data) for _, data in attachments),
        timeout,
    )
    stage = "generation"
    try:
        if model_needed:
            async with asyncio.timeout(timeout):
                output = await generate(
                    body,
                    provider,
                    slots,
                    request_id=request_id,
                    attachments=attachments,
                    names=names,
                    skills=candidates,
                )
                generated = output.draft
        else:
            generated = None
        stage = "validation"
        spec = _assemble(body, generated)
        validate_questions(spec)
        stage = "save"
        async with identity.engine.begin() as db:
            held = await row(
                db,
                """
                SELECT 1 FROM household_drafts WHERE household_id=:household AND request_key=:key
                  AND lease_until=:lease AND lease_until>:now AND task_id IS NULL FOR UPDATE
            """,
                **scope,
                lease=lease,
                now=identity.clock.now(),
            )
            if not held:
                raise Failure.PRACTICE_DRAFT_BUSY.error()
            result = await put_task(
                db, actor, uuid5(actor.household_id, f"task-draft:{key}"), spec, now, reviewed=False
            )
            await execute(
                db,
                "UPDATE household_drafts SET task_id=:task WHERE household_id=:household AND request_key=:key",
                **scope,
                task=result.id,
            )
        draft_logger.info(
            "exercise_draft_saved request_id=%s elapsed_ms=%d",
            request_id,
            (monotonic() - started) * 1000,
        )
        return result
    except (TimeoutError, EvaluationError, ValueError, IdentityError) as error:
        match error:
            case TimeoutError():
                reason = "timeout"
            case EvaluationError():
                reason = error.reason
            case IdentityError():
                reason = error.failure.name
            case ValueError():
                reason = "invalid_draft"
        draft_logger.warning(
            "exercise_draft_failed request_id=%s stage=%s reason=%s elapsed_ms=%d",
            request_id,
            stage,
            reason,
            (monotonic() - started) * 1000,
        )
        if isinstance(error, IdentityError):
            raise
        raise Failure.PRACTICE_DRAFT_FAILED.error() from None
    finally:
        async with identity.engine.begin() as db:
            await execute(
                db,
                """
                UPDATE household_drafts SET lease_until=:now WHERE household_id=:household AND request_key=:key
                  AND task_id IS NULL AND lease_until=:lease
            """,
                **scope,
                now=identity.clock.now(),
                lease=lease,
            )


def external_prompt(body):
    brief = dict(
        practice_brief=exercise_brief(body),
        language=body.language,
        subject=body.subject,
        grade=body.grade,
        difficulty=body.difficulty,
        counts=body.counts,
        guidance=body.guidance,
        skills=[],
    )
    instructions = exercise_instructions(body.counts)
    if body.question_count and body.question_count > sum(body.counts.values()):
        instructions += (
            f"\nUse counts as minimums. Distribute exactly {body.question_count} questions "
            "across only those formats."
        )
    return instructions + "\n\n" + json.dumps(brief, ensure_ascii=False)


def import_exercise(body, names):
    draft = body.draft
    raw = body.response.strip()
    if raw.startswith("```") and raw.endswith("```"):
        raw = raw[3:-3].strip().removeprefix("json").strip()
    try:
        generated = dto.practice.GeneratedSet.model_validate_json(raw)
        counts = Counter(q.format for q in generated.questions)
        if (
            generated.language != draft.language
            or generated.subject != draft.subject
            or counts.keys() != draft.counts.keys()
            or any(counts[k] < n for k, n in draft.counts.items())
            or counts.total() != (draft.question_count or sum(draft.counts.values()))
            or draft.words
        ):
            raise ValueError("The result does not match the brief.")
        content = [
            generated.title,
            *(p.text for p in generated.passages),
            *(
                value
                for q in generated.questions
                for value in (*rules.question_text(q), q.primary_skill, q.secondary_skill)
            ),
        ]
        if any(value and not rules.brief_allowed(value, names) for value in content):
            raise ValueError("Use non-personal content.")
        rules.validate(
            generated.questions, draft.subject, draft.grade, (), tuple(generated.passages)
        )
        spec = _assemble(draft, generated)
        validate_questions(spec)
        return spec
    except (ValueError, RecursionError):
        raise Failure.PRACTICE_INVALID_QUESTIONS.error() from None


def _assemble(body, generated):
    subject, language = body.subject, body.language
    if generated and (generated.subject != subject or not generated.title):
        raise ValueError("The draft needs a title and the requested subject.")
    if body.sentence_practice:
        if (
            not generated
            or generated.passages
            or any(
                q.format != "short_answer" or q.rubric or not q.answer or not q.prompt
                for q in generated.questions
            )
        ):
            raise ValueError("Use independent sentence questions.")
        return dto.TaskInput(
            title=generated.title,
            subject=subject,
            kind="practice",
            grade=body.grade,
            english_pack="custom",
            sentences=[
                dto.SentenceQuestion(
                    mode="write", prompt=q.prompt, answer=q.answer, variants=q.variants
                )
                for q in generated.questions
            ],
        )
    questions = [dto.practice.QuestionDraft(format="dictation", answer=word) for word in body.words]
    if generated:
        questions.extend(generated.questions)
    title = (
        generated.title
        if generated
        else {"zh-HK": "默書", "zh-Hans": "听写"}.get(language, "Dictation")
    )
    if body.exam_minutes is None and all(question.format == "dictation" for question in questions):
        return dto.TaskInput(
            title=title,
            subject=subject,
            language=language,
            kind="dictation",
            grade=body.grade,
            words=[q.answer for q in questions],
        )
    return dto.TaskInput(
        title=title,
        subject=subject,
        language=language,
        kind="practice",
        grade=body.grade,
        shuffle_options=body.shuffle_options,
        questions=questions,
        exam_minutes=body.exam_minutes,
        passages=generated.passages if generated else [],
    )
