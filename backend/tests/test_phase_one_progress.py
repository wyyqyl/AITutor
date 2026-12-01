import asyncio
from dataclasses import replace
from datetime import timedelta

from fastapi.testclient import TestClient
from test_identity import key
from test_learning import paired, start
from test_subject_practice import answer, next_item

from app.main import create_app
from app.runtime import default_runtime
from app.settings import Settings


def test_two_children_four_subjects_corrections_and_fresh_api_instance(world):
    client, identity, (uid, other_uid) = world
    parent = identity.credential(uid)
    children = [paired(client, identity, parent, alias) for alias in ("Phase Oak", "Phase Pine")]
    saved = {}
    for child, auth, _ in children:
        root = f"/api/v1/children/{child}"
        questions, translated = {}, {}
        for deck in ("math", "dictation", "english", "science"):
            if deck == "math":
                item = client.get(root + "/math/practice", headers=auth).json()["item"]
                zh = client.get(root + "/math/practice?language=zh-HK", headers=auth).json()["item"]
            else:
                item = next_item(client, auth, child, deck)
                zh = next_item(client, auth, child, deck, language="zh-HK")
            exercise, _ = start(client, child, auth, item)
            questions[item["id"]] = item
            translated[item["id"]] = zh
            if deck == "science":
                assert client.post(exercise + "/hint", headers=key(auth)).status_code == 200
            response = (
                item["choices"][0]["id"]
                if item["choices"]
                else "19"
                if deck == "math"
                else "synthetic"
            )
            answer(client, exercise, auth, response)
            identity.clock.instant += timedelta(seconds=1)
        rows = client.get(root + "/evidence", headers=parent).json()
        assert [r["subject"] for r in rows] == ["science", "english", "chinese", "math"]
        zh_rows = client.get(root + "/evidence?language=zh-HK", headers=parent).json()
        assert len(zh_rows) == len(rows)
        for row in zh_rows:
            item = translated[row["item_version_id"]]
            assert row["question"] == item["prompt"] and row["choices"] == item["choices"]
            solution = client.get(
                f"{root}/exercises/{row['exercise_id']}/solution?language=zh-HK", headers=auth
            ).json()
            assert row["solution_steps"] == solution["steps"]
        for row in rows:
            item = questions[row["item_version_id"]]
            assert row["question"] == item["prompt"]
            assert row["answer_format"] == item["answer_format"]
            assert row["choices"] == item["choices"]
            assert row["unit"] == item.get("unit")
            assert row["voices"] == item.get("voices", [])
            assert row["original_outcome"] == row["outcome"]
        dictation = rows[2]
        child_solution = client.get(
            f"{root}/exercises/{dictation['exercise_id']}/solution", headers=auth
        ).json()
        assert dictation["solution_steps"] == child_solution["steps"]
        assert dictation["solution_steps"][0] == "晴天"
        path = f"/evidence/{dictation['id']}/audio/cmn"
        clip = client.get(root + path, headers=parent)
        assert clip.status_code == 200 and clip.content.startswith(b"RIFF")
        assert clip.headers["cache-control"] == "no-store"
        assert client.get(root + path, headers=auth).status_code == 403
        assert client.get(root + path, headers=identity.credential(other_uid)).status_code == 404
        sibling = next(s[0] for s in children if s[0] != child)
        assert client.get(f"/api/v1/children/{sibling}" + path, headers=parent).status_code == 404
        assert (
            rows[0]["attempt_kind"] == "assisted" and rows[0]["answer_label"] != rows[0]["response"]
        )
        assert (
            client.get(root + "/evidence?limit=2&before=" + rows[1]["id"], headers=parent).json()
            == rows[2:]
        )
        assert client.get(root + "/evidence", headers=auth).status_code == 403
        assert (
            client.get(root + "/evidence", headers=identity.credential(other_uid)).status_code
            == 404
        )
        assert all("accepted_answer" not in entry for entry in rows)
        saved[child] = rows

    # Recreate the API, runtime and SQLAlchemy pool with the same persistent DB.
    app = create_app(
        settings=replace(
            Settings.from_environment(), identity_key="synthetic-identity-test-key-32-or-more"
        ),
        runtime=replace(default_runtime(), identity=identity, clock=identity.clock),
    )
    with TestClient(app, backend_options={"loop_factory": asyncio.SelectorEventLoop}) as fresh:
        for child, _, _ in children:
            root = f"/api/v1/children/{child}"
            assert fresh.get(root + "/evidence", headers=parent).json() == saved[child]
        child = children[0][0]
        root = f"/api/v1/children/{child}"
        record = saved[child][2]
        before = fresh.get(root + "/progress/activity", headers=parent).json()
        change = {
            "expected_revision": 0,
            "reason": "Parent checked the synthetic worksheet on paper",
            "outcome": "correct",
        }
        assert (
            fresh.post(
                f"/api/v1/attempts/{record['id']}/corrections", headers=key(parent), json=change
            ).status_code
            == 200
        )
        entry = fresh.get(root + "/evidence", headers=parent).json()[2]
        assert entry["revision"] == 1 and entry["outcome"] == "correct"
        assert entry["original_outcome"] == "incorrect"
        assert entry["submitted_at"] == record["submitted_at"]
        assert (
            entry["correction_reason"] == change["reason"]
            and entry["response"] == record["response"]
        )
        after = fresh.get(root + "/progress/activity", headers=parent).json()

        def chinese_correct(report):
            return next(row["correct"] for row in report["subjects"] if row["subject"] == "chinese")

        assert chinese_correct(after) == chinese_correct(before) + 1
        assert (
            fresh.get(f"/api/v1/children/{children[1][0]}/evidence", headers=parent).json()
            == saved[children[1][0]]
        )
