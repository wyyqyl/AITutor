from datetime import timedelta
from uuid import UUID, uuid4

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection

from app.identity import contracts as dto
from app.identity import family_access
from app.identity.errors import Failure
from app.identity.service import FRESH_AUTH, Actor, IdentityService, _row, lock_registration


async def membership(connection: AsyncConnection, uid: str):
    return await _row(
        connection,
        "SELECT id, household_id, is_admin, is_owner, revoked_at FROM parent_memberships WHERE uid = :uid",
        uid=uid,
    )


async def has_administrator(connection: AsyncConnection) -> bool:
    return await connection.scalar(
        text("SELECT EXISTS (SELECT 1 FROM parent_memberships WHERE is_admin)")
    )


async def grant_membership(
    connection: AsyncConnection, uid: str, *, administrator: bool = False
) -> UUID:
    existing = await membership(connection, uid)
    if existing:
        if administrator and not existing["is_admin"]:
            await connection.execute(
                text("UPDATE parent_memberships SET is_admin = true WHERE uid = :uid"),
                {"uid": uid},
            )
        return existing["id"]
    household, member = uuid4(), uuid4()
    await connection.execute(text("INSERT INTO households (id) VALUES (:id)"), {"id": household})
    await connection.execute(
        text("""
            INSERT INTO parent_memberships (uid, id, household_id, is_admin)
            VALUES (:uid, :id, :household, :admin)
        """),
        {"uid": uid, "id": member, "household": household, "admin": administrator},
    )
    return member


async def request_entry(
    service: IdentityService, token: str, invite_token: str | None = None
) -> dto.ActorView:
    account = await service.verified_identity(token)
    if account.uid.startswith("device-"):
        raise Failure.PARENT_REQUIRED.error()
    if not account.verified_email or len(account.verified_email) > 320:
        raise Failure.EMAIL_VERIFICATION_REQUIRED.error()
    async with service.engine.begin() as connection:
        await lock_registration(connection)
        existing = await membership(connection, account.uid)
        if invite_token is not None:
            return await family_access.accept(
                connection, account, existing, invite_token, service.clock.now()
            )
        if existing:
            if existing["revoked_at"] is not None:
                raise Failure.AUTH_REQUIRED.error()
            if existing["is_owner"]:
                await connection.execute(
                    text(
                        "UPDATE parent_memberships SET email=:email WHERE uid=:uid AND email IS DISTINCT FROM :email"
                    ),
                    {"email": account.verified_email.lower(), "uid": account.uid},
                )
            return dto.ActorView(role="parent", subject_id=existing["id"])
        if not await connection.scalar(text("SELECT EXISTS (SELECT 1 FROM parent_memberships)")):
            if not timedelta(0) <= service.clock.now() - account.auth_time < FRESH_AUTH:
                raise Failure.REAUTH_REQUIRED.error()
            member = await grant_membership(connection, account.uid, administrator=True)
            await connection.execute(
                text("UPDATE parent_memberships SET email=:email WHERE id=:id"),
                {"email": account.verified_email.lower(), "id": member},
            )
            return dto.ActorView(role="parent", subject_id=member)
        await connection.execute(
            text("""
                INSERT INTO parent_access_requests (id, uid, email, requested_at)
                VALUES (:id, :uid, :email, :at) ON CONFLICT (uid) DO NOTHING
            """),
            {
                "id": uuid4(),
                "uid": account.uid,
                "email": account.verified_email,
                "at": service.clock.now(),
            },
        )
    raise Failure.PARENT_APPROVAL_REQUIRED.error()


async def pending(service: IdentityService) -> list[dto.ParentAccessRequest]:
    async with service.engine.connect() as connection:
        result = await connection.execute(
            text("""
                SELECT r.id, r.email, r.requested_at FROM parent_access_requests r
                LEFT JOIN parent_memberships m ON m.uid = r.uid
                WHERE r.approved_at IS NULL AND m.id IS NULL
                ORDER BY r.requested_at, r.id LIMIT 100
            """)
        )
        return [dto.ParentAccessRequest.model_validate(row) for row in result.mappings()]


async def approve(service: IdentityService, administrator: Actor, request_id: UUID) -> None:
    async with service.engine.begin() as connection:
        await lock_registration(connection)
        request = await _row(
            connection,
            "SELECT uid, approved_at FROM parent_access_requests WHERE id = :id FOR UPDATE",
            id=request_id,
        )
        if request is None:
            raise Failure.NOT_FOUND.error()
        if request["approved_at"] is not None:
            return
        await grant_membership(connection, request["uid"])
        await connection.execute(
            text("""
                UPDATE parent_access_requests SET approved_by = :admin, approved_at = :at
                WHERE id = :id
            """),
            {"id": request_id, "admin": administrator.id, "at": service.clock.now()},
        )
