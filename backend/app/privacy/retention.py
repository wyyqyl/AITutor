import asyncio

from app.focus.ledger import execute, row
from app.materials.files import file_path
from app.privacy.removal import remove_materials


async def expire_next(engine, clock) -> bool:
    """Bound each run to one child and preserve approved library revisions."""
    now = clock.now()
    async with engine.begin() as db:
        child = await row(
            db,
            """
            SELECT s.id,s.household_id,coalesce(r.capture_days,30) AS capture_days,
                coalesce(r.transcript_days,90) AS transcript_days
            FROM children s LEFT JOIN retention_preferences r ON r.child_id=s.id
            WHERE EXISTS (
                SELECT 1 FROM materials m JOIN focus_sessions f ON f.id=m.capture_session
                WHERE m.child_id=s.id AND m.created_at<:now-make_interval(days=>coalesce(r.capture_days,30))
                  AND f.deadline < :now AND NOT EXISTS (
                    SELECT 1 FROM material_revisions v WHERE v.material_id=m.id AND v.parent_approved
                  )
            ) OR EXISTS (
                SELECT 1 FROM tutor_lessons l JOIN focus_sessions f ON f.id=l.session_id
                WHERE l.child_id=s.id AND f.deadline<:now AND (
                  (l.typed_question <> '' AND l.created_at<:now-make_interval(days=>coalesce(r.transcript_days,90)))
                  OR EXISTS (
                    SELECT 1 FROM tutor_turns t WHERE t.session_id=l.session_id
                      AND t.created_at<:now-make_interval(days=>coalesce(r.transcript_days,90))
                  )
                )
            )
            ORDER BY s.id FOR UPDATE OF s SKIP LOCKED LIMIT 1
            """,
            now=now,
        )
        if child is None:
            return False
        scope = {"household": child["household_id"], "child": child["id"]}
        materials = await execute(
            db,
            """
            SELECT m.id,m.digest FROM materials m JOIN focus_sessions f ON f.id=m.capture_session
            WHERE m.household_id=:household AND m.child_id=:child AND f.deadline<:now
              AND m.created_at<:now-make_interval(days=>:days) AND NOT EXISTS (
                SELECT 1 FROM material_revisions v WHERE v.material_id=m.id AND v.parent_approved
              )
            ORDER BY m.created_at,m.id LIMIT 16
            """,
            **scope,
            now=now,
            days=child["capture_days"],
        )
        expired = materials.mappings().all()
        await remove_materials(db, scope, [entry["id"] for entry in expired])
        for material in expired:
            await execute(
                db,
                """INSERT INTO expired_material_files VALUES (:household,:child,:digest)
                ON CONFLICT DO NOTHING""",
                **scope,
                digest=material["digest"],
            )
        options = {**scope, "now": now, "days": child["transcript_days"]}
        await execute(
            db,
            """
            DELETE FROM tutor_turns t USING tutor_lessons l, focus_sessions f
            WHERE l.household_id=:household AND l.child_id=:child
              AND l.session_id=t.session_id AND f.id=l.session_id AND f.deadline<:now
              AND t.created_at<:now-make_interval(days=>:days)
            """,
            **options,
        )
        await execute(
            db,
            """
            UPDATE tutor_lessons l SET typed_question='' FROM focus_sessions f
            WHERE l.household_id=:household AND l.child_id=:child AND f.id=l.session_id
              AND f.deadline<:now AND l.typed_question<>'' AND l.created_at<:now-make_interval(days=>:days)
            """,
            **options,
        )
        return True


async def unlink_expired(engine, root) -> bool:
    async with engine.begin() as db:
        record = await row(
            db,
            """
            SELECT e.* FROM expired_material_files e JOIN children s ON s.id=e.child_id
            ORDER BY e.child_id,e.digest FOR UPDATE OF s SKIP LOCKED LIMIT 1
            """,
        )
        if record is None:
            return False
        scope = dict(
            household=record["household_id"], child=record["child_id"], digest=record["digest"]
        )
        if (
            await row(
                db,
                """
            SELECT 1 FROM materials WHERE household_id=:household AND child_id=:child
              AND digest=:digest LIMIT 1
        """,
                **scope,
            )
            is None
        ):
            path = file_path(root, scope["household"], scope["child"], scope["digest"])
            await asyncio.to_thread(path.unlink, missing_ok=True)
        await execute(
            db,
            "DELETE FROM expired_material_files WHERE child_id=:child AND digest=:digest",
            **scope,
        )
        return True
