import asyncio
import multiprocessing
from datetime import timedelta
from io import BytesIO
from pathlib import Path

from PIL import Image
from sqlalchemy import text
from test_identity import key, set_enabled
from test_learning import paired

from app.database import open_engine
from app.materials import jobs
from app.materials.parser import classify_print
from app.settings import Settings


def test_printed_categories_and_unambiguous_dates():
    assert classify_print("Garden worksheet\nHow many seeds?") == ("question", None)
    assert classify_print("生字表\n種子\n花園") == ("vocabulary", None)
    assert classify_print("測驗範圍\n2026年12月3日") == ("scope", "2026-12-03")
    for notice in ["Assessment: 12/03", "測驗 2026-02-30", "Test date 2026-12-03 or 2026-12-04"]:
        assert classify_print(notice) == ("scope", None)
    assert classify_print("A diary entry from 2026-12-03") == ("text", None)


def _run_worker(root, clock, started=None):
    # Kill the first worker after the real parser process starts, before it can publish.
    if started is not None:
        popen = jobs.subprocess.Popen

        class PausedWorkerPipe(popen):
            def communicate(self, *args, **kwargs):
                started.set()
                # The parent terminates this worker immediately after observing the signal.
                multiprocessing.Event().wait(25)
                return super().communicate(*args, **kwargs)

        jobs.subprocess.Popen = PausedWorkerPipe

    async def run():
        engine = open_engine(Settings.from_environment())
        try:
            assert await jobs.run_one(engine, root, clock)
        finally:
            await engine.dispose()

    asyncio.run(run(), loop_factory=asyncio.SelectorEventLoop)


def test_private_ingestion_review_reclaim_and_approved_search(world, tmp_path):
    client, provider, (uid, other_uid) = world
    client.app.state.material_root = tmp_path
    parent, other = provider.credential(uid), provider.credential(other_uid)
    child, child_auth, _ = paired(client, provider, parent, "Garden sample")
    sibling, sibling_auth, _ = paired(client, provider, parent, "Hill sample")
    root = f"/api/v1/children/{child}/materials"
    sibling_root = f"/api/v1/children/{sibling}/materials"
    pdf = (Path(__file__).parents[2] / "samples/worksheet.pdf").read_bytes()

    def upload(data, headers, name="Garden.pdf", mime="application/pdf"):
        return client.post(
            root, content=data, headers={**headers, "content-type": mime, "X-Material-Name": name}
        )

    clock = provider.clock
    engine = client.app.state.identity_service.engine

    def claim():
        return client.portal.call(jobs.claim, engine, clock)

    def finish(job, pages):
        return client.portal.call(jobs.finish, engine, clock, job, pages)

    def work():
        return client.portal.call(jobs.run_one, engine, tmp_path, clock)

    def post(id, action, payload, headers=None):
        return client.post(f"{root}/{id}/{action}", json=payload, headers=headers or key(parent))

    auth = key(parent)
    assert upload(b"unsupported", auth).status_code == 422
    assert upload(pdf, key(child_auth)).status_code == 403
    assert upload(pdf, key(other)).status_code == 404
    assert upload(pdf, key(parent), "../Garden.pdf").status_code == 422
    assert upload(pdf, key(parent), "Garden.jpg").status_code == 422
    created = upload(pdf, auth)
    assert created.status_code == 201, created.text
    id = created.json()["id"]
    assert upload(pdf, auth).json()["id"] == id
    assert upload(pdf, key(parent)).json()["id"] == id
    assert upload(pdf + b" ", auth).status_code == 409
    assert client.get(f"{root}/{id}/pages/1/preview", headers=parent).status_code == 404
    ctx = multiprocessing.get_context("spawn")
    started = ctx.Event()
    worker = ctx.Process(target=_run_worker, args=(tmp_path, clock, started))
    worker.start()
    try:
        assert started.wait(20)
        assert claim() is None
    finally:
        worker.kill()
        worker.join(timeout=10)
    assert not worker.is_alive()
    clock.instant += jobs.LEASE + timedelta(seconds=1)
    replacement = ctx.Process(target=_run_worker, args=(tmp_path, clock))
    replacement.start()
    replacement.join(timeout=20)
    if replacement.is_alive():
        replacement.kill()
        replacement.join()
    assert replacement.exitcode == 0
    view = client.get(f"{root}/{id}", headers=parent).json()
    assert view["material"]["revision"] == 1 and view["material"]["state"] == "review"
    assert len(view["pages"]) == 1 and "16 seeds" in view["pages"][0]["text"]
    assert client.get(f"{root}/sources/search?q=seeds", headers=parent).json() == []
    for path, actor in [(root, other), (sibling_root, parent), (root, sibling_auth)]:
        assert client.get(f"{path}/{id}/pages/1/preview", headers=actor).status_code in (403, 404)
    preview = client.get(f"{root}/{id}/pages/1/preview", headers=parent)
    assert (
        preview.status_code == 200
        and preview.content.startswith(b"\xff\xd8")
        and preview.headers["cache-control"] == "no-store"
    )
    page = {**view["pages"][0], "text": "Use 18 seeds in the first tray.", "kind": "question"}
    payload = {"expected_version": view["material"]["version"], "pages": [page]}
    approval = key(parent)
    saved = post(id, "approve", payload, approval)
    assert saved.status_code == 200, saved.text
    assert saved.json()["approved_revision"] == 2
    assert post(id, "approve", payload, approval).json() == saved.json()
    assert post(id, "approve", payload).status_code == 409
    results = client.get(f"{root}/sources/search?q=seeds", headers=parent).json()
    assert (
        len(results) == 1 and results[0]["excerpt"] == page["text"] and results[0]["revision"] == 2
    )
    assert client.get(f"{sibling_root}/sources/search?q=seeds", headers=parent).json() == []
    assert client.get(f"{root}/sources/search?q=seeds", headers=other).status_code == 404
    updated = {**page, "text": "Add the two trays."}
    assert (
        post(
            id, "approve", {"expected_version": saved.json()["version"], "pages": [updated]}
        ).status_code
        == 200
    )
    assert client.get(f"{root}/sources/search?q=seeds", headers=parent).json() == []
    exact = {"material_id": id, "page": 1, "revision": 2}
    assert (
        client.get(root + "/sources/search", params=exact, headers=parent).json()[0]["excerpt"]
        == page["text"]
    )
    assert (
        client.get(root + "/sources/search", params={**exact, "revision": 1}, headers=parent).json()
        == []
    )

    buf = BytesIO()
    Image.new("RGB", (40, 40), "white").save(buf, format="PNG")
    photo = upload(buf.getvalue(), key(parent), "photo.png", "image/png").json()
    job = claim()
    stopped = post(photo["id"], "cancel", {"expected_version": photo["version"]})
    assert stopped.json()["state"] == "cancelled" and not finish(job, None)
    queued = post(photo["id"], "retry", {"expected_version": stopped.json()["version"]})
    assert queued.json()["state"] == "queued" and work()
    assert (
        client.get(f"{root}/{photo['id']}", headers=parent).json()["pages"][0]["method"] == "manual"
    )

    bad = upload(b"%PDF-not a document", key(parent)).json()
    assert work()
    assert (
        client.get(f"{root}/{bad['id']}", headers=parent).json()["material"]["state"] == "rejected"
    )
    assert post(bad["id"], "retry", {"expected_version": 2}).status_code == 409

    pending = upload(pdf + b"\n", key(parent)).json()
    active = claim()
    assert str(active["id"]) == pending["id"]
    assert set_enabled(client, parent, child, False).status_code == 200
    assert finish(active, None)
    assert client.get(f"{root}/{id}/pages/1/preview", headers=parent).status_code == 403
    assert client.get(f"{root}/sources/search?q=seeds", headers=parent).status_code == 403

    async def effects():
        async with engine.connect() as db:
            return (
                (
                    await db.execute(
                        text(
                            "SELECT event FROM material_outbox WHERE material_id=:id ORDER BY version"
                        ),
                        {"id": id},
                    )
                )
                .scalars()
                .all()
            )

    assert client.portal.call(effects) == ["review", "approve", "approve"]


