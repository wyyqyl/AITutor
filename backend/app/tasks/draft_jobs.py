import asyncio
import json
import logging
from base64 import b64decode
from datetime import timedelta
from hashlib import sha256
from uuid import uuid5

from sqlalchemy.exc import SQLAlchemyError

from app.focus.ledger import execute, row
from app.identity.errors import Failure, IdentityError
from app.identity.service import Actor
from app.practice_sets import skills
from app.tasks import adaptive_spelling
from app.tasks import contracts as dto
from app.tasks import service as tasks
from app.tasks.exercise_drafts import DraftResult, generate
from app.tutor.external import EvaluationError

logger = logging.getLogger("uvicorn.error.exercise_draft")
MODEL_SECONDS = 600
LEASE = timedelta(seconds=MODEL_SECONDS + 30)
INPUT_TTL = timedelta(days=1)
NOTICE_TTL = timedelta(minutes=10)
RECEIPT_TTL = timedelta(days=7)

_VIEWS = """
    SELECT j.id,j.task_id,j.subject,j.state,j.version,j.requested,j.saved,
        j.notification IS NOT NULL AND j.parent_id=:parent AS notify,
        j.state IN ('partial','failed') AND j.input IS NOT NULL AND j.expires_at>:now
            AND (j.task_id IS NULL OR (NOT t.reviewed AND t.version=j.task_version)) AS can_retry
    FROM exercise_draft_jobs j
    LEFT JOIN household_tasks t ON (t.household_id,t.id)=(j.household_id,j.task_id)
    WHERE j.household_id=:household AND j.state<>'closed' AND t.deleted_at IS NULL
        AND (:owner OR j.parent_id=:parent)
        AND (j.task_id IS NULL OR NOT t.reviewed OR j.state='complete')
"""


async def listing(db, actor, now):
    rows = await execute(
        db,
        _VIEWS + " ORDER BY (j.state IN ('queued','running')) DESC,j.updated_at DESC",
        household=actor.household_id,
        parent=actor.id,
        owner=actor.is_family_owner,
        now=now,
    )
    return [dto.DraftJobView.model_validate(record) for record in rows.mappings()]


async def _view(db, actor, job, now):
    record = await row(
        db,
        _VIEWS + " AND j.id=:job",
        job=job,
        household=actor.household_id,
        parent=actor.id,
        owner=actor.is_family_owner,
        now=now,
    )
    if record is None:
        raise Failure.NOT_FOUND.error()
    return dto.DraftJobView.model_validate(record)


async def _check_capacity(db, household):
    count = await row(
        db,
        "SELECT count(*) AS active FROM exercise_draft_jobs WHERE household_id=:household "
        "AND state IN ('queued','running')",
        household=household,
    )
    if count["active"] >= 3:
        raise Failure.PRACTICE_DRAFT_BUSY.error()


async def enqueue(identity, actor, key, body, attachments, *, push):
    job = uuid5(actor.scope_parent_id or actor.household_id, f"exercise-generation:{key}")
    spec = dto.AIDraft.model_validate(
        body.model_dump(exclude={"attachments", "references_are_non_personal", "notification"})
    )
    fingerprint = identity.turn_request_tag(
        key,
        spec.model_dump_json()
        + json.dumps([(mime, sha256(data).hexdigest()) for mime, data in attachments]),
    )
    now = identity.clock.now()
    async with identity.engine.begin() as db:
        await execute(
            db, "SELECT id FROM households WHERE id=:id FOR UPDATE", id=actor.household_id
        )
        existing = await row(
            db, "SELECT fingerprint FROM exercise_draft_jobs WHERE id=:job", job=job
        )
        if existing:
            if existing["fingerprint"] != fingerprint:
                raise Failure.REQUEST_CONFLICT.error()
            return await _view(db, actor, job, now)
        await _check_capacity(db, actor.household_id)
        await tasks.draft_aliases(db, actor.household_id, spec, attachments)
        await execute(
            db,
            """
            INSERT INTO exercise_draft_jobs
                (id,household_id,parent_id,fingerprint,subject,requested,state,
                 input,notification,created_at,updated_at,expires_at)
            VALUES (:job,:household,:parent,:fingerprint,:subject,:requested,'queued',
                    CAST(:input AS jsonb),CAST(:notification AS jsonb),:now,:now,:expires)
            """,
            job=job,
            household=actor.household_id,
            parent=actor.id,
            fingerprint=fingerprint,
            subject=spec.subject,
            requested=spec.question_count or sum(spec.counts.values()),
            input=body.model_dump_json(exclude={"notification", "references_are_non_personal"}),
            notification=body.notification.model_dump_json()
            if push and body.notification
            else None,
            now=now,
            expires=now + INPUT_TTL,
        )
        return await _view(db, actor, job, now)


