import hmac
import re
from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Any, Literal
from uuid import UUID, uuid4

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection, AsyncEngine

from app.focus.ledger import settle
from app.identity import contracts as dto
from app.identity.errors import Failure
from app.runtime import Clock, IdentityProvider, VerifiedIdentity

PAIRING_TTL = timedelta(minutes=5)
FRESH_AUTH = timedelta(minutes=5)
MAX_PAIRING_ATTEMPTS = 6
MAX_GLOBAL_ATTEMPTS = 120
SESSION_TTL = timedelta(days=365)


@dataclass(frozen=True)
class Actor:
    id: UUID
    household_id: UUID
    role: Literal["parent", "child"]
    auth_time: datetime
    child_id: UUID | None = None
    is_admin: bool = False
    pin_device_id: UUID | None = None
    child_ids: tuple[UUID, ...] | None = None
    scope_parent_id: UUID | None = None

    @property
    def is_family_owner(self) -> bool:
        return self.role == "parent" and self.child_ids is None

    @property
    def child_filter(self) -> list[UUID] | None:
        return None if self.child_ids is None else list(self.child_ids)


def require_family_owner(actor: Actor) -> None:
    if not actor.is_family_owner:
        raise Failure.FAMILY_OWNER_REQUIRED.error()


async def lock_registration(connection: AsyncConnection) -> None:
    await connection.execute(text("SELECT pg_advisory_xact_lock(hashtext('parent-registration'))"))


async def granted_children(connection, parent_id: UUID) -> tuple[UUID, ...]:
    result = await connection.execute(
        text("""
            SELECT g.child_id FROM parent_child_grants g
            JOIN parent_memberships p ON p.id=g.parent_id
            WHERE p.id=:parent AND p.revoked_at IS NULL
        """),
        {"parent": parent_id},
    )
    return tuple(result.scalars())


async def _row(connection: AsyncConnection, statement: str, **params: Any) -> dict[str, Any] | None:
    result = await connection.execute(text(statement), params)
    row = result.mappings().first()
    return dict(row) if row is not None else None


async def _event(
    connection: AsyncConnection,
    household_id: UUID,
    actor_id: UUID,
    target_id: UUID,
    kind: str,
    at: datetime,
    *,
    version: int | None = None,
    key: UUID | None = None,
) -> None:
    await connection.execute(
        text("""
            INSERT INTO identity_events
                (id, household_id, actor_id, target_id, kind, access_version,
                 request_idempotency, created_at)
            VALUES (:id, :household, :actor, :target, :kind, :version, :key, :at)
        """),
        {
            "id": uuid4(),
            "household": household_id,
            "actor": actor_id,
            "target": target_id,
            "kind": kind,
            "version": version,
            "key": key,
            "at": at,
        },
    )