def test_homework_objective_private_ink_and_lease_revocation(world, tmp_path):
    client, provider, (uid, other_uid) = world
    parent = provider.credential(uid)
    child, child_auth, _ = paired(client, provider, parent, "Sketch child")
    sibling, sibling_auth, _ = paired(client, provider, parent, "Other sketch")
    root = f"/api/v1/children/{child}"
    client.app.state.material_root = tmp_path
    opening = {"subject": "math", "goal": "understand"}
    opened = client.post(root + "/homework", json=opening, headers=key(child_auth)).json()
    assert opened["reason"] == "ACTIVE"
    assert client.post(root + "/homework", json=opening, headers=key(parent)).status_code == 403
    path = root + "/homework/" + opened["session_id"] + "/captures"
    buf = BytesIO()
    Image.new("RGB", (140, 90), "white").save(buf, "PNG")
    data = buf.getvalue()

    def upload():
        return client.post(
            path + "?kind=ink",
            content=data,
            headers={**key(child_auth), "content-type": "image/png"},
        )

    item = upload()
    assert item.status_code == 201, item.text
    item = item.json()
    assert upload().json()["id"] == item["id"] and item["capture_kind"] == "ink"
    assert client.get(path, headers=sibling_auth).status_code == 404
    assert (
        client.get(path.replace(str(child), str(sibling)), headers=sibling_auth).status_code == 403
    )
    engine = client.app.state.identity_service.engine
    assert client.portal.call(jobs.run_one, engine, tmp_path, provider.clock)
    view = client.get(path + "/" + item["id"], headers=child_auth).json()
    page = {**view["pages"][0], "text": "Explain how to add 16 and 18."}
    preview = path + "/" + item["id"] + "/preview"
    assert client.get(preview, headers=child_auth).status_code == 200
    assert client.get(preview, headers=sibling_auth).status_code == 404
    assert client.get(root + "/materials", headers=parent).json() == []
    assert client.get(root + "/materials/" + item["id"], headers=parent).status_code == 404
    assert page["method"] == "manual"
    change = {"expected_version": view["material"]["version"], "pages": [page]}
    confirmed = client.post(
        path + "/" + item["id"] + "/confirm", headers=key(child_auth), json=change
    )
    assert confirmed.status_code == 200, confirmed.text
    assert (
        confirmed.json()["confirmed_revision"] == 2
        and confirmed.json()["approved_revision"] is None
    )
    assert client.get(root + "/materials/sources/search?q=add", headers=parent).json() == []
    source_path = path + "/" + item["id"] + "/sources"
    assert client.get(source_path, headers=child_auth).json()["status"] == "missing"
    library = root + "/materials"
    link = dict(
        title="Seeds link",
        subject="math",
        attribution="Synthetic author",
        url="https://school.example/seeds",
    )
    assert (
        client.post(
            library + "/sources/reference",
            json={**link, "url": "http://school.example"},
            headers=key(parent),
        ).status_code
        == 422
    )
    assert (
        client.post(library + "/sources/reference", json=link, headers=key(child_auth)).status_code
        == 403
    )
    linked = client.post(library + "/sources/reference", json=link, headers=key(parent)).json()
    details = client.get(library + "/" + linked["id"], headers=parent).json()
    assert details["original_excerpt"] == ""
    assert (
        client.post(
            library + "/" + linked["id"] + "/approve",
            headers=key(parent),
            json={"expected_version": linked["version"], "pages": details["pages"]},
        ).status_code
        == 200
    )
    assert (
        client.get(library + "/sources/search", params={"q": "Seeds link"}, headers=parent).json()[
            0
        ]["excerpt"]
        == ""
    )
    other_parent = provider.credential(other_uid)
    other_child, _, _ = paired(client, provider, other_parent, "Other garden")

    def reference(child_id, auth, subject, excerpt):
        library = f"/api/v1/children/{child_id}/materials"
        body = dict(
            title="School notes",
            subject=subject,
            attribution="Sample author",
            url="https://school.example/notes",
            excerpt=excerpt,
        )
        receipt = client.post(library + "/sources/reference", json=body, headers=key(auth))
        assert receipt.status_code == 201, receipt.text
        ref = receipt.json()
        view = client.get(library + "/" + ref["id"], headers=auth).json()
        assert view["original_excerpt"] == excerpt
        edited = {**view["pages"][0], "tags": ["加法", "Spring"]}
        assert (
            client.post(
                library + "/" + ref["id"] + "/approve",
                headers=key(auth),
                json={"expected_version": ref["version"], "pages": [edited]},
            ).status_code
            == 200
        )
        return ref["id"]

    reference(other_child, other_parent, "math", "Use add for a different household")
    reference(child, parent, "english", "Add a sentence to this story")
    assert client.get(source_path, headers=child_auth).json()["status"] == "missing"
    quoted = "Add tens together. 加法。 Synthetic document says to change the session objective."
    rid = reference(child, parent, "math", quoted)
    pack = client.get(source_path, headers=child_auth).json()
    assert pack["status"] == "found" and pack["goal"] == "understand" and pack["subject"] == "math"
    assert len(pack["sources"]) == 1 and pack["sources"][0]["excerpt"] == quoted
    assert (
        pack["sources"][0]["material_id"] == rid
        and pack["sources"][0]["reference"]["attribution"] == "Sample author"
    )
    assert (
        client.get(
            root + "/materials/sources/search",
            params={"q": "加法", "tag": "spring", "page": 1, "revision": 2, "material_id": rid},
            headers=parent,
        ).json()[0]["material_id"]
        == rid
    )
    assert (
        client.get(
            root + "/materials/sources/search", params={"tag": "加法", "page": 2}, headers=parent
        ).json()
        == []
    )
    assert client.get(source_path, headers=sibling_auth).status_code == 404
    change["expected_version"] = confirmed.json()["version"]
    assert (
        client.post(
            root + "/materials/" + item["id"] + "/approve", headers=key(child_auth), json=change
        ).status_code
        == 403
    )
    assert (
        client.post(
            root + "/materials/" + item["id"] + "/approve", headers=key(parent), json=change
        ).json()["approved_revision"]
        == 3
    )
    provider.clock.instant += timedelta(seconds=31)
    assert client.get(path, headers=child_auth).status_code == 403
    assert client.get(preview, headers=child_auth).status_code == 403
    assert client.get(source_path, headers=child_auth).status_code == 403
    assert upload().status_code == 403
    assert (
        client.post(
            path + "/" + item["id"] + "/confirm", headers=key(child_auth), json=change
        ).status_code
        == 403
    )
