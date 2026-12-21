import secrets
from datetime import timedelta
from hashlib import sha256
from uuid import UUID, uuid4

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.identity import contracts as dto
from app.identity.errors import Failure
from app.identity.service import _event, lock_registration

INVITE_TTL = timedelta(days=7)


def _digest(token: str) -> bytes:
    return sha256(token.encode()).digest()


async def _children(db, household, children, failure=Failure.NOT_FOUND):
    found = sorted(
        (
            await execute(
                db,
                "SELECT id FROM children WHERE household_id=:h AND id=ANY(:ids) FOR KEY SHARE",
                h=household,
                ids=list(children),
            )
        ).scalars()
    )
    if len(found) != len(children):
        raise failure.error()
    return found


async def overview(service, actor):
    async with service.engine.connect() as db:
        parents = await execute(
            db,
            """
            SELECT m.id,m.email,ARRAY(SELECT g.child_id FROM parent_child_grants g
                WHERE g.parent_id=m.id ORDER BY g.child_id) AS children
            FROM parent_memberships m WHERE m.household_id=:h AND NOT m.is_owner
                AND m.revoked_at IS NULL ORDER BY m.email,m.id
            """,
            h=actor.household_id,
        )
        invites = await execute(
            db,
            """
            SELECT i.id,i.email,i.expires_at,ARRAY(SELECT s.id FROM children s
                WHERE s.household_id=i.household_id AND s.id=ANY(i.children) ORDER BY s.id) AS children
            FROM family_invites i WHERE i.household_id=:h AND i.closed_at IS NULL
                AND i.expires_at>:now ORDER BY i.expires_at,i.id
            """,
            h=actor.household_id,
            now=service.clock.now(),
        )
    return dto.FamilyAccess(parents=list(parents.mappings()), invitations=list(invites.mappings()))


async def invite(service, actor, body):
    email = body.email.lower()
    token = secrets.token_urlsafe(32)
    now = service.clock.now()
    async with service.engine.begin() as db:
        await lock_registration(db)
        if await row(
            db,
            "SELECT 1 FROM parent_memberships WHERE household_id=:h AND email=:email AND revoked_at IS NULL",
            h=actor.household_id,
            email=email,
        ):
            raise Failure.PARENT_ALREADY_MEMBER.error()
        children = await _children(db, actor.household_id, body.children)
        await execute(
            db,
            "UPDATE family_invites SET closed_at=:now WHERE household_id=:h AND email=:email AND closed_at IS NULL",
            h=actor.household_id,
            email=email,
            now=now,
        )
        invitation = uuid4()
        await execute(
            db,
            """
            INSERT INTO family_invites(id,household_id,inviter_id,email,digest,children,expires_at)
            VALUES (:id,:h,:inviter,:email,:digest,:children,:expires)
            """,
            id=invitation,
            h=actor.household_id,
            inviter=actor.id,
            email=email,
            digest=_digest(token),
            children=children,
            expires=now + INVITE_TTL,
        )
        await _event(db, actor.household_id, actor.id, invitation, "family_invited", now)
    return dto.FamilyInviteLink(token=token)


async def cancel(service, actor, invitation):
    async with service.engine.begin() as db:
        now = service.clock.now()
        result = await execute(
            db,
            "UPDATE family_invites SET closed_at=:now WHERE id=:id AND household_id=:h AND closed_at IS NULL",
            id=invitation,
            h=actor.household_id,
            now=now,
        )
        if result.rowcount:
            await _event(
                db, actor.household_id, actor.id, invitation, "family_invite_cancelled", now
            )


async def _release_unused_family(db, uid, member):
    if member["is_admin"] or not member["is_owner"] or member["revoked_at"] is not None:
        raise Failure.PARENT_ALREADY_MEMBER.error()
    # Lock before checking emptiness so concurrent child or library creation cannot be lost.
    old = member["household_id"]
    await row(db, "SELECT id FROM households WHERE id=:h FOR UPDATE", h=old)
    unused = await row(
        db,
        """
        SELECT 1 FROM parent_access_requests WHERE uid=:uid AND approved_at IS NOT NULL
            AND NOT EXISTS (SELECT FROM parent_memberships WHERE household_id=:h AND uid<>:uid)
            AND NOT EXISTS (SELECT FROM children WHERE household_id=:h)
            AND NOT EXISTS (SELECT FROM identity_events WHERE household_id=:h)
            AND NOT EXISTS (SELECT FROM family_invites WHERE household_id=:h)
            AND NOT EXISTS (SELECT FROM household_tasks WHERE household_id=:h)
            AND NOT EXISTS (SELECT FROM household_drafts WHERE household_id=:h)
            AND NOT EXISTS (SELECT FROM exercise_draft_jobs WHERE household_id=:h)
            AND NOT EXISTS (SELECT FROM exercise_skills WHERE household_id=:h)
        """,
        uid=uid,
        h=old,
    )
    if not unused:
        raise Failure.PARENT_ALREADY_MEMBER.error()


