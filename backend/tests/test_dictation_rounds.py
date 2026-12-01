from concurrent.futures import ThreadPoolExecutor

from test_identity import key
from test_learning import paired, start
from test_subject_practice import answer, next_item


def test_repeat_dictation_resumes_and_keeps_evidence_separate(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    child, auth, _ = paired(client, provider, parent, "Dictation rounds")
    _, sibling, _ = paired(client, provider, parent, "Dictation sibling")
    root = f"/api/v1/children/{child}"
    practice = f"{root}/practice/dictation"
    rounds = f"{practice}/rounds"
    assert client.put(f"{rounds}/1", headers=auth).status_code == 409
    assert client.put(f"{rounds}/1", headers=sibling).status_code == 404
    assert client.put(f"{rounds}/1", headers=parent).status_code == 403

    first = next_item(client, auth, child, "dictation")
    original, original_open = start(client, child, auth, first)
    assert answer(client, original, auth, "晴天")["fresh"]
    second = next_item(client, auth, child, "dictation")
    exercise, _ = start(client, child, auth, second)
    answer(client, exercise, auth, "written_on_paper", "paper")
    assert client.get(practice, headers=auth).json()["completed"] == 2
    before = client.get(f"{root}/reviews/queue", headers=parent).json()

    with ThreadPoolExecutor(2) as workers:
        statuses = list(
            workers.map(lambda _: client.put(f"{rounds}/1", headers=auth).status_code, range(2))
        )
    assert statuses == [204, 204]
    assert client.put(f"{rounds}/2", headers=auth).status_code == 409
    active = client.get(practice, headers=auth).json()
    assert (active["dictation_round"], active["completed"], active["total"]) == (1, 0, 2)
    assert active["item"]["id"] == first["id"]

    payload = {"item_version_id": first["id"], "dictation_round": 1}
    assert client.post(f"{root}/exercises", headers=key(sibling), json=payload).status_code == 404
    assert (
        client.post(
            f"{root}/exercises", headers=key(auth), json={**payload, "dictation_round": 2}
        ).status_code
        == 404
    )
    request = key(auth)
    opened = client.post(f"{root}/exercises", headers=request, json=payload)
    assert opened.status_code == 200, opened.text
    assert opened.json()["id"] != original_open["id"]
    assert client.post(f"{root}/exercises", headers=request, json=payload).json() == opened.json()
    replay = f"{root}/exercises/{opened.json()['id']}"
    assert client.get(f"{replay}/solution", headers=auth).status_code == 404
    assert client.get(f"{replay}/audio/yue", headers=auth).status_code == 200
    submission = key(auth)
    result = answer(client, replay, auth, "晴天", headers=submission)
    assert result["outcome"] == "correct" and not result["fresh"] and result["dictation_round"] == 1
    assert answer(client, replay, auth, "晴天", headers=submission) == result
    resumed = client.get(practice, headers=auth).json()
    assert resumed["completed"] == 1 and resumed["item"]["id"] == second["id"]
    second_open = client.post(
        f"{root}/exercises",
        headers=key(auth),
        json={"item_version_id": second["id"], "dictation_round": 1},
    )
    assert second_open.status_code == 200, second_open.text
    answer(client, f"{root}/exercises/{second_open.json()['id']}", auth, "臺階")
    assert client.get(practice, headers=auth).json()["item"] is None
    assert client.put(f"{rounds}/1", headers=auth).status_code == 204
    assert client.get(practice, headers=auth).json()["item"] is None
    after = client.get(f"{root}/reviews/queue", headers=parent).json()
    assert before["next_due_at"] == after["next_due_at"]
    assert before["due_count"] == after["due_count"]
    attempts = client.get(f"{root}/attempts", headers=parent).json()
    assert len(attempts) == 4 and sum(row.get("dictation_round") == 1 for row in attempts) == 2
    assert client.put(f"{rounds}/2", headers=auth).status_code == 204
