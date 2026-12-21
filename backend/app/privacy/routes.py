import asyncio
import re
from urllib.parse import quote
from uuid import UUID

from fastapi import APIRouter, Depends, Request, Response

from app.focus.ledger import execute, row
from app.identity.contracts import IdentityProblem
from app.identity.errors import Failure
from app.identity.routes import FamilyOwner, Parent, Service, no_store
from app.materials.files import file_path
from app.privacy import contracts as dto
from app.privacy.export import export_child
from app.privacy.removal import remove_child

router = APIRouter(
    prefix="/api/v1/children/{child}/privacy",
    tags=["privacy"],
    dependencies=[Depends(no_store)],
    responses={status: {"model": IdentityProblem} for status in (401, 403, 404, 409, 422, 503)},
)
FILE_DIGEST = re.compile("[a-f0-9]{64}")


async def _settings(db, scope, automatic):
    saved = await row(
        db,
        """
        SELECT capture_days,transcript_days,version FROM retention_preferences
        WHERE household_id=:household AND child_id=:child
        """,
        **scope,
    )
    return dto.RetentionView(**(saved or {}), automatic_cleanup=automatic)


@router.get("", operation_id="getChildPrivacySettings")
async def retention(
    child: UUID, actor: Parent, service: Service, request: Request
) -> dto.RetentionView:
    async with service.engine.connect() as db:
        await service.scoped_child(db, actor, child)
        return await _settings(
            db,
            {"household": actor.household_id, "child": child},
            request.app.state.privacy_maintenance,
        )


@router.put("", operation_id="setChildPrivacySettings")
async def set_retention(
    child: UUID,
    body: dto.RetentionChange,
    actor: FamilyOwner,
    service: Service,
    request: Request,
) -> dto.RetentionView:
    scope = {"household": actor.household_id, "child": child}
    active = request.app.state.privacy_maintenance
    async with service.engine.begin() as db:
        await service.scoped_child(db, actor, child, lock=True)
        current = await _settings(db, scope, active)
        if current.version != body.version:
            if current.version == body.version + 1 and (
                current.capture_days,
                current.transcript_days,
            ) == (
                body.capture_days,
                body.transcript_days,
            ):
                return current
            raise Failure.VERSION_CONFLICT.error()
        await execute(
            db,
            """
            INSERT INTO retention_preferences VALUES (:child,:household,:capture,:transcript,:version)
            ON CONFLICT (child_id) DO UPDATE SET capture_days=EXCLUDED.capture_days,
              transcript_days=EXCLUDED.transcript_days,version=EXCLUDED.version
            """,
            **scope,
            capture=body.capture_days,
            transcript=body.transcript_days,
            version=body.version + 1,
        )
        return await _settings(db, scope, active)


@router.get("/export", operation_id="exportChildData")
async def export(child: UUID, actor: FamilyOwner, service: Service) -> dto.ChildExport:
    return await export_child(service, actor, child)


@router.get(
    "/files/{material}",
    operation_id="exportChildFile",
    response_class=Response,
    responses={
        200: {
            "content": {
                "application/octet-stream": {"schema": {"type": "string", "format": "binary"}}
            }
        }
    },
)
async def export_file(
    child: UUID,
    material: UUID,
    actor: FamilyOwner,
    service: Service,
    request: Request,
) -> Response:
    async with service.engine.connect() as db:
        await service.scoped_child(db, actor, child)
        saved = await row(
            db,
            """
            SELECT digest,name FROM materials
            WHERE household_id=:household AND child_id=:child AND id=:id
            """,
            household=actor.household_id,
            child=child,
            id=material,
        )
    if saved is None or not FILE_DIGEST.fullmatch(saved["digest"]):
        raise Failure.NOT_FOUND.error()
    path = file_path(request.app.state.material_root, actor.household_id, child, saved["digest"])
    try:
        async with request.app.state.material_uploads:
            data = await asyncio.to_thread(path.read_bytes)
    except FileNotFoundError:
        raise Failure.NOT_FOUND.error() from None
    return Response(
        data,
        media_type="application/octet-stream",
        headers={
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
            "Content-Disposition": f"attachment; filename*=UTF-8''{quote(saved['name'], safe='')}",
        },
    )


@router.post("/delete", status_code=202, operation_id="deleteChildData")
async def delete(
    child: UUID,
    body: dto.DeleteChild,
    actor: FamilyOwner,
    service: Service,
) -> dto.DeletionReceipt:
    scope = {"household": actor.household_id, "child": child}
    async with service.engine.begin() as db:
        profile = await row(
            db,
            "SELECT alias FROM children WHERE household_id=:household AND id=:child FOR UPDATE",
            **scope,
        )
        if profile:
            if profile["alias"] != body.confirmation:
                raise Failure.INVALID_REQUEST.error()
            await remove_child(db, actor.household_id, child, service.clock.now())
        return await _receipt(db, scope)


@router.get("/deletion", operation_id="getChildDeletionReceipt")
async def deletion(child: UUID, actor: FamilyOwner, service: Service) -> dto.DeletionReceipt:
    async with service.engine.connect() as db:
        return await _receipt(db, {"household": actor.household_id, "child": child})


async def _receipt(db, scope) -> dto.DeletionReceipt:
    record = await row(
        db,
        """
        SELECT deleted_at,files_removed_at FROM child_deletions
        WHERE household_id=:household AND child_id=:child
        """,
        **scope,
    )
    if record is None:
        raise Failure.NOT_FOUND.error()
    return dto.DeletionReceipt(
        state="complete" if record["files_removed_at"] else "queued",
        deleted_at=record["deleted_at"],
    )
