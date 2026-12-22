import asyncio
import subprocess
from base64 import b64decode
from binascii import Error as DecodeError
from pathlib import Path as FilePath
from tempfile import TemporaryDirectory
from typing import Annotated, Literal
from uuid import UUID, uuid4, uuid5

from fastapi import APIRouter, Depends, Path, Query, Request, Response
from pydantic import ValidationError

from app.focus.ledger import execute
from app.identity.errors import Failure
from app.identity.routes import Parent, RequestKey, Service, SignedIn, no_store
from app.materials.files import SIGNATURES
from app.materials.jobs import extract_pages
from app.practice_sets.rules import brief_allowed
from app.tasks import audio, dictation, draft_jobs, english
from app.tasks import contracts as dto
from app.tasks import service as tasks

router = APIRouter(prefix="/api/v1", tags=["tasks"], dependencies=[Depends(no_store)])
Position = Annotated[int, Path(ge=0, lt=dto.practice.MAX_QUESTIONS)]
ATTACHMENT_BYTES = 8 * 1024**2


@router.get("/tasks", operation_id="listHouseholdTasks")
async def listing(actor: Parent, service: Service) -> list[dto.LibraryTask]:
    async with service.engine.connect() as db:
        result = await execute(
            db,
            f"""SELECT t.*,a.audio_ready,a.audio_issues,a.audio_clips,{tasks.TASK_EDITABLE} AS can_edit,
                ARRAY(SELECT x.child_id FROM task_assignments x
                    WHERE (x.household_id,x.task_id)=(t.household_id,t.id) AND x.removed_at IS NULL
                    AND (CAST(:children AS uuid[]) IS NULL OR x.child_id=ANY(:children))
                    ORDER BY x.child_id) AS assigned_child_ids
                FROM household_tasks t """
            + audio.AUDIO_STATUS
            + f"""WHERE household_id=:household AND deleted_at IS NULL AND {tasks.TASK_VISIBLE}
                ORDER BY created_at DESC,id""",
            household=actor.household_id,
            owner=actor.is_family_owner,
            parent=actor.id,
            children=actor.child_filter,
        )
        return [tasks.library_task_view(record) for record in result.mappings()]


@router.post("/tasks", operation_id="createHouseholdTask", status_code=201)
async def create(
    body: dto.TaskInput, actor: Parent, key: RequestKey, service: Service
) -> dto.TaskView:
    async with service.engine.begin() as db:
        return await tasks.put_task(
            db,
            actor,
            uuid5(actor.scope_parent_id or actor.household_id, f"task:{key}"),
            body,
            service.clock.now(),
        )


@router.post("/tasks/draft/prompt", operation_id="exercisePrompt")
async def exercise_prompt(body: dto.AIDraft, actor: Parent, service: Service) -> dto.ExercisePrompt:
    async with service.engine.connect() as db:
        await tasks.draft_aliases(db, actor.household_id, body, ())
    return dto.ExercisePrompt(text=tasks.external_prompt(body))


@router.post("/tasks/draft/import", operation_id="importExercise")
async def import_exercise(body: dto.DraftImport, actor: Parent, service: Service) -> dto.TaskInput:
    async with service.engine.connect() as db:
        names = await tasks.draft_aliases(db, actor.household_id, body.draft, ())
    return tasks.import_exercise(body, names)


@router.post("/tasks/draft", operation_id="draftHouseholdTask")
async def draft(
    body: dto.AIDraft, actor: Parent, key: RequestKey, service: Service, request: Request
) -> dto.TaskView:
    state = request.app.state
    request.state.exercise_draft_id = str(uuid4())
    return await tasks.draft_task(
        service,
        actor,
        key,
        body,
        state.practice_draft_provider,
        state.practice_draft_slots,
        request_id=request.state.exercise_draft_id,
    )


def _attachment_schema(model):
    schema = model.model_json_schema()
    definitions = schema.pop("$defs")
    schema["properties"]["attachments"]["items"] = definitions["DraftAttachment"]
    if "DraftNotice" in definitions:
        schema["properties"]["notification"]["anyOf"][0] = definitions["DraftNotice"]
    return {"requestBody": {"required": True, "content": {"application/json": {"schema": schema}}}}


