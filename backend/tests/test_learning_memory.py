from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta

from fsrs import Card
from test_identity import key
from test_learning import paired, start
from test_subject_practice import answer, next_item

from app.learning.evidence import replay


def test_reviews_replay_the_same_clock():
    at = datetime(2026, 11, 24, 5, tzinfo=UTC)
    first = replay(1, [(at, 1)])
    assert first.due == at + timedelta(minutes=1)
    history = [(at, 1), (first.due, 3)]
    assert Card.from_json(replay(1, history).to_json()).due == replay(1, history).due


def test_due_review_is_scoped_idempotent(world):
    client, provider, (uid, other_uid) = world
    parent = provider.credential(uid)
    child, auth, _ = paired(client, provider, parent, "Recall child")
    _, sibling_auth, _ = paired(client, provider, parent, "Recall sibling")
    root = f"/api/v1/children/{child}"
    item = next_item(client, auth, child, "dictation")
    exercise, _ = start(client, child, auth, item)
    first = answer(client, exercise, auth, "睛天")
    assert first["outcome"] == "incorrect"
    state = client.get(f"{root}/reviews/queue", headers=auth).json()
    assert state["due_count"] == 0
    before = provider.clock.now()
    assert datetime.fromisoformat(state["next_due_at"]) == before + timedelta(minutes=1)
    assert client.get(f"{root}/reviews/queue", headers=sibling_auth).status_code == 404
    assert (
        client.get(f"{root}/reviews/queue", headers=provider.credential(other_uid)).status_code
        == 404
    )
    assert client.post(f"{root}/reviews/next", headers=key(parent)).status_code == 403
    assert client.post(f"{root}/reviews/next", headers=key(auth)).json()["item"] is None

    provider.clock.instant += timedelta(minutes=1)
    assert client.get(f"{root}/reviews/queue", headers=auth).json()["due_count"] == 1
    keys = [key(auth), key(auth)]
    with ThreadPoolExecutor(2) as workers:
        reviews = list(
            workers.map(
                lambda headers: client.post(f"{root}/reviews/next", headers=headers).json(), keys
            )
        )
    assert reviews[0] == reviews[1]
    opened = reviews[0]["exercise"]["id"]
    assert reviews[0]["item"]["id"] == item["id"]
    assert "accepted_answer" not in reviews[0]["item"]
    review_url = f"{root}/exercises/{opened}"
    assert client.get(f"{review_url}/solution", headers=auth).status_code == 404
    assert (
        client.post(
            f"{review_url}/attempts", headers=key(sibling_auth), json={"response": "晴天"}
        ).status_code
        == 404
    )
    submission = key(auth)
    reviewed = answer(client, review_url, auth, "晴天", headers=submission)
    assert reviewed["outcome"] == "correct" and not reviewed["fresh"]
    assert answer(client, review_url, auth, "晴天", headers=submission) == reviewed
    for headers in keys:
        response = client.post(f"{root}/reviews/next", headers=headers).json()
        assert response["exercise"]["id"] == opened and response["exercise"]["submitted"]
    after = client.get(f"{root}/reviews/queue", headers=parent).json()
    assert after["due_count"] == 0
    assert next_item(client, auth, child, "dictation")["id"] != item["id"]

    path = f"/api/v1/attempts/{first['id']}/corrections"
    change = {"expected_revision": 0, "reason": "Synthetic correction", "outcome": "correct"}
    corrected = key(parent)
    assert client.post(path, headers=corrected, json=change).status_code == 200
    updated = client.get(f"{root}/reviews/queue", headers=parent).json()
    due = replay(1, [(before, 3), (provider.clock.now(), 3)]).due
    assert datetime.fromisoformat(updated["next_due_at"]) == due
    assert client.post(path, headers=corrected, json=change).status_code == 200
    assert client.get(f"{root}/reviews/queue", headers=parent).json() == updated


def test_assisted_and_uncertain_work_does_not_schedule_recall(world):
    client, provider, (uid, _) = world
    child, auth, _ = paired(client, provider, provider.credential(uid), "No recall yet")
    root = f"/api/v1/children/{child}"
    recognition, _ = start(client, child, auth, next_item(client, auth, child, "chinese"))
    assert client.post(f"{recognition}/hint", headers=key(auth)).status_code == 200
    assert answer(client, recognition, auth, "0")["attempt_kind"] == "assisted"
    paper, _ = start(client, child, auth, next_item(client, auth, child, "dictation"))
    assert answer(client, paper, auth, "written_on_paper", "paper")["outcome"] == "unassessed"
    skipped, _ = start(client, child, auth, next_item(client, auth, child, "dictation"))
    assert (
        answer(client, skipped, auth, "audio_unavailable", "audio_skip")["outcome"] == "unassessed"
    )
    state = client.get(f"{root}/reviews/queue", headers=auth).json()
    assert state["due_count"] == 0 and state["next_due_at"] is None


