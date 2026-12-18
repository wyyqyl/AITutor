import asyncio
import unicodedata
from pathlib import Path
from typing import Annotated, Literal
from urllib.parse import unquote
from uuid import UUID

from fastapi import APIRouter, Depends, Header, Query, Request, Response
from sqlalchemy import text

from app.focus import contracts as focus_dto
from app.focus import sessions
from app.identity.errors import Failure
from app.identity.routes import PageSize, Parent, RequestKey, Service, SignedIn, no_store
from app.materials import contracts as dto
from app.materials import retrieval
from app.materials.admission import require_capture
from app.materials.files import MAX_BYTES, SIGNATURES, TYPES
from app.materials.service import MaterialService
from app.practice_sets.player import active_exam

router = APIRouter(
    prefix="/api/v1/children/{child_id}/materials",
    tags=["materials"],
    dependencies=[Depends(no_store)],
)


def materials(request: Request, identity: Service) -> MaterialService:
    return MaterialService(identity, request.app.state.material_root)


Materials = Annotated[MaterialService, Depends(materials)]


@router.get("", operation_id="listMaterials")
async def listing(
    child_id: UUID,
    actor: Parent,
    service: Materials,
    after: UUID | None = None,
    limit: PageSize = 25,
) -> list[dto.Material]:
    return await service.listing(actor, child_id, after, limit)


@router.post(
    "",
    status_code=201,
    operation_id="uploadMaterial",
    openapi_extra={
        "requestBody": {
            "required": True,
            "content": {
                mime: {"schema": {"type": "string", "format": "binary"}} for mime in SIGNATURES
            },
        }
    },
)
async def upload(
    child_id: UUID,
    request: Request,
    actor: Parent,
    key: RequestKey,
    service: Materials,
    filename: Annotated[str, Header(alias="X-Material-Name", max_length=1200)],
) -> dto.Material:
    return await receive(child_id, request, actor, key, service, filename)


async def receive(child_id, request, actor, key, service, filename, session=None, kind=None):
    try:
        name = unquote(filename, errors="strict").strip()
    except UnicodeDecodeError:
        raise Failure.UNSUPPORTED_FILE.error() from None
    mime = request.headers.get("content-type", "")
    if (
        not 1 <= len(name) <= 120
        or any(c in "/\\" or unicodedata.category(c).startswith("C") for c in name)
        or mime not in SIGNATURES
        or TYPES.get(Path(name).suffix.lower()) != mime
    ):
        raise Failure.UNSUPPORTED_FILE.error()
    if length := request.headers.get("content-length"):
        if not length.isdecimal() or len(length) > 9 or int(length) > MAX_BYTES:
            raise Failure.FILE_TOO_LARGE.error()
    async with service.engine.connect() as db:
        await service.child(db, actor, child_id)
        if session is not None:
            await require_capture(db, actor, child_id, session, service.identity.clock.now())
    slots = request.app.state.material_uploads
    if slots.locked():
        raise Failure.UPLOAD_LIMIT.error()
    async with slots:
        data = bytearray()
        try:
            async with asyncio.timeout(45):
                async for chunk in request.stream():
                    if len(data) + len(chunk) > MAX_BYTES:
                        raise Failure.FILE_TOO_LARGE.error()
                    data.extend(chunk)
        except TimeoutError:
            raise Failure.INVALID_REQUEST.error() from None
        if not data.startswith(SIGNATURES[mime]):
            raise Failure.UNSUPPORTED_FILE.error()
        return await service.upload(actor, child_id, key, name, mime, data, session, kind)


homework_router = APIRouter(
    prefix="/api/v1/children/{child_id}/homework",
    tags=["homework"],
    dependencies=[Depends(no_store)],
)


@homework_router.post("", operation_id="startHomework")
async def start_homework(
    child_id: UUID,
    body: focus_dto.OpenHomework,
    actor: SignedIn,
    key: RequestKey,
    service: Materials,
) -> focus_dto.FocusView:
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    async with service.engine.begin() as db:
        child = await service.child(db, actor, child_id, lock=True)
        now = service.identity.clock.now()
        if await active_exam(db, {"child": child_id, "household": actor.household_id}, now):
            raise Failure.EXAM_TUTOR_UNAVAILABLE.error()
        return await sessions.open_session(db, child, actor, body, key, now)


