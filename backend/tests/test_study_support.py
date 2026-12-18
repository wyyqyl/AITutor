from datetime import timedelta

import pytest
from test_identity import key, set_enabled
from test_learning import submit
from test_tutor import _child, _post, _turn, _turn_path


@pytest.mark.parametrize("expires", [False, True])
def test_timed_paper_hides_marks_and_preserves_deadline(world, expires):
    client, auth, parent, child, root = _child(world, grade=5)
    library = "/api/v1/tasks"
    body = {
        "kind": "practice",
        "title": "Timed addition paper",
        "subject": "math",
        "exam_minutes": 5,
        "questions": [
            {"format": "numeric_answer", "calculation": {"operation": "add", "operands": [26, 38]}},
            {"format": "numeric_answer", "calculation": {"operation": "add", "operands": [14, 19]}},
        ],
    }
    assert (
        client.post(library, headers=key(parent), json={**body, "exam_minutes": 0}).status_code
        == 422
    )
    created = client.post(library, headers=key(parent), json=body)
    assert created.status_code == 201, created.text
    task = created.json()
    assigned = client.post(
        f"{library}/{task['id']}/assignments",
        headers=parent,
        json={"version": task["version"], "children": [root.split("/")[-1]]},
    )
    assert assigned.status_code == 200, assigned.text
    assignment = assigned.json()[0]
    assert assignment["exam_minutes"] == 5
    next_item = f"{root}/practice-sets/{assignment['practice_id']}/next"
    version = {"version": 1}
    answers = ["64", "33"]

    paper = client.post(next_item, headers=child, json=version).json()
    exam = paper["exam"]
    assert exam["seconds_left"] == 300 and exam["marks"] is None and not exam["finished"]
    assert not paper["item"]["has_hint"] and not paper["item"]["has_solution"]
    assert paper["total"] >= 2
    denied = client.post(
        root + "/tutor/lessons",
        headers=key(child),
        json={"mode": "homework", "subject": "math", "question": "26 + 38"},
    )
    assert denied.status_code == 409 and denied.json()["code"] == "EXAM_TUTOR_UNAVAILABLE"
    assert client.get(root + "/tutor/conversations", headers=child).status_code == 409
    auth.clock.instant += timedelta(seconds=2)
    resumed = client.post(next_item, headers=child, json=version).json()
    assert resumed["exam"]["deadline"] == exam["deadline"]
    assert resumed["exam"]["seconds_left"] == 298 and resumed["exercise"] == paper["exercise"]

    correct = answers[0]
    exercise = f"{root}/exercises/{paper['exercise']['id']}"
    assert client.post(exercise + "/hint", headers=key(child)).status_code == 404
    attempt_key = key(child)
    result = submit(client, exercise, attempt_key, correct)
    assert result.status_code == 201, result.text
    assert result.json()["attempt_kind"] == "exam"
    assert result.json()["outcome"] == "unassessed"
    assert submit(client, exercise, attempt_key, correct).json() == result.json()
    assert client.get(root + "/attempts", headers=child).json()[0]["outcome"] == "unassessed"
    assert client.get(exercise + "/solution", headers=child).status_code == 404
    assert client.get(root + "/tasks", headers=child).json()[0]["completed_at"] is None

    current = client.post(next_item, headers=child, json=version).json()
    if expires:
        auth.clock.instant += timedelta(minutes=5)
        second = f"{root}/exercises/{current['exercise']['id']}"
        assert submit(client, second, key(child), "0").json()["code"] == "EXAM_TIME_ENDED"
    else:
        for position in range(1, current["total"]):
            item = f"{root}/exercises/{current['exercise']['id']}"
            answer = answers[position]
            receipt = submit(client, item, key(child), answer)
            assert receipt.status_code == 201, receipt.text
            current = client.post(next_item, headers=child, json=version).json()
        submitted = client.post(
            next_item.removesuffix("/next") + "/exam",
            headers=child,
            json={"version": 1, "round": 1, "action": "submit"},
        )
        assert submitted.status_code == 200, submitted.text

    summary = client.post(next_item, headers=child, json=version).json()
    assert summary["exam"]["finished"] and summary["item"] is None
    assert client.get(root + "/tutor/conversations", headers=child).status_code == 200
    assert summary["exam"]["marks"] == (1 if expires else paper["total"])
    assert summary["exam"]["deadline"] == exam["deadline"]
    assert submit(client, exercise, attempt_key, correct).json() == result.json()
    assert client.get(exercise + "/solution", headers=child).json()["steps"] == [correct]
    assert client.get(root + "/tasks", headers=child).json()[0]["completed_at"]
    evidence = client.get(root + "/evidence", headers=parent).json()
    assert len(evidence) == (1 if expires else paper["total"])
    assert {entry["attempt_kind"] for entry in evidence} == {"exam"}


def test_voice_permit_is_bound_to_current_policy_and_stage(world):
    client, auth, parent, child, root = _child(world)
    initial = _post(
        client,
        root + "/tutor/lessons",
        child,
        {"mode": "homework", "subject": "math", "question": "26 + 38"},
    )
    path = _turn_path(root, initial)
    voice = path + "/voice"
    request = key(child)
    permit = client.post(voice, headers=request)
    assert permit.status_code == 200, permit.text
    assert permit.json()["seconds"] == 10
    assert client.post(voice, headers=request).json() == permit.json()
    assert client.post(voice, headers=key(child)).status_code == 409
    assert client.post(voice, headers=key(parent)).status_code == 403
    auth.clock.instant += timedelta(seconds=11)

    policy = client.get(root + "/policy", headers=parent).json()
    limits = {**policy["limits"], "voice_minutes": 0}
    change = client.put(
        root + "/policy",
        headers=key(parent),
        json={"expected_version": policy["version"], "limits": limits},
    )
    assert change.status_code == 200, change.text
    assert client.post(voice, headers=key(child)).json()["code"] in {
        "VOICE_LIMIT",
        "HOMEWORK_SESSION_REQUIRED",
    }
    denied = set_enabled(client, parent, root.split("/")[-1], False)
    assert denied.status_code == 200, denied.text
    assert client.post(voice, headers=request).status_code == 401


def test_fresh_transfer_turn_cannot_request_microphone(world):
    client, _, _, child, root = _child(world)
    initial = _post(
        client,
        root + "/tutor/lessons",
        child,
        {"mode": "homework", "subject": "math", "question": "26 + 38"},
    )
    path = _turn_path(root, initial)
    _turn(client, path, child, initial, "next")
    assert (
        client.post(path + "/voice", headers=key(child)).json()["code"]
        == "HOMEWORK_SESSION_REQUIRED"
    )