async def retry(identity, actor, job, body, *, push):
    now = identity.clock.now()
    async with identity.engine.begin() as db:
        await execute(
            db, "SELECT id FROM households WHERE id=:id FOR UPDATE", id=actor.household_id
        )
        receipt = await row(
            db,
            "SELECT state FROM exercise_draft_jobs WHERE household_id=:household AND id=:job "
            "AND (:owner OR parent_id=:parent) FOR UPDATE",
            household=actor.household_id,
            job=job,
            parent=actor.id,
            owner=actor.is_family_owner,
        )
        if receipt is not None and receipt["state"] == "closed":
            raise Failure.DRAFT_RETRY_CLOSED.error()
        current = await _view(db, actor, job, now)
        if current.task_id is not None:
            await tasks.editable_task(db, actor, current.task_id)
        if body.version < current.version:
            return current
        if body.version != current.version or not current.can_retry:
            raise Failure.VERSION_CONFLICT.error()
        await _check_capacity(db, actor.household_id)
        await execute(
            db,
            """
            UPDATE exercise_draft_jobs SET state='queued',version=version+1,claims=0,parent_id=:parent,
                lease_until=NULL,updated_at=:now,notification=CAST(:notification AS jsonb)
            WHERE id=:job
            """,
            job=job,
            parent=actor.id,
            now=now,
            notification=body.notification.model_dump_json()
            if push and body.notification
            else None,
        )
        return await _view(db, actor, job, now)


async def mute(identity, actor, job):
    async with identity.engine.begin() as db:
        await execute(
            db,
            "UPDATE exercise_draft_jobs SET notification=NULL "
            "WHERE id=:job AND household_id=:household AND parent_id=:parent",
            job=job,
            household=actor.household_id,
            parent=actor.id,
        )


async def close_task_jobs(db, actor, task, now):
    await execute(
        db,
        """
        UPDATE exercise_draft_jobs SET state='closed',input=NULL,notification=NULL,
            lease_until=NULL,updated_at=:now
        WHERE household_id=:household AND task_id=:task AND state<>'closed'
        """,
        household=actor.household_id,
        task=task,
        now=now,
    )


async def _claim(engine, now):
    async with engine.begin() as db:
        await execute(
            db,
            """
            UPDATE exercise_draft_jobs
            SET state=CASE WHEN task_id IS NULL THEN 'failed' ELSE 'partial' END,
                updated_at=:now,lease_until=NULL
            WHERE state='running' AND lease_until<=:now AND claims>=2
            """,
            now=now,
        )
        return await row(
            db,
            """
            WITH next_job AS (
                SELECT j.id FROM exercise_draft_jobs j JOIN parent_memberships p ON p.id=j.parent_id
                WHERE p.household_id=j.household_id AND p.revoked_at IS NULL
                    AND j.input IS NOT NULL AND j.expires_at>:now
                    AND (j.state='queued' OR (j.state='running' AND j.lease_until<=:now))
                ORDER BY j.updated_at,j.id LIMIT 1 FOR UPDATE OF j SKIP LOCKED
            )
            UPDATE exercise_draft_jobs j SET state='running',updated_at=:now,lease_until=:lease,
                claims=claims+1 FROM next_job n WHERE j.id=n.id RETURNING j.*
            """,
            now=now,
            lease=now + LEASE,
        )


