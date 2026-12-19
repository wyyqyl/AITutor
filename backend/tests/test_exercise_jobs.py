import asyncio
import json
from base64 import b64encode
from datetime import timedelta

import pytest
from firebase_admin import messaging
from test_identity import key

from app.focus.ledger import row
from app.practice_sets.contracts import GeneratedSet
from app.practice_sets.provider import GatewayDraftProvider
from app.tasks import contracts as dto
from app.tasks import draft_jobs
from app.tasks.draft_notifications import FirebaseDraftNotifications
from app.tasks.exercise_drafts import generate
from app.tutor.external import EvaluationError, EvaluationRoute


@pytest.mark.parametrize(
    ("attachments", "deadlines"),
    [((), [45, 90]), ((("text/plain", b"Synthetic vocabulary list"),), [75, 120])],
)
def test_queued_drafts_give_each_provider_call_more_time(monkeypatch, attachments, deadlines):
    model = GatewayDraftProvider(
        EvaluationRoute("https://gateway.example.invalid/v1", "test", "synthetic-key")
    )
    observed = []

    async def complete(_route, request, *, timeout):
        observed.append(timeout)
        if len(observed) == 1:
            return '{"single_choice": 2}'
        return json.dumps(
            {
                "title": "Counting flowers",
                "questions": [
                    {
                        "format": "single_choice",
                        "prompt": f"Which number comes after {n}?",
                        "choices": [str(n - 1), str(n + 1)],
                        "correct_choice": 1,
                    }
                    for n in (4, 8)
                ],
            }
        )

    monkeypatch.setattr("app.practice_sets.provider.complete", complete)
    body = dto.AIDraft(
        prompt="Practise counting.",
        subject="math",
        grade=2,
        counts={"single_choice": 1},
        question_count=2,
    )
    result = asyncio.run(
        generate(
            body,
            model,
            asyncio.Semaphore(1),
            attachments=attachments,
            request_id="synthetic-timeout",
            deadline=draft_jobs.MODEL_SECONDS,
        )
    )
    assert observed == deadlines
    assert result.draft and len(result.draft.questions) == 2
    assert not result.missing


def test_similar_question_generation_replaces_the_source_question():
    source = "How many sides does a triangle have?"
    fresh = "How many sides does a pentagon have?"

    class Model:
        async def generate(self, context):
            assert source in context.previous_questions
            return GeneratedSet.model_validate(
                {
                    "title": "Polygon sides",
                    "questions": [
                        {
                            "format": "numeric_answer",
                            "prompt": fresh if context.replacement else source,
                            "answer": "5" if context.replacement else "3",
                        }
                    ],
                }
            )

    body = dto.AIDraft(
        prompt="Practise counting polygon sides.",
        subject="math",
        grade=4,
        counts={"numeric_answer": 1},
        avoid_question=source,
    )
    result = asyncio.run(
        generate(body, Model(), asyncio.Semaphore(1), request_id="synthetic-revision")
    )
    assert not result.missing and result.draft.questions[0].prompt == fresh


def test_draft_repair_gets_schema_feedback_without_logging_invalid_field_names(monkeypatch, caplog):
    model = GatewayDraftProvider(
        EvaluationRoute("https://gateway.example.invalid/v1", "test", "synthetic-key")
    )
    private_key = "unexpected model field with synthetic private text"
    question = {
        "format": "matching",
        "prompt": "Match each shape to its number of sides.",
        "choices": ["Triangle", "Square"],
        "targets": ["Four", "Three"],
        "correct_choices": [1, 0],
    }

    async def complete(_route, request, **_):
        system, user = [message["content"] for message in request["messages"]]
        brief = json.loads(user)
        assert 'Include "format"' in system and "two shuffled lists" in system
        if brief["replacement"]:
            assert brief["repair_checks"] == ["schema"]
            return json.dumps({"title": "Shape properties", "questions": [question]})
        return json.dumps(
            {
                "title": "Shape properties",
                "questions": [{**question, "correct_choices": ["1", "0"], private_key: True}],
            }
        )

    monkeypatch.setattr("app.practice_sets.provider.complete", complete)
    caplog.set_level("INFO", logger="uvicorn.error.exercise_draft")
    body = dto.AIDraft(
        prompt="Practise shape properties.", subject="math", grade=4, counts={"matching": 1}
    )
    result = asyncio.run(
        generate(body, model, asyncio.Semaphore(1), request_id="synthetic-validation-repair")
    )
    assert not result.missing and result.draft.questions[0].correct_choices == [1, 0]
    assert "matching.correct_choices:int_type" in caplog.text
    assert "matching.unknown_field:extra_forbidden" in caplog.text
    assert private_key not in caplog.text and question["prompt"] not in caplog.text


