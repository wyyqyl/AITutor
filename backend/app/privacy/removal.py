import asyncio
import json
import shutil
from datetime import datetime, timedelta
from pathlib import Path
from uuid import UUID

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.materials.files import publish

JOURNAL = ".child-deletions"
CHILD_TABLES = (
    "tutor_turns",
    "tutor_lessons",
    "focus_overrides",
    "focus_events",
    "focus_segments",
    "focus_sessions",
    "focus_policies",
    "review_open_requests",
    "english_events",
    "learning_attempts",
    "learning_exercises",
    "dictation_rounds",
    "review_cards",
    "pairings",
    "devices",
)


async def remove_materials(db, scope, ids: list[UUID]) -> None:
    if not ids:
        return
    params = {**scope, "ids": ids}
    await execute(
        db,
        """
        UPDATE tutor_lessons SET capture_id=NULL,capture_revision=NULL,typed_question=''
        WHERE household_id=:household AND child_id=:child
          AND capture_id=ANY(CAST(:ids AS uuid[]))
        """,
        **params,
    )
    await execute(
        db,
        "UPDATE materials SET approved_revision=NULL WHERE id=ANY(CAST(:ids AS uuid[]))",
        **params,
    )
    for table in (
        "material_outbox",
        "material_jobs",
        "material_requests",
        "material_previews",
        "material_revisions",
    ):
        await execute(
            db, f"DELETE FROM {table} WHERE material_id=ANY(CAST(:ids AS uuid[]))", **params
        )
    await execute(
        db,
        """DELETE FROM materials WHERE household_id=:household AND child_id=:child
               AND id=ANY(CAST(:ids AS uuid[]))""",
        **params,
    )


async def remove_child(db, household: UUID, child: UUID, now: datetime) -> None:
    """The caller holds the scoped child row lock and commits the receipt with the purge."""
    scope = {"household": household, "child": child}
    materials = list(
        (
            await db.scalars(
                text("SELECT id FROM materials WHERE household_id=:household AND child_id=:child"),
                scope,
            )
        ).all()
    )
    await remove_materials(db, scope, materials)
    await execute(db, "DELETE FROM material_requests WHERE child_id=:child", **scope)
    for table in ("review_logs", "assessment_revisions"):
        await execute(
            db,
            f"""
            DELETE FROM {table} WHERE household_id=:household AND attempt_id IN (
                SELECT id FROM learning_attempts WHERE household_id=:household AND child_id=:child
            )
            """,
            **scope,
        )
    await execute(
        db,
        """DELETE FROM shared_workspaces WHERE device_id IN (
            SELECT id FROM devices WHERE household_id=:household AND child_id=:child
        )""",
        **scope,
    )
    await execute(
        db,
        """
        DELETE FROM identity_events WHERE household_id=:household AND (
            target_id=:child OR actor_id IN (
                SELECT id FROM devices WHERE household_id=:household AND child_id=:child
            ) OR target_id IN (
                SELECT id FROM devices WHERE household_id=:household AND child_id=:child
            )
        )
        """,
        **scope,
    )
    # Child UUIDs are installation-wide. The scoped lock above establishes ownership.
    for table in CHILD_TABLES:
        await execute(db, f"DELETE FROM {table} WHERE child_id=:child", **scope)
    versions = (
        await execute(
            db,
            """
        SELECT v.id,v.item_id FROM practice_sets s JOIN practice_set_items i ON i.set_id=s.id
        JOIN item_versions v ON v.id=i.item_version_id
        WHERE s.household_id=:household AND s.child_id=:child
        UNION ALL
        SELECT v.id,v.item_id FROM tutor_bank b JOIN item_versions v ON v.id=b.item_version_id
        WHERE b.child_id=:child
        """,
            **scope,
        )
    ).all()
    await execute(
        db,
        "DELETE FROM practice_sets WHERE household_id=:household AND child_id=:child",
        **scope,
    )
    if versions:
        ids = [version.id for version in versions]
        for table in ("tutor_bank", "recall_items", "item_answer_keys"):
            await execute(
                db,
                f"DELETE FROM {table} WHERE item_version_id=ANY(CAST(:ids AS uuid[]))",
                ids=ids,
            )
        await execute(db, "DELETE FROM item_versions WHERE id=ANY(CAST(:ids AS uuid[]))", ids=ids)
        await execute(
            db,
            "DELETE FROM content_items WHERE id=ANY(CAST(:ids AS uuid[]))",
            ids=[version.item_id for version in versions],
        )
    await execute(
        db,
        "DELETE FROM children WHERE household_id=:household AND id=:child",
        **scope,
    )
    await save_tombstone(db, household, child, now)


async def save_tombstone(db, household: UUID, child: UUID, now: datetime) -> None:
    await execute(
        db,
        """
        INSERT INTO child_deletions (child_id,household_id,deleted_at,retry_at)
        VALUES (:child,:household,:now,:now) ON CONFLICT (child_id) DO NOTHING
        """,
        child=child,
        household=household,
        now=now,
    )


def remove_files(root: Path, household: UUID, child: UUID, deleted_at: datetime) -> None:
    # The journal is independent of a PostgreSQL snapshot and contains no learning content.
    journal = root / JOURNAL / f"{child}.json"
    data = {
        "child_id": str(child),
        "household_id": str(household),
        "deleted_at": deleted_at.isoformat(),
    }
    publish(journal, json.dumps(data, separators=(",", ":")).encode())
    directory = root / str(household) / str(child)
    if directory.is_symlink():
        directory.unlink()
    elif directory.exists():
        shutil.rmtree(directory)


async def cleanup_next(engine, root, clock) -> bool:
    now = clock.now()
    async with engine.begin() as db:
        receipt = await row(
            db,
            """
            SELECT child_id,household_id,deleted_at FROM child_deletions
            WHERE files_removed_at IS NULL AND retry_at<=:now
            ORDER BY retry_at,child_id FOR UPDATE SKIP LOCKED LIMIT 1
            """,
            now=now,
        )
        if receipt is None:
            return False
        await execute(
            db,
            "UPDATE child_deletions SET retry_at=:later WHERE child_id=:child",
            later=now + timedelta(minutes=2),
            child=receipt["child_id"],
        )
    await asyncio.to_thread(
        remove_files, root, receipt["household_id"], receipt["child_id"], receipt["deleted_at"]
    )
    async with engine.begin() as db:
        await execute(
            db,
            "UPDATE child_deletions SET files_removed_at=:now WHERE child_id=:child",
            now=clock.now(),
            child=receipt["child_id"],
        )
    return True
