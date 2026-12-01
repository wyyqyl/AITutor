from datetime import UTC, datetime, time, timedelta
from uuid import UUID
from zoneinfo import ZoneInfo

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection

from app.focus.contracts import Limits, UsageView

FAMILY_ZONE = ZoneInfo("Asia/Hong_Kong")
SEGMENT = timedelta(seconds=30)


def day_bounds(now: datetime) -> tuple[datetime, datetime]:
    day = now.astimezone(FAMILY_ZONE).date()
    start = datetime.combine(day, time.min, FAMILY_ZONE)
    return start.astimezone(UTC), (start + timedelta(days=1)).astimezone(UTC)


async def row(db, sql, **params):
    return (await db.execute(text(sql), params)).mappings().first()


async def execute(db, sql, **params):
    return await db.execute(text(sql), params)


async def active(db, child, now):
    return await row(
        db,
        """
        SELECT session_id, expires_at, started_at FROM focus_segments
        WHERE child_id=:child AND ended_at IS NULL AND expires_at > :now
    """,
        child=child,
        now=now,
    )


async def settle(db, child, now, session=None):
    await execute(
        db,
        """
        UPDATE focus_segments SET ended_at=greatest(started_at,least(expires_at,:now))
        WHERE child_id=:child AND ended_at IS NULL
          AND (CAST(:session AS uuid) IS NULL OR session_id=:session)
    """,
        child=child,
        session=session,
        now=now,
    )


async def elapsed(db, child, now, start_day=None, last_day=None):
    return await row(
        db,
        """
        SELECT coalesce(sum(duration) FILTER (WHERE mode <> 'game'),interval '0') AS ai,
               coalesce(sum(duration) FILTER (WHERE mode = 'game'),interval '0') AS game
        FROM (
            SELECT s.mode, greatest(interval '0',
                coalesce(g.ended_at,least(g.expires_at,:now))-g.started_at) AS duration
            FROM focus_segments g JOIN focus_sessions s ON s.id=g.session_id
            WHERE g.child_id=:child AND g.day BETWEEN :start_day AND :day
        ) totals
    """,
        child=child,
        day=last_day or now.astimezone(FAMILY_ZONE).date(),
        start_day=start_day or now.astimezone(FAMILY_ZONE).date(),
        now=now,
    )


async def reserve(db, child, session, mode, deadline, limits: Limits, now):
    """Caller holds the child lock. Replacing a segment settles exactly its elapsed portion."""
    current = await active(db, child, now)
    if current and current["session_id"] != session:
        return "LEASE_IN_USE", None
    if current and now < current["started_at"]:
        return "CLOCK_UNAVAILABLE", None
    await settle(db, child, now)
    used = await elapsed(db, child, now)
    game = mode == "game"
    minutes = limits.game_minutes if game else limits.daily_ai_minutes
    remaining = timedelta(minutes=minutes) - used["game" if game else "ai"]
    until = min(now + remaining, now + SEGMENT, deadline, day_bounds(now)[1])
    if remaining <= timedelta(0):
        return "GAME_LIMIT" if game else "DAILY_AI_LIMIT", None
    if until <= now:
        return "SESSION_LIMIT", None
    await execute(
        db,
        """
        INSERT INTO focus_segments(child_id,session_id,day,started_at,expires_at)
        VALUES(:child,:session,:day,:now,:until)
    """,
        child=child,
        session=session,
        day=now.astimezone(FAMILY_ZONE).date(),
        now=now,
        until=until,
    )
    return "ACTIVE", until


async def usage(
    db: AsyncConnection,
    child: UUID,
    now: datetime,
    *,
    start: datetime | None = None,
    end: datetime | None = None,
) -> UsageView:
    day_start, day_end = day_bounds(now)
    start = start or day_start
    end = min(end, day_end) if end is not None else day_end
    used = await elapsed(
        db,
        child,
        min(now, end),
        start.astimezone(FAMILY_ZONE).date(),
        (end - timedelta(microseconds=1)).astimezone(FAMILY_ZONE).date(),
    )
    events = await row(
        db,
        """
        SELECT count(*) FILTER (WHERE admitted) AS turns, count(*) FILTER (WHERE redirect) AS redirects
        FROM focus_events WHERE child_id=:child AND created_at>=:start AND created_at<:end
    """,
        child=child,
        start=start,
        end=end,
    )
    reasons = await execute(
        db,
        """
        SELECT reason FROM focus_events WHERE child_id=:child AND created_at>=:start AND created_at<:end
          AND reason NOT IN ('ACTIVE','HEARTBEAT','HELP','BREAK','SAFETY','PAUSED','FINISHED')
        ORDER BY created_at DESC, request_key DESC LIMIT 5
    """,
        child=child,
        start=start,
        end=end,
    )
    return UsageView(
        ai_seconds=int(used["ai"].total_seconds()),
        game_seconds=int(used["game"].total_seconds()),
        admitted_turns=events["turns"],
        redirects=events["redirects"],
        recent_reasons=reasons.scalars().all(),
    )