def test_saved_skills_are_reused_and_progress_counts_primary_skills(world, monkeypatch):
    client, identity, (uid, other_uid) = world
    parent, other = identity.credential(uid), identity.credential(other_uid)
    service = client.app.state.identity_service
    library = "/api/v1/tasks"
    jobs = f"{library}/draft-jobs"
    child = client.post(
        "/api/v1/children", headers=key(parent), json={"alias": "Private Sample", "grade": 4}
    ).json()
    root = f"/api/v1/children/{child['id']}"
    child_auth = identity.exchange(client.post(f"{root}/workspace", headers=key(parent)).json())

    def question(a, b, primary, secondary=None):
        return {
            "format": "numeric_answer",
            "calculation": {"operation": "add", "operands": [a, b]},
            "primary_skill": primary,
            "secondary_skill": secondary,
        }

    def create(auth, subject, questions):
        return client.post(
            library,
            headers=key(auth),
            json={
                "title": "Number exercises",
                "kind": "practice",
                "subject": subject,
                "grade": 4,
                "questions": questions,
            },
        )

    assert create(other, "math", [question(10, 2, "Other household skill")]).status_code == 201
    assert (
        create(
            parent,
            "english",
            [
                {
                    "format": "short_answer",
                    "prompt": "Give a noun for an animal.",
                    "answer": "cat",
                    "primary_skill": "Identify nouns",
                }
            ],
        ).status_code
        == 201
    )
    blocked = create(parent, "math", [question(10, 3, "Private Sample addition")])
    assert blocked.status_code == 422
    assert blocked.json()["code"] == "PRACTICE_SKILL_PRIVATE"

    response = create(
        parent,
        "math",
        [question(10, 1, "Add two-digit numbers", "Use place value")]
        + [question(20, n, f"Number skill {n}") for n in range(1, 16)],
    )
    assert response.status_code == 201, response.text
    seed = response.json()
    model = GatewayDraftProvider(
        EvaluationRoute("https://gateway.example.invalid/v1", "test", "synthetic-key")
    )
    client.app.state.practice_draft_provider = model
    calls = []

    async def complete(_route, request, **_):
        brief = json.loads(request["messages"][1]["content"])
        calls.append(brief)
        shortlist = {skill["label"]: skill["id"] for skill in brief["skills"]}
        assert len(shortlist) == 15
        assert (
            not {"Other household skill", "Identify nouns", "Private Sample addition"}
            & shortlist.keys()
        )
        return json.dumps(
            {
                "title": "More number exercises",
                "questions": [
                    question(13, 4, shortlist["Add two-digit numbers"], "Estimate a total"),
                    question(16, 4, "add  two-digit numbers"),
                ],
            },
        )

    monkeypatch.setattr("app.practice_sets.provider.complete", complete)
    draft = client.post(
        jobs,
        headers=key(parent),
        json={
            "prompt": "Add two-digit numbers.",
            "subject": "math",
            "grade": 4,
            "counts": {"numeric_answer": 2},
        },
    )
    assert draft.status_code == 202, draft.text

    async def work():
        assert await draft_jobs.run_one(service.engine, identity.clock, model, asyncio.Semaphore(2))

    async def skill_count():
        async with service.engine.connect() as db:
            return (
                await row(db, "SELECT count(*) FROM exercise_skills WHERE label='Estimate a total'")
            )["count"]

    client.portal.call(work)
    [finished] = client.get(jobs, headers=parent).json()["jobs"]
    assert finished["state"] == "complete" and len(calls) == 1
    assert client.portal.call(skill_count) == 0
    draft_id = finished["task_id"]
    proposed = next(
        task for task in client.get(library, headers=parent).json() if task["id"] == draft_id
    )
    assert proposed["questions"][0]["secondary_skill"] == "Estimate a total"
    draft_body = {
        field: proposed[field]
        for field in ("title", "kind", "subject", "grade", "questions", "version")
    }
    saved = client.put(f"{library}/{draft_id}", headers=parent, json=draft_body)
    assert saved.status_code == 200, saved.text
    assert {q["primary_skill"] for q in saved.json()["questions"]} == {"Add two-digit numbers"}
    assert client.portal.call(skill_count) == 1

    for task, answer in ((seed, "11"), (saved.json(), "0")):
        assignment = client.post(
            f"{library}/{task['id']}/assignments",
            headers=parent,
            json={"children": [child["id"]], "version": task["version"]},
        )
        assert assignment.status_code == 200, assignment.text
        practice = assignment.json()[0]["practice_id"]
        opened = client.post(
            f"{root}/practice-sets/{practice}/next", headers=child_auth, json={"version": 1}
        )
        exercise = opened.json()["exercise"]["id"]
        receipt = client.post(
            f"{root}/exercises/{exercise}/attempts",
            headers=key(child_auth),
            json={"response": answer},
        )
        assert receipt.status_code == 201, receipt.text

    progress = f"{root}/progress/activity"
    [skill] = client.get(progress, headers=parent).json()["skills"]
    assert (skill["label"], skill["independent"], skill["correct"]) == (
        "Add two-digit numbers",
        2,
        1,
    )
    assert client.get(progress, headers=child_auth).json()["skills"] == []
    assert client.get(progress, headers=other).status_code == 404
    evidence = client.get(
        f"{root}/evidence",
        headers=parent,
        params={"group": f"skill:{skill['skill_id']}", "independent": True},
    ).json()
    assert {entry["outcome"] for entry in evidence} == {"correct", "incorrect"}