@router.post(
    "/tasks/draft/with-attachments",
    operation_id="draftHouseholdTaskWithAttachments",
    openapi_extra=_attachment_schema(dto.AttachedDraft),
)
async def attached_draft(
    actor: Parent, key: RequestKey, service: Service, request: Request
) -> dto.TaskView:
    state = request.app.state
    request.state.exercise_draft_id = str(uuid4())
    body, attachments = await _read_attachments(request, dto.AttachedDraft)
    return await tasks.draft_task(
        service,
        actor,
        key,
        dto.AIDraft.model_validate(
            body.model_dump(exclude={"attachments", "references_are_non_personal"})
        ),
        state.practice_draft_provider,
        state.practice_draft_slots,
        request_id=request.state.exercise_draft_id,
        attachments=attachments,
    )


@router.get("/tasks/draft-jobs", operation_id="listExerciseDraftJobs")
async def list_jobs(actor: Parent, service: Service, request: Request) -> dto.DraftJobsView:
    async with service.engine.connect() as db:
        jobs = await draft_jobs.listing(db, actor, service.clock.now())
    return dto.DraftJobsView(jobs=jobs, notifications_available=request.app.state.exercise_push)


@router.post(
    "/tasks/draft-jobs",
    operation_id="queueExerciseDraftJob",
    status_code=202,
    openapi_extra=_attachment_schema(dto.DraftJobCreate),
)
async def queue_job(
    actor: Parent, key: RequestKey, service: Service, request: Request
) -> dto.DraftJobView:
    if request.app.state.practice_draft_provider is None:
        raise Failure.PRACTICE_AI_UNAVAILABLE.error()
    body, attachments = await _read_attachments(request, dto.DraftJobCreate)
    return await draft_jobs.enqueue(
        service, actor, key, body, attachments, push=request.app.state.exercise_push
    )


@router.post("/tasks/draft-jobs/{job}/retry", operation_id="retryExerciseDraftJob", status_code=202)
async def retry_job(
    job: UUID, body: dto.DraftJobRetry, actor: Parent, service: Service, request: Request
) -> dto.DraftJobView:
    if request.app.state.practice_draft_provider is None:
        raise Failure.PRACTICE_AI_UNAVAILABLE.error()
    return await draft_jobs.retry(service, actor, job, body, push=request.app.state.exercise_push)


@router.delete(
    "/tasks/draft-jobs/{job}/notification", operation_id="muteExerciseDraftJob", status_code=204
)
async def mute_job(job: UUID, actor: Parent, service: Service):
    await draft_jobs.mute(service, actor, job)


@router.post(
    "/tasks/dictation/read-words",
    operation_id="readDictationReferences",
    openapi_extra=_attachment_schema(dto.DictationReferences),
)
async def read_words(
    actor: Parent, service: Service, request: Request
) -> dto.DictationWords | dto.PassageTranscription | dto.PaperTranscription:
    state = request.app.state
    provider = state.practice_draft_provider
    if provider is None:
        raise Failure.PRACTICE_AI_UNAVAILABLE.error()
    body, attachments = await _read_attachments(request, dto.DictationReferences)
    async with service.engine.connect() as db:
        aliases = await execute(
            db,
            "SELECT alias FROM children WHERE household_id=:household",
            household=actor.household_id,
        )
        names = list(aliases.scalars())
    if any(
        mime == "text/plain" and not brief_allowed(data.decode("utf-8-sig"), names)
        for mime, data in attachments
    ):
        raise Failure.PRACTICE_BRIEF_PRIVATE.error()
    return await dictation.read_words(
        body, attachments, provider.route, state.practice_draft_slots, names
    )


