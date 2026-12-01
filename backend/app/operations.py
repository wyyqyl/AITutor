"""Report installation health for a host monitoring job."""

import argparse
import asyncio
import json
import shutil
from datetime import timedelta

from app.database import migration_head, open_engine, schema_ready
from app.focus.ledger import row
from app.runtime import UtcClock
from app.settings import Settings


async def health(settings: Settings, min_free: int) -> dict:
    engine = open_engine(settings)
    try:
        if not await schema_ready(engine, migration_head()):
            return {"ready": False, "alerts": ["schema_unavailable"]}
        now = UtcClock().now()
        async with engine.connect() as db:
            jobs = dict(
                await row(
                    db,
                    """
                SELECT count(*) FILTER (WHERE state IN ('queued','processing')) AS pending,
                    count(*) FILTER (WHERE state='failed' AND error IN
                      ('retry_limit','processing_failed') AND available_at>=:recent) AS failed_recently,
                    min(available_at) FILTER (WHERE state IN ('queued','processing')) AS oldest
                FROM material_jobs
                """,
                    recent=now - timedelta(days=1),
                )
            )
            deletion = dict(
                await row(
                    db,
                    """
                SELECT count(*) AS pending, min(deleted_at) AS oldest
                FROM child_deletions WHERE files_removed_at IS NULL
                """,
                )
            )
        free = shutil.disk_usage(settings.material_root).free
        alerts = []
        if jobs["oldest"] and jobs["oldest"] < now - timedelta(minutes=10):
            alerts.append("material_jobs_delayed")
        if jobs["failed_recently"]:
            alerts.append("material_jobs_failed")
        if deletion["oldest"] and deletion["oldest"] < now - timedelta(minutes=10):
            alerts.append("deletion_cleanup_delayed")
        if free < min_free:
            alerts.append("materials_disk_low")
        return {
            "ready": True,
            "material_jobs_pending": jobs["pending"],
            "material_jobs_failed_recently": jobs["failed_recently"],
            "deletions_pending": deletion["pending"],
            "material_disk_free_bytes": free,
            "alerts": alerts,
        }
    finally:
        await engine.dispose()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--min-free-mib", type=int, default=1024)
    options = parser.parse_args()
    result = asyncio.run(
        health(Settings.from_environment(), max(0, options.min_free_mib) * 1024**2),
        loop_factory=asyncio.SelectorEventLoop,
    )
    print(json.dumps(result))
    raise SystemExit(1 if result["alerts"] else 0)


if __name__ == "__main__":
    main()
