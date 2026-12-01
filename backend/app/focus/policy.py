from datetime import timedelta

from app.focus import contracts as dto
from app.focus.ledger import execute, row, settle
from app.identity.errors import Failure


async def current(db, child) -> dto.PolicyView:
    stored = await row(
        db,
        "SELECT version,settings FROM focus_policies WHERE child_id=:s ORDER BY version DESC LIMIT 1",
        s=child,
    )
    if not stored:
        return dto.PolicyView(version=0, limits=dto.Limits())
    return dto.PolicyView(
        version=stored["version"], limits=dto.Limits.model_validate(stored["settings"])
    )


async def change(db, child, actor, request, key, now) -> dto.PolicyView:
    previous = await row(
        db, "SELECT * FROM focus_policies WHERE child_id=:s AND request_key=:k", s=child, k=key
    )
    version = request.expected_version + 1
    if previous:
        if (
            previous["version"],
            previous["parent_id"],
            dto.Limits.model_validate(previous["settings"]),
        ) != (
            version,
            actor.id,
            request.limits,
        ):
            raise Failure.REQUEST_CONFLICT.error()
    else:
        if (await current(db, child)).version != request.expected_version:
            raise Failure.VERSION_CONFLICT.error()
        await execute(
            db,
            """
            INSERT INTO focus_policies(child_id,version,settings,parent_id,request_key,created_at)
            VALUES(:s,:v,CAST(:limits AS jsonb),:parent,:k,:now)
        """,
            s=child,
            v=version,
            limits=request.limits.model_dump_json(),
            parent=actor.id,
            k=key,
            now=now,
        )
        await settle(db, child, now)
        await execute(
            db,
            "UPDATE focus_sessions SET state='FOCUS_CLOSED', override_until=NULL WHERE child_id=:s AND override_until IS NOT NULL AND state <> 'FINISHED'",
            s=child,
        )
    return dto.PolicyView(version=version, limits=request.limits)


async def override(db, child, actor, request, key, now) -> dto.OverrideView:
    previous = await row(
        db, "SELECT * FROM focus_overrides WHERE child_id=:s AND request_key=:k", s=child, k=key
    )
    duration = timedelta(minutes=request.duration_minutes)
    if previous:
        if (
            previous["session_id"],
            previous["parent_id"],
            previous["expires_at"] - previous["starts_at"],
        ) != (request.session_id, actor.id, duration):
            raise Failure.REQUEST_CONFLICT.error()
        return dto.OverrideView(expires_at=previous["expires_at"])
    session = await row(
        db,
        "SELECT state,override_until FROM focus_sessions WHERE child_id=:s AND id=:id",
        s=child,
        id=request.session_id,
    )
    if not session:
        raise Failure.NOT_FOUND.error()
    if session["state"] != "FOCUS_CLOSED" and not (
        session["state"] != "FINISHED"
        and session["override_until"]
        and session["override_until"] <= now
    ):
        raise Failure.VERSION_CONFLICT.error()
    version = (await current(db, child)).version
    await execute(
        db,
        """
        INSERT INTO focus_overrides(child_id,session_id,parent_id,request_key,starts_at,expires_at,policy_version)
        VALUES(:s,:id,:parent,:k,:now,:end,:v)
    """,
        s=child,
        id=request.session_id,
        parent=actor.id,
        k=key,
        now=now,
        end=now + duration,
        v=version,
    )
    return dto.OverrideView(expires_at=now + duration)