def test_batch_reviews_and_period_activity_use_scoped_evidence(world):
    from uuid import uuid4

    client, provider, (uid, _) = world
    provider.clock.instant = datetime(2026, 11, 29, 15, 55, tzinfo=UTC)
    parent = provider.credential(uid)
    child, auth, _ = paired(client, provider, parent, "Batch child")
    _, sibling, _ = paired(client, provider, parent, "Batch sibling")
    root = f"/api/v1/children/{child}"
    for deck in ("dictation", "english"):
        item = next_item(client, auth, child, deck)
        exercise, _ = start(client, child, auth, item)
        assert answer(client, exercise, auth, "wrong")["outcome"] == "incorrect"
    provider.clock.instant += timedelta(minutes=6)
    activity = f"{root}/progress/activity"
    for period, count in (("today", 0), ("week", 0), ("month", 2)):
        report = client.get(activity, headers=auth, params={"period": period}).json()
        assert sum(row["answers"] for row in report["subjects"]) == count
        assert report["due_count"] == sum(report["due_by_subject"].values()) == 2
        assert report["usage"] is None
    assert client.get(activity, headers=sibling).status_code == 404
    assert client.get(activity, headers=parent).json()["usage"]["ai_seconds"] == 0
    assert len(client.get(f"{root}/evidence?period=month", headers=parent).json()) == 2
    assert client.get(f"{root}/evidence?period=week", headers=parent).json() == []
    for period, days in (("today", 1), ("week", 7), ("month", 30)):
        window = {"period": period, "date": "2026-11-29"}
        report = client.get(activity, headers=parent, params=window)
        assert report.status_code == 200, report.text
        assert report.json()["daily_answers"]["2026-11-29"] == 2
        assert report.json()["daily_accuracy"] == {"2026-11-29": {"independent": 2, "correct": 0}}
        assert len(report.json()["daily_answers"]) == days
        assert len(client.get(f"{root}/evidence", headers=parent, params=window).json()) == 2
    assert client.get(activity, headers=auth, params={"date": "2026-12-01"}).status_code == 422
    historical = {"period": "week", "date": "2026-11-29"}
    assert client.get(activity, headers=parent, params=historical).json()["due_count"] == 0
    assert client.get(activity, headers=sibling, params=historical).status_code == 404

    due_questions = f"{root}/reviews/questions"
    for subject in ("chinese", "english"):
        prompts = client.get(due_questions, headers=parent, params={"subject": subject})
        assert prompts.status_code == 200, prompts.text
        [question] = prompts.json()
        assert question["prompt"] and question["answer_format"]
        assert not {"accepted_answer", "solution_steps"} & question.keys()
        if subject == "english":
            assert len(question["choices"]) > 1
        for voice in question["voices"]:
            audio = f"{due_questions}/{question['id']}/audio/{voice}"
            assert client.get(audio, headers=parent).content.startswith(b"RIFF")
            assert client.get(audio, headers=auth).status_code == 403
            assert client.get(audio, headers=sibling).status_code == 403
    assert client.get(due_questions, headers=auth, params={"subject": "chinese"}).status_code == 403
    assert client.get(due_questions, headers=parent, params={"subject": "math"}).json() == []

    open_batch = f"{root}/reviews/open"
    submit_batch = f"{root}/reviews/submit"
    assert client.post(open_batch, headers=parent).status_code == 403
    assert client.post(open_batch, headers=sibling).status_code == 404
    rows = client.post(open_batch, headers=auth).json()
    assert len(rows) == 2
    assert all("accepted_answer" not in row["item"] for row in rows)
    assert client.post(open_batch, headers=auth).json() == rows
    payload = [{"exercise_id": row["exercise"]["id"], "response": "wrong"} for row in rows]
    bad = [payload[0], {**payload[1], "exercise_id": str(uuid4())}]
    assert client.post(submit_batch, headers=key(auth), json=bad).status_code == 404
    assert client.get(activity, headers=auth).json()["subjects"] == []
    assert client.post(submit_batch, headers=key(auth), json=[payload[0]] * 2).status_code == 422
    request = key(auth)
    submitted = client.post(submit_batch, headers=request, json=payload)
    assert submitted.status_code == 200, submitted.text
    assert all(not receipt["fresh"] for receipt in submitted.json())
    assert client.post(submit_batch, headers=request, json=payload).json() == submitted.json()
    after = client.get(activity, headers=auth).json()
    assert sum(row["answers"] for row in after["subjects"]) == 2
    assert sum(row["independent"] for row in after["subjects"]) == after["due_count"] == 0
    assert after["daily_accuracy"] == {}
    assert (
        sum(
            client.get(activity, headers=parent, params=historical).json()["daily_answers"].values()
        )
        == 2
    )
    assert len(client.get(f"{root}/evidence", headers=parent, params=historical).json()) == 2
