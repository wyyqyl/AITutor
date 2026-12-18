"""Admission for offline homework capture. External photo/model routes stay separately gated."""

from app.focus import ledger, policy, sessions
from app.identity.errors import Failure
from app.practice_sets.player import active_exam


async def capture_allowed(db, child, session, now, device=None):
    record = await ledger.row(
        db,
        """
        SELECT f.*,s.household_id,s.enabled,s.access_version AS current_access,d.revoked_at
        FROM focus_sessions f JOIN children s ON s.id=f.child_id JOIN devices d ON d.id=f.device_id
        WHERE f.child_id=:s AND f.id=:id AND f.homework_subject IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM tutor_lessons l WHERE l.session_id=f.id AND l.typed_question='')
    """,
        s=child,
        id=session,
    )
    if record is None or (device and record["device_id"] != device):
        return False
    config = await policy.current(db, child)
    lease = await ledger.active(db, child, now)
    return (
        record["enabled"]
        and record["access_version"] == record["current_access"]
        and record["revoked_at"] is None
        and record["policy_version"] == config.version
        and record["state"] == "ACTIVE"
        and record["last_input"] <= now < record["deadline"]
        and record["turns"] < config.limits.session_turns
        and lease is not None
        and lease["session_id"] == session
        and not await active_exam(db, {"child": child, "household": record["household_id"]}, now)
        and (record["override_until"] is None or now < record["override_until"])
        and not await sessions.activity_blocked(db, child, None, "practice")
    )


async def require_capture(db, actor, child, session, now):
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    if not await capture_allowed(db, child, session, now, actor.id):
        raise Failure.HOMEWORK_SESSION_REQUIRED.error()
