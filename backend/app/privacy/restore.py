"""Replay the independent deletion journal before serving a restored database."""

import argparse
import asyncio
import json
from datetime import datetime
from pathlib import Path
from uuid import UUID

from app.database import migration_head, open_engine, schema_ready
from app.focus.ledger import execute, row
from app.privacy.removal import remove_child, remove_files, save_tombstone
from app.runtime import UtcClock
from app.settings import Settings


def read_journal(source: Path) -> list[tuple[UUID, UUID, datetime]]:
    if not source.is_dir():
        raise ValueError("The latest deletion journal directory is required")
    receipts = []
    for file in sorted(source.glob("*.json")):
        if file.is_symlink() or file.stat().st_size > 4096:
            raise ValueError("Invalid deletion journal entry")
        value = json.loads(file.read_bytes())
        child = UUID(value["child_id"])
        household = UUID(value["household_id"])
        deleted_at = datetime.fromisoformat(value["deleted_at"])
        if file.stem != str(child) or deleted_at.utcoffset() is None:
            raise ValueError("Invalid deletion journal entry")
        receipts.append((household, child, deleted_at))
    return receipts


async def replay(engine, root: Path, source: Path) -> int:
    receipts = await asyncio.to_thread(read_journal, source)
    async with engine.begin() as db:
        for household, child, deleted_at in receipts:
            profile = await row(
                db,
                "SELECT household_id FROM children WHERE id=:child FOR UPDATE",
                child=child,
            )
            if profile is None:
                await save_tombstone(db, household, child, deleted_at)
            elif profile["household_id"] == household:
                await remove_child(db, household, child, deleted_at)
            else:
                raise ValueError("Deletion journal does not match restored child scope")
        await execute(db, "DELETE FROM homework_provider_review")
    for household, child, deleted_at in receipts:
        await asyncio.to_thread(remove_files, root, household, child, deleted_at)
    # Reconcile records already included in the backup as well as those from the journal.
    async with engine.begin() as db:
        for _, child, _ in receipts:
            await execute(
                db,
                "UPDATE child_deletions SET files_removed_at=:at WHERE child_id=:child",
                at=UtcClock().now(),
                child=child,
            )
    return len(receipts)


async def run(source: Path) -> int:
    settings = Settings.from_environment()
    engine = open_engine(settings)
    try:
        if not await schema_ready(engine, migration_head()):
            raise ValueError("Migrate the isolated restore database before replay")
        return await replay(engine, settings.material_root, source)
    finally:
        await engine.dispose()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("journal", type=Path)
    options = parser.parse_args()
    try:
        count = asyncio.run(run(options.journal), loop_factory=asyncio.SelectorEventLoop)
    except (ValueError, KeyError, OSError):
        raise SystemExit("Restore replay failed. Keep the restored app offline.") from None
    print(f"Replayed {count} child deletions.")


if __name__ == "__main__":
    main()