class IdentityService:
    def __init__(
        self,
        engine: AsyncEngine,
        provider: IdentityProvider,
        clock: Clock,
        key: str,
    ):
        self.engine = engine
        self.provider = provider
        self.clock = clock
        self._key = key.encode()

    def _digest(self, purpose: str, *parts: str | UUID) -> bytes:
        if len(self._key) < 32:
            raise Failure.IDENTITY_UNAVAILABLE.error()
        value = ":".join((purpose, *(str(part) for part in parts)))
        return hmac.digest(self._key, value.encode(), "sha256")

    def turn_request_tag(self, key: UUID, message: str) -> str:
        return self._digest("turn-retry", key, message).hex()

    async def verified_identity(self, token: str) -> VerifiedIdentity:
        if token.startswith("ds_"):
            raise Failure.AUTH_REQUIRED.error()
        verified = await self.provider.resolve(token)
        if verified is None or verified.expires_at <= self.clock.now():
            raise Failure.AUTH_REQUIRED.error()
        return verified

    async def actor(self, token: str, unlock: str | None = None) -> Actor:
        local = token.startswith("ds_")
        verified = None if local else await self.verified_identity(token)
        async with self.engine.connect() as connection:
            if verified and unlock is None and not verified.uid.startswith("device-"):
                member = await _row(
                    connection,
                    "SELECT id, household_id, is_admin, is_owner FROM parent_memberships "
                    "WHERE uid = :uid AND revoked_at IS NULL",
                    uid=verified.uid,
                )
                if member:
                    return Actor(
                        member["id"],
                        member["household_id"],
                        "parent",
                        verified.auth_time,
                        is_admin=member["is_admin"],
                        child_ids=None
                        if member["is_owner"]
                        else await granted_children(connection, member["id"]),
                        scope_parent_id=None if member["is_owner"] else member["id"],
                    )
            device = await _row(
                connection,
                """
                SELECT d.id, d.household_id, d.child_id, d.scope_parent_id FROM devices d
                JOIN children s ON (s.household_id, s.id) = (d.household_id, d.child_id)
                WHERE ((d.uid = :uid AND d.uid LIKE 'device-%')
                       OR (d.session_digest = :digest AND d.session_expires_at > :now))
                    AND d.revoked_at IS NULL AND s.enabled
                """,
                uid=verified.uid if verified else None,
                digest=self._digest("session", token) if local else None,
                now=self.clock.now(),
            )
            if not device:
                raise Failure.AUTH_REQUIRED.error()
            parent_id = device["scope_parent_id"]
            children = await granted_children(connection, parent_id) if parent_id else None
            if children is not None and device["child_id"] not in children:
                raise Failure.AUTH_REQUIRED.error()
            if unlock is not None:
                return await self._unlocked_parent(connection, device, unlock, children)
            return Actor(
                device["id"],
                device["household_id"],
                "child",
                verified.auth_time if verified else self.clock.now(),
                device["child_id"],
                child_ids=children,
                scope_parent_id=parent_id,
            )

    async def start_session(
        self, db, device: UUID, *, retry=False, legacy=False
    ) -> dto.PairingToken:
        row = await _row(
            db,
            """
            SELECT session_nonce, session_expires_at, uid FROM devices
            WHERE id=:id AND revoked_at IS NULL FOR UPDATE
        """,
            id=device,
        )
        if not row and retry:
            raise Failure.PAIRING_UNAVAILABLE.error()
        if not row or (legacy and not row["uid"]):
            raise Failure.AUTH_REQUIRED.error()
        now = self.clock.now()
        nonce = row["session_nonce"]
        if not nonce or row["session_expires_at"] <= now:
            if retry:
                raise Failure.PAIRING_UNAVAILABLE.error()
            nonce = uuid4()
        # Reproduce an active credential for a lost response without storing the bearer.
        token = "ds_" + self._digest("device", device, nonce).hex()
        if nonce != row["session_nonce"]:
            await db.execute(
                text("""
                UPDATE devices SET session_nonce=:nonce, session_digest=:digest,
                    session_expires_at=:expires WHERE id=:id
            """),
                dict(
                    id=device,
                    nonce=nonce,
                    digest=self._digest("session", token),
                    expires=now + SESSION_TTL,
                ),
            )
        return dto.PairingToken(device_id=device, device_token=token)

    async def confirm_session(self, token: str) -> None:
        now = self.clock.now()
        async with self.engine.begin() as db:
            # Retire the old Firebase login only after the client saved and used its replacement.
            await db.execute(
                text("""
                UPDATE devices SET uid=NULL, session_expires_at=:expires
                WHERE session_digest=:digest AND session_expires_at > :now AND revoked_at IS NULL
                    AND (uid IS NOT NULL OR session_expires_at < :renew)
            """),
                dict(
                    digest=self._digest("session", token),
                    now=now,
                    expires=now + SESSION_TTL,
                    renew=now + SESSION_TTL / 2,
                ),
            )

    async def end_session(self, token: str) -> None:
        async with self.engine.begin() as db:
            await db.execute(
                text("""
                WITH ended AS (
                    UPDATE devices SET uid=NULL, session_nonce=NULL, session_digest=NULL, session_expires_at=NULL
                    WHERE session_digest=:digest RETURNING id
                )
                UPDATE shared_workspaces SET grant_digest=NULL, grant_issued_at=NULL, pin_version=NULL
                WHERE device_id IN (SELECT id FROM ended)
            """),
                dict(digest=self._digest("session", token)),
            )

    async def _unlocked_parent(self, connection, device, unlock: str, children) -> Actor:
        if not re.fullmatch(r"[A-Za-z0-9_-]{43}", unlock):
            raise Failure.WORKSPACE_LOCKED.error()
        grant = await _row(
            connection,
            """
            SELECT w.parent_id, w.grant_digest, w.grant_issued_at, m.is_admin
            FROM shared_workspaces w
            JOIN workspace_pins p ON p.parent_id = w.parent_id AND p.version = w.pin_version
            JOIN parent_memberships m ON m.id = w.parent_id
            WHERE w.device_id = :device AND m.household_id = :household
                AND w.grant_issued_at IS NOT NULL AND m.revoked_at IS NULL
            """,
            device=device["id"],
            household=device["household_id"],
        )
        if grant is None or not hmac.compare_digest(
            grant["grant_digest"], self._digest("workspace-grant", device["id"], unlock)
        ):
            raise Failure.WORKSPACE_LOCKED.error()
        return Actor(
            grant["parent_id"],
            device["household_id"],
            "parent",
            grant["grant_issued_at"],
            is_admin=grant["is_admin"],
            pin_device_id=device["id"],
            child_ids=children,
            scope_parent_id=device["scope_parent_id"],
        )

    def require_fresh_parent(self, actor: Actor) -> None:
        if actor.role != "parent":
            raise Failure.PARENT_REQUIRED.error()
        elapsed = self.clock.now() - actor.auth_time
        if not timedelta(0) <= elapsed < FRESH_AUTH:
            raise Failure.REAUTH_REQUIRED.error()

    async def _child(
        self,
        connection: AsyncConnection,
        household_id: UUID,
        child_id: UUID,
        *,
        lock: bool = False,
    ) -> dict[str, Any]:
        query = """
            SELECT id, alias, grade, avatar, enabled, profile_version, access_version FROM children
            WHERE household_id = :household AND id = :child
        """
        child = await _row(
            connection,
            query + (" FOR UPDATE" if lock else ""),
            household=household_id,
            child=child_id,
        )
        if child is None:
            raise Failure.NOT_FOUND.error()
        return child

    async def list_children(
        self, actor: Actor, after: UUID | None, limit: int
    ) -> list[dto.ChildView]:
        async with self.engine.connect() as connection:
            result = await connection.execute(
                text("""
                    SELECT id, alias, grade, avatar, enabled, profile_version FROM children
                    WHERE household_id = :household AND
                        (CAST(:after AS uuid) IS NULL OR id > CAST(:after AS uuid))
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

    async def create_child(self, actor: Actor, child: dto.ChildCreate, key: UUID) -> dto.ChildView:
        require_family_owner(actor)
        child_id = UUID(bytes=self._digest("child", actor.id, key)[:16], version=4)
        async with self.engine.begin() as connection:
            inserted = await connection.execute(
                text("""
                    INSERT INTO children (id, household_id, alias, grade, avatar)
                    VALUES (:id, :household, :alias, :grade, :avatar) ON CONFLICT (id) DO NOTHING
                """),
                {"id": child_id, "household": actor.household_id, **child.model_dump()},
            )
            record = await self._child(connection, actor.household_id, child_id)
            if (record["alias"], record["grade"], record["avatar"]) != (
                child.alias,
                child.grade,
                child.avatar,
            ):
                raise Failure.REQUEST_CONFLICT.error()
            if inserted.rowcount:
                await _event(
                    connection,
                    actor.household_id,
                    actor.id,
                    child_id,
                    "child_created",
                    self.clock.now(),
                )
            return dto.ChildView.model_validate(record)

    async def scoped_child(
        self, connection: AsyncConnection, actor: Actor, child_id: UUID, *, lock: bool = False
    ) -> dict[str, Any]:
        if actor.role == "child" and actor.child_id != child_id:
            raise Failure.NOT_FOUND.error()
        await self.check_child_grant(connection, actor, child_id, lock=lock)
        child = await self._child(connection, actor.household_id, child_id, lock=lock)
        if actor.role == "child":
            active = await _row(
                connection,
                """
                SELECT 1 FROM devices d JOIN children s
                    ON (s.household_id, s.id) = (d.household_id, d.child_id)
                WHERE d.household_id = :household AND d.child_id = :child
                    AND d.id = :device AND d.revoked_at IS NULL AND s.enabled
                """,
                household=actor.household_id,
                child=child_id,
                device=actor.id,
            )
            if active is None:
                raise Failure.NOT_FOUND.error()
        return child

    async def check_child_grant(self, connection, actor: Actor, child_id: UUID, *, lock=False):
        if actor.scope_parent_id is not None:
            granted = await _row(
                connection,
                """
                SELECT 1 FROM parent_child_grants g JOIN parent_memberships p ON p.id=g.parent_id
                WHERE g.parent_id=:parent AND g.household_id=:household AND g.child_id=:child
                    AND p.revoked_at IS NULL
                """
                + (" FOR SHARE OF p,g" if lock else ""),
                parent=actor.scope_parent_id,
                household=actor.household_id,
                child=child_id,
            )
            if granted is None:
                raise Failure.NOT_FOUND.error()

    async def get_child(self, actor: Actor, child_id: UUID) -> dto.ChildView:
        async with self.engine.connect() as connection:
            child = await self.scoped_child(connection, actor, child_id)
            return dto.ChildView.model_validate(child)

    async def update_child(
        self, actor: Actor, child_id: UUID, body: dto.ChildUpdate
    ) -> dto.ChildView:
        async with self.engine.begin() as db:
            child = await self.scoped_child(db, actor, child_id, lock=True)
            changes = body.model_dump(exclude={"profile_version"})
            previous = {key: child[key] for key in changes}
            if changes == previous and body.profile_version in (
                child["profile_version"],
                child["profile_version"] - 1,
            ):
                return dto.ChildView.model_validate(child)
            if body.profile_version != child["profile_version"]:
                raise Failure.VERSION_CONFLICT.error()
            switching_access = child["enabled"] != body.enabled
            scope = {"household": actor.household_id, "child": child_id}
            updated = await _row(
                db,
                """
                UPDATE children SET alias=:alias, grade=:grade, avatar=:avatar, enabled=:enabled,
                    profile_version=profile_version+1, access_version=access_version+:bump
                WHERE household_id=:household AND id=:child RETURNING *
            """,
                **scope,
                **changes,
                bump=int(switching_access),
            )
            now = self.clock.now()
            if switching_access and not body.enabled:
                await settle(db, child_id, now)
                await db.execute(
                    text("""
                    UPDATE pairings SET revoked_at=:now
                    WHERE household_id=:household AND child_id=:child AND revoked_at IS NULL
                """),
                    {**scope, "now": now},
                )
                await db.execute(
                    text("""
                    UPDATE shared_workspaces w SET grant_digest=NULL,grant_issued_at=NULL,pin_version=NULL
                    FROM devices d WHERE d.id=w.device_id AND d.household_id=:household AND d.child_id=:child
                """),
                    scope,
                )
            action = "child_enabled" if body.enabled else "child_disabled"
            await _event(
                db,
                actor.household_id,
                actor.id,
                child_id,
                action if switching_access else "child_updated",
                now,
                version=updated["access_version"],
            )
            return dto.ChildView.model_validate(updated)

    async def issue_pairing(self, actor: Actor, child_id: UUID, key: UUID) -> dto.PairingCode:
        issue = self._digest("pairing-issue", actor.id, child_id, key)
        async with self.engine.begin() as connection:
            child = await self.scoped_child(connection, actor, child_id, lock=True)
            if not child["enabled"]:
                raise Failure.CHILD_DISABLED.error()
            now = self.clock.now()
            expires = now + PAIRING_TTL
            existing = await _row(
                connection,
                """
                SELECT code_digest, expires_at, revoked_at, device_id FROM pairings
                WHERE issue_digest=:issue
                """,
                issue=issue,
            )
            if existing and (
                existing["revoked_at"] or existing["device_id"] or existing["expires_at"] <= now
            ):
                raise Failure.PAIRING_UNAVAILABLE.error()
            # The same request can retry. A numeric collision must never return another family's code.
            for attempt in range(10):
                secret = self._digest("pairing", actor.id, child_id, key, str(attempt))
                code = f"{int.from_bytes(secret) % 100_000_000:08d}"
                digest = self._digest("code", code).hex()
                if existing:
                    if existing["code_digest"] == digest:
                        return dto.PairingCode(code=code, expires_at=existing["expires_at"])
                    continue
                inserted = await _row(
                    connection,
                    """
                    INSERT INTO pairings (code_digest, issue_digest, household_id, child_id, expires_at, scope_parent_id)
                    VALUES (:digest, :issue, :household, :child, :expires, :parent)
                    ON CONFLICT (code_digest) DO NOTHING RETURNING code_digest
                """,
                    digest=digest,
                    issue=issue,
                    household=actor.household_id,
                    child=child_id,
                    expires=expires,
                    parent=actor.scope_parent_id,
                )
                if inserted:
                    break
            else:
                raise Failure.IDENTITY_UNAVAILABLE.error()
            await connection.execute(
                text("""
                UPDATE pairings SET revoked_at=:now WHERE child_id=:child AND device_id IS NULL
                AND revoked_at IS NULL AND scope_parent_id IS NOT DISTINCT FROM CAST(:parent AS uuid)
                AND code_digest<>:digest
            """),
                dict(now=now, child=child_id, parent=actor.scope_parent_id, digest=digest),
            )
            await _event(connection, actor.household_id, actor.id, child_id, "pairing_issued", now)
            return dto.PairingCode(code=code, expires_at=expires)

    async def admit_pairing_attempt(self, peer: str) -> None:
        peer_digest = self._digest("peer", peer).hex()
        minute = self.clock.now().replace(second=0, microsecond=0)
        async with self.engine.begin() as connection:
            await connection.execute(
                text("DELETE FROM pairing_rate_limits WHERE minute < :cutoff"),
                {"cutoff": minute - timedelta(minutes=5)},
            )
            for bucket, limit in (
                (peer_digest, MAX_PAIRING_ATTEMPTS),
                ("all", MAX_GLOBAL_ATTEMPTS),
            ):
                attempt = await _row(
                    connection,
                    """
                    INSERT INTO pairing_rate_limits (peer_digest, minute, attempts)
                    VALUES (:peer, :minute, 1)
                    ON CONFLICT (peer_digest, minute) DO UPDATE
                        SET attempts = LEAST(pairing_rate_limits.attempts + 1, :max_count)
                    RETURNING attempts
                    """,
                    peer=bucket,
                    minute=minute,
                    max_count=limit + 1,
                )
                if attempt["attempts"] > limit:
                    break
            else:
                return
        raise Failure.RATE_LIMIT.error()

    async def redeem(self, code: str, key: UUID) -> dto.PairingToken:
        digest = self._digest("code", code).hex()
        redemption = self._digest("redemption", key).hex()
        async with self.engine.begin() as connection:
            candidate = await _row(
                connection,
                "SELECT household_id, child_id FROM pairings WHERE code_digest = :digest",
                digest=digest,
            )
            if not candidate:
                raise Failure.PAIRING_UNAVAILABLE.error()
            household, child_id = candidate["household_id"], candidate["child_id"]
            child = await self._child(connection, household, child_id, lock=True)
            pairing = await _row(
                connection,
                """
                SELECT expires_at, revoked_at, device_id, redemption_digest, scope_parent_id FROM pairings
                WHERE code_digest = :digest AND household_id = :household AND child_id = :child
                FOR UPDATE
                """,
                digest=digest,
                household=household,
                child=child_id,
            )
            now = self.clock.now()
            if (
                not pairing
                or pairing["revoked_at"]
                or pairing["expires_at"] <= now
                or not child["enabled"]
            ):
                raise Failure.PAIRING_UNAVAILABLE.error()
            if pairing["device_id"] is None:
                device_id = uuid4()
                await connection.execute(
                    text("""
                        INSERT INTO devices (id, household_id, child_id, created_at, scope_parent_id)
                        VALUES (:id, :household, :child, :at, :parent)
                    """),
                    {
                        "id": device_id,
                        "household": household,
                        "child": child_id,
                        "at": now,
                        "parent": pairing["scope_parent_id"],
                    },
                )
                await connection.execute(
                    text(
                        "UPDATE pairings SET device_id = :id, redemption_digest = :proof WHERE code_digest = :code"
                    ),
                    {"id": device_id, "proof": redemption, "code": digest},
                )
                await _event(connection, household, device_id, child_id, "pairing_redeemed", now)
            else:
                if not hmac.compare_digest(pairing["redemption_digest"], redemption):
                    raise Failure.PAIRING_UNAVAILABLE.error()
                device_id = pairing["device_id"]
            return await self.start_session(
                connection, device_id, retry=pairing["device_id"] is not None
            )

    async def list_devices(
        self, actor: Actor, child_id: UUID, after: UUID | None, limit: int
    ) -> list[dto.DeviceView]:
        async with self.engine.connect() as connection:
            await self.scoped_child(connection, actor, child_id)
            result = await connection.execute(
                text("""
                    SELECT id, created_at, revoked_at, EXISTS (SELECT 1 FROM shared_workspaces w WHERE w.device_id=devices.id) AS shared
                    FROM devices WHERE household_id = :household
                    AND child_id = :child AND (CAST(:after AS uuid) IS NULL OR id > CAST(:after AS uuid))
                    ORDER BY id LIMIT :limit
                """),
                {
                    "household": actor.household_id,
                    "child": child_id,
                    "after": after,
                    "limit": limit,
                },
            )
            return [dto.DeviceView.model_validate(row) for row in result.mappings()]

    async def revoke_device(self, actor: Actor, device_id: UUID) -> None:
        async with self.engine.begin() as connection:
            device = await _row(
                connection,
                "SELECT child_id FROM devices WHERE household_id = :household AND id = :id",
                household=actor.household_id,
                id=device_id,
            )
            if not device:
                raise Failure.NOT_FOUND.error()
            await self.scoped_child(connection, actor, device["child_id"], lock=True)
            now = self.clock.now()
            update = await connection.execute(
                text("""
                    UPDATE devices SET revoked_at = :at
                    WHERE household_id = :household AND id = :id AND revoked_at IS NULL
                """),
                {"id": device_id, "household": actor.household_id, "at": now},
            )
            if update.rowcount:
                await connection.execute(
                    text("""
                        UPDATE focus_segments g SET ended_at=greatest(g.started_at,least(g.expires_at,:at))
                        FROM focus_sessions f WHERE f.id=g.session_id AND f.device_id=:device
                            AND f.child_id=:child AND g.ended_at IS NULL
                    """),
                    {"at": now, "device": device_id, "child": device["child_id"]},
                )
                await _event(
                    connection, actor.household_id, actor.id, device_id, "device_revoked", now
                )