async def accept(db, account, existing, token, now):
    invitation = await row(
        db,
        "SELECT * FROM family_invites WHERE digest=:digest AND closed_at IS NULL AND expires_at>:now FOR UPDATE",
        digest=_digest(token),
        now=now,
    )
    if invitation is None:
        raise Failure.INVITATION_UNAVAILABLE.error()
    if account.verified_email.lower() != invitation["email"]:
        raise Failure.INVITATION_EMAIL_MISMATCH.error()
    household = invitation["household_id"]
    if existing:
        if existing["household_id"] != household:
            await _release_unused_family(db, account.uid, existing)
        elif existing["revoked_at"] is None:
            raise Failure.PARENT_ALREADY_MEMBER.error()
    children = await _children(
        db, household, invitation["children"], Failure.INVITATION_UNAVAILABLE
    )
    member = existing["id"] if existing else uuid4()
    await execute(
        db,
        """
        INSERT INTO parent_memberships(uid,id,household_id,is_owner,email)
        VALUES (:uid,:id,:h,false,:email)
        ON CONFLICT (uid) DO UPDATE SET revoked_at=NULL,email=EXCLUDED.email,
            household_id=EXCLUDED.household_id,is_owner=false
        """,
        uid=account.uid,
        id=member,
        h=household,
        email=invitation["email"],
    )
    if existing and existing["household_id"] != household:
        await execute(db, "DELETE FROM households WHERE id=:h", h=existing["household_id"])
    await _replace_grants(db, household, member, children)
    await execute(
        db, "UPDATE family_invites SET closed_at=:now WHERE id=:id", now=now, id=invitation["id"]
    )
    await execute(
        db,
        "UPDATE parent_access_requests SET approved_at=:now,approved_by=:inviter WHERE uid=:uid AND approved_at IS NULL",
        now=now,
        inviter=invitation["inviter_id"],
        uid=account.uid,
    )
    await _event(db, household, member, invitation["id"], "family_joined", now)
    return dto.ActorView(role="parent", subject_id=member)


async def _replace_grants(db, household, member, children):
    await execute(
        db,
        "DELETE FROM parent_child_grants WHERE parent_id=:p AND NOT (child_id=ANY(:children))",
        p=member,
        children=children,
    )
    await execute(
        db,
        """
        INSERT INTO parent_child_grants(household_id,parent_id,child_id)
        SELECT :h,:p,unnest(CAST(:children AS uuid[])) ON CONFLICT DO NOTHING
        """,
        h=household,
        p=member,
        children=children,
    )


async def change(service, actor, member: UUID, body: dto.ChildGrants | None):
    async with service.engine.begin() as db:
        await lock_registration(db)
        household, now = actor.household_id, service.clock.now()
        current = await row(
            db,
            "SELECT id FROM parent_memberships WHERE household_id=:h AND id=:p AND NOT is_owner AND revoked_at IS NULL FOR UPDATE",
            h=household,
            p=member,
        )
        if current is None:
            raise Failure.NOT_FOUND.error()
        children = await _children(db, household, body.children) if body else []
        await _replace_grants(db, household, member, children)
        # A concurrent pairing redemption can create a device before releasing its pairing row.
        for table in ("pairings", "devices"):
            await db.execute(
                text(f"""
                    UPDATE {table} SET revoked_at=:now
                    WHERE scope_parent_id=:p AND revoked_at IS NULL
                        AND NOT (child_id=ANY(CAST(:children AS uuid[])))
                """),
                dict(now=now, p=member, children=children),
            )
        await execute(
            db,
            """
            UPDATE focus_segments g SET ended_at=greatest(g.started_at,least(g.expires_at,:now))
            FROM focus_sessions f JOIN devices d ON d.id=f.device_id
            WHERE g.session_id=f.id AND g.ended_at IS NULL AND d.scope_parent_id=:p
                AND d.revoked_at=:now
            """,
            p=member,
            now=now,
        )
        if body is None:
            await execute(
                db, "UPDATE parent_memberships SET revoked_at=:now WHERE id=:p", now=now, p=member
            )
            await execute(
                db,
                """
                UPDATE exercise_draft_jobs SET state='closed',input=NULL,notification=NULL,
                    lease_until=NULL,updated_at=:now WHERE parent_id=:p AND state<>'closed'
                """,
                now=now,
                p=member,
            )
        await _event(
            db,
            household,
            actor.id,
            member,
            "family_grants_changed" if body else "family_parent_revoked",
            now,
        )
