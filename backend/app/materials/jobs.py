import asyncio
import base64
import json
import os
import subprocess
import sys
from datetime import timedelta
from pathlib import Path
from uuid import uuid4

from sqlalchemy import text

from app.materials.admission import capture_allowed
from app.materials.contracts import Page
from app.materials.files import file_path
from app.materials.service import row

LEASE = timedelta(seconds=100)
MAX_ATTEMPTS = 3


async def claim(engine, clock):
    now = clock.now()
    async with engine.begin() as db:
        job = await row(
            db,
            """
            SELECT m.*,j.attempts,s.enabled,s.access_version AS current_access
            FROM material_jobs j JOIN materials m ON m.id=j.material_id
            JOIN children s ON s.id=m.child_id
            WHERE (j.state='queued' AND j.available_at<=:now) OR (j.state='processing' AND j.expires_at<=:now)
            ORDER BY j.available_at,m.id FOR UPDATE OF j SKIP LOCKED LIMIT 1
        """,
            now=now,
        )
        if not job:
            return None
        params = dict(id=job["id"], now=now, lease=uuid4(), end=now + LEASE)
        session_blocked = job["capture_session"] and not await capture_allowed(
            db, job["child_id"], job["capture_session"], now
        )
        if (
            not job["enabled"]
            or job["current_access"] != job["access_version"]
            or job["attempts"] >= MAX_ATTEMPTS
            or session_blocked
        ):
            error = "access_changed" if job["attempts"] < MAX_ATTEMPTS else "retry_limit"
            if session_blocked:
                error = "session_closed"
            await db.execute(
                text(
                    "UPDATE material_jobs SET state='failed',error=:error,lease=NULL,expires_at=NULL WHERE material_id=:id"
                ),
                {**params, "error": error},
            )
            await db.execute(text("UPDATE materials SET version=version+1 WHERE id=:id"), params)
            await db.execute(
                text(
                    "INSERT INTO material_outbox SELECT id,version,'failed',:now FROM materials WHERE id=:id"
                ),
                params,
            )
            return None
        await db.execute(
            text("""UPDATE material_jobs SET state='processing',attempts=attempts+1,lease=:lease,
            expires_at=:end,error=NULL WHERE material_id=:id"""),
            params,
        )
        return {**job, "lease": params["lease"], "attempts": job["attempts"] + 1}


def extract(root, job):
    path = file_path(root, job["household_id"], job["child_id"], job["digest"])
    if not path.is_file():
        raise OSError("unavailable original")
    return extract_pages(path, job["mime"], job.get("capture_kind") or "printed")


def extract_pages(path, mime, kind="printed", *, timeout=85):
    env = {
        k: os.environ[k]
        for k in ("SystemRoot", "TEMP", "TMP", "MATERIAL_OCR_MODELS")
        if k in os.environ
    }
    env.update(OPENBLAS_NUM_THREADS="1", OMP_NUM_THREADS="1")
    result = subprocess.run(
        [
            sys.executable,
            "-I",
            str(Path(__file__).with_name("parser.py")),
            str(path),
            mime,
            kind,
        ],
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        timeout=timeout,
        check=False,
    )
    if result.returncode == 2:
        return None
    if result.returncode or len(result.stdout) > 16 * 1024**2:
        raise OSError("parser unavailable")
    return json.loads(result.stdout)


async def finish(engine, clock, job, pages, *, transient=False):
    now = clock.now()
    async with engine.begin() as db:
        child = await row(
            db,
            "SELECT enabled,access_version FROM children WHERE id=:s FOR UPDATE",
            s=job["child_id"],
        )
        current = await row(
            db, "SELECT * FROM material_jobs WHERE material_id=:id FOR UPDATE", id=job["id"]
        )
        if (
            child is None
            or current is None
            or current["lease"] != job["lease"]
            or current["expires_at"] <= now
        ):
            return False
        params = dict(now=now, id=job["id"], available=now, error=None)
        if not child["enabled"] or child["access_version"] != job["access_version"]:
            params.update(state="failed", error="access_changed")
        elif job["capture_session"] and not await capture_allowed(
            db, job["child_id"], job["capture_session"], now
        ):
            params.update(state="failed", error="session_closed")
        elif transient:
            params.update(
                state="queued" if current["attempts"] < MAX_ATTEMPTS else "failed",
                available=now + timedelta(seconds=5 * 2 ** (current["attempts"] - 1)),
                error="processing_failed",
            )
        elif pages is None:
            params.update(state="rejected", error="unsupported_content")
        else:
            content = []
            for p in pages:
                fields = {k: v for k, v in p.items() if k != "preview"}
                content.append(Page.model_validate(fields).model_dump(mode="json"))
                await db.execute(
                    text("INSERT INTO material_previews VALUES(:id,:page,:image)"),
                    {
                        **params,
                        "page": p["page"],
                        "image": base64.b64decode(p["preview"], validate=True),
                    },
                )
            await db.execute(
                text("INSERT INTO material_revisions VALUES(:id,1,CAST(:pages AS jsonb),:now)"),
                {**params, "pages": json.dumps(content)},
            )
            await db.execute(text("UPDATE materials SET revision=1 WHERE id=:id"), params)
            params["state"] = "review"
        await db.execute(
            text("""UPDATE material_jobs SET state=:state,error=:error,lease=NULL,expires_at=NULL,
            available_at=:available WHERE material_id=:id"""),
            params,
        )
        await db.execute(text("UPDATE materials SET version=version+1 WHERE id=:id"), params)
        await db.execute(
            text(
                "INSERT INTO material_outbox SELECT id,version,:state,:now FROM materials WHERE id=:id"
            ),
            params,
        )
        return True


async def run_one(engine, root, clock):
    job = await claim(engine, clock)
    if not job:
        return False
    try:
        pages = await asyncio.to_thread(extract, root, job)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        await finish(engine, clock, job, None, transient=True)
    else:
        try:
            await finish(engine, clock, job, pages)
        except (ValueError, KeyError, TypeError):
            # The failed transaction rolls back every preview before quarantining the file.
            await finish(engine, clock, job, None)
    return True