async def _task(db, actor, job, *, lock=False):
    if job["task_id"] is None:
        return None
    record = await tasks.owned_task(db, actor, job["task_id"], lock=lock)
    if record["reviewed"] or record["version"] != job["task_version"]:
        raise Failure.VERSION_CONFLICT.error()
    return tasks.task_view(record)


def _previous(task, body):
    if task is None:
        return None
    questions = task.questions
    if task.sentences:
        questions = [
            dto.practice.QuestionDraft(
                format="short_answer", prompt=q.prompt, answer=q.answer, variants=q.variants
            )
            for q in task.sentences
        ]
    if task.kind == "dictation":
        questions = [
            dto.practice.QuestionDraft(format="dictation", answer=word) for word in task.words
        ]
    questions = questions[len(body.words) :]
    return (
        dto.practice.GeneratedSet(title=task.title, questions=questions, passages=task.passages)
        if questions
        else None
    )


async def run_one(engine, clock, provider, slots):
    job = await _claim(engine, clock.now())
    if job is None:
        return False
    actor = Actor(job["parent_id"], job["household_id"], "parent", job["created_at"])
    saved = spec = output = None
    try:
        job_input = job["input"]
        attachments = tuple(
            (file["mime"], b64decode(file["data"])) for file in job_input["attachments"]
        )
        body = dto.AIDraft.model_validate(
            {k: v for k, v in job_input.items() if k != "attachments"}
        )
        if job["targets"] is not None:
            body = body.model_copy(update={"counts": job["targets"], "question_count": None})
        async with engine.connect() as db:
            saved = await _task(db, actor, job)
            names = await tasks.draft_aliases(db, actor.household_id, body, attachments)
            candidates = await skills.shortlist(db, actor.household_id, body, names)
        if provider is None:
            raise Failure.PRACTICE_AI_UNAVAILABLE.error()
        output = await generate(
            body,
            provider,
            slots,
            request_id=str(job["id"]),
            attachments=attachments,
            names=names,
            skills=candidates,
            previous=_previous(saved, body),
            deadline=MODEL_SECONDS,
        )
        if output.draft is not None or body.words:
            spec = tasks._assemble(body, output.draft)
            tasks.validate_questions(spec)
    except (EvaluationError, IdentityError, TimeoutError, ValueError) as error:
        reason = error.failure.name if isinstance(error, IdentityError) else type(error).__name__
        logger.warning("exercise_draft_job_error request_id=%s reason=%s", job["id"], reason)
        spec = None
    await _finish(engine, clock.now(), actor, job, spec, output)
    return True


async def _finish(engine, now, actor, job, spec, output: DraftResult | None):
    async with engine.begin() as db:
        held = await row(
            db,
            """
            SELECT j.id FROM exercise_draft_jobs j JOIN parent_memberships p ON p.id=j.parent_id
            WHERE j.id=:id AND p.household_id=j.household_id AND p.revoked_at IS NULL AND j.state='running'
                AND j.version=:version AND j.lease_until=:lease AND j.lease_until>:now
            FOR UPDATE OF j
            """,
            id=job["id"],
            version=job["version"],
            lease=job["lease_until"],
            now=now,
        )
        if held is None:
            return
        try:
            previous = await _task(db, actor, job, lock=True)
        except IdentityError:
            await execute(
                db,
                "UPDATE exercise_draft_jobs SET state='closed',input=NULL,notification=NULL,"
                "lease_until=NULL,updated_at=:now WHERE id=:id",
                id=job["id"],
                now=now,
            )
            return
        total = job["saved"]
        task_id, task_version = job["task_id"], job["task_version"]
        if spec is not None:
            total = len(spec.words or spec.sentences or spec.questions)
            if previous is None:
                saved = await tasks.put_task(db, actor, job["id"], spec, now, reviewed=False)
                task_id, task_version = saved.id, saved.version
            elif total > job["saved"]:
                # A retry only extends the version read before generation.
                task_version = previous.version + 1
                await execute(
                    db,
                    "UPDATE household_tasks SET title=:title,kind=:kind,body=CAST(:body AS jsonb),"
                    "version=:version WHERE id=:id AND household_id=:household",
                    title=spec.title,
                    kind=spec.kind,
                    body=json.dumps(tasks.payload(spec)),
                    version=task_version,
                    id=task_id,
                    household=actor.household_id,
                )
        state = "failed"
        if total:
            state = "complete" if total == job["requested"] else "partial"
        targets = output.targets if output is not None else job["targets"]
        await execute(
            db,
            """
            UPDATE exercise_draft_jobs SET state=:state,task_id=:task,task_version=:task_version,
                saved=:saved,updated_at=:now,lease_until=NULL,targets=CAST(:targets AS jsonb),
                input=CASE WHEN :state='complete' THEN NULL ELSE input END WHERE id=:id
            """,
            id=job["id"],
            state=state,
            task=task_id,
            task_version=task_version,
            saved=total,
            now=now,
            targets=json.dumps(targets) if targets is not None else None,
        )
        logger.info(
            "exercise_draft_job_finished request_id=%s state=%s saved=%d", job["id"], state, total
        )


