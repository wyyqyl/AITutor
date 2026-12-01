from concurrent.futures import ThreadPoolExecutor
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.exc import IntegrityError
from test_identity import create_child, issue, key, redeem

from app.learning.grading import evaluate
from app.settings import Settings


def pair_child(client, provider, parent, child):
    pairing = issue(client, parent, child).json()
    device = redeem(client, pairing["code"]).json()
    return child, provider.exchange(device), device["device_id"]


def paired(client, provider, parent, alias, grade=3):
    child = create_child(client, parent, alias, grade)
    return pair_child(client, provider, parent, child)


def catalogue(client, auth):
    response = client.get("/api/v1/learning/items", headers=auth)
    assert response.status_code == 200, response.text
    return {item["source"]["reference"]: item for item in response.json()}


def start(client, child, auth, item, headers=None):
    response = client.post(
        f"/api/v1/children/{child}/exercises",
        headers=headers or key(auth),
        json={"item_version_id": item["id"]},
    )
    assert response.status_code == 200, response.text
    state = response.json()
    expected = {"id", "item_version_id", "assisted", "submitted"}
    assert set(state) == (expected | {"answer"} if state["submitted"] else expected)
    return f"/api/v1/children/{child}/exercises/{response.json()['id']}", response.json()


def submit(client, exercise, headers, response):
    return client.post(f"{exercise}/attempts", headers=headers, json={"response": response})


def test_three_item_kinds_and_independent_evidence(world):
    client, provider, (uid, _) = world
    assert isinstance(client, TestClient)
    parent = provider.credential(uid)
    child, auth, device = paired(client, provider, parent, "Sycamore")
    assert client.get("/api/v1/learning/items").status_code == 401
    assert {s["code"] for s in client.get("/api/v1/subjects", headers=auth).json()} == {
        "math",
        "chinese",
        "english",
        "science",
        "other",
    }
    items = catalogue(client, auth)
    for item in items.values():
        assert set(item) == {
            "id",
            "item_id",
            "version",
            "kind",
            "language",
            "subject",
            "prompt",
            "choices",
            "source",
        }
        assert all(set(choice) == {"id", "label"} for choice in item["choices"])
    number = items["synthetic:learning-domain/math-addition"]
    numeric, num_open = start(client, child, auth, number)

    request = key(auth)
    with ThreadPoolExecutor(max_workers=2) as pool:
        attempts = list(pool.map(lambda _: submit(client, numeric, request, "41.00"), range(2)))
    assert [r.status_code for r in attempts] == [201, 201]
    first = attempts[0].json()
    assert first == attempts[1].json()
    assert first["attempt_kind"] == "independent" and first["outcome"] == "correct"
    assert first["item_version_id"] == number["id"]
    assert submit(client, numeric, request, "41").json()["code"] == "REQUEST_CONFLICT"
    assert submit(client, numeric, key(auth), "41").json()["code"] == "ATTEMPT_CLOSED"
    assert client.post(f"{numeric}/hint", headers=key(auth)).status_code == 409
    retry, reopened = start(client, child, auth, number)
    assert retry == numeric and reopened["submitted"] and num_open["id"] == reopened["id"]
    assert reopened["answer"]["response"] == "41.00" and reopened["answer"]["outcome"] == "correct"

    choice, _ = start(client, child, auth, items["synthetic:learning-domain/chinese-sunny"])
    hint = client.post(f"{choice}/hint", headers=key(auth))
    assert hint.status_code == 200 and set(hint.json()) == {"text"}
    forged = client.post(
        f"{choice}/attempts",
        headers=key(auth),
        json={"response": "a", "attempt_kind": "independent", "outcome": "correct"},
    )
    assert forged.status_code == 422
    assisted = submit(client, choice, key(auth), "a").json()
    assert (assisted["attempt_kind"], assisted["outcome"]) == ("assisted", "correct")
    writing, _ = start(client, child, auth, items["synthetic:learning-domain/english-sentence"])
    written = submit(client, writing, key(auth), "I like to read by a window.").json()
    assert written["review_status"] == "needs_review" and written["outcome"] == "unassessed"
    attempts = client.get(f"/api/v1/children/{child}/attempts", headers=auth).json()
    assert len(attempts) == 3
    report = {
        row["subject"]: row
        for row in client.get(f"/api/v1/children/{child}/progress/activity", headers=parent).json()[
            "subjects"
        ]
    }
    assert report["math"]["correct"] == report["math"]["independent"] == 1
    assert report["chinese"]["answers"] == 1 and report["chinese"]["independent"] == 0
    assert report["english"]["answers"] == 1 and report["english"]["correct"] == 0
    assert client.delete(f"/api/v1/devices/{device}", headers=key(parent)).status_code == 204
    assert (
        client.get(f"/api/v1/children/{child}/progress/activity", headers=auth).status_code == 401
    )