async def _read_attachments(request, model):
    state = request.app.state
    if state.material_uploads.locked():
        raise Failure.UPLOAD_LIMIT.error()
    async with state.material_uploads:
        try:
            body = model.model_validate_json(
                await _bounded_body(
                    request, ATTACHMENT_BYTES * 4 // 3 + 16_384, Failure.EXERCISE_ATTACHMENT_LIMIT
                )
            )
            attachments = []
            total = 0
            for entry in body.attachments:
                data = b64decode(entry.data, validate=True)
                total += len(data)
                if total > ATTACHMENT_BYTES or (
                    entry.mime == "text/plain" and len(data) > 64 * 1024
                ):
                    raise Failure.EXERCISE_ATTACHMENT_LIMIT.error()
                if not data or (
                    entry.mime in SIGNATURES and not data.startswith(SIGNATURES[entry.mime])
                ):
                    raise ValueError("Unsupported reference")
                if entry.mime == "text/plain":
                    data.decode("utf-8-sig")
                attachments.append((entry.mime, data))
        except (ValidationError, ValueError, DecodeError, TimeoutError):
            raise Failure.EXERCISE_ATTACHMENT_INVALID.error() from None
    return body, tuple(attachments)


@router.put("/tasks/{task}", operation_id="updateHouseholdTask")
async def update(task: UUID, body: dto.TaskInput, actor: Parent, service: Service) -> dto.TaskView:
    async with service.engine.begin() as db:
        await draft_jobs.close_task_jobs(db, actor, task, service.clock.now())
        return await tasks.edit_task(db, actor, task, body)


@router.delete("/tasks/{task}", operation_id="deleteHouseholdTask", status_code=204)
async def delete(task: UUID, actor: Parent, service: Service):
    async with service.engine.begin() as db:
        await draft_jobs.close_task_jobs(db, actor, task, service.clock.now())
        if not actor.is_family_owner:
            await tasks.editable_task(db, actor, task)
        await execute(
            db,
            """
            UPDATE household_tasks SET enabled=false,deleted_at=:now
            WHERE household_id=:household AND id=:id AND deleted_at IS NULL
        """,
            household=actor.household_id,
            id=task,
            now=service.clock.now(),
        )
        await execute(
            db,
            """DELETE FROM dictation_spelling s USING household_tasks t
               WHERE s.task_id=t.id AND t.household_id=:family AND t.id=:id""",
            family=actor.household_id,
            id=task,
        )


@router.get("/tasks/{task}/assignments", operation_id="listTaskAssignments")
async def assignments(task: UUID, actor: Parent, service: Service) -> list[dto.Assignment]:
    async with service.engine.connect() as db:
        await tasks.owned_task(db, actor, task)
        result = await execute(
            db,
            """
            SELECT * FROM task_assignments WHERE household_id=:household AND task_id=:task
                AND removed_at IS NULL AND (CAST(:children AS uuid[]) IS NULL OR child_id=ANY(:children))
            ORDER BY assigned_at,id
        """,
            household=actor.household_id,
            task=task,
            children=actor.child_filter,
        )
        return [tasks.assignment_view(record) for record in result.mappings()]


@router.post("/tasks/{task}/assignments", operation_id="assignHouseholdTask")
async def assign(
    task: UUID, body: dto.Assign, actor: Parent, service: Service
) -> list[dto.Assignment]:
    async with service.engine.begin() as db:
        return await tasks.assign_task(db, service, actor, task, body)


@router.put("/tasks/{task}/assignments/{assignment}", operation_id="editTaskAssignment")
async def edit_assignment(
    task: UUID, assignment: UUID, body: dto.AssignmentEdit, actor: Parent, service: Service
) -> dto.Assignment:
    async with service.engine.begin() as db:
        return await tasks.edit_assignment(db, service, actor, task, assignment, body)


@router.delete(
    "/tasks/{task}/assignments/{assignment}", operation_id="removeTaskAssignment", status_code=204
)
async def unassign(task: UUID, assignment: UUID, actor: Parent, service: Service):
    async with service.engine.begin() as db:
        if not actor.is_family_owner:
            record = await tasks.row(
                db,
                "SELECT child_id FROM task_assignments WHERE household_id=:h AND task_id=:t AND id=:id",
                h=actor.household_id,
                t=task,
                id=assignment,
            )
            if record is None:
                raise Failure.NOT_FOUND.error()
            await service.scoped_child(db, actor, record["child_id"], lock=True)
        await tasks.owned_task(db, actor, task, lock=True)
        await execute(
            db,
            """
            UPDATE task_assignments SET removed_at=:now
            WHERE household_id=:household AND task_id=:task AND id=:id AND removed_at IS NULL
        """,
            household=actor.household_id,
            task=task,
            id=assignment,
            now=service.clock.now(),
        )


