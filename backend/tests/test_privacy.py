from datetime import timedelta
from io import BytesIO
from pathlib import Path
from uuid import UUID

from PIL import Image
from sqlalchemy import text
from test_identity import key
from test_learning import catalogue, paired, start, submit

from app.materials import jobs
from app.privacy.removal import JOURNAL, cleanup_next
from app.privacy.restore import replay
from app.privacy.retention import expire_next, unlink_expired
from app.tutor.bank import allocate

PDF = (Path(__file__).parents[2] / "samples/worksheet.pdf").read_bytes()


def upload(client, child, parent, name):
    response = client.post(
        f"/api/v1/children/{child}/materials",
        content=PDF,
        headers={**key(parent), "content-type": "application/pdf", "X-Material-Name": name},
    )
    assert response.status_code == 201, response.text
    return response.json()["id"]


def test_export_delete_retry_and_restore_replay(world, tmp_path):
    client, identity, (owner, outsider) = world
    client.app.state.material_root = tmp_path
    parent = identity.credential(owner)
    other = identity.credential(outsider)
    _, engine = client.app.state.runtime.clock, client.app.state.identity_service.engine
    # Other fixtures share this queue and clock. Keep their receipts out of the restore journal.
    while client.portal.call(cleanup_next, engine, tmp_path / "earlier", identity.clock):
        pass
    child, profile, _ = paired(client, identity, parent, "Synthetic privacy child")
    sibling, sibling_auth, _ = paired(client, identity, parent, "Synthetic sibling")
    privacy = f"/api/v1/children/{child}/privacy"
    private_id = upload(client, child, parent, "Synthetic private worksheet.pdf")
    sibling_id = upload(client, sibling, parent, "Synthetic sibling worksheet.pdf")
    assert (
        client.post(
            f"/api/v1/children/{sibling}/materials/{sibling_id}/cancel",
            headers=key(parent),
            json={"expected_version": 1},
        ).status_code
        == 200
    )
    paper = client.post(
        f"/api/v1/children/{child}/english/paper",
        headers=key(parent),
        json={
            "confirmed": True,
            "rows": [{"target": "game", "response": "gam", "status": "observed"}],
        },
    )
    assert paper.status_code == 204
    private_url = f"{privacy}/files/{private_id}"
    stale = identity.credential(owner, age=timedelta(minutes=10))
    assert client.get(f"{privacy}/export", headers=profile).status_code == 403
    assert client.get(f"{privacy}/export", headers=other).status_code == 404
    assert client.get(f"{privacy}/files/{sibling_id}", headers=parent).status_code == 404
    assert client.get(private_url, headers=parent).content == PDF
    item = catalogue(client, profile)["synthetic:learning-domain/math-addition"]
    exercise, _ = start(client, child, profile, item)
    assert submit(client, exercise, key(profile), "12").status_code == 201

    async def generate_tutor_question():
        async with engine.begin() as db:
            household = await db.scalar(
                text("SELECT household_id FROM children WHERE id=:child"), {"child": child}
            )
            scope = {"household": household, "child": child}
            exercise = await allocate(db, scope, "addition", 3)
            return await db.scalar(
                text("SELECT item_version_id FROM learning_exercises WHERE id=:exercise"),
                {"exercise": exercise},
            )

    generated = client.portal.call(generate_tutor_question)
    exported = client.get(f"{privacy}/export", headers=stale)
    assert exported.status_code == 200, exported.text
    assert exported.headers["cache-control"] == "no-store"
    payload = exported.json()
    [observation] = payload["records"]["english"]
    assert observation["state"]["observed"] == "gam" and observation["target"] == "game"
    assert "request_key" not in observation and "item" not in observation["state"]
    assert payload["child"]["id"] == child
    assert payload["records"]["attempts"][0]["response"] == "12"
    assert "request_key" not in payload["records"]["attempts"][0]
    assert "uid" not in payload["records"]["devices"][0]
    [question] = payload["records"]["tutor_questions"]
    assert question["id"] == str(generated) and "accepted_answer" not in question
    assert [entry["material_id"] for entry in payload["files"]] == [private_id]
    assert "Synthetic sibling" not in exported.text

    body = {"confirmation": "Synthetic privacy child"}
    assert client.post(f"{privacy}/delete", headers=other, json=body).status_code == 404
    assert (
        client.post(f"{privacy}/delete", headers=parent, json={"confirmation": "wrong"}).status_code
        == 422
    )
    job = client.portal.call(jobs.claim, engine, identity.clock)
    assert job and str(job["id"]) == private_id
    deleted = client.post(f"{privacy}/delete", headers=stale, json=body)
    assert deleted.status_code == 202, deleted.text
    assert deleted.json()["state"] == "queued"
    assert client.post(f"{privacy}/delete", headers=parent, json=body).json() == deleted.json()
    assert client.get("/api/v1/me", headers=profile).status_code == 401
    assert client.get("/api/v1/me", headers=sibling_auth).status_code == 200
    assert not client.portal.call(jobs.finish, engine, identity.clock, job, None)
    assert client.portal.call(cleanup_next, engine, tmp_path, identity.clock)
    assert client.get(f"{privacy}/deletion", headers=parent).json()["state"] == "complete"
    household = job["household_id"]
    assert not (tmp_path / str(household) / child).exists()
    assert (tmp_path / str(household) / sibling).is_dir()

    async def simulate_old_snapshot():
        async with engine.begin() as db:
            assert not await db.scalar(
                text("SELECT 1 FROM english_events WHERE child_id=:child"), {"child": child}
            )
            assert not await db.scalar(
                text("SELECT 1 FROM item_versions WHERE id=:question"), {"question": generated}
            )
            await db.execute(text("DELETE FROM child_deletions WHERE child_id=:s"), {"s": child})
            await db.execute(
                text(
                    "INSERT INTO children(id,household_id,alias,grade) VALUES(:s,:h,'Synthetic restored',3)"
                ),
                {"s": child, "h": household},
            )
        restored = tmp_path / str(household) / child
        restored.mkdir()
        (restored / "synthetic-source").write_bytes(PDF)
        assert await replay(engine, tmp_path, tmp_path / JOURNAL) == 1
        assert await replay(engine, tmp_path, tmp_path / JOURNAL) == 1
        assert not restored.exists()

    client.portal.call(simulate_old_snapshot)
    assert client.get(f"{privacy}/export", headers=parent).status_code == 404
    assert (
        client.get(f"/api/v1/children/{sibling}/privacy/export", headers=parent).status_code == 200
    )


