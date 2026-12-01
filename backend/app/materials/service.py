import asyncio
import hashlib
import json
from pathlib import Path
from uuid import UUID, uuid4

from sqlalchemy import text

from app.identity.errors import Failure
from app.identity.service import Actor, IdentityService
from app.materials import contracts as dto
from app.materials.admission import require_capture
from app.materials.files import file_path, publish

VIEW = """
    SELECT m.*, j.state, j.error FROM materials m JOIN material_jobs j ON j.material_id=m.id
"""


async def row(db, sql, **params):
    return (await db.execute(text(sql), params)).mappings().first()


class MaterialService:
    def __init__(self, identity: IdentityService, root: Path):
        self.identity = identity
        self.engine = identity.engine
        self.root = root

    async def child(self, db, actor, child, *, lock=False):
        record = await self.identity.scoped_child(db, actor, child, lock=lock)
        if not record["enabled"]:
            raise Failure.CHILD_DISABLED.error()
        return record

    async def find(self, db, actor, child, material):
        result = await row(
            db,
            VIEW + " WHERE m.id=:id AND m.child_id=:s AND m.household_id=:h",
            id=material,
            s=child,
            h=actor.household_id,
        )
        if result is None or (
            actor.role == "parent"
            and result["capture_session"]
            and not result["confirmed_revision"]
        ):
            raise Failure.NOT_FOUND.error()
        return result

    async def listing(self, actor, child, after, limit):
        async with self.engine.connect() as db:
            await self.identity.scoped_child(db, actor, child)
            result = await db.execute(
                text(
                    VIEW
                    + """
                WHERE m.child_id=:s AND m.household_id=:h
                AND (m.capture_session IS NULL OR m.confirmed_revision IS NOT NULL)
                AND (CAST(:after AS uuid) IS NULL OR (m.created_at,m.id) < (
                    SELECT created_at,id FROM materials WHERE id=:after AND household_id=:h AND child_id=:s))
                ORDER BY m.created_at DESC,m.id DESC LIMIT :limit
            """
                ),
                dict(s=child, h=actor.household_id, after=after, limit=limit),
            )
            return [dto.Material.model_validate(r) for r in result.mappings()]

    async def replay(self, db, child, key, signature):
        prior = await row(
            db,
            "SELECT material_id,fingerprint FROM material_requests WHERE child_id=:s AND key=:key",
            s=child,
            key=key,
        )
        if prior and prior["fingerprint"] != signature:
            raise Failure.REQUEST_CONFLICT.error()
        return prior["material_id"] if prior else None

    async def record(self, db, child, key, material, signature):
        await db.execute(
            text("INSERT INTO material_requests VALUES (:s,:key,:id,:fp)"),
            dict(s=child, key=key, id=material, fp=signature),
        )

    async def upload(
        self,
        actor: Actor,
        child: UUID,
        key: UUID,
        name,
        mime,
        data,
        session=None,
        kind=None,
        reference: dto.Curated | None = None,
    ):
        digest = hashlib.sha256(data).hexdigest()
        signature = f"upload:{session}:{kind}:{digest}:{name}"
        now = self.identity.clock.now()
        async with self.engine.begin() as db:
            profile = await self.child(db, actor, child, lock=True)
            if session is not None:
                await require_capture(db, actor, child, session, now)
            prior = await self.replay(db, child, key, signature)
            if prior:
                return await self.find(db, actor, child, prior)
            existing = await row(
                db,
                """SELECT id FROM materials WHERE child_id=:s AND digest=:d
                    AND capture_session IS NOT DISTINCT FROM CAST(:session AS uuid)
                    AND capture_kind IS NOT DISTINCT FROM CAST(:kind AS text)""",
                s=child,
                d=digest,
                session=session,
                kind=kind,
            )
            if existing:
                material = existing["id"]
            else:
                if (
                    session is not None
                    and await db.scalar(
                        text("SELECT count(*) FROM materials WHERE capture_session=:id"),
                        {"id": session},
                    )
                    >= 4
                ):
                    raise Failure.UPLOAD_LIMIT.error()
                counts = await row(
                    db,
                    """SELECT count(*) FILTER (WHERE created_at>=:now - interval '1 hour') AS recent,
                    coalesce(sum(size),0) AS total FROM materials WHERE child_id=:s""",
                    s=child,
                    now=now,
                )
                if counts["recent"] >= 30 or counts["total"] + len(data) > 512 * 1024 * 1024:
                    raise Failure.UPLOAD_LIMIT.error()
                material = uuid4()
                await asyncio.to_thread(
                    publish, file_path(self.root, actor.household_id, child, digest), data
                )
                await db.execute(
                    text("""INSERT INTO materials
                    (id,household_id,child_id,name,mime,digest,size,created_at,access_version,capture_session,capture_kind)
                    VALUES(:id,:h,:s,:name,:mime,:d,:size,:now,:consent,:session,:kind)"""),
                    dict(
                        id=material,
                        h=actor.household_id,
                        s=child,
                        name=name,
                        mime=mime,
                        d=digest,
                        size=len(data),
                        now=now,
                        consent=profile["access_version"],
                        session=session,
                        kind=kind,
                    ),
                )
                state = "review" if reference else "queued"
                await db.execute(
                    text(
                        "INSERT INTO material_jobs(material_id,state,available_at) VALUES(:id,:state,:now)"
                    ),
                    dict(id=material, now=now, state=state),
                )
                if reference:
                    page = dto.Page(
                        page=1,
                        text=reference.excerpt,
                        method="manual",
                        subject=reference.subject,
                        reference=dto.Reference(
                            attribution=reference.attribution, url=reference.url
                        ),
                    )
                    await db.execute(
                        text(
                            "INSERT INTO material_revisions VALUES(:id,1,CAST(:pages AS jsonb),:now)"
                        ),
                        dict(
                            id=material, now=now, pages=json.dumps([page.model_dump(mode="json")])
                        ),
                    )
                    await db.execute(
                        text("UPDATE materials SET revision=1 WHERE id=:id"), dict(id=material)
                    )
                    await db.execute(
                        text("INSERT INTO material_outbox VALUES(:id,1,'review',:now)"),
                        dict(id=material, now=now),
                    )
            await self.record(db, child, key, material, signature)
            return await self.find(db, actor, child, material)

    async def review(self, actor, child, material, session=None):
        async with self.engine.connect() as db:
            await self.child(db, actor, child)
            item = await self.find(db, actor, child, material)
            if session is not None:
                await require_capture(db, actor, child, session, self.identity.clock.now())
                if item["capture_session"] != session:
                    raise Failure.NOT_FOUND.error()
            pages = await db.scalar(
                text("SELECT pages FROM material_revisions WHERE material_id=:id AND revision=:r"),
                dict(id=material, r=item["revision"]),
            )
            original = None
            if item["mime"] == "application/json":
                original = await db.scalar(
                    text(
                        "SELECT pages->0->>'text' FROM material_revisions WHERE material_id=:id AND revision=1"
                    ),
                    dict(id=material),
                )
            return dto.Review(
                material=dto.Material.model_validate(item),
                pages=pages or [],
                original_excerpt=original,
            )

    async def change(self, actor, child, material, key, action, change, session=None):
        signature = hashlib.sha256(
            f"{material}:{action}:{change.model_dump_json()}".encode()
        ).hexdigest()
        now = self.identity.clock.now()
        async with self.engine.begin() as db:
            profile = await self.child(db, actor, child, lock=True)
            item = await self.find(db, actor, child, material)
            if session is not None:
                await require_capture(db, actor, child, session, now)
                if item["capture_session"] != session:
                    raise Failure.NOT_FOUND.error()
            if await self.replay(db, child, key, signature):
                return item
            if session is not None and (
                action != "confirm" or item["approved_revision"] is not None
            ):
                raise Failure.VERSION_CONFLICT.error()
            if item["version"] != change.expected_version:
                raise Failure.VERSION_CONFLICT.error()
            params = dict(id=material, now=now, cv=profile["access_version"])
            state = item["state"]
            if action == "cancel" and state in ("processing", "queued"):
                await db.execute(
                    text(
                        "UPDATE material_jobs SET state='cancelled',lease=NULL,expires_at=NULL WHERE material_id=:id"
                    ),
                    params,
                )
            elif action == "retry" and state in ("cancelled", "failed"):
                await db.execute(
                    text(
                        "UPDATE material_jobs SET state='queued',attempts=0,error=NULL,available_at=:now WHERE material_id=:id"
                    ),
                    params,
                )
            elif (
                action in ("approve", "confirm")
                and state == "review"
                and isinstance(change, dto.Edit)
            ):
                old = await db.scalar(
                    text(
                        "SELECT pages FROM material_revisions WHERE material_id=:id AND revision=:r"
                    ),
                    {**params, "r": item["revision"]},
                )
                link_only = item["mime"] == "application/json" and old[0]["reference"]["url"]
                if len(old) != len(change.pages) or (
                    not link_only and not any(p.text.strip() for p in change.pages)
                ):
                    raise Failure.INVALID_REQUEST.error()
                pages = []
                for saved, edited in zip(old, change.pages, strict=True):
                    if (saved["page"], saved["region"]) != (edited.page, list(edited.region)):
                        raise Failure.INVALID_REQUEST.error()
                    page = edited.model_dump(mode="json")
                    page["reference"] = saved.get("reference")
                    if session is not None:
                        page["subject"] = await db.scalar(
                            text("SELECT homework_subject FROM focus_sessions WHERE id=:id"),
                            {"id": session},
                        )
                        page["tags"] = []
                    page["printed_lines"] = saved.get("printed_lines", [])
                    page["method"] = saved["method"] if page["text"] == saved["text"] else "manual"
                    pages.append(page)
                params.update(
                    r=item["revision"] + 1, pages=json.dumps(pages), approved=action == "approve"
                )
                await db.execute(
                    text(
                        "INSERT INTO material_revisions(material_id,revision,pages,created_at,parent_approved) VALUES(:id,:r,CAST(:pages AS jsonb),:now,:approved)"
                    ),
                    params,
                )
                await db.execute(
                    text(
                        "UPDATE materials SET revision=:r,approved_revision=:r WHERE id=:id"
                        if action == "approve"
                        else "UPDATE materials SET revision=:r,confirmed_revision=:r WHERE id=:id"
                    ),
                    params,
                )
            else:
                raise Failure.VERSION_CONFLICT.error()
            await db.execute(
                text("UPDATE materials SET version=version+1, access_version=:cv WHERE id=:id"),
                params,
            )
            await db.execute(
                text(
                    """INSERT INTO material_outbox SELECT id,version,:event,:now FROM materials WHERE id=:id"""
                ),
                {**params, "event": action},
            )
            await self.record(db, child, key, material, signature)
            return await self.find(db, actor, child, material)