def test_scope_and_append_only_corrections(world):
    client, provider, (uid, another) = world
    parent, outsider = provider.credential(uid), provider.credential(another)
    child, auth, _ = paired(client, provider, parent, "Aspen")
    sibling, sibling_auth, _ = paired(client, provider, parent, "Elm")
    item = catalogue(client, auth)["synthetic:learning-domain/english-sentence"]
    exercise, state = start(client, child, auth, item)
    original = submit(client, exercise, key(auth), "I read near the window.").json()
    assert original["response"] == "I read near the window."
    assert client.get(f"/api/v1/children/{child}/attempts", headers=sibling_auth).status_code == 404
    assert (
        client.get(f"/api/v1/children/{child}/progress/activity", headers=outsider).status_code
        == 404
    )
    assert (
        client.post(
            f"/api/v1/children/{sibling}/exercises/{state['id']}/hint", headers=key(sibling_auth)
        ).status_code
        == 404
    )
    assert (
        client.post(
            f"/api/v1/children/{child}/exercises",
            headers=key(parent),
            json={"item_version_id": item["id"]},
        ).status_code
        == 403
    )

    path = f"/api/v1/attempts/{original['id']}/corrections"
    change = {
        "expected_revision": 0,
        "outcome": "correct",
        "reason": "Complete sentence about a reading place",
    }
    assert client.post(path, headers=key(sibling_auth), json=change).status_code == 403
    assert client.post(path, headers=key(outsider), json=change).status_code == 404
    request = key(parent)
    first = client.post(path, headers=request, json=change)
    assert first.status_code == 200 and first.json()["revision"] == 1
    assert first.json()["review_status"] == "corrected"
    assert client.post(path, headers=key(parent), json=change).json()["code"] == "VERSION_CONFLICT"
    progress = f"/api/v1/children/{child}/progress/activity"
    assert client.get(progress, headers=parent).json()["subjects"][0]["correct"] == 1
    assert (
        client.post(
            path, headers=key(parent), json={**change, "expected_revision": 1, "outcome": "partial"}
        ).json()["revision"]
        == 2
    )
    assert client.get(progress, headers=auth).json()["subjects"][0]["correct"] == 0
    assert client.post(path, headers=request, json=change).json() == first.json()

    engine = create_engine(Settings.from_environment().database_url(), hide_parameters=True)
    try:
        with engine.connect() as connection:
            assert (
                connection.scalar(
                    text("SELECT outcome FROM learning_attempts WHERE id = :id"),
                    {"id": UUID(original["id"])},
                )
                == "unassessed"
            )
            assert connection.scalars(
                text(
                    "SELECT outcome FROM assessment_revisions WHERE attempt_id = :id ORDER BY revision"
                ),
                {"id": UUID(original["id"])},
            ).all() == ["correct", "partial"]
    finally:
        engine.dispose()


def test_immutable_catalogue_and_repeat_version(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    child, auth, _ = paired(client, provider, parent, "Birch")
    item, original_version, next_version = uuid4(), uuid4(), uuid4()
    engine = create_engine(Settings.from_environment().database_url(), hide_parameters=True)
    try:
        with engine.begin() as connection:
            connection.execute(text("INSERT INTO content_items (id) VALUES (:id)"), {"id": item})
            for index, version in enumerate((original_version, next_version), start=1):
                connection.execute(
                    text("""
                    INSERT INTO item_versions (id, item_id, version, kind, language, subject,
                                               prompt, choices, source_kind, source_reference)
                    VALUES (:version, :item, :index, 'number', 'en', 'math',
                            :prompt, '[]'::jsonb, 'synthetic_test', :source)
                """),
                    {
                        "version": version,
                        "item": item,
                        "index": index,
                        "prompt": f"Synthetic arithmetic version {index}",
                        "source": f"test:immutable/{item}",
                    },
                )
                connection.execute(
                    text("""
                    INSERT INTO item_answer_keys (item_version_id, accepted_answer, hint, checker_version)
                    VALUES (:id, '2', 'Add the ones.', 'number:1')
                """),
                    {"id": version},
                )
        with pytest.raises(IntegrityError), engine.begin() as connection:
            connection.execute(
                text("UPDATE item_versions SET prompt = 'Changed' WHERE id = :id"),
                {"id": original_version},
            )
        assert catalogue(client, auth)[f"test:immutable/{item}"]["id"] == str(next_version)
        old, _ = start(client, child, auth, {"id": str(original_version)})
        assert submit(client, old, key(auth), "2").json()["fresh"] is True
        revised, _ = start(client, child, auth, {"id": str(next_version)})
        assert submit(client, revised, key(auth), "2").json()["fresh"] is False
        assert (
            client.get(f"/api/v1/children/{child}/progress/activity", headers=auth).json()[
                "subjects"
            ][0]["correct"]
            == 1
        )
    finally:
        engine.dispose()


def test_numeric_input_is_checked_exactly():
    assert evaluate("number", "0.1", "0.10") == ("correct", "verified")
    assert evaluate("number", "1", "1 + 0") == ("incorrect", "verified")
    assert evaluate("short_text", None, "I read a book.") == ("unassessed", "needs_review")