@router.post("/tasks/draft/preview-pdf", operation_id="previewExercisePdf")
async def preview_pdf(
    actor: Parent, request: Request, page: Annotated[int, Query(ge=1, le=100)] = 1
) -> dto.PdfPreview:
    mime = "application/pdf"
    if request.headers.get("content-type") != mime:
        raise Failure.EXERCISE_ATTACHMENT_INVALID.error()

    def render(data, mime):
        with TemporaryDirectory(prefix="aitutor-exercise-") as folder:
            path = FilePath(folder) / "source.pdf"
            path.write_bytes(data)
            result = extract_pages(path, mime, f"preview:{page}")
        if not result:
            raise ValueError("Invalid PDF")
        return dto.PdfPreview.model_validate(result)

    return await _read_upload(request, mime, ATTACHMENT_BYTES, render)


async def _bounded_body(request, limit, failure=Failure.FILE_TOO_LARGE):
    data = bytearray()
    async with asyncio.timeout(30):
        async for chunk in request.stream():
            if len(data) + len(chunk) > limit:
                raise failure.error()
            data.extend(chunk)
    return bytes(data)


async def _read_upload(request, mime, limit, extract):
    slots = request.app.state.material_uploads
    if slots.locked():
        raise Failure.UPLOAD_LIMIT.error()
    async with slots:
        try:
            data = await _bounded_body(request, limit)
            if mime in SIGNATURES and not data.startswith(SIGNATURES[mime]):
                raise Failure.UNSUPPORTED_FILE.error()
            return await asyncio.to_thread(extract, data, mime)
        except (OSError, ValueError, TimeoutError, subprocess.TimeoutExpired):
            raise Failure.UNSUPPORTED_FILE.error() from None