async def _prune(engine, now):
    async with engine.begin() as db:
        await execute(
            db,
            """
            UPDATE exercise_draft_jobs SET input=NULL,lease_until=NULL,
                state=CASE WHEN task_id IS NULL THEN 'failed' ELSE 'partial' END
            WHERE input IS NOT NULL AND expires_at<=:now AND (lease_until IS NULL OR lease_until<=:now)
            """,
            now=now,
        )
        await execute(
            db,
            "UPDATE exercise_draft_jobs SET notification=NULL WHERE updated_at<=:cutoff "
            "AND notification IS NOT NULL AND state NOT IN ('queued','running')",
            cutoff=now - NOTICE_TTL,
        )
        await execute(
            db,
            "DELETE FROM exercise_draft_jobs WHERE updated_at<=:cutoff",
            cutoff=now - RECEIPT_TTL,
        )


async def notify_one(engine, clock, notifier):
    async with engine.begin() as db:
        record = await row(
            db,
            """
            SELECT j.id,j.notification FROM exercise_draft_jobs j
            JOIN parent_memberships p ON p.id=j.parent_id AND p.household_id=j.household_id
            LEFT JOIN household_tasks t ON (t.household_id,t.id)=(j.household_id,j.task_id)
            WHERE p.revoked_at IS NULL AND j.state IN ('complete','partial','failed') AND j.notification IS NOT NULL
                AND j.updated_at>:cutoff AND t.deleted_at IS NULL
            ORDER BY j.updated_at LIMIT 1 FOR UPDATE OF j SKIP LOCKED
            """,
            cutoff=clock.now() - NOTICE_TTL,
        )
        if record is None:
            return False
        await execute(
            db, "UPDATE exercise_draft_jobs SET notification=NULL WHERE id=:id", id=record["id"]
        )
    # A network timeout can be an accepted push. The Library remains the source of truth.
    await notifier.send(dto.DraftNotice.model_validate(record["notification"]))
    return True


async def serve(engine, clock, stop, provider, notifier):
    slots = asyncio.Semaphore(2)
    loop = asyncio.get_running_loop()
    prune_at = 0.0
    while not stop.is_set():
        try:
            if loop.time() >= prune_at:
                await _prune(engine, clock.now())
                prune_at = loop.time() + 60
            if notifier is not None and await notify_one(engine, clock, notifier):
                continue
            if await run_one(engine, clock, provider, slots):
                continue
            if provider is not None and await adaptive_spelling.run_one(
                engine, clock, provider.route, slots
            ):
                continue
        except SQLAlchemyError:
            logger.warning("Exercise generation queue will retry")
        try:
            await asyncio.wait_for(stop.wait(), timeout=2)
        except TimeoutError:
            pass