def test_retention_removes_temporary_capture_and_typed_question(world, tmp_path):
    client, identity, (uid, _) = world
    client.app.state.material_root = tmp_path
    parent = identity.credential(uid)
    child, profile, _ = paired(client, identity, parent, "Synthetic retention child")
    privacy = f"/api/v1/children/{child}/privacy"
    saved = client.put(f"{privacy}", headers=parent, json={"capture_days": 1, "transcript_days": 1})
    assert saved.status_code == 200 and saved.json()["version"] == 1
    assert client.get(privacy, headers=parent).json()["automatic_cleanup"] is False
    lesson = client.post(
        f"/api/v1/children/{child}/tutor/lessons",
        headers=key(profile),
        json={"mode": "homework", "subject": "math", "language": "en", "question": "7 + 5"},
    )
    assert lesson.status_code == 200, lesson.text
    session = lesson.json()["focus"]["session_id"]
    image = BytesIO()
    Image.new("RGB", (80, 80), "white").save(image, "PNG")
    capture = client.post(
        f"/api/v1/children/{child}/homework/{session}/captures?kind=ink",
        headers={**key(profile), "content-type": "image/png"},
        content=image.getvalue(),
    )
    assert capture.status_code == 201, capture.text
    older_file = capture.json()["id"]
    library = upload(client, child, parent, "Synthetic library worksheet.pdf")
    assert (
        client.post(
            f"/api/v1/children/{child}/materials/{library}/cancel",
            headers=key(parent),
            json={"expected_version": 1},
        ).status_code
        == 200
    )
    engine = client.app.state.identity_service.engine
    identity.clock.instant += timedelta(days=2)

    async def expire():
        while await expire_next(engine, identity.clock):
            pass
        while await unlink_expired(engine, tmp_path):
            pass
        async with engine.connect() as db:
            assert (
                await db.scalar(
                    text("SELECT typed_question FROM tutor_lessons WHERE child_id=:child"),
                    {"child": UUID(child)},
                )
                == ""
            )

    client.portal.call(expire)
    fresh_parent = identity.credential(uid)
    assert client.get(f"{privacy}/files/{older_file}", headers=fresh_parent).status_code == 404
    assert client.get(f"{privacy}/files/{library}", headers=fresh_parent).content == PDF
    exported = client.get(f"{privacy}/export", headers=fresh_parent)
    assert exported.status_code == 200
    assert len(list(tmp_path.glob(f"*/{child}/*"))) == 1