@router.post(
    "/tasks/dictation/preview-audio",
    operation_id="previewPassageAudio",
    response_class=Response,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def preview_passage_audio(
    body: dto.PassagePreview, actor: Parent, service: Service, request: Request
) -> Response:
    try:
        dto.validate_words([body.word], "english")
    except ValueError:
        raise Failure.DICTATION_WORD_INVALID.error() from None
    state = request.app.state
    if state.review_speech is None or state.review_speech_slots.locked():
        raise Failure.SPEECH_UNAVAILABLE.error()
    async with state.review_speech_slots:
        async with service.engine.connect() as db:
            if not await audio.allowed_words(db, actor.household_id, [body.word]):
                raise Failure.PRACTICE_BRIEF_PRIVATE.error()
        spoken = audio.speak_punctuation(body.voice, body.word) if body.punctuation else body.word
        wav, _ = await audio.render_clip(state.review_speech, body.voice, spoken)
    return Response(wav, media_type="audio/wav", headers={"Cache-Control": "no-store"})


@router.get(
    "/tasks/{task}/audio/{version}/{position}/{voice}",
    operation_id="previewDictationAudio",
    response_class=Response,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def preview_dictation_audio(
    task: UUID, version: int, position: Position, voice: dto.Voice, actor: Parent, service: Service
) -> Response:
    async with service.engine.begin() as db:
        record = await tasks.owned_task(db, actor, task, lock=True)
        if record["version"] != version:
            raise Failure.NOT_FOUND.error()
        clip = await dictation.clip(db, {"task_id": task, "task_version": version}, position, voice)
        return Response(clip["wav"], media_type="audio/wav", headers={"Cache-Control": "no-store"})


@router.post("/tasks/{task}/audio/{version}/retry", operation_id="retryExerciseAudio")
async def retry_audio(task: UUID, version: int, actor: Parent, service: Service) -> dto.TaskView:
    async with service.engine.begin() as db:
        record = await tasks.editable_task(db, actor, task)
        if record["version"] != version or not record["reviewed"] or not record["enabled"]:
            raise Failure.VERSION_CONFLICT.error()
        await execute(
            db,
            """
            UPDATE dictation_audio SET failed=false WHERE wav IS NULL AND failed
              AND task_id=:task AND task_version=:version
            """,
            task=task,
            version=version,
        )
        return tasks.task_view(await tasks.owned_task(db, actor, task))


@router.get("/children/{child}/tasks", operation_id="listChildTasks")
async def child_tasks(child: UUID, actor: SignedIn, service: Service) -> list[dto.Assignment]:
    async with service.engine.connect() as db:
        await service.scoped_child(db, actor, child)
        result = await execute(
            db,
            """
            SELECT a.* FROM task_assignments a JOIN household_tasks t ON (t.household_id,t.id)=(a.household_id,a.task_id)
            WHERE a.household_id=:household AND a.child_id=:child AND a.removed_at IS NULL
              AND (:parent OR t.enabled) AND t.deleted_at IS NULL AND t.kind IN ('practice','dictation')
            ORDER BY a.completed_at NULLS FIRST,a.assigned_at DESC,a.id
        """,
            household=actor.household_id,
            child=child,
            parent=actor.role == "parent",
        )
        return [
            tasks.assignment_view(
                {
                    **record,
                    "voices": await audio.voices_for(db, record),
                    "paper_chunks": await dictation.paper_chunks(db, record)
                    if actor.role == "parent"
                    and record["completed_at"]
                    and record["snapshot"].get("script")
                    else [],
                }
            )
            for record in result.mappings()
        ]


async def child_assignment(db, identity, actor, child, assignment):
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    await identity.scoped_child(db, actor, child, lock=True)
    saved = await tasks.active_assignment(db, actor, child, assignment)
    if saved["snapshot"].get("script"):
        await english.Ledger(db, actor, child, identity.clock.now()).check_exam(assignment)
    return saved


@router.get(
    "/children/{child}/tasks/{assignment}/dictation",
    operation_id="getDictationSetup",
    response_model_exclude_none=True,
)
async def dictation_setup(
    child: UUID, assignment: UUID, actor: SignedIn, service: Service, include_words: bool = True
) -> dto.DictationSetup:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        setup = await dictation.setup(db, saved)
        if not include_words:
            return setup.model_copy(update={"words": []})
        if setup.words and saved["snapshot"]["subject"] == "english":
            await english.Ledger(db, actor, child, service.clock.now()).exposed(saved)
        return setup


async def shown(db, service, actor, child, saved, view):
    if view.word and saved["snapshot"]["subject"] == "english":
        await english.Ledger(db, actor, child, service.clock.now()).exposed(saved, view.word)
    return view


@router.post("/children/{child}/tasks/{assignment}/dictation", operation_id="startDictation")
async def start(
    child: UUID,
    assignment: UUID,
    body: dto.DictationStart,
    actor: SignedIn,
    service: Service,
    key: RequestKey,
) -> dto.DictationView:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        view = await dictation.start(db, saved, body, key, service.clock.now())
        return await shown(db, service, actor, child, saved, view)


@router.post(
    "/children/{child}/tasks/{assignment}/dictation/{run}/next", operation_id="nextDictationWord"
)
async def advance(
    child: UUID,
    assignment: UUID,
    run: UUID,
    body: dto.DictationPosition,
    actor: SignedIn,
    service: Service,
    manual: bool = False,
) -> dto.DictationView:
    return await move_word(child, assignment, run, body, actor, service, manual=manual)


@router.post(
    "/children/{child}/tasks/{assignment}/dictation/{run}/previous",
    operation_id="previousDictationWord",
)
async def previous(
    child: UUID,
    assignment: UUID,
    run: UUID,
    body: dto.DictationPosition,
    actor: SignedIn,
    service: Service,
) -> dto.DictationView:
    return await move_word(child, assignment, run, body, actor, service, previous=True)


@router.put(
    "/children/{child}/tasks/{assignment}/dictation/{run}/position",
    operation_id="selectDictationWord",
)
async def select_word(
    child: UUID,
    assignment: UUID,
    run: UUID,
    body: dto.DictationPosition,
    actor: SignedIn,
    service: Service,
) -> dto.DictationView:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        current, spec = await dictation.current(db, saved, run)
        view = await dictation.select_word(db, current, spec, body.position, service.clock.now())
        return await shown(db, service, actor, child, saved, view)


@router.put(
    "/children/{child}/tasks/{assignment}/dictation/{run}/options",
    operation_id="setDictationOptions",
)
async def set_dictation_options(
    child: UUID,
    assignment: UUID,
    run: UUID,
    body: dto.DictationUpdateOptions,
    actor: SignedIn,
    service: Service,
) -> dto.DictationView:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        current, spec = await dictation.current(db, saved, run)
        view = await dictation.set_options(db, saved, current, spec, body, service.clock.now())
        return await shown(db, service, actor, child, saved, view)


async def move_word(child, assignment, run, body, actor, service, *, previous=False, manual=False):
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        current, spec = await dictation.current(db, saved, run)
        view = await dictation.move(
            db,
            saved,
            current,
            spec,
            body.position,
            service.clock.now(),
            previous=previous,
            manual=manual,
        )
        return await shown(db, service, actor, child, saved, view)


@router.put(
    "/children/{child}/tasks/{assignment}/dictation/{run}/pause",
    operation_id="setDictationExamPaused",
)
async def pause_exam(
    child: UUID,
    assignment: UUID,
    run: UUID,
    body: dto.DictationPause,
    actor: SignedIn,
    service: Service,
) -> dto.DictationView:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        current, spec = await dictation.current(db, saved, run)
        return await dictation.pause_exam(db, current, spec, body, service.clock.now())


@router.delete(
    "/children/{child}/tasks/{assignment}/dictation/{run}",
    operation_id="discardDictationExam",
    status_code=204,
)
async def discard_exam(child: UUID, assignment: UUID, run: UUID, actor: SignedIn, service: Service):
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        await dictation.discard_exam(db, saved, run)


@router.get(
    "/children/{child}/tasks/{assignment}/dictation/{run}/reveal/{position}",
    operation_id="revealDictationWord",
)
async def reveal(
    child: UUID,
    assignment: UUID,
    run: UUID,
    position: Position,
    actor: SignedIn,
    service: Service,
) -> dto.DictationView:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        current, spec = await dictation.current(db, saved, run)
        if (
            current["mode"] != "practice"
            or current["position"] != position
            or current["finished_at"]
        ):
            raise Failure.NOT_FOUND.error()
        view = dictation.show(current, spec, service.clock.now(), reveal=True)
        return await shown(db, service, actor, child, saved, view)


@router.get(
    "/children/{child}/tasks/{assignment}/dictation/{run}/audio/{position}",
    operation_id="playDictationWord",
    response_class=Response,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def play_audio(
    child: UUID,
    assignment: UUID,
    run: UUID,
    position: Position,
    actor: SignedIn,
    service: Service,
) -> Response:
    async with service.engine.begin() as db:
        saved = await child_assignment(db, service, actor, child, assignment)
        current, _ = await dictation.current(db, saved, run)
        if (
            current["position"] != position
            or current["finished_at"]
            or current["paused_seconds"] is not None
        ):
            raise Failure.NOT_FOUND.error()
        clip = await dictation.clip(
            db, saved, dictation.audio_position(current, position), current["voice"]
        )
        return Response(clip["wav"], media_type="audio/wav", headers={"Cache-Control": "no-store"})


@router.post(
    "/children/{child}/tasks/{assignment}/dictation/review-audio",
    operation_id="playReviewWord",
    response_class=Response,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def review_audio(
    child: UUID,
    assignment: UUID,
    body: dto.ReviewAudio,
    actor: SignedIn,
    service: Service,
    request: Request,
) -> Response:
    async def source(db):
        saved = await child_assignment(db, service, actor, child, assignment)
        setup = await dictation.setup(db, saved)
        if setup.exam_active:
            raise Failure.EXAM_IN_PROGRESS.error()
        return saved, setup.words

    state = request.app.state
    speech = state.review_speech
    async with state.review_speech_slots:
        async with service.engine.begin() as db:
            saved, words = await source(db)
            wav, job = await audio.reserve_review(
                db, saved, words, body, service.clock.now(), speech is not None
            )
        if job:
            wav, _ = await audio.render_clip(speech, job["voice"], job["word"])
            async with service.engine.begin() as db:
                current, _ = await source(db)
                if (current["task_id"], current["task_version"]) != (job["task"], job["version"]):
                    raise Failure.VERSION_CONFLICT.error()
                await execute(
                    db,
                    """
                    UPDATE dictation_review_audio SET wav=:wav WHERE task_id=:task AND task_version=:version
                        AND voice=:voice AND word=:word AND attempts=:attempts AND wav IS NULL
                """,
                    **job,
                    wav=wav,
                )
    return Response(wav, media_type="audio/wav", headers={"Cache-Control": "no-store"})


@router.post("/children/{child}/tasks/{assignment}/english", operation_id="englishPractice")
async def english_action(
    child: UUID,
    assignment: UUID,
    body: english.EnglishAction,
    key: RequestKey,
    actor: SignedIn,
    service: Service,
) -> english.EnglishTurn:
    async with service.engine.begin() as db:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        await service.scoped_child(db, actor, child, lock=True)
        return await english.Ledger(db, actor, child, service.clock.now()).transition(
            actor, assignment, body, key
        )


@router.post(
    "/children/{child}/tasks/{assignment}/english/{prompt}/audio",
    operation_id="englishAudio",
    response_class=Response,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def english_clip(
    child: UUID,
    assignment: UUID,
    prompt: UUID,
    key: RequestKey,
    actor: SignedIn,
    service: Service,
    voice: Literal["en", "uk"] | None = None,
    readings: int | None = Query(None, ge=1, le=5),
    rate: float | None = Query(None, ge=0.6, le=1),
) -> Response:
    async with service.engine.begin() as db:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        await service.scoped_child(db, actor, child, lock=True)
        clip = await english.Ledger(db, actor, child, service.clock.now()).play(
            actor, assignment, prompt, key, voice, readings, rate
        )
        return Response(clip, media_type="audio/wav", headers={"Cache-Control": "no-store"})


@router.get("/children/{child}/english", operation_id="englishHistory")
async def english_history(
    child: UUID, actor: Parent, service: Service
) -> list[english.EnglishRecord]:
    async with service.engine.connect() as db:
        await service.scoped_child(db, actor, child)
        return await english.Ledger(db, actor, child, service.clock.now()).history()


@router.post("/children/{child}/english/paper", operation_id="englishPaper", status_code=204)
async def english_paper(
    child: UUID, body: english.EnglishPaper, key: RequestKey, actor: Parent, service: Service
):
    async with service.engine.begin() as db:
        await service.scoped_child(db, actor, child, lock=True)
        await english.Ledger(db, actor, child, service.clock.now()).paper(actor, body, key)


@router.post(
    "/children/{child}/english/{prompt}/correction",
    operation_id="englishCorrection",
    status_code=204,
)
async def english_correct(
    child: UUID,
    prompt: UUID,
    body: english.EnglishCorrection,
    key: RequestKey,
    actor: Parent,
    service: Service,
):
    async with service.engine.begin() as db:
        await service.scoped_child(db, actor, child, lock=True)
        await english.Ledger(db, actor, child, service.clock.now()).correct(prompt, body, key)


@router.post(
    "/children/{child}/english/{prompt}/retry", operation_id="englishRetry", status_code=204
)
async def english_retry(
    child: UUID, prompt: UUID, different: bool, key: RequestKey, actor: Parent, service: Service
):
    async with service.engine.begin() as db:
        await service.scoped_child(db, actor, child, lock=True)
        await english.Ledger(db, actor, child, service.clock.now()).retry(
            service, actor, prompt, different, key
        )