@homework_router.post(
    "/{session}/captures",
    operation_id="submitHomeworkCapture",
    status_code=201,
    openapi_extra={
        "requestBody": {
            "required": True,
            "content": {m: {"schema": {"type": "string", "format": "binary"}} for m in SIGNATURES},
        }
    },
)
async def capture(
    child_id: UUID,
    session: UUID,
    kind: Literal["photo", "ink"],
    request: Request,
    actor: SignedIn,
    key: RequestKey,
    service: Materials,
    filename: Annotated[str | None, Header(alias="X-Material-Name", max_length=1200)] = None,
) -> dto.Material:
    mime = request.headers.get("content-type")
    if mime == "application/pdf" and kind != "photo":
        raise Failure.UNSUPPORTED_FILE.error()
    name = "Homework " + kind + {"image/png": ".png", "application/pdf": ".pdf"}.get(mime, ".jpg")
    return await receive(child_id, request, actor, key, service, filename or name, session, kind)


@homework_router.get("/{session}/captures/{material_id}", operation_id="readHomeworkCapture")
async def read_capture(
    child_id: UUID, session: UUID, material_id: UUID, actor: SignedIn, service: Materials
) -> dto.Review:
    return await service.review(actor, child_id, material_id, session)


@homework_router.get("/{session}/captures", operation_id="listHomeworkCaptures")
async def captures(
    child_id: UUID, session: UUID, actor: SignedIn, service: Materials
) -> list[dto.Material]:
    from app.materials.service import VIEW

    async with service.engine.connect() as db:
        await service.child(db, actor, child_id)
        await require_capture(db, actor, child_id, session, service.identity.clock.now())
        rows = await db.execute(
            text(
                VIEW
                + " WHERE m.household_id=:h AND m.child_id=:s AND m.capture_session=:id ORDER BY m.created_at DESC,m.id DESC"
            ),
            {"h": actor.household_id, "s": child_id, "id": session},
        )
        return [dto.Material.model_validate(r) for r in rows.mappings()]


@homework_router.post(
    "/{session}/captures/{material_id}/confirm", operation_id="confirmHomeworkText"
)
async def confirm(
    child_id: UUID,
    session: UUID,
    material_id: UUID,
    body: dto.Edit,
    actor: SignedIn,
    key: RequestKey,
    service: Materials,
) -> dto.Material:
    return await service.change(actor, child_id, material_id, key, "confirm", body, session)


@router.get("/{material_id}", operation_id="getMaterialReview")
async def review(
    child_id: UUID, material_id: UUID, actor: Parent, service: Materials
) -> dto.Review:
    return await service.review(actor, child_id, material_id)


@router.get(
    "/{material_id}/pages/{page}/preview",
    operation_id="getMaterialPagePreview",
    responses={
        200: {"content": {"image/jpeg": {"schema": {"type": "string", "format": "binary"}}}}
    },
    response_class=Response,
)
async def preview(
    child_id: UUID, material_id: UUID, page: int, actor: Parent, service: Materials
) -> Response:
    return await page_preview(service, actor, child_id, material_id, page)


@homework_router.get(
    "/{session}/captures/{material_id}/preview",
    operation_id="getHomeworkPreview",
    response_class=Response,
    responses={
        200: {"content": {"image/jpeg": {"schema": {"type": "string", "format": "binary"}}}}
    },
)
async def homework_preview(
    child_id: UUID,
    session: UUID,
    material_id: UUID,
    actor: SignedIn,
    service: Materials,
    page: Annotated[int, Query(ge=1, le=100)] = 1,
) -> Response:
    return await page_preview(service, actor, child_id, material_id, page, session)


async def page_preview(service, actor, child_id, material_id, page, session=None):
    async with service.engine.connect() as db:
        profile = await service.child(db, actor, child_id)
        if session is not None:
            now = service.identity.clock.now()
            if actor.role != "child":
                raise Failure.CHILD_REQUIRED.error()
            scope = dict(child=child_id, household=actor.household_id)
            saved = await db.scalar(
                text("""
                    SELECT 1 FROM tutor_lessons l JOIN focus_sessions f ON f.id=l.session_id
                    JOIN materials m ON m.capture_session=l.session_id
                    WHERE l.session_id=:session AND l.child_id=:child AND l.household_id=:household
                        AND l.capture_id=m.id AND m.id=:material AND m.access_version=:version
                        AND f.access_version=:version
                """),
                dict(
                    **scope,
                    session=session,
                    material=material_id,
                    version=profile["access_version"],
                ),
            )
            if not saved:
                await require_capture(db, actor, child_id, session, now)
        item = await service.find(db, actor, child_id, material_id)
        if session is not None and item["capture_session"] != session:
            raise Failure.NOT_FOUND.error()
        data = await db.scalar(
            text("SELECT jpeg FROM material_previews WHERE material_id=:id AND page=:page"),
            dict(id=item["id"], page=page),
        )
        if data is None:
            raise Failure.NOT_FOUND.error()
        return Response(
            bytes(data),
            media_type="image/jpeg",
            headers={"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"},
        )


