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
        first = not await connection.scalar(
            text("SELECT EXISTS (SELECT 1 FROM parent_memberships)")
        )
        if first and not timedelta(0) <= service.clock.now() - account.auth_time < FRESH_AUTH:
            raise Failure.REAUTH_REQUIRED.error()
        if first or await _row(
            connection,
            """SELECT 1 FROM parent_access_requests WHERE uid=:uid AND lower(email)=:email
                AND approved_at IS NOT NULL""",
            uid=account.uid,
            email=account.verified_email.lower(),
        ):
            member = await grant_membership(connection, account.uid, administrator=first)
            await connection.execute(
                text("UPDATE parent_memberships SET email=:email WHERE id=:id"),
                {"email": account.verified_email.lower(), "id": member},
            )
            return dto.ActorView(role="parent", subject_id=member)
        await _record_request(connection, account.uid, account.verified_email, service.clock.now())
    raise Failure.PARENT_APPROVAL_REQUIRED.error()


async def register(service: IdentityService, token: str) -> None:
    account = await service.verified_identity(token)
    email = account.verified_email or account.unverified_email
    if account.uid.startswith("device-") or not email or len(email) > 320:
        raise Failure.PARENT_REQUIRED.error()
    async with service.engine.begin() as connection:
        await lock_registration(connection)
        if not await membership(connection, account.uid):
            await _record_request(connection, account.uid, email, service.clock.now())


async def _record_request(connection, uid, email, now):
    await connection.execute(
        text("""
            INSERT INTO parent_access_requests (id, uid, email, requested_at)
            VALUES (:id, :uid, :email, :at)
            ON CONFLICT (uid) DO UPDATE SET email=EXCLUDED.email, id=EXCLUDED.id,
                requested_at=EXCLUDED.requested_at, approved_at=NULL, approved_by=NULL
            WHERE lower(parent_access_requests.email) <> EXCLUDED.email
        """),
        {"id": uuid4(), "uid": uid, "email": email.lower(), "at": now},
    )


async def pending(service: IdentityService) -> list[dto.ParentAccessRequest]:
    async with service.engine.connect() as connection:
        result = await connection.execute(
            text("""
                SELECT r.uid, r.id, r.email, r.requested_at FROM parent_access_requests r
                LEFT JOIN parent_memberships m ON m.uid = r.uid
                WHERE r.approved_at IS NULL AND m.id IS NULL
                ORDER BY r.requested_at, r.id
            """)
        )
        requests = result.mappings().all()
    # Firebase accepts up to 100 UIDs per lookup. Check only app registrations.
    visible = []
    for start in range(0, len(requests), 100):
        batch = requests[start : start + 100]
        verified = await service.provider.verified_emails([r["uid"] for r in batch])
        visible.extend(
            dto.ParentAccessRequest.model_validate(r)
            for r in batch
            if verified.get(r["uid"]) == r["email"].lower()
        )
        if len(visible) >= 100:
            break
    return visible[:100]


async def approve(service: IdentityService, administrator: Actor, request_id: UUID) -> None:
    query = "SELECT uid, email, approved_at FROM parent_access_requests WHERE id = :id"
    async with service.engine.connect() as connection:
        request = await _row(connection, query, id=request_id)
    if request is None:
        raise Failure.NOT_FOUND.error()
    if request["approved_at"] is not None:
        return
    uid = request["uid"]
    verified = await service.provider.verified_emails([uid])
    if verified.get(uid) != request["email"].lower():
        raise Failure.NOT_FOUND.error()
    async with service.engine.begin() as connection:
        await lock_registration(connection)
        current = await _row(connection, query + " FOR UPDATE", id=request_id)
        if current is None:
            raise Failure.NOT_FOUND.error()
        if current["approved_at"] is not None:
            return
        await connection.execute(
            text("""
                UPDATE parent_access_requests SET approved_by = :admin, approved_at = :at
                WHERE id = :id
            """),
            {"id": request_id, "admin": administrator.id, "at": service.clock.now()},
        )