def test_job_saves_valid_questions_and_retries_only_missing_with_one_notification(
    world, monkeypatch
):
    client, identity, (uid, other_uid) = world
    parent = identity.credential(uid)
    other = identity.credential(other_uid)
    state = client.app.state
    state.exercise_push = True
    route = "/api/v1/tasks/draft-jobs"
    reference = b"Synthetic worksheet about measuring lengths."
    calls = []

    class Model:
        retrying = False

        async def generate(self, context):
            assert context.attachments == (("text/plain", reference),)
            calls.append(context.counts)
            if self.retrying:
                assert context.counts == {"numeric_answer": 1}
                assert len(context.previous_questions) == 1
                question = {
                    "format": "numeric_answer",
                    "prompt": "Add 16 cm to a 14 cm ribbon. How long is it now?",
                    "answer": "30",
                }
            else:
                if context.replacement:
                    raise EvaluationError("Synthetic timeout", reason="timeout")
                question = {
                    "format": "single_choice",
                    "prompt": "How long is a 9 m ribbon joined to a 3 m ribbon?",
                    "choices": ["12 m", "15 m", "18 m"],
                    "correct_choice": 0,
                }
            return GeneratedSet.model_validate({"title": "Ribbon lengths", "questions": [question]})

    model = Model()
    state.practice_draft_provider = model
    sent = []
    monkeypatch.setattr(messaging, "send", lambda message, **_: sent.append(message))

    async def work():
        identity_service = state.identity_service
        engine, clock = identity_service.engine, identity_service.clock
        assert await draft_jobs.run_one(engine, clock, model, asyncio.Semaphore(2))
        notifier = FirebaseDraftNotifications()
        try:
            await draft_jobs.notify_one(engine, clock, notifier)
            assert not await draft_jobs.notify_one(engine, clock, notifier)
        finally:
            notifier.close()

    def jobs(headers=parent):
        return client.get(route, headers=headers).json()["jobs"]

    notice = {"installation_id": "synthetic-test-install-id", "language": "en"}
    body = {
        "subject": "math",
        "grade": 5,
        "counts": {"single_choice": 1, "numeric_answer": 1},
        "prompt": "Write questions about measuring length.",
        "notification": notice,
        "attachments": [{"mime": "text/plain", "data": b64encode(reference).decode()}],
        "references_are_non_personal": True,
    }
    token = key(parent)
    response = client.post(route, headers=token, json=body)
    assert response.status_code == 202, response.text
    queued = response.json()
    assert queued["state"] == "queued" and queued["notify"] and not calls and not sent
    assert client.post(route, headers=token, json=body).json() == queued
    assert jobs(other) == []
    retry_url = f"{route}/{queued['id']}/retry"
    assert client.post(retry_url, headers=other, json={"version": 1}).status_code == 404

    client.portal.call(work)
    [partial] = jobs()
    assert (partial["state"], partial["saved"], partial["requested"], partial["can_retry"]) == (
        "partial",
        1,
        2,
        True,
    )
    [message] = sent
    assert message.fid == notice["installation_id"] and message.data == {"kind": "exercise-draft"}
    assert message.android.ttl == timedelta(minutes=10)
    assert "Ribbon" not in message.notification.body
    [draft] = client.get("/api/v1/tasks", headers=parent).json()
    assert draft["id"] == partial["task_id"] and not draft["reviewed"]

    model.retrying = True
    retry = {"version": partial["version"], "notification": notice}
    response = client.post(retry_url, headers=parent, json=retry)
    assert response.status_code == 202, response.text
    assert client.post(retry_url, headers=parent, json=retry).json() == response.json()
    assert client.delete(f"{route}/{queued['id']}/notification", headers=parent).status_code == 204

    async def abandoned_claim():
        service = state.identity_service
        claim = await draft_jobs._claim(service.engine, service.clock.now())
        assert str(claim["id"]) == queued["id"]
        assert not await draft_jobs.run_one(
            service.engine, service.clock, model, asyncio.Semaphore(2)
        )
        service.clock.instant += draft_jobs.LEASE + timedelta(seconds=1)

    client.portal.call(abandoned_claim)
    client.portal.call(work)
    [complete] = jobs()
    assert (complete["state"], complete["saved"], complete["task_id"], complete["can_retry"]) == (
        "complete",
        2,
        draft["id"],
        False,
    )
    assert calls == [
        {"single_choice": 1, "numeric_answer": 1},
        {"numeric_answer": 1},
        {"numeric_answer": 1},
    ]
    [updated] = client.get("/api/v1/tasks", headers=parent).json()
    assert updated["questions"][0] == draft["questions"][0] and len(sent) == 1
    assert updated["version"] == draft["version"] + 1 and not updated["reviewed"]

    async def released_input():
        async with state.identity_service.engine.connect() as db:
            result = await row(
                db,
                "SELECT input,notification FROM exercise_draft_jobs WHERE id=:id",
                id=queued["id"],
            )
            return result["input"] is None and result["notification"] is None

    assert client.portal.call(released_input)

    saved = client.put(
        f"/api/v1/tasks/{updated['id']}",
        headers=parent,
        json={
            field: value
            for field, value in updated.items()
            if field
            not in {
                "id",
                "audio_ready",
                "audio_total",
                "audio_issues",
                "audio_clips",
                "reviewed",
                "can_edit",
                "assigned_child_ids",
                "minimum_grade",
            }
        },
    )
    assert saved.status_code == 200 and saved.json()["reviewed"], saved.text
    assert jobs() == []
    stale = client.post(retry_url, headers=parent, json=retry)
    assert stale.status_code == 409 and stale.json()["code"] == "DRAFT_RETRY_CLOSED"
    assert client.post(retry_url, headers=other, json=retry).status_code == 404


def test_deadline_keeps_a_completed_attachment_batch_while_another_batch_is_waiting():
    class Model:
        async def generate(self, context):
            if "numeric_answer" not in context.counts:
                await asyncio.Event().wait()
            return GeneratedSet.model_validate(
                {
                    "title": "Lengths",
                    "questions": [
                        {
                            "format": "numeric_answer",
                            "prompt": f"A rope is {n} m long. Add 4 m. How long is it now?",
                            "answer": str(n + 4),
                        }
                        for n in range(11, 21)
                    ],
                }
            )

    async def draft():
        body = dto.AIDraft(
            prompt="Practise adding lengths.",
            subject="math",
            grade=5,
            counts={"numeric_answer": 10, "single_choice": 1},
        )
        return await generate(
            body,
            Model(),
            asyncio.Semaphore(2),
            request_id="synthetic-deadline",
            attachments=(("text/plain", b"Lengths by addition"),),
            deadline=0.05,
        )

    result = asyncio.run(draft())
    assert len(result.draft.questions) == 10 and result.missing == {"single_choice": 1}
