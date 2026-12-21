import asyncio
import hashlib
import hmac
import secrets
from datetime import timedelta
from uuid import UUID

from sqlalchemy import text

from app.identity import contracts as dto
from app.identity.errors import Failure
from app.identity.service import Actor, IdentityService, _event, _row

PIN_ATTEMPTS = 5
PIN_RETRY_SECONDS = 5


async def options(service: IdentityService, actor: Actor) -> dto.WorkspaceOptions:
    async with service.engine.connect() as connection:
        if actor.role == "parent":
            configured = await _row(
                connection, "SELECT 1 FROM workspace_pins WHERE parent_id = :id", id=actor.id
            )
            return dto.WorkspaceOptions(
                can_approve=actor.is_admin,
                pin_configured=configured is not None,
                can_unlock=False,
                is_family_owner=actor.is_family_owner,
            )
        configured = await _row(
            connection,
            """
            SELECT 1 FROM shared_workspaces w
            JOIN parent_memberships m ON m.id = w.parent_id
            JOIN workspace_pins p ON p.parent_id = m.id
            WHERE w.device_id = :id AND m.household_id = :household AND m.revoked_at IS NULL
            """,
            id=actor.id,
            household=actor.household_id,
        )
        return dto.WorkspaceOptions(
            can_approve=False, pin_configured=False, can_unlock=configured is not None
        )


async def children(service: IdentityService, actor: Actor, after: UUID | None, limit: int):
    async with service.engine.connect() as connection:
        if actor.role == "child":
            await service.scoped_child(connection, actor, actor.child_id)
        result = await connection.execute(
            text("""
                SELECT id,alias,grade,avatar,enabled,profile_version FROM children
                WHERE household_id=:household AND enabled
                  AND (CAST(:after AS uuid) IS NULL OR id>:after)
                  AND (CAST(:children AS uuid[]) IS NULL OR id=ANY(:children))
                ORDER BY id LIMIT :limit
            """),
            {
                "household": actor.household_id,
                "after": after,
                "limit": limit,
                "children": actor.child_filter,
            },
        )
        return [dto.ChildView.model_validate(row) for row in result.mappings()]


async def open_child(
    service: IdentityService, actor: Actor, child_id: UUID, device_key: UUID
) -> dto.PairingToken:
    async with service.engine.begin() as connection:
        await service.check_child_grant(connection, actor, child_id, lock=True)
        parent_id = actor.id if actor.role == "parent" else None
        if actor.role == "child":
            await connection.execute(
                text(
                    "SELECT id FROM children WHERE household_id=:household AND id IN (:source,:target) ORDER BY id FOR UPDATE"
                ),
                {"household": actor.household_id, "source": actor.child_id, "target": child_id},
            )
            await service.scoped_child(connection, actor, actor.child_id)
            shared = await _row(
                connection,
                "SELECT w.parent_id FROM shared_workspaces w JOIN parent_memberships m ON m.id=w.parent_id WHERE w.device_id=:device AND m.household_id=:household",
                device=actor.id,
                household=actor.household_id,
            )
            parent_id = shared["parent_id"] if shared else None
        device = UUID(
            bytes=service._digest(
                "shared-device",
                parent_id or actor.scope_parent_id or actor.household_id,
                child_id,
                device_key,
            )[:16],
            version=4,
        )
        uid = f"device-{device.hex}"
        child = await service._child(connection, actor.household_id, child_id, lock=True)
        if not child["enabled"]:
            raise Failure.CHILD_DISABLED.error()
        existing = await _row(
            connection,
            """
            SELECT d.revoked_at
            FROM devices d LEFT JOIN shared_workspaces w ON w.device_id = d.id
            WHERE d.id = :device AND d.household_id = :household
                AND d.child_id = :child AND w.parent_id IS NOT DISTINCT FROM CAST(:parent AS uuid)
            """,
            device=device,
            household=actor.household_id,
            child=child_id,
            parent=parent_id,
        )
        if existing is not None and existing["revoked_at"] is not None:
            raise Failure.WORKSPACE_DEVICE_REVOKED.error()
        if existing is None:
            now = service.clock.now()
            await connection.execute(
                text("""
                    INSERT INTO devices (id, household_id, child_id, uid, created_at, scope_parent_id)
                    VALUES (:device, :household, :child, :uid, :at, :scope_parent)
                """),
                {
                    "device": device,
                    "household": actor.household_id,
                    "child": child_id,
                    "uid": uid,
                    "at": now,
                    "scope_parent": actor.scope_parent_id,
                },
            )
            if parent_id is not None:
                await connection.execute(
                    text(
                        "INSERT INTO shared_workspaces (device_id, parent_id) VALUES (:device, :parent)"
                    ),
                    {"device": device, "parent": parent_id},
                )
            await _event(
                connection,
                actor.household_id,
                actor.id,
                device,
                "shared_device_created" if parent_id else "child_device_created",
                now,
            )
    return dto.PairingToken(
        device_id=device, custom_token=await service.provider.mint_device_token(uid)
    )