@router.post("/{material_id}/approve", operation_id="approveMaterialRevision")
async def approve(
    child_id: UUID,
    material_id: UUID,
    change: dto.Edit,
    actor: Parent,
    key: RequestKey,
    service: Materials,
) -> dto.Material:
    return await service.change(actor, child_id, material_id, key, "approve", change)


@router.post("/{material_id}/cancel", operation_id="cancelMaterialJob")
async def cancel(
    child_id: UUID,
    material_id: UUID,
    change: dto.Change,
    actor: Parent,
    key: RequestKey,
    service: Materials,
) -> dto.Material:
    return await service.change(actor, child_id, material_id, key, "cancel", change)


@router.post("/{material_id}/retry", operation_id="retryMaterialJob")
async def retry(
    child_id: UUID,
    material_id: UUID,
    change: dto.Change,
    actor: Parent,
    key: RequestKey,
    service: Materials,
) -> dto.Material:
    return await service.change(actor, child_id, material_id, key, "retry", change)


@router.get("/sources/search", operation_id="findApprovedMaterialSources")
async def sources(
    child_id: UUID,
    actor: Parent,
    service: Materials,
    q: Annotated[str, Query(max_length=160)] = "",
    material_id: UUID | None = None,
    page: Annotated[int, Query(ge=1, le=100)] | None = None,
    revision: Annotated[int, Query(ge=1)] | None = None,
    subject: focus_dto.Subject | None = None,
    tag: Annotated[str, Query(min_length=1, max_length=48)] | None = None,
) -> list[dto.Source]:
    async with service.engine.connect() as db:
        await service.child(db, actor, child_id)
        if not any((q.strip(), material_id, subject, tag)):
            return []
        return await retrieval.search(
            db,
            actor.household_id,
            child_id,
            [q],
            material=material_id,
            page=page,
            revision=revision,
            subject=subject,
            tag=tag,
        )


@router.post("/sources/reference", operation_id="addCuratedReference", status_code=201)
async def add_reference(
    child_id: UUID, body: dto.Curated, actor: Parent, key: RequestKey, service: Materials
) -> dto.Material:
    return await service.upload(
        actor,
        child_id,
        key,
        body.title,
        "application/json",
        body.model_dump_json().encode("utf-8"),
        reference=body,
    )


@homework_router.get(
    "/{session}/captures/{material_id}/sources", operation_id="getHomeworkSourceContext"
)
async def homework_sources(
    child_id: UUID, session: UUID, material_id: UUID, actor: SignedIn, service: Materials
) -> dto.SourceContext:
    async with service.engine.begin() as db:
        await service.child(db, actor, child_id, lock=True)
        await require_capture(db, actor, child_id, session, service.identity.clock.now())
        item = await service.find(db, actor, child_id, material_id)
        if item["capture_session"] != session or not item["confirmed_revision"]:
            raise Failure.NOT_FOUND.error()
        if await db.scalar(
            text(
                "SELECT 1 FROM tutor_lessons WHERE session_id=:id AND stage IN ('transfer','complete')"
            ),
            {"id": session},
        ):
            raise Failure.HOMEWORK_SESSION_REQUIRED.error()
        task = (
            await db.execute(
                text("SELECT homework_subject,homework_goal FROM focus_sessions WHERE id=:id"),
                {"id": session},
            )
        ).one()
        question = await db.scalar(
            text(
                "SELECT pages->0->>'text' FROM material_revisions WHERE material_id=:id AND revision=:r"
            ),
            {"id": material_id, "r": item["confirmed_revision"]},
        )
        terms = retrieval.question_terms(question)
        sources = (
            await retrieval.search(
                db,
                actor.household_id,
                child_id,
                terms,
                subject=task.homework_subject,
                exclude=material_id,
            )
            if terms
            else []
        )
        return dto.SourceContext(
            subject=task.homework_subject,
            goal=task.homework_goal,
            status="found" if sources else "missing",
            sources=sources,
        )