async def _pin_digest(service: IdentityService, parent_id: UUID, pin: str, salt: bytes) -> bytes:
    peppered = service._digest("workspace-pin", parent_id, pin)
    return await asyncio.to_thread(hashlib.pbkdf2_hmac, "sha256", peppered, salt, 600_000)


async def set_pin(service: IdentityService, actor: Actor, pin: str, token: str) -> None:
    salt = secrets.token_bytes(16)
    digest = await _pin_digest(service, actor.id, pin, salt)
    async with service.engine.begin() as connection:
        await connection.execute(
            text("""
                INSERT INTO workspace_pins (parent_id, salt, digest, version)
                VALUES (:id, :salt, :digest, 1)
                ON CONFLICT (parent_id) DO UPDATE SET salt = excluded.salt,
                    digest = excluded.digest, version = workspace_pins.version + 1,
                    failures = 0, window_started_at = NULL
            """),
            {"id": actor.id, "salt": salt, "digest": digest},
        )
        if actor.pin_device_id is not None:
            # Only the session changing its own PIN survives the version bump.
            updated = await connection.execute(
                text("""
                    UPDATE shared_workspaces w SET pin_version = p.version
                    FROM workspace_pins p
                    WHERE w.parent_id = p.parent_id AND p.parent_id = :parent
                        AND w.device_id = :device AND w.grant_digest = :digest
                        AND w.pin_version = p.version - 1
                """),
                {
                    "parent": actor.id,
                    "device": actor.pin_device_id,
                    "digest": service._digest("workspace-grant", actor.pin_device_id, token),
                },
            )
            if not updated.rowcount:
                raise Failure.WORKSPACE_LOCKED.error()
        await _event(
            connection,
            actor.household_id,
            actor.id,
            actor.id,
            "workspace_pin_changed",
            service.clock.now(),
        )


async def unlock_parent(service: IdentityService, actor: Actor, pin: str) -> dto.WorkspaceGrant:
    async with service.engine.begin() as connection:
        await service.scoped_child(connection, actor, actor.child_id, lock=True)
        record = await _row(
            connection,
            """
            SELECT p.parent_id, p.salt, p.digest, p.version, p.failures, p.window_started_at
            FROM shared_workspaces w JOIN parent_memberships m ON m.id = w.parent_id
            JOIN workspace_pins p ON p.parent_id = m.id
            WHERE w.device_id = :device AND m.household_id = :household
                AND m.revoked_at IS NULL FOR UPDATE OF p
            """,
            device=actor.id,
            household=actor.household_id,
        )
        if record is None:
            raise Failure.WORKSPACE_LOCKED.error()
        now = service.clock.now()
        window = record["window_started_at"]
        failures = record["failures"]
        if window is None or window + timedelta(minutes=1) <= now:
            failures = 0
        elif failures >= PIN_ATTEMPTS and window + timedelta(seconds=PIN_RETRY_SECONDS) > now:
            raise Failure.PIN_RATE_LIMIT.error()
        actual = await _pin_digest(service, record["parent_id"], pin, record["salt"])
        valid = hmac.compare_digest(actual, record["digest"])
        await connection.execute(
            text("""
                UPDATE workspace_pins SET failures = :failures, window_started_at = :window
                WHERE parent_id = :id
            """),
            {
                "id": record["parent_id"],
                "failures": 0 if valid else min(failures + 1, PIN_ATTEMPTS),
                "window": None if valid else now,
            },
        )
        if valid:
            token = secrets.token_urlsafe(32)
            await connection.execute(
                text("""
                    UPDATE shared_workspaces
                    SET grant_digest = :digest, grant_issued_at = :now, pin_version = :version
                    WHERE device_id = :device
                """),
                {
                    "device": actor.id,
                    "digest": service._digest("workspace-grant", actor.id, token),
                    "now": now,
                    "version": record["version"],
                },
            )
            await _event(
                connection,
                actor.household_id,
                record["parent_id"],
                actor.id,
                "workspace_unlocked",
                now,
            )
            return dto.WorkspaceGrant(token=token)
    # Return the error after committing the failed attempt.
    raise Failure.INCORRECT_PIN.error()


async def lock_parent(service: IdentityService, actor: Actor, token: str) -> None:
    if actor.pin_device_id is None:
        raise Failure.WORKSPACE_LOCKED.error()
    async with service.engine.begin() as connection:
        await connection.execute(
            text("""
                UPDATE shared_workspaces SET grant_digest = NULL, grant_issued_at = NULL, pin_version = NULL
                WHERE device_id = :device AND parent_id = :parent AND grant_digest = :digest
            """),
            {
                "device": actor.pin_device_id,
                "parent": actor.id,
                "digest": service._digest("workspace-grant", actor.pin_device_id, token),
            },
        )
