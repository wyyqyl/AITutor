import asyncio
import json
import logging
import os
from base64 import b64decode, b64encode
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
from datetime import timedelta
from functools import partial
from io import BytesIO
from unittest.mock import AsyncMock
from uuid import uuid4
from wave import open as wave_open
from xml.etree.ElementTree import fromstring

import httpx
import pytest
from alembic.command import upgrade
from alembic.config import Config
from conftest import FakeClock, FakeIdentity
from fastapi.testclient import TestClient
from PIL import Image, ImageDraw
from pypdf import PdfWriter
from sqlalchemy import create_engine, text
from test_identity import key

from app.learning.assessment import AssessmentModel
from app.main import create_app
from app.practice_sets.contracts import GeneratedSet
from app.practice_sets.provider import GatewayDraftProvider
from app.runtime import default_runtime
from app.settings import Settings
from app.speech import VOICES, AzureSpeech, speak_punctuation
from app.tasks.audio import run_one as prepare_audio
from app.tutor.external import EvaluationError, EvaluationRoute, complete


def test_first_verified_signup_claims_the_only_admin():
    if os.environ.get("IDENTITY_TEST_DATABASE") != "1":
        pytest.skip("requires disposable PostgreSQL")
    base = Settings.from_environment()
    assert (base.database_host, base.database_name) == ("127.0.0.1", "aitutor_identity_test")
    name = f"aitutor_signup_{uuid4().hex}"
    settings = replace(
        base, database_name=name, identity_key="synthetic-registration-key-32-characters"
    )
    admin = create_engine(base.database_url(), isolation_level="AUTOCOMMIT", hide_parameters=True)
    try:
        with admin.connect() as database:
            database.execute(text(f"CREATE DATABASE {name}"))
        with pytest.MonkeyPatch.context() as changes:
            changes.setenv("DB_NAME", name)
            upgrade(Config("alembic.ini"), "head")
        clock = FakeClock()
        provider = FakeIdentity(clock)
        runtime = replace(default_runtime(), identity=provider, clock=clock)
        with TestClient(
            create_app(settings=settings, runtime=runtime),
            backend_options={"loop_factory": asyncio.SelectorEventLoop},
        ) as client:
            registration = "/api/v1/parent-access"
            assert (
                client.post(registration, headers=provider.credential("unverified")).json()["code"]
                == "EMAIL_VERIFICATION_REQUIRED"
            )
            users = [
                provider.credential(uid, email=f"{uid}@example.test") for uid in ("first", "second")
            ]
            with ThreadPoolExecutor(max_workers=2) as pool:
                responses = list(
                    pool.map(lambda headers: client.post(registration, headers=headers), users)
                )
            assert sorted(response.status_code for response in responses) == [200, 403]
            [winner] = [
                headers
                for headers, response in zip(users, responses, strict=True)
                if response.status_code == 200
            ]
            assert client.get("/api/v1/workspace", headers=winner).json()["can_approve"]
            [pending] = client.get(f"{registration}/requests", headers=winner).json()
            assert (
                client.post(
                    f"{registration}/requests/{pending['id']}/approve", headers=winner
                ).status_code
                == 204
            )
            assert all(
                client.post(registration, headers=headers).status_code == 200 for headers in users
            )
    finally:
        with admin.connect() as database:
            database.execute(text(f"DROP DATABASE IF EXISTS {name}"))
        admin.dispose()


def enrolled_child(client, provider, parent, name):
    path = "/api/v1/children"
    created = client.post(path, headers=key(parent), json={"alias": name, "grade": 5})
    assert created.status_code == 201, created.text
    child = created.json()
    root = f"{path}/{child['id']}"
    session = key(parent)
    device = client.post(root + "/workspace", headers=session)
    assert device.status_code == 200, device.text
    return child, root, provider.exchange(device.json()), session, device.json()


def test_profile_edit_disable_device_reuse_and_delete(world):
    client, provider, (uid, other_uid) = world
    parent = provider.credential(uid)
    child, root, auth, session, device = enrolled_child(
        client, provider, parent, "Synthetic profile"
    )
    assert child["enabled"] and child["avatar"] == "book"
    assert client.post("/api/v1/sample-data", headers=parent).status_code == 404
    assert client.put(root + "/consent", headers=parent).status_code == 404
    assert (
        client.post(root + "/workspace", headers=session).json()["device_id"] == device["device_id"]
    )
    assert len(client.get(root + "/devices", headers=parent).json()) == 1
    update = {
        "alias": "Synthetic updated",
        "grade": 4,
        "enabled": False,
        "avatar": "rocket",
        "profile_version": child["profile_version"],
    }
    assert client.put(root, headers=auth, json=update).status_code == 403
    assert client.put(root, headers=provider.credential(other_uid), json=update).status_code == 404
    changed = client.put(root, headers=parent, json=update)
    assert changed.status_code == 200, changed.text
    assert client.put(root, headers=parent, json=update).json() == changed.json()
    assert client.get(root, headers=auth).status_code == 401
    assert client.post(root + "/workspace", headers=session).json()["code"] == "CHILD_DISABLED"
    enabled = client.put(
        root, headers=parent, json={**update, "enabled": True, "profile_version": 1}
    )
    assert enabled.status_code == 200, enabled.text
    assert (
        client.post(root + "/workspace", headers=session).json()["device_id"] == device["device_id"]
    )
    assert client.get(root, headers=auth).json()["avatar"] == "rocket"
    assert (
        client.post(
            root + "/privacy/delete", headers=parent, json={"confirmation": "Synthetic updated"}
        ).status_code
        == 202
    )
    assert client.get(root, headers=auth).status_code == 401


def test_shared_practice_is_reviewed_once_and_graded_per_child(world):
    client, provider, (uid, other_uid) = world
    parent = provider.credential(uid)
    outsider = provider.credential(other_uid)
    requests = []

    class FakeDraft:
        async def generate(self, context):
            requests.append(context)
            return GeneratedSet.model_validate(
                {
                    "title": "Two-digit addition",
                    "subject": "math",
                    "language": "en",
                    "questions": [
                        {
                            "format": "numeric_answer",
                            "calculation": {"operation": "add", "operands": [26, 38]},
                        }
                    ],
                }
            )

    client.app.state.practice_draft_provider = FakeDraft()
    library = "/api/v1/tasks"
    for kind in ("homework", "practice"):
        assert (
            client.post(
                library,
                headers=key(parent),
                json={
                    "kind": kind,
                    "title": "Old creation entry",
                    "subject": "math",
                    "instructions": "Read a page.",
                },
            ).status_code
            == 422
        )
    request = key(parent)
    body = {
        "prompt": "One two-digit addition problem",
        "subject": "math",
        "grade": 4,
        "language": "en",
        "counts": {"numeric_answer": 1},
    }
    draft = client.post(library + "/draft", headers=request, json=body)
    assert draft.status_code == 200, draft.text
    task = draft.json()
    endpoint = f"{library}/{task['id']}"
    assert not task["reviewed"]
    assert client.post(library + "/draft", headers=request, json=body).json() == task
    assert len(requests) == 1 and requests[0].counts == body["counts"]
    one, root, child, _, _ = enrolled_child(client, provider, parent, "Synthetic first")
    two, other_root, sibling, _, _ = enrolled_child(client, provider, parent, "Synthetic second")
    selection = {"children": [one["id"], two["id"]], "version": task["version"]}
    assert client.post(endpoint + "/assignments", headers=parent, json=selection).status_code == 409
    for field in ("id", "audio_ready", "audio_total", "audio_issues", "audio_clips", "reviewed"):
        del task[field]
    reviewed = client.put(endpoint, headers=parent, json=task)
    assert reviewed.status_code == 200, reviewed.text
    assert reviewed.json()["reviewed"]
    assignments = client.post(endpoint + "/assignments", headers=parent, json=selection)
    assert assignments.status_code == 200, assignments.text
    assert (
        client.post(endpoint + "/assignments", headers=parent, json=selection).json()
        == assignments.json()
    )
    assert client.get(library, headers=outsider).json() == []
    assert client.get(library, headers=child).status_code == 403
    assigned = client.get(root + "/tasks", headers=child).json()[0]
    assert not {"questions", "words", "answer", "snapshot"} & assigned.keys()
    set_id = assigned["practice_id"]
    play = f"{root}/practice-sets/{set_id}/next"
    assert (
        client.post(
            f"{other_root}/practice-sets/{set_id}/next", headers=sibling, json={"version": 1}
        ).status_code
        == 404
    )
    question = client.post(play, headers=child, json={"version": 1})
    assert question.status_code == 200, question.text
    exercise = root + "/exercises/" + question.json()["exercise"]["id"]
    assert client.get(exercise + "/solution", headers=child).status_code == 404
    answer = client.post(exercise + "/attempts", headers=key(child), json={"response": "64"})
    assert answer.status_code == 201 and answer.json()["outcome"] == "correct"
    assert client.post(play, headers=child, json={"version": 1}).json()["completed"] == 1
    assert client.get(root + "/tasks", headers=child).json()[0]["completed_at"]

    [sibling_task] = client.get(other_root + "/tasks", headers=sibling).json()
    other_question = client.post(
        f"{other_root}/practice-sets/{sibling_task['practice_id']}/next",
        headers=sibling,
        json={"version": 1},
    ).json()
    other_attempt = f"{other_root}/exercises/{other_question['exercise']['id']}/attempts"
    assert (
        client.post(other_attempt, headers=key(sibling), json={"response": "0"}).json()["outcome"]
        == "incorrect"
    )
    provider.clock.instant += timedelta(minutes=1)
    memory = other_root + "/reviews/queue"
    assert client.get(memory, headers=sibling).json()["due_count"] == 1
    review = client.post(other_root + "/reviews/next", headers=key(sibling)).json()
    reviewed_attempt = f"{other_root}/exercises/{review['exercise']['id']}/attempts"
    receipt = client.post(reviewed_attempt, headers=key(sibling), json={"response": "64"})
    assert receipt.status_code == 201, receipt.text
    assert receipt.json()["outcome"] == "correct" and not receipt.json()["fresh"]
    history = client.get(other_root + "/evidence?limit=1", headers=parent).json()
    assert len(history) == 1
    assert history[0]["task_id"] == sibling_task["practice_id"]
    assert history[0]["task_title"] == task["title"]
    assert (history[0]["task_answers"], history[0]["task_correct"]) == (2, 1)
    assert history[0]["subject"] == "math"
    filtered = client.get(
        other_root + "/evidence",
        headers=parent,
        params={"group": sibling_task["practice_id"], "independent": True},
    ).json()
    assert len(filtered) == 1 and filtered[0]["outcome"] == "incorrect" and filtered[0]["fresh"]
    incorrect = client.get(
        other_root + "/evidence",
        headers=parent,
        params={"subject": "math", "outcome": "incorrect", "group": sibling_task["practice_id"]},
    ).json()
    assert len(incorrect) == 1 and incorrect[0]["outcome"] == "incorrect"
    assert (
        incorrect[0]["task_answers"],
        incorrect[0]["task_correct"],
        incorrect[0]["task_wrong"],
    ) == (2, 1, 1)
    accuracy = client.get(
        other_root + "/evidence",
        headers=parent,
        params={"subject": "math", "outcome": "incorrect", "independent": True},
    ).json()
    assert len(accuracy) == 1 and accuracy[0]["task_answers"] == accuracy[0]["task_wrong"] == 1
    assert client.get(other_root + "/evidence?subject=other", headers=parent).json() == []
    assert (
        client.get(other_root + "/evidence", headers=parent, params={"group": str(uuid4())}).json()
        == []
    )

    # Moving an older assignment must still use the original grade requirements.
    task["questions"][0]["calculation"]["operands"] = [1200, 8]
    updated_template = client.put(endpoint, headers=parent, json=task)
    assert updated_template.status_code == 200, updated_template.text
    task["version"] = updated_template.json()["version"]
    assert client.get(library, headers=parent).json()[0]["minimum_grade"] == 3
    assert client.get(other_root + "/tasks", headers=parent).json()[0]["minimum_grade"] == 1
    assignment = f"{endpoint}/assignments/{sibling_task['id']}"
    date_change = {"child_id": two["id"], "due_on": "2026-12-01"}
    assert client.put(assignment, headers=outsider, json=date_change).status_code == 404
    updated = client.put(assignment, headers=parent, json=date_change)
    assert updated.status_code == 200, updated.text
    assert updated.json()["id"] == sibling_task["id"]
    assert updated.json()["due_on"] == "2026-12-01"
    assert (
        client.put(
            assignment, headers=parent, json={**date_change, "child_id": one["id"]}
        ).status_code
        == 409
    )
    three, third_root, third_child, _, _ = enrolled_child(
        client, provider, parent, "Synthetic third"
    )
    moved = client.put(assignment, headers=parent, json={**date_change, "child_id": three["id"]})
    assert moved.status_code == 200, moved.text
    assert moved.json()["task_version"] == sibling_task["task_version"]
    assert set(client.get(library, headers=parent).json()[0]["assigned_child_ids"]) == {
        one["id"],
        three["id"],
    }
    assert moved.json()["completed_at"] is None
    assert client.get(other_root + "/tasks", headers=sibling).json() == []
    assert (
        client.get(third_root + "/tasks", headers=third_child).json()[0]["id"] == moved.json()["id"]
    )
    assert len(client.get(other_root + "/evidence", headers=parent).json()) == 2

    switched = client.put(endpoint, headers=parent, json={**task, "enabled": False})
    assert switched.status_code == 200, switched.text
    assert client.get(root + "/tasks", headers=child).json() == []
    assert client.get(root + "/tasks", headers=parent).json()[0]["id"] == assigned["id"]
    assert client.get(root + "/tasks", headers=outsider).status_code == 404
    assert client.post(play, headers=child, json={"version": 1}).status_code == 404
    assert client.get(exercise + "/solution", headers=child).status_code == 404
    assert client.get(memory, headers=sibling).json()["next_due_at"] is None
    assert client.delete(endpoint, headers=parent).status_code == 204
    assert client.get(library, headers=parent).json() == []
    assert client.get(root + "/evidence", headers=parent).json()[0]["outcome"] == "correct"
    assert (
        client.post(
            root + "/privacy/delete", headers=parent, json={"confirmation": "Synthetic first"}
        ).status_code
        == 202
    )


def test_english_dictation_counts_code_points_including_spaces_and_punctuation():
    from app.tasks.contracts import validate_words

    validate_words(["Let's meet at the café—bring your bag."], "english")
    line = " ".join(["word"] * 32) + "!"
    assert len(line) == 160
    validate_words([line], "english")
    with pytest.raises(ValueError):
        validate_words([line + "!"], "english")
    with pytest.raises(ValueError):
        validate_words(["Word.", "word."], "english")


def test_dictation_speech_keeps_separators_inside_numbers():
    assert speak_punctuation("en", "It is 1,000.50, at 9:30.") == (
        "It is 1,000.50, comma at 9:30. full stop"
    )
    assert speak_punctuation("cmn", "有3．5公升，夠嗎？") == "有3．5公升， 逗號 夠嗎？ 問號"


@pytest.mark.parametrize("voice", ["en", "uk"])
def test_english_dictation_speaks_parentheses(voice):
    assert speak_punctuation(voice, "Turn left (after the bridge).") == (
        "Turn left ( open parenthesis after the bridge) close parenthesis . full stop"
    )


@pytest.mark.parametrize("voice", ["cmn", "yue"])
def test_chinese_dictation_speaks_full_width_parentheses(voice):
    assert speak_punctuation(voice, "轉左（過橋後）。") == "轉左（ 左括號 過橋後） 右括號 。 句號"


@pytest.mark.parametrize(
    ("subject", "voice", "words", "spoken_first"),
    [
        ("chinese", "yue", ["下雨時，我帶雨傘。", "晴朗"], "下雨時， 逗號 我帶雨傘。 句號"),
        (
            "english",
            "en",
            ["Take an umbrella with you when you walk to the café, because it might rain.", "sun"],
            "Take an umbrella with you when you walk to the café, comma because it might rain. full stop",
        ),
    ],
)
def test_dictation_modes_keep_exam_words_private(
    world, monkeypatch, subject, voice, words, spoken_first
):
    client, provider, (uid, other_uid) = world
    parent = provider.credential(uid)
    calls = []
    clip_seconds = 18 if subject == "english" else 0.1
    wave = BytesIO()
    with wave_open(wave, "wb") as wav:
        wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        wav.writeframes(b"\0\0" * int(16000 * clip_seconds))
    second_clip = wave.getvalue()[:-2] + b"\x11\0"
    other_voice = "cmn" if subject == "chinese" else "uk"
    failed = set()

    async def reply(request):
        assert str(request.url) == "https://eastasia.tts.speech.microsoft.com/cognitiveservices/v1"
        assert request.headers["Ocp-Apim-Subscription-Key"] == "fixture-key"
        [element] = fromstring(request.content)
        name = element.attrib["name"]
        assert name in (VOICES[voice][1], VOICES[other_voice][1])
        calls.append((name, element.text))
        if (name, element.text) in {
            (VOICES[other_voice][1], spoken_first),
            (VOICES[voice][1], words[1]),
        } and (name, element.text) not in failed:
            failed.add((name, element.text))
            return httpx.Response(503)
        return httpx.Response(
            200, content=second_clip if element.text == words[1] else wave.getvalue()
        )

    speech = AzureSpeech("eastasia", "fixture-key")
    monkeypatch.setattr(
        AzureSpeech, "synthesize", partial(speech.synthesize, transport=httpx.MockTransport(reply))
    )
    engine = client.app.state.identity_service.engine
    created = client.post(
        "/api/v1/tasks",
        headers=key(parent),
        json={
            "title": "Weather words",
            "kind": "dictation",
            "subject": subject,
            "words": words,
            "voice": voice,
            "dictation_date": "2026-12-04",
        },
    )
    assert created.status_code == 201, created.text
    task = created.json()
    assert task["audio_total"] == 4 and task["audio_ready"] == 0 and not calls
    endpoint = f"/api/v1/tasks/{task['id']}"
    child, root, profile, _, _ = enrolled_child(client, provider, parent, "Synthetic listener")
    selection = {"version": 1, "children": [child["id"]], "due_on": "2026-12-05"}
    assert (
        client.post(endpoint + "/assignments", headers=parent, json=selection).json()["code"]
        == "DICTATION_AUDIO_REQUIRED"
    )
    for _ in range(4):
        assert client.portal.call(prepare_audio, engine, speech, provider.clock)
    [prepared] = client.get("/api/v1/tasks", headers=parent).json()
    assert prepared["audio_ready"] == 2
    assert prepared["audio_issues"] == [
        {"position": 0, "voice": other_voice},
        {"position": 1, "voice": voice},
    ]
    assert {(clip["position"], clip["voice"]) for clip in prepared["audio_clips"]} == {
        (0, voice),
        (1, other_voice),
    }
    parent_clip = f"{endpoint}/audio/1/1/{other_voice}"
    preview = client.get(parent_clip, headers=parent)
    assert preview.status_code == 200 and preview.content == second_clip
    assert preview.headers["cache-control"] == "no-store"
    assert client.get(parent_clip, headers=profile).status_code == 403
    assert client.get(parent_clip, headers=provider.credential(other_uid)).status_code == 404
    retry_all = f"{endpoint}/audio/1/retry"
    assert client.post(retry_all, headers=profile).status_code == 403
    assert client.post(retry_all, headers=provider.credential(other_uid)).status_code == 404
    assert client.post(f"{endpoint}/audio/2/retry", headers=parent).status_code == 409
    for _ in range(2):
        result = client.post(retry_all, headers=parent)
        assert result.status_code == 200 and not result.json()["audio_issues"]
        assert result.json()["audio_ready"] == 2
    assert client.portal.call(prepare_audio, engine, speech, provider.clock)
    assert client.portal.call(prepare_audio, engine, speech, provider.clock)
    assert not client.portal.call(prepare_audio, engine, speech, provider.clock)
    assert calls.count((VOICES[other_voice][1], spoken_first)) == 2
    assert calls.count((VOICES[voice][1], spoken_first)) == 1
    assigned = client.post(endpoint + "/assignments", headers=parent, json=selection).json()[0]
    assert assigned["due_on"] == "2026-12-05"
    assert assigned["dictation_date"] == "2026-12-04"
    assert assigned["assigned_at"]
    reassigned = client.post(endpoint + "/assignments", headers=parent, json=selection).json()[0]
    assert reassigned["id"] == assigned["id"] and reassigned["due_on"] == "2026-12-05"
    assert set(assigned["voices"]) == {voice, other_voice}
    base = f"{root}/tasks/{assigned['id']}/dictation"
    setup = client.get(base, headers=profile)
    assert setup.json() == {"words": words, "total": 2, "exam_active": False}
    assert setup.headers["cache-control"] == "no-store"
    assert client.get(base, headers=parent).status_code == 403
    review = f"{base}/review-audio"
    picked = "雨傘" if subject == "chinese" else "umbrella"
    span = dict(voice=voice, position=0, start=words[0].index(picked), length=len(picked))
    assert client.post(review, headers=parent, json=span).status_code == 403
    assert client.post(review, headers=profile, json=span).status_code == 503
    whole = dict(voice=voice, position=1, start=0, length=len(words[1]))
    assert client.post(review, headers=profile, json=whole).content == second_clip
    client.app.state.review_speech = speech
    for invalid in (
        {"position": 2},
        {"length": len(picked) + 1},
        {"voice": "en" if subject == "chinese" else "cmn"},
        {"word": "anything"},
    ):
        assert client.post(review, headers=profile, json={**span, **invalid}).status_code == 422
    for _ in range(2):
        response = client.post(review, headers=profile, json=span)
        assert response.status_code == 200 and response.content == wave.getvalue()
        assert response.headers["cache-control"] == "no-store"
    assert calls[6:] == [(VOICES[voice][1], picked)]
    other = review.replace(assigned["id"], str(uuid4()))
    assert client.post(other, headers=profile, json=span).status_code == 404
    broken = AsyncMock()
    broken.synthesize.return_value = b"invalid wave"
    client.app.state.review_speech = broken
    retry = {**span, "voice": other_voice}
    before = provider.clock.instant
    for seconds in (0, 10, 61, 122):
        provider.clock.instant = before + timedelta(seconds=seconds)
        assert client.post(review, headers=profile, json=retry).status_code == 503
    provider.clock.instant = before
    assert broken.synthesize.await_count == 2
    if subject == "chinese":
        # Overlapping words share a character budget, even if synthesis fails.
        broken.synthesize.return_value = wave.getvalue()
        for word in ("下雨時", "我帶雨傘", "我帶雨", "帶雨傘", "下雨", "雨時", "我帶"):
            body = dict(span, start=words[0].index(word), length=len(word))
            assert client.post(review, headers=profile, json=body).status_code == 200
        over = dict(span, start=words[0].index("帶雨"), length=2)
        assert client.post(review, headers=profile, json=over).status_code == 503
        assert broken.synthesize.await_count == 9
    assert client.post(review, headers=profile, json=span).content == wave.getvalue()
    client.app.state.review_speech = speech
    for mode, positions in (("exam", []), ("learn", [2]), ("practice", [0, 0])):
        response = client.post(
            base, headers=key(profile), json={"mode": mode, "positions": positions}
        )
        assert response.status_code == 422
    subset_key = key(profile)
    subset = client.post(
        base, headers=subset_key, json={"mode": "practice", "positions": [1]}
    ).json()
    assert (subset["position"], subset["total"], subset["word"]) == (0, 1, None)
    subset_path = f"{base}/{subset['id']}"
    assert (
        client.put(subset_path + "/position", headers=profile, json={"position": 0}).status_code
        == 404
    )
    assert client.get(subset_path + "/reveal/0", headers=profile).json()["word"] == words[1]
    assert client.get(subset_path + "/audio/0", headers=profile).content == second_clip
    assert client.get(subset_path + "/audio/1", headers=profile).status_code == 404
    assert (
        client.post(
            base, headers=subset_key, json={"mode": "practice", "positions": [0]}
        ).status_code
        == 409
    )
    assert client.post(subset_path + "/next", headers=profile, json={"position": 0}).json()[
        "finished"
    ]
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None
    subset_exam = client.post(
        base, headers=key(profile), json={"mode": "exam", "positions": [1]}
    ).json()
    assert client.post(review, headers=profile, json=span).status_code == 409
    assert (subset_exam["total"], subset_exam["word"]) == (1, None)
    assert subset_exam["seconds_left"] == pytest.approx(
        2 * sum(character.isalnum() for character in words[1]) + 2 * clip_seconds / 0.8
    )
    assert client.get(base, headers=profile).json() == {
        "words": [],
        "total": 1,
        "exam_active": True,
    }
    assert (
        client.post(base, headers=key(profile), json={"mode": "exam", "positions": [0]}).status_code
        == 409
    )
    restarted_subset = client.post(base, headers=key(profile), json={"mode": "exam"}).json()
    assert (restarted_subset["position"], restarted_subset["total"], restarted_subset["word"]) == (
        0,
        1,
        None,
    )
    subset_exam_path = f"{base}/{restarted_subset['id']}"
    assert client.get(subset_exam_path + "/audio/0", headers=profile).content == second_clip
    assert client.get(subset_exam_path + "/reveal/0", headers=profile).status_code == 404
    provider.clock.instant += timedelta(seconds=restarted_subset["seconds_left"] + 1)
    done = client.post(subset_exam_path + "/next", headers=profile, json={"position": 0}).json()
    assert done["finished"] and done["word"] is None
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None

    subset_learn = client.post(
        base, headers=key(profile), json={"mode": "learn", "positions": [1]}
    ).json()
    subset_position = f"{base}/{subset_learn['id']}/position"
    assert (
        client.put(subset_position, headers=profile, json={"position": 0}).json()["word"]
        == words[1]
    )
    assert client.put(subset_position, headers=profile, json={"position": 1}).status_code == 404

    learn_key, practice_key = key(profile), key(profile)
    learn_body = {"mode": "learn", "voice": other_voice}
    learn = client.post(base, headers=learn_key, json=learn_body).json()
    assert learn["word"] == words[0] and learn["voice"] == other_voice
    position = f"{base}/{learn['id']}/position"
    assert client.put(position, headers=parent, json={"position": 1}).status_code == 403
    for _ in range(2):
        jumped = client.put(position, headers=profile, json={"position": 1}).json()
        assert (jumped["position"], jumped["word"]) == (1, words[1])
    assert client.put(position, headers=profile, json={"position": 0}).json()["word"] == words[0]
    practice_body = {"mode": "practice", "repetitions": 3, "seconds_per_character": 30}
    started_practice = client.post(base, headers=practice_key, json=practice_body)
    assert started_practice.status_code == 200, started_practice.text
    practice = started_practice.json()
    assert practice["word"] is None
    assert practice["repetitions"] == 3
    assert practice["pause_seconds"] == 30 * sum(character.isalnum() for character in words[0])
    assert (
        client.get(f"{base}/{practice['id']}/reveal/0", headers=profile).json()["word"] == words[0]
    )
    _, _, sibling, _, _ = enrolled_child(client, provider, parent, "Synthetic sibling")
    for run in (learn, practice):
        is_learn = run["mode"] == "learn"
        start_body = learn_body if is_learn else practice_body
        start_key = learn_key if is_learn else practice_key
        path = f"{base}/{run['id']}"
        first_word = words[0] if is_learn else None
        second_word = words[1] if is_learn else None
        assert (
            client.post(path + "/previous", headers=profile, json={"position": 0}).status_code
            == 404
        )
        advanced = client.post(path + "/next", headers=profile, json={"position": 0}).json()
        assert (advanced["position"], advanced["word"]) == (1, second_word)
        settings = {
            "position": 1,
            "voice": voice if is_learn else other_voice,
            "repetitions": 4,
            "seconds_per_character": 6,
        }
        options = path + "/options"
        assert client.put(options, headers=parent, json=settings).status_code == 403
        assert client.put(options, headers=sibling, json=settings).status_code == 404
        assert (
            client.put(options, headers=profile, json={**settings, "position": 0}).status_code
            == 409
        )
        assert (
            client.put(options, headers=profile, json={**settings, "repetitions": 6}).status_code
            == 422
        )
        changed = client.put(options, headers=profile, json=settings)
        assert changed.status_code == 200, changed.text
        assert changed.json() == {
            **advanced,
            "voice": settings["voice"],
            "repetitions": 4,
            "pause_seconds": 6 * sum(character.isalnum() for character in words[1]),
        }
        assert client.put(options, headers=profile, json=settings).json() == changed.json()
        assert (
            client.post(path + "/previous", headers=parent, json={"position": 1}).status_code == 403
        )
        for _ in range(2):
            response = client.post(path + "/previous", headers=profile, json={"position": 1})
            assert response.status_code == 200, response.text
            prior = response.json()
            assert (prior["position"], prior["word"], prior["finished"]) == (0, first_word, False)
        assert client.get(path + "/audio/0", headers=profile).content == wave.getvalue()
        assert client.post(path + "/next", headers=profile, json={"position": 0}).status_code == 200
        retry = client.post(base, headers=start_key, json=start_body).json()
        assert (retry["id"], retry["position"]) == (run["id"], 1)
        fresh = client.post(base, headers=key(profile), json=start_body).json()
        assert (fresh["position"], fresh["word"]) == (0, first_word)
        assert fresh["id"] != run["id"]
        assert client.get(path + "/audio/1", headers=profile).status_code == 404
        if is_learn:
            learn = fresh
        else:
            practice = fresh
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None
    assert (
        client.post(
            base, headers=key(profile), json={"mode": "exam", "seconds_per_character": 31}
        ).status_code
        == 422
    )
    exam = client.post(
        base,
        headers=key(profile),
        json={"mode": "exam", "repetitions": 3, "seconds_per_character": 30},
    ).json()
    exam_path = f"{base}/{exam['id']}"
    assert (
        client.put(exam_path + "/options", headers=profile, json={"position": 0}).status_code == 404
    )
    assert (
        client.put(
            f"{base}/{practice['id']}/options", headers=profile, json={"position": 0}
        ).status_code
        == 409
    )
    assert (
        exam["word"] is None
        and exam["pause_seconds"] == 30 * sum(character.isalnum() for character in words[0])
        and exam["repetitions"] == 3
    )
    assert exam["seconds_left"] == pytest.approx(
        30 * sum(character.isalnum() for character in words[0]) + 3 * clip_seconds / 0.8
    )
    assert client.get(base, headers=profile).json() == {
        "words": [],
        "total": 2,
        "exam_active": True,
    }
    assert client.post(base, headers=key(profile), json={"mode": "learn"}).status_code == 409
    assert (
        client.put(
            f"{base}/{learn['id']}/position", headers=profile, json={"position": 0}
        ).status_code
        == 409
    )
    assert (
        client.put(exam_path + "/position", headers=profile, json={"position": 1}).status_code
        == 404
    )
    assert client.get(f"{base}/{practice['id']}/reveal/0", headers=profile).status_code == 409
    assert (
        client.post(
            f"{base}/{learn['id']}/previous", headers=profile, json={"position": 1}
        ).status_code
        == 409
    )
    assert client.get(exam_path + "/reveal/0", headers=profile).status_code == 404
    assert client.get(exam_path + "/audio/1", headers=profile).status_code == 404
    assert client.get(exam_path + "/audio/0", headers=profile).content == wave.getvalue()
    assert (
        client.post(exam_path + "/next", headers=profile, json={"position": 0}).json()["code"]
        == "DICTATION_EXAM_WAIT"
    )
    pause = {"position": 0, "paused": True}
    held = client.put(exam_path + "/pause", headers=profile, json=pause)
    assert held.status_code == 200 and held.json()["paused"]
    provider.clock.instant += timedelta(seconds=60)
    assert client.put(exam_path + "/pause", headers=profile, json=pause).json() == held.json()
    assert client.get(exam_path + "/audio/0", headers=profile).status_code == 404
    assert (
        client.post(
            exam_path + "/next?manual=true", headers=profile, json={"position": 0}
        ).status_code
        == 409
    )
    resume = client.put(
        exam_path + "/pause", headers=profile, json={**pause, "paused": False}
    ).json()
    assert not resume["paused"] and resume["seconds_left"] == held.json()["seconds_left"]
    assert client.delete(exam_path, headers=parent).status_code == 403
    assert (
        client.post(exam_path + "/next?manual=true", headers=profile, json={"position": 0}).json()[
            "position"
        ]
        == 1
    )
    assert client.delete(exam_path, headers=profile).status_code == 204
    assert client.delete(exam_path, headers=profile).status_code == 204
    assert client.get(exam_path + "/audio/1", headers=profile).status_code == 404
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None
    restarted = client.post(
        base, headers=key(profile), json={"mode": "exam", "seconds_per_character": 5}
    ).json()
    assert restarted["position"] == 0 and restarted["pause_seconds"] == 5 * sum(
        character.isalnum() for character in words[0]
    )
    exam_path = f"{base}/{restarted['id']}"
    for index, word in enumerate(words):
        writing = 5 * sum(character.isalnum() for character in word)
        playback = restarted["repetitions"] * clip_seconds / 0.8
        provider.clock.instant += timedelta(seconds=writing + playback + 1)
        response = client.post(exam_path + "/next", headers=profile, json={"position": index})
        assert response.status_code == 200, response.text
        assert response.json()["word"] is None
        assert (
            client.post(
                exam_path + "/previous", headers=profile, json={"position": index + 1}
            ).status_code
            == 404
        )
    assert response.json()["finished"]
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"]
    edited = {
        field: value
        for field, value in task.items()
        if field
        not in {"id", "audio_ready", "audio_total", "audio_issues", "audio_clips", "reviewed"}
    }
    edited["title"] = "Reviewed weather vocabulary"
    edited["words"] = words[::-1]
    shared_audio = client.put(endpoint, headers=parent, json=edited)
    assert shared_audio.status_code == 200, shared_audio.text
    assert shared_audio.json()["audio_ready"] == 4 and shared_audio.json()["version"] == 2
    assert client.get(f"{endpoint}/audio/2/0/{other_voice}", headers=parent).content == second_clip
    assert client.get(parent_clip, headers=parent).status_code == 404
    assert not client.portal.call(prepare_audio, engine, speech, provider.clock)
    assert len(calls) == 7

    async def mark_old_recordings():
        async with engine.begin() as db:
            await db.execute(
                text("""
                    UPDATE dictation_audio SET punctuation_names=false
                    WHERE task_id=:task AND word=:word
                """),
                {"task": task["id"], "word": words[0]},
            )

    client.portal.call(mark_old_recordings)
    edited["version"] = 2
    refreshed = client.put(endpoint, headers=parent, json=edited)
    assert refreshed.status_code == 200, refreshed.text
    assert (refreshed.json()["version"], refreshed.json()["audio_ready"]) == (3, 2)
    assert client.put(endpoint, headers=parent, json=edited).json()["version"] == 3
    assert client.get(base, headers=profile).json()["words"] == words
    for _ in range(2):
        assert client.portal.call(prepare_audio, engine, speech, provider.clock)
    assert not client.portal.call(prepare_audio, engine, speech, provider.clock)
    assert set(calls[-2:]) == {
        (VOICES[voice][1], spoken_first),
        (VOICES[other_voice][1], spoken_first),
    }
    assert client.get(f"{endpoint}/audio/3/0/{other_voice}", headers=parent).content == second_clip


def test_mixed_exam_uses_typed_questions_private_keys_and_weighted_marks(world):
    client, provider, (uid, outsider_uid) = world
    parent = provider.credential(uid)
    contexts = []

    class Model:
        async def generate(self, context):
            contexts.append(context)
            return GeneratedSet.model_validate(
                {
                    "title": "Weather and reading",
                    "subject": "english",
                    "passages": [
                        {"id": "weather", "text": "Jules heard thunder and moved indoors."}
                    ],
                    "questions": [
                        {
                            "format": "fill_blank",
                            "prompt": "Ice is cold, and steam is ____.",
                            "answer": "hot",
                            "marks": 2,
                        },
                        {
                            "format": "single_choice",
                            "prompt": "Where did Jules go after hearing the thunder?",
                            "choices": ["Outside", "Inside", "To the roof"],
                            "correct_choice": 1,
                            "passage_id": "weather",
                            "section": {"title": "Reading", "instructions": "Read the passage."},
                            "marks": 3,
                        },
                    ],
                }
            )

    calls = []
    wave = BytesIO()
    with wave_open(wave, "wb") as wav:
        wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        wav.writeframes(b"\0\0" * 800)

    class Speech:
        async def synthesize(self, voice, word):
            calls.append((voice, word))
            return wave.getvalue()

    client.app.state.practice_draft_provider = Model()
    library = "/api/v1/tasks"
    request = {
        "prompt": "Use weather to practise vocabulary and reading in context.",
        "subject": "english",
        "grade": 4,
        "language": "en",
        "counts": {"dictation": 1, "fill_blank": 1, "single_choice": 1},
        "words": ["shelter"],
        "exam_minutes": 5,
    }
    bad = {**request, "counts": {"dictation": 1, "fill_blank": 2, "single_choice": 1}}
    assert client.post(library + "/draft", headers=key(parent), json=bad).status_code == 503
    assert client.get(library, headers=parent).json() == []
    result = client.post(library + "/draft", headers=key(parent), json=request)
    assert result.status_code == 200, result.text
    draft = result.json()
    assert contexts[-1].counts == {"fill_blank": 1, "single_choice": 1}
    assert contexts[-1].grade == 4 and "shelter" not in contexts[-1].prompt
    assert not draft["reviewed"] and draft["audio_total"] == 2
    engine = client.app.state.identity_service.engine
    assert not client.portal.call(prepare_audio, engine, Speech(), provider.clock)
    path = f"{library}/{draft['id']}"
    edited = {
        field: value
        for field, value in draft.items()
        if field
        not in {"id", "audio_ready", "audio_total", "audio_issues", "audio_clips", "reviewed"}
    }
    saved = client.put(path, headers=parent, json=edited)
    assert saved.status_code == 200, saved.text
    for _ in range(2):
        assert client.portal.call(prepare_audio, engine, Speech(), provider.clock)
    assert set(calls) == {("en", "shelter"), ("uk", "shelter")}
    child, root, profile, _, _ = enrolled_child(client, provider, parent, "Synthetic exam child")
    sibling, other_root, other_child, _, _ = enrolled_child(
        client, provider, parent, "Synthetic sibling"
    )
    preview_audio = f"{path}/audio/{draft['version']}/0/uk"
    assert client.get(preview_audio, headers=parent).content == wave.getvalue()
    assert client.get(preview_audio, headers=profile).status_code == 403
    assert client.get(preview_audio, headers=provider.credential(outsider_uid)).status_code == 404
    assigned = client.post(
        path + "/assignments",
        headers=parent,
        json={"version": draft["version"], "children": [child["id"]]},
    )
    assert assigned.status_code == 200, assigned.text
    paper = f"{root}/practice-sets/{assigned.json()[0]['practice_id']}"
    play = paper + "/next"
    tutor = root + "/tutor/lessons"
    homework = {"mode": "homework", "subject": "math", "question": "27 + 16 = ?"}
    chat = client.post(tutor, headers=key(profile), json=homework).json()
    turn = f"{tutor}/{chat['focus']['session_id']}/turns"
    first = client.post(play, headers=profile, json={"version": 1}).json()
    whole = client.post(
        paper + "/exam",
        headers=profile,
        json={
            "version": 1,
            "round": 1,
            "action": "paper",
        },
    ).json()["paper_questions"]
    assert [question["position"] for question in whole] == [1, 2, 3]
    assert whole[2]["section"] == {"title": "Reading", "instructions": "Read the passage."}
    assert (
        whole[2]["marks"] == 3
        and "shelter" not in str(whole)
        and "accepted_answer" not in str(whole)
    )
    for route, body in (
        (tutor, homework),
        (tutor, {"mode": "homework", "subject": "chinese", "character_lookup": True}),
        (root + "/homework", {"subject": "chinese", "goal": "understand"}),
        (turn, {"command": "ask", "text": "Can you help?", "expected_version": chat["version"]}),
    ):
        denied = client.post(route, headers=key(profile), json=body)
        assert denied.status_code == 409 and denied.json()["code"] == "EXAM_TUTOR_UNAVAILABLE"
    for route in (tutor + "/active", root + "/tutor/conversations", turn.removesuffix("/turns")):
        denied = client.get(route, headers=profile)
        assert denied.status_code == 409 and denied.json()["code"] == "EXAM_TUTOR_UNAVAILABLE"
    assert (
        client.post(
            other_root + "/tutor/lessons", headers=key(other_child), json=homework
        ).status_code
        == 200
    )
    flag = {"version": 1, "round": 1, "action": "flag", "position": 3}
    assert client.post(paper + "/exam", headers=profile, json=flag).json()["exam"]["flagged"] == [3]
    assert client.post(play, headers=profile, json={"version": 1}).json()["exam"]["flagged"] == [3]
    assert first["item"]["answer_format"] == "dictation"
    assert set(first["item"]["voices"]) == {"en", "uk"} and "shelter" not in str(first)
    exercise = first["exercise"]["id"]
    current = f"{root}/exercises/{exercise}"
    assert (
        client.get(f"{other_root}/exercises/{exercise}/audio/uk", headers=other_child).status_code
        == 404
    )
    assert client.get(current + "/audio/uk", headers=profile).content == wave.getvalue()
    assert client.get(current + "/solution", headers=profile).status_code == 404
    assert client.post(play, headers=profile, json={"version": 1, "position": 4}).status_code == 422
    at_end = client.post(play, headers=profile, json={"version": 1, "position": 3}).json()
    assert at_end["position"] == 3
    assert (
        at_end["item"]["subject"] == "english"
        and at_end["item"]["question_type"] == "single_choice"
    )
    assert not at_end["item"]["has_solution"]
    assert client.post(
        play, headers=other_child, json={"version": 1, "position": 1}
    ).status_code in (403, 404)
    for answer, fmt in [("shelter", "dictation"), ("HOT", "text"), ("1", "choice")]:
        question = client.post(play, headers=profile, json={"version": 1}).json()
        assert question["item"]["answer_format"] == fmt
        assert question["exam"]["max_marks"] == 6 and question["exam"]["marks"] is None
        current = f"{root}/exercises/{question['exercise']['id']}"
        if fmt == "choice":
            assert question["item"]["prompt"].startswith("Jules heard thunder")
        receipt = client.post(
            current + "/attempts", headers=key(profile), json={"response": answer}
        )
        assert receipt.status_code == 201, receipt.text
        assert receipt.json()["outcome"] == "unassessed"
        if fmt == "dictation":
            revisit = client.post(play, headers=profile, json={"version": 1, "position": 1}).json()
            assert revisit["exercise"]["submitted"] and revisit["exercise"]["id"] == exercise
            assert revisit["exercise"]["answer"]["response"] == "shelter"
            assert revisit["exercise"]["answer"]["outcome"] == "unassessed"
            assert revisit["completed"] == 1
            assert client.get(current + "/solution", headers=profile).status_code == 404
    assert not client.post(play, headers=profile, json={"version": 1}).json()["exam"]["finished"]
    submit = {"version": 1, "round": 1, "action": "submit"}
    final = client.post(paper + "/exam", headers=profile, json=submit).json()
    assert final["exam"]["finished"] and final["exam"]["marks"] == 6
    assert final["completed"] == 3
    review = client.post(play, headers=profile, json={"version": 1, "position": 2}).json()
    assert review["exercise"]["answer"]["outcome"] == "correct" and review["item"]["has_solution"]
    old_exercise = f"{root}/exercises/{review['exercise']['id']}"
    assert (
        client.post(
            turn,
            headers=key(profile),
            json={"command": "example", "expected_version": chat["version"]},
        ).status_code
        == 200
    )
    retake = {**submit, "action": "retake"}
    restarted = client.post(paper + "/exam", headers=profile, json=retake).json()
    assert restarted["exam"]["round"] == 2 and not restarted["exam"]["flagged"]
    assert not restarted["completed"] and restarted["exercise"]["id"] != first["exercise"]["id"]
    assert client.post(paper + "/exam", headers=profile, json=retake).json() == restarted
    assert client.get(old_exercise + "/solution", headers=profile).status_code == 404
    assert client.post(paper + "/exam", headers=profile, json=submit).status_code == 409
    final = client.post(paper + "/exam", headers=profile, json={**submit, "round": 2}).json()
    assert final["exam"]["finished"] and final["exam"]["marks"] == 0
    assert len(client.get(root + "/attempts", headers=profile).json()) == 3
    assert (
        client.post(paper + "/exam", headers=profile, json={**retake, "round": 2}).status_code
        == 200
    )
    current = client.post(play, headers=profile, json={"version": 1, "position": 2}).json()
    draft = f"{root}/exercises/{current['exercise']['id']}/answer-draft"
    assert client.put(draft, headers=profile, json={"response": "HOT"}).status_code == 204
    assert client.put(draft, headers=other_child, json={"response": "cold"}).status_code in (
        403,
        404,
    )
    assert len(client.get(root + "/attempts", headers=profile).json()) == 3
    reopened = client.post(play, headers=profile, json={"version": 1, "position": 2}).json()
    assert reopened["exercise"]["draft_response"] == "HOT"
    assert reopened["exam"]["answered"] == [2] and reopened["exam"]["marks"] is None
    provider.clock.instant += timedelta(minutes=6)
    assert client.put(draft, headers=profile, json={"response": "cold"}).status_code == 409
    assert client.post(tutor, headers=key(profile), json=homework).status_code == 200
    expired = client.post(play, headers=profile, json={"version": 1}).json()["exam"]
    assert expired["finished"] and expired["marks"] == 2 and expired["answered"] == [2]
    assert client.post(play, headers=profile, json={"version": 1}).json()["exam"] == expired


def reference_pdf():
    stream = BytesIO()
    writer = PdfWriter()
    for _ in range(2):
        writer.add_blank_page(width=144, height=144)
    writer.write(stream)
    return stream.getvalue()


def test_exercise_pdf_preview_renders_pages_without_text_and_is_parent_scoped(world):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    _, _, child, *_ = enrolled_child(client, identity, parent, "Synthetic file child")
    route = "/api/v1/tasks/draft/preview-pdf?page=2"

    def upload(auth, data, mime):
        return client.post(route, content=data, headers={**auth, "Content-Type": mime})

    pdf = reference_pdf()
    assert upload(child, pdf, "application/pdf").status_code == 403
    assert upload(parent, b"%PDF-invalid", "application/pdf").status_code == 422
    preview = upload(parent, pdf, "application/pdf")
    assert preview.status_code == 200, preview.text
    assert set(preview.json()) == {"image", "pages"} and preview.json()["pages"] == 2
    assert b64decode(preview.json()["image"]).startswith(b"\xff\xd8\xff")
    assert preview.headers["cache-control"] == "no-store"
    assert client.get("/api/v1/tasks", headers=parent).json() == []


@pytest.mark.parametrize("provider_name", ("openai", "gemini"))
def test_original_parent_references_reach_the_configured_gateway_with_the_prompt(
    world, monkeypatch, provider_name
):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    route = EvaluationRoute(
        "https://provider.example.invalid/v1beta"
        if provider_name == "gemini"
        else "https://provider.example.invalid/v1",
        "gemini-2.5-flash" if provider_name == "gemini" else "test-model",
        "fake-key",
        provider=provider_name,
    )
    client.app.state.practice_draft_provider = GatewayDraftProvider(route)
    path = "/api/v1/tasks/draft/with-attachments"
    image = BytesIO()
    Image.new("RGB", (4, 4), "white").save(image, "PNG")
    png, pdf = [b64encode(data).decode() for data in (image.getvalue(), reference_pdf())]
    subject_reference = "Adding lengths in metres"
    prompt = "Write an addition exercise using the attached worksheet."
    payload = dict(
        prompt=prompt,
        subject="math",
        grade=5,
        counts={"single_choice": 1},
        attachments=[
            {"mime": mime, "data": data}
            for mime, data in (
                ("image/png", png),
                ("application/pdf", pdf),
                ("text/plain", b64encode(subject_reference.encode()).decode()),
            )
        ],
        references_are_non_personal=True,
    )
    sent = []

    async def reply(request):
        wire = json.loads(request.content)
        sent.append(wire)
        document = json.dumps(wire)
        assert (
            png in document
            and pdf in document
            and subject_reference in document
            and prompt in document
        )
        assert "image/png" in document and "application/pdf" in document
        answer = json.dumps(
            {
                "title": "Measuring lengths",
                "subject": "math",
                "questions": [
                    {
                        "format": "single_choice",
                        "prompt": "A ribbon is 5 m. Add 7 m. How long is it now?",
                        "choices": ["12 m", "15 m", "18 m"],
                        "correct_choice": 0,
                    }
                ],
            }
        )
        if provider_name == "gemini":
            assert wire["contents"][0]["role"] == "user"
            assert wire["generationConfig"]["responseMimeType"] == "application/json"
            assert wire["systemInstruction"]["parts"][0]["text"]
            assert wire["contents"][0]["parts"][1:3] == [
                {"inlineData": {"mimeType": "image/png", "data": png}},
                {"inlineData": {"mimeType": "application/pdf", "data": pdf}},
            ]
            return httpx.Response(
                200,
                json={
                    "candidates": [
                        {
                            "finishReason": "STOP",
                            "content": {
                                "role": "model",
                                "parts": [{"text": answer}],
                            },
                        }
                    ],
                    "usageMetadata": {
                        "promptTokenCount": 2,
                        "candidatesTokenCount": 3,
                        "totalTokenCount": 5,
                    },
                },
            )
        assert [block["type"] for block in wire["messages"][1]["content"]] == [
            "text",
            "image_url",
            "file",
            "text",
        ]
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {
                            "role": "assistant",
                            "content": answer,
                        },
                    }
                ]
            },
        )

    monkeypatch.setattr(
        "app.practice_sets.provider.complete",
        partial(complete, transport=httpx.MockTransport(reply)),
    )
    headers = key(parent)
    assert (
        client.post(
            path, headers=headers, json={**payload, "references_are_non_personal": False}
        ).status_code
        == 422
    )

    result = client.post(path, headers=headers, json=payload)
    assert result.status_code == 200, (result.text, len(sent))
    assert client.post(path, headers=headers, json=payload).json() == result.json()
    assert len(sent) == 1 and result.json()["title"] == "Measuring lengths"
    assert (
        png not in result.text and pdf not in result.text and subject_reference not in result.text
    )


def test_attachment_draft_logs_why_successful_gateway_responses_cannot_make_a_draft(
    world, monkeypatch, caplog
):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    route = EvaluationRoute("https://provider.example.invalid/v1", "test-model", "fake-key")
    client.app.state.practice_draft_provider = GatewayDraftProvider(route)
    title = "Measuring lengths with ribbons"
    question = {
        "format": "single_choice",
        "prompt": "How long is a 9 m ribbon after joining it to a 3 m ribbon?",
        "choices": ["12 m", "14 m", "16 m"],
        "correct_choice": 0,
    }
    answer_echo = {**question, "prompt": "The joined ribbon is 12 m. How long is it?"}
    document = {"title": title, "questions": [question, answer_echo, {"format": "invalid"}]}
    partial_reply = "Synthetic provider content from a cut-short reply"
    invalid_json = "Synthetic provider content from a malformed reply"
    replies = {
        (False, 10): ("length", partial_reply),
        (False, 2): ("stop", json.dumps(document)),
        (True, 10): ("stop", invalid_json),
        (True, 1): ("stop", json.dumps({**document, "questions": [question]})),
    }

    def reply(request):
        parts = json.loads(request.content)["messages"][1]["content"]
        brief = json.loads(parts[0]["text"])
        finish, content = replies.pop((brief["replacement"], brief["counts"]["single_choice"]))
        return httpx.Response(
            200,
            json={
                "choices": [
                    {"finish_reason": finish, "message": {"role": "assistant", "content": content}}
                ]
            },
        )

    monkeypatch.setattr(
        "app.practice_sets.provider.complete",
        partial(complete, transport=httpx.MockTransport(reply)),
    )
    caplog.set_level(logging.INFO, logger="uvicorn.error.exercise_draft")
    prompt = "Write length exercises based on the reference."
    reference = "Synthetic ribbon worksheet Reference A."
    attachment = b64encode(reference.encode()).decode()
    response = client.post(
        "/api/v1/tasks/draft/with-attachments",
        headers=key(parent),
        json={
            "prompt": prompt,
            "subject": "math",
            "grade": 5,
            "counts": {"single_choice": 12},
            "attachments": [{"mime": "text/plain", "data": attachment}],
            "references_are_non_personal": True,
        },
    )
    assert response.status_code == 503 and response.json()["code"] == "PRACTICE_DRAFT_FAILED"
    assert not replies
    request_id = response.json()["request_id"]
    for event, fields in (
        ("started", "attachments={'text/plain': 1}"),
        ("model_failed", "call=1 stage=generate reason=token_limit http_status=200"),
        ("schema", "call=2 received=3 schema_rejected=1"),
        ("schema", "'unknown_format.format:literal_error': 1"),
        ("batch", "call=2 accepted={'single_choice': 1} rejected={'answer_revealed': 1}"),
        ("model_failed", "call=3 stage=repair reason=invalid_draft_json"),
        ("batch", "call=4 accepted={} rejected={'duplicate_question': 1}"),
        ("incomplete", "calls=4 missing={'single_choice': 11}"),
        ("failed", "stage=generation reason=invalid_draft"),
    ):
        assert any(
            message.startswith(f"exercise_draft_{event} request_id={request_id} ")
            and fields in message
            for message in caplog.messages
        ), caplog.text
    assert all(
        value not in caplog.text
        for value in (
            route.api_key,
            prompt,
            reference,
            attachment,
            title,
            question["prompt"],
            answer_echo["prompt"],
            "12 m",
            partial_reply,
            invalid_json,
        )
    )
    assert client.get("/api/v1/tasks", headers=parent).json() == []


def test_attachment_repairs_cover_all_missing_formats_after_two_batch_timeouts(world, monkeypatch):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    route = EvaluationRoute("https://provider.example.invalid/v1", "test-model", "fake-key")
    client.app.state.practice_draft_provider = GatewayDraftProvider(route)
    image = BytesIO()
    Image.new("RGB", (4, 4), "white").save(image, "PNG")
    encoded = b64encode(image.getvalue()).decode()
    requested = {"single_choice": 10, "numeric_answer": 10, "word_bank": 10}
    calls = []
    active = peak = 0

    async def model(_route, request, *, timeout):
        nonlocal active, peak
        instruction, user = request["messages"]
        brief, photo = user["content"]
        assert photo["image_url"]["url"] == f"data:image/png;base64,{encoded}"
        assert timeout == 50
        brief = json.loads(brief["text"])
        [(kind, count)] = brief["counts"].items()
        replacement = brief["replacement"]
        calls.append((kind, count, replacement))
        active += 1
        peak = max(peak, active)
        try:
            await asyncio.sleep(0)
            if not replacement and kind != "word_bank":
                raise EvaluationError("Synthetic read timeout", reason="timeout")
            if kind == "numeric_answer":
                assert "unitless string" in instruction["content"]
            start = 10 + len(brief["previous_questions"])
            questions = []
            for number in range(start, start + (count if replacement else 9)):
                item = {"format": kind}
                total = number + 7
                choices = [str(total), str(total + 1), str(total + 2)]
                if kind == "single_choice":
                    item.update(
                        prompt=f"A bag holds {number} balls. Add 7 balls. How many are in the bag?",
                        choices=choices,
                        correct_choice=0,
                    )
                elif kind == "word_bank":
                    item.update(
                        prompt=f"There are {number} red and 7 blue counters. There are ____ counters in all.",
                        choices=choices,
                        correct_choices=[0],
                    )
                else:
                    item.update(
                        prompt=f"A tank holds {number} litres. Add 7 litres. How many litres are in the tank?",
                        answer=total if count == 10 and number == start else str(total),
                    )
                questions.append(item)
            return json.dumps({"title": "Adding quantities", "questions": questions})
        finally:
            active -= 1

    monkeypatch.setattr("app.practice_sets.provider.complete", model)
    headers = key(parent)
    body = {
        "prompt": "Write maths exercises based on the reference.",
        "subject": "math",
        "grade": 5,
        "counts": requested,
        "attachments": [{"mime": "image/png", "data": encoded}],
        "references_are_non_personal": True,
    }
    path = "/api/v1/tasks/draft/with-attachments"
    response = client.post(path, headers=headers, json=body)
    assert response.status_code == 200, response.text
    assert Counter(q["format"] for q in response.json()["questions"]) == requested
    assert not response.json()["reviewed"]
    assert client.post(path, headers=headers, json=body).json() == response.json()
    assert calls == [
        ("single_choice", 10, False),
        ("numeric_answer", 10, False),
        ("word_bank", 10, False),
        ("single_choice", 10, True),
        ("numeric_answer", 10, True),
        ("word_bank", 1, True),
        ("numeric_answer", 1, True),
    ]
    assert peak == 2 and active == 0


@pytest.mark.parametrize("mime", ["application/pdf", "image/jpeg"])
def test_dictation_reads_original_files_and_merges_only_valid_words(world, monkeypatch, mime):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    alias = "Synthetic dictation pupil"
    _, _, child, *_ = enrolled_child(client, identity, parent, alias)
    route = EvaluationRoute("https://provider.example.invalid/v1", "test-model", "fake-key")
    client.app.state.practice_draft_provider = GatewayDraftProvider(route)
    sentences = [
        "On Monday, Mia planted beans in the garden.",
        "She couldn't wait to see them grow!",
    ]
    if mime == "image/jpeg":
        image = Image.new("RGB", (360, 120), "white")
        ImageDraw.Draw(image).multiline_text(
            (10, 10),
            "On Monday, Mia planted beans\nin the garden. She couldn't wait\nto see them grow!",
            fill="black",
        )
        buffer = BytesIO()
        image.save(buffer, "JPEG")
        original = buffer.getvalue()
    else:
        original = reference_pdf()
    encoded = b64encode(original).decode()
    payload = {
        "words": ["Apple", "Pear"],
        "attachments": [{"mime": mime, "data": encoded}],
        "references_are_non_personal": True,
    }
    path = "/api/v1/tasks/dictation/read-words"
    sent = []
    bilingual = False

    async def reply(request):
        wire = json.loads(request.content)
        system, message = wire["messages"]
        user = message["content"]
        sent.append(user)
        assert json.loads(user[0]["text"]) == {"languages": ["chinese", "english"]}
        inline = f"data:{mime};base64,{encoded}"
        if mime == "image/jpeg":
            assert user[1]["image_url"]["url"] == inline
            assert "join lines that belong to the same sentence" in system["content"]
            assert "one sentence per entry" in system["content"]
            assert "160 characters" in system["content"]
            assert "Include both Chinese and English" in system["content"]
            recognized = sentences
        else:
            assert user[1]["file"]["file_data"] == inline
            recognized = ["banana", "green apple"]
        assert "Pear" not in json.dumps(user)
        if bilingual:
            recognized = [*recognized, "雨傘"]
        answer = json.dumps({"words": ["apple", *recognized, alias, "word#"]})
        return httpx.Response(
            200,
            json={
                "choices": [
                    {"finish_reason": "stop", "message": {"role": "assistant", "content": answer}}
                ]
            },
        )

    monkeypatch.setattr(
        "app.tasks.dictation.complete", partial(complete, transport=httpx.MockTransport(reply))
    )
    assert client.post(path, headers=child, json=payload).status_code == 403
    private_text = b64encode(f"Child: {alias}".encode()).decode()
    private = client.post(
        path,
        headers=parent,
        json={**payload, "attachments": [{"mime": "text/plain", "data": private_text}]},
    )
    assert private.status_code == 422 and not sent
    invalid = client.post(path, headers=parent, json={**payload, "words": ["Apple", "word#"]})
    assert invalid.status_code == 422 and invalid.json()["code"] == "DICTATION_WORD_INVALID"
    assert not sent
    result = client.post(path, headers=parent, json=payload)
    assert result.status_code == 200, result.text
    expected = sentences if mime == "image/jpeg" else ["banana", "green apple"]
    assert result.json() == {"words": ["Apple", "Pear", *expected]}
    assert len(sent) == 1 and client.get("/api/v1/tasks", headers=parent).json() == []
    if mime == "image/jpeg":
        for words in (["晴天", "Cloud"], ["晴天 cloud"]):
            invalid = client.post(path, headers=parent, json={**payload, "words": words})
            assert (
                invalid.status_code == 422 and invalid.json()["code"] == "DICTATION_MIXED_LANGUAGE"
            )
        assert len(sent) == 1
        mixed = client.post(path, headers=parent, json={**payload, "words": ["晴天"]})
        assert mixed.status_code == 422 and mixed.json()["code"] == "DICTATION_MIXED_LANGUAGE"
        bilingual = True
        mixed = client.post(path, headers=parent, json={**payload, "words": []})
        assert mixed.status_code == 422 and mixed.json()["code"] == "DICTATION_MIXED_LANGUAGE"
        bilingual = False
        mismatch = client.post(
            path, headers=parent, json={**payload, "subject": "chinese", "words": []}
        )
        assert (
            mismatch.status_code == 422
            and mismatch.json()["code"] == "DICTATION_REFERENCE_LANGUAGE_MISMATCH"
        )


def test_open_answer_ai_suggestion_uses_configured_model_and_leaves_marks_to_the_parent(
    world, monkeypatch
):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, root, profile, *_ = enrolled_child(client, identity, parent, "Synthetic written child")
    model = AssessmentModel(
        EvaluationRoute("https://provider.example.invalid/v1", "test-model", "fake-key")
    )
    client.app.state.exercise_assessment_model = model
    seen = []

    async def judge(route, request, **kwargs):
        assert route == model.route
        fields = json.loads(request["messages"][1]["content"])
        assert set(fields) - {"rubric_marks"} == {
            "question",
            "expected",
            "variants",
            "rubric",
            "response",
        }
        seen.append(fields)
        if fields.get("rubric_marks") == [1, 2]:
            return json.dumps(
                {
                    "outcome": "partial",
                    "criteria": [
                        {"index": 1, "marks": 1, "feedback": "Names the signal."},
                        {
                            "index": 2,
                            "marks": 0,
                            "feedback": "Explain how it prevents an accident.",
                        },
                    ],
                }
            )
        return '{"outcome":"correct"}'

    monkeypatch.setattr("app.learning.assessment.complete", judge)
    questions = [
        ("short_answer", "Give one purpose of a bicycle helmet.", "It protects the head."),
        ("short_answer", "Give one purpose of a seat belt.", "It keeps a rider in place."),
        (
            "long_answer",
            "Explain how a lighthouse helps boats.",
            "Its light helps boats avoid dangerous rocks.",
        ),
    ]
    created = client.post(
        "/api/v1/tasks",
        headers=key(parent),
        json=dict(
            kind="practice",
            subject="english",
            title="Safety equipment",
            grade=5,
            questions=[
                dict(
                    format=kind,
                    prompt=prompt,
                    answer=answer,
                    **(
                        {
                            "rubric": [
                                "Names the signal.",
                                "Connects a signal with avoiding a hazard.",
                            ],
                            "marks": 3,
                            "rubric_marks": [1, 2],
                        }
                        if kind == "long_answer"
                        else {}
                    ),
                )
                for kind, prompt, answer in questions
            ],
        ),
    )
    assert created.status_code == 201, created.text
    task = created.json()
    assigned = client.post(
        f"/api/v1/tasks/{task['id']}/assignments",
        headers=parent,
        json={"version": task["version"], "children": [child["id"]]},
    )
    assert assigned.status_code == 200, assigned.text
    play = f"{root}/practice-sets/{assigned.json()[0]['practice_id']}/next"

    def submit(position, answer):
        question = client.post(
            play, headers=profile, json={"version": 1, "position": position}
        ).json()
        url = f"{root}/exercises/{question['exercise']['id']}/attempts"
        headers = key(profile)
        result = client.post(url, headers=headers, json={"response": answer})
        assert result.status_code == 201, result.text
        return result.json(), url, headers

    for position, answer in [
        (1, "It covers your skull in a crash."),
        (2, "So you do not fly forward."),
        (3, "It flashes to warn ships of rocks."),
    ]:
        result, url, headers = submit(position, answer)
        suggestion = "partial" if position == 3 else "correct"
        assert result["ai_suggestion"] == suggestion and result["outcome"] == "unassessed"
        assert "earned_marks" not in result
        if position == 3:
            assert [item["marks"] for item in result["ai_criteria"]] == [1, 0]
        assert client.post(url, headers=headers, json={"response": answer}).json() == result
        revisited = client.post(
            play, headers=profile, json={"version": 1, "position": position}
        ).json()
        assert revisited["exercise"]["answer"]["ai_suggestion"] == suggestion
    assert len(seen) == 3 and seen[-1]["rubric_marks"] == [1, 2]
    records = client.get(root + "/evidence", headers=parent).json()
    assert sum(row.get("ai_suggestion") == "correct" for row in records) == 2
    assert all(row["outcome"] == "unassessed" for row in records)
    written = next(record for record in records if record.get("ai_suggestion") == "partial")
    change = {
        "expected_revision": 0,
        "outcome": "partial",
        "reason": "Award a mark for the signal.",
    }
    path = f"/api/v1/attempts/{written['id']}/corrections"
    assert (
        client.post(path, headers=key(parent), json={**change, "earned_marks": 4}).status_code
        == 422
    )
    assert (
        client.post(path, headers=key(parent), json={**change, "earned_marks": 1.5}).json()[
            "earned_marks"
        ]
        == 1.5
    )


def test_multiblank_and_weighted_choice_award_partial_exam_marks(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    child, root, profile, *_ = enrolled_child(client, provider, parent, "Synthetic marking child")
    response = client.post(
        "/api/v1/tasks",
        headers=key(parent),
        json={
            "title": "Vocabulary",
            "kind": "practice",
            "subject": "english",
            "exam_minutes": 5,
            "questions": [
                {
                    "format": "fill_blank",
                    "prompt": "Grass is ____, and the sky is ____.",
                    "blank_answers": [["green"], ["blue", "azure"]],
                    "partial_credit": True,
                    "marks": 3,
                    "part_marks": [1, 2],
                },
                {
                    "format": "multiple_choice",
                    "prompt": "Which of these are fruits?",
                    "choices": ["Pear", "Carrot", "Apple"],
                    "correct_choices": [0, 2],
                    "partial_credit": True,
                    "marks": 3,
                },
            ],
        },
    )
    assert response.status_code == 201, response.text
    task = response.json()
    assigned = client.post(
        f"/api/v1/tasks/{task['id']}/assignments",
        headers=parent,
        json={"version": task["version"], "children": [child["id"]]},
    ).json()[0]
    paper = f"{root}/practice-sets/{assigned['practice_id']}"
    for position, answer in [(1, '["pink","azure"]'), (2, "0")]:
        question = client.post(paper + "/next", headers=profile, json={"version": 1}).json()
        assert question["position"] == position
        assert "azure" not in str(question)
        result = client.post(
            f"{root}/exercises/{question['exercise']['id']}/attempts",
            headers=key(profile),
            json={"response": answer},
        )
        assert result.status_code == 201, result.text
        assert result.json()["outcome"] == "unassessed" and "earned_marks" not in result.json()
    finished = client.post(
        paper + "/exam", headers=profile, json={"version": 1, "round": 1, "action": "submit"}
    ).json()
    assert finished["exam"]["marks"] == 3.5
    records = client.get(root + "/evidence", headers=parent).json()
    assert sorted(record["earned_marks"] for record in records) == [1.5, 2]
    assert all(record["outcome"] == "partial" for record in records)


def test_advanced_questions_render_and_grade_with_private_keys(world, monkeypatch):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, root, profile, *_ = enrolled_child(client, identity, parent, "Synthetic advanced child")
    triangle = {"paths": [[[2, 18], [10, 2], [18, 18], [2, 18]]]}
    square = {"paths": [[[3, 3], [17, 3], [17, 17], [3, 17], [3, 3]]]}
    questions = [
        (
            dict(
                format="table_completion",
                prompt="Complete the season table.",
                interaction={"table": [["Month", "Season"], ["July", "____"]]},
                blank_answers=[["summer"]],
            ),
            '["summer"]',
            "correct",
        ),
        (
            dict(
                format="multi_step",
                prompt="Solve the story in two steps.",
                interaction={"steps": ["Add the two amounts.", "Subtract the amount spent."]},
                blank_answers=[["9"], ["6"]],
            ),
            '["9","6"]',
            "correct",
        ),
        (
            dict(
                format="select_text",
                prompt="Select the adjective in these words.",
                choices=["bright", "jump", "tree"],
                correct_choices=[0],
            ),
            "0",
            "correct",
        ),
        (
            dict(
                format="label_diagram",
                prompt="Label the top and base of the figure.",
                interaction={"figures": [triangle], "hotspots": [[10, 2], [10, 18]]},
                choices=["1", "2"],
                targets=["Base", "Peak"],
                correct_choices=[1, 0],
            ),
            "t1,t0",
            "correct",
        ),
        (
            dict(
                format="image_choice",
                prompt="Which drawing has three corners?",
                choices=["A", "B"],
                correct_choice=0,
                interaction={"figures": [triangle, square]},
            ),
            "0",
            "correct",
        ),
        (
            dict(
                format="drawing",
                prompt="Make a drawing that shows symmetry.",
                answer="A balanced drawing",
                rubric=["Both halves mirror one another."],
            ),
            "00ff|f0",
            "unassessed",
        ),
        (
            dict(format="handwriting", prompt="Write one word that describes rain.", answer="wet"),
            "00ff|f0",
            "unassessed",
        ),
        (
            dict(
                format="graph_plotting",
                prompt="Plot a point where y is twice x and x is three.",
                plot_points=[[3, 6]],
                interaction={"grid": [8, 8]},
            ),
            "3,6",
            "correct",
        ),
        (
            dict(
                format="listening",
                prompt="Where did the child go before breakfast?",
                audio_script="Tom walked to the garden before breakfast.",
                choices=["Market", "Garden"],
                correct_choice=1,
            ),
            "1",
            "correct",
        ),
        (
            dict(format="read_aloud", prompt="The boat is on the lake."),
            "the boat is on the lake",
            "correct",
        ),
        (
            dict(
                format="spoken_answer",
                prompt="Describe a way to save water.",
                answer="Turn off the tap while brushing.",
                rubric=["Gives a practical action."],
            ),
            "I turn off the tap when I brush.",
            "unassessed",
        ),
    ]

    class Model:
        async def generate(self, context):
            return GeneratedSet.model_validate(
                {
                    "title": "Advanced practice",
                    "questions": [
                        question
                        for question, _, _ in questions
                        if question["format"] in context.counts
                    ],
                }
            )

    client.app.state.practice_draft_provider = Model()
    made = client.post(
        "/api/v1/tasks/draft",
        headers=key(parent),
        json={
            "prompt": "Practise using visual and written evidence.",
            "subject": "other",
            "grade": 5,
            "counts": {question["format"]: 1 for question, _, _ in questions},
        },
    )
    assert made.status_code == 200, made.text
    task = made.json()
    assert not task["reviewed"]
    body = {
        name: value
        for name, value in task.items()
        if name
        not in {"id", "reviewed", "audio_ready", "audio_total", "audio_clips", "audio_issues"}
    }
    saved = client.put(f"/api/v1/tasks/{task['id']}", headers=parent, json=body)
    assert saved.status_code == 200, saved.text
    task = saved.json()
    assert task["audio_total"] == 2
    stream = BytesIO()
    with wave_open(stream, "wb") as wav:
        wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        wav.writeframes(b"\0\0" * 800)

    class Speech:
        async def synthesize(self, voice, word):
            assert "before breakfast" in word
            return stream.getvalue()

    for _ in range(2):
        assert client.portal.call(
            prepare_audio, client.app.state.identity_service.engine, Speech(), identity.clock
        )
    monkeypatch.setenv("MATERIAL_OCR_MODELS", "synthetic")
    monkeypatch.setattr("app.learning.ink_recognition.recognize", lambda response: ("wet", 0.95))
    assigned = client.post(
        f"/api/v1/tasks/{task['id']}/assignments",
        headers=parent,
        json={"version": task["version"], "children": [child["id"]]},
    )
    assert assigned.status_code == 200, assigned.text
    play = f"{root}/practice-sets/{assigned.json()[0]['practice_id']}/next"
    expected_answers = {
        question["format"]: (answer, outcome) for question, answer, outcome in questions
    }
    for index, expected in enumerate(task["questions"], 1):
        answer, outcome = expected_answers[expected["format"]]
        opened = client.post(play, headers=profile, json={"version": 1, "position": index})
        assert opened.status_code == 200, opened.text
        item = opened.json()["item"]
        assert item["question_type"] == expected["format"]
        for name in (
            "answer",
            "audio_script",
            "blank_answers",
            "plot_points",
            "correct_choices",
            "correct_choice",
        ):
            assert name not in item
        exercise = f"{root}/exercises/{opened.json()['exercise']['id']}"
        if expected["format"] == "listening":
            assert item["answer_format"] == "choice" and set(item["voices"]) == {"en", "uk"}
            assert client.get(exercise + "/audio/en", headers=profile).content == stream.getvalue()
        result = client.post(
            exercise + "/attempts", headers=key(profile), json={"response": answer}
        )
        assert result.status_code == 201, result.text
        assert result.json()["outcome"] == outcome
        if expected["format"] == "handwriting":
            assert result.json()["recognition_text"] == "wet"
    reviewed = client.get(root + "/evidence?limit=20", headers=parent).json()
    assert len(reviewed) == 11 and any(entry.get("recognition_text") == "wet" for entry in reviewed)


@pytest.mark.parametrize("counts", [{}, None])
def test_exercise_draft_requires_format_counts(world, monkeypatch, counts):
    client, identity, (uid, _) = world

    async def complete(*args, **kwargs):
        pytest.fail("Invalid requests must stop before calling the model.")

    monkeypatch.setattr("app.practice_sets.provider.complete", complete)
    client.app.state.practice_draft_provider = GatewayDraftProvider(
        EvaluationRoute("https://models.example.test/v1", "example", "synthetic-key")
    )
    body = {"prompt": "Practise following directions.", "subject": "other", "grade": 4}
    if counts is not None:
        body["counts"] = counts
    response = client.post(
        "/api/v1/tasks/draft",
        headers=key(identity.credential(uid)),
        json=body,
    )
    assert response.status_code == 422, response.text
    assert response.json()["code"] == "INVALID_REQUEST"


def test_exercise_prompt_and_repair_keep_requested_questions(world, monkeypatch):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    calls = []

    async def complete(route, request, *, timeout):
        system, user = [message["content"] for message in request["messages"]]
        brief = json.loads(user)
        calls.append(brief)
        assert "山" in system and "Verify the counts, indices and keys" in system
        assert "single_choice:" in system and "ordering:" not in system
        assert "exact counts" in system
        if brief["replacement"]:
            assert brief["repair_checks"] == ["answer_revealed"]
        assert "渡輪" not in user
        questions = [
            {
                "format": "single_choice",
                "prompt": stem,
                "choices": choices,
                "correct_choice": 0,
            }
            for stem, choices in (
                [("哪個字適合填入『我們去爬____。』？", ["山", "河", "海"])]
                if brief["replacement"]
                else [
                    ("哪個字是「山」？", ["山", "河", "海"]),
                    ("哪個字適合填入『夜空中的____』？", ["月", "木", "石"]),
                ]
            )
        ]
        return json.dumps(
            {"title": "字詞運用", "subject": "chinese", "language": "zh-HK", "questions": questions}
        )

    monkeypatch.setattr("app.practice_sets.provider.complete", complete)
    client.app.state.practice_draft_provider = GatewayDraftProvider(
        EvaluationRoute("https://models.example.test/v1", "example", "synthetic-key")
    )
    body = {
        "prompt": "用句子練習常見字詞。",
        "grade": 4,
        "subject": "chinese",
        "language": "zh-HK",
        "counts": {"single_choice": 2, "dictation": 1},
        "words": ["渡輪"],
    }
    authorization = key(parent)
    response = client.post("/api/v1/tasks/draft", headers=authorization, json=body)
    assert response.status_code == 200, response.text
    draft = response.json()
    assert len(draft["questions"]) == 3 and not draft["reviewed"]
    assert [call["counts"] for call in calls] == [{"single_choice": 2}, {"single_choice": 1}]
    assert calls[-1]["previous_questions"] == ["哪個字適合填入『夜空中的____』？"]
    assert all("哪個字是" not in (item["prompt"] or "") for item in draft["questions"])
    assert client.post("/api/v1/tasks/draft", headers=authorization, json=body).json() == draft
    assert len(calls) == 2
    drafts = {draft["id"]}
    for _ in range(6):
        response = client.post("/api/v1/tasks/draft", headers=key(parent), json=body)
        assert response.status_code == 200, response.text
        drafts.add(response.json()["id"])
    assert len(drafts) == 7


def test_ai_distribution_builds_and_assigns_a_fifty_question_paper(world):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, root, profile, *_ = enrolled_child(client, identity, parent, "Example child")
    contexts = []

    class Model:
        async def plan_counts(self, context, minima, total):
            assert context.subject == "science" and context.language == "zh-Hans"
            assert (minima, total) == ({"numeric_answer": 1, "fill_blank": 1}, 50)
            return {"numeric_answer": 41, "fill_blank": 9}

        async def generate(self, context):
            contexts.append(context.counts)
            start = len(context.previous_questions) + 100
            questions = []
            for format, count in context.counts.items():
                for step in range(count):
                    number = start + step
                    prompt = f"实验中记录了 {number} 次，增加两次后记录了多少次？"
                    if format == "fill_blank":
                        prompt = f"实验中记录了 {number} 次，增加两次后记录了 ____ 次。"
                    questions.append(
                        {
                            "format": format,
                            "prompt": prompt,
                            "answer": str(number + 2),
                        }
                    )
            return GeneratedSet.model_validate(
                {
                    "title": "实验记录",
                    "subject": "science",
                    "language": "zh-Hans",
                    "questions": questions,
                }
            )

    client.app.state.practice_draft_provider = Model()
    library = "/api/v1/tasks"
    response = client.post(
        library + "/draft",
        headers=key(parent),
        json={
            "prompt": "根据实验记录练习数值运算。",
            "subject": "science",
            "language": "zh-Hans",
            "grade": 5,
            "difficulty": "medium",
            "exam_minutes": 15,
            "counts": {"numeric_answer": 1, "fill_blank": 1},
            "question_count": 50,
        },
    )
    assert response.status_code == 200, response.text
    draft = response.json()
    assert len(contexts) == 5 and all(sum(batch.values()) == 10 for batch in contexts)
    path = f"{library}/{draft['id']}"
    review = {
        k: v
        for k, v in draft.items()
        if k not in {"id", "audio_ready", "audio_total", "audio_issues", "audio_clips", "reviewed"}
    }
    saved = client.put(path, headers=parent, json=review)
    assert saved.status_code == 200, saved.text
    assignment = client.post(
        path + "/assignments",
        headers=parent,
        json={"version": saved.json()["version"], "children": [child["id"]]},
    )
    assert assignment.status_code == 200, assignment.text
    practice = assignment.json()[0]["practice_id"]
    first = client.post(
        f"{root}/practice-sets/{practice}/next", headers=profile, json={"version": 1}
    ).json()
    assert first["total"] == 50 and first["item"]["language"] == "zh-Hans"


def test_practice_feedback_replays_only_for_the_submitted_assignment(world):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, root, profile, *_ = enrolled_child(client, identity, parent, "Example child")
    library = "/api/v1/tasks"
    created = client.post(
        library,
        headers=key(parent),
        json={
            "kind": "practice",
            "title": "Animal groups",
            "subject": "english",
            "grade": 5,
            "questions": [
                {
                    "format": "classification",
                    "prompt": "Group the animals.",
                    "choices": ["Finch", "Cat", "Crow"],
                    "targets": ["Bird", "Mammal"],
                    "correct_choices": [0, 1, 0],
                    "hint": "Think about how each animal moves.",
                    "more_hints": ["Look for animals with feathers."],
                    "explanation": "Finches and crows are birds.",
                }
            ],
        },
    )
    assert created.status_code == 201, created.text
    task = created.json()
    assigned = client.post(
        f"{library}/{task['id']}/assignments",
        headers=parent,
        json={"version": task["version"], "children": [child["id"]]},
    )
    assert assigned.status_code == 200, assigned.text
    assignment = assigned.json()[0]
    play = f"{root}/practice-sets/{assignment['practice_id']}/next"
    position = {"version": 1, "position": 1}
    opened = client.post(play, headers=profile, json=position).json()
    assert "feedback" not in str(opened) and "Finches and crows" not in str(opened)
    attempt = f"{root}/exercises/{opened['exercise']['id']}/attempts"
    hint = attempt.removesuffix("/attempts") + "/hint"
    assert client.post(hint, headers=key(profile)).json()["has_more"] is True
    assert client.post(hint + "?level=2", headers=key(profile)).json() == {
        "text": "Look for animals with feathers."
    }
    assert client.post(hint + "?level=3", headers=key(profile)).status_code == 404
    headers, response = key(profile), {"response": "t0,t0,t0"}
    graded = client.post(attempt, headers=headers, json=response).json()
    assert graded["outcome"] == "incorrect"
    assert graded["attempt_kind"] == "assisted"
    assert graded["feedback"] == {
        "correct_response": "t0,t1,t0",
        "explanation": "Finches and crows are birds.",
    }
    assert client.post(attempt, headers=headers, json=response).json() == graded
    restored = client.post(play, headers=profile, json=position).json()
    assert restored["exercise"]["answer"]["response"] == response["response"]
    assert restored["exercise"]["answer"]["feedback"] == graded["feedback"]
    assert restored["completed"] == 1
    parent_evidence = client.get(root + "/evidence", headers=parent).json()[0]
    assert parent_evidence["question_type"] == "classification"
    assert parent_evidence["feedback"] == graded["feedback"]
    assert client.get(root + "/evidence", headers=profile).status_code == 403
    removed = client.delete(
        f"{library}/{task['id']}/assignments/{assignment['id']}", headers=parent
    )
    assert removed.status_code == 204, removed.text
    assert client.post(play, headers=profile, json=position).status_code == 404
    assert "feedback" not in client.post(attempt, headers=headers, json=response).json()


def test_indexed_exercises_and_written_marking_keep_private_keys(world, monkeypatch):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, root, profile, *_ = enrolled_child(client, identity, parent, "Example child")
    types = [
        ("multiple_choice", "Select the birds.", ["Wren", "Shark", "Owl"], [], [0, 2], "2,0"),
        (
            "ordering",
            "Order the events of the day.",
            ["Go to bed", "Wake up", "Eat lunch"],
            [],
            [1, 2, 0],
            "1,2,0",
        ),
        (
            "matching",
            "Match each animal to a movement.",
            ["Fish", "Horse"],
            ["Gallop", "Swim"],
            [1, 0],
            "t1,t0",
        ),
        (
            "classification",
            "Group each animal by type.",
            ["Finch", "Cat", "Crow"],
            ["Bird", "Mammal"],
            [0, 1, 0],
            "t0,t1,t0",
        ),
        ("word_bank", "A seal can ____. A deer can ____.", ["graze", "swim"], [], [1, 0], "1,0"),
    ]
    questions = [
        {
            "format": format,
            "prompt": prompt,
            "choices": choices,
            "targets": targets,
            "correct_choices": indices,
        }
        for format, prompt, choices, targets, indices, _ in types
    ] + [
        {
            "format": "long_answer",
            "prompt": "Explain how to look after a pet.",
            "answer": "Give it fresh water and keep its home clean.",
            "marks": 3,
            "rubric": ["Names two appropriate ways to care for it."],
            "hint": "Think about its daily needs.",
        }
    ]
    library = "/api/v1/tasks"
    created = client.post(
        library,
        headers=key(parent),
        json={
            "kind": "practice",
            "title": "Animal activities",
            "subject": "english",
            "questions": questions,
            "grade": 5,
            "exam_minutes": 15,
        },
    )
    assert created.status_code == 201, created.text
    task = created.json()
    assignment = client.post(
        f"{library}/{task['id']}/assignments",
        headers=parent,
        json={"version": task["version"], "children": [child["id"]]},
    )
    assert assignment.status_code == 200, assignment.text
    play = f"{root}/practice-sets/{assignment.json()[0]['practice_id']}/next"
    model = AssessmentModel(
        EvaluationRoute("https://provider.example.invalid/v1", "test-model", "fake-key")
    )
    client.app.state.exercise_assessment_model = model

    async def judge(*args, **kwargs):
        return '{"outcome":"partial"}'

    monkeypatch.setattr("app.learning.assessment.complete", judge)

    position = {"version": 1, "position": len(questions)}
    written_question = client.post(play, headers=profile, json=position).json()
    assert written_question["item"]["answer_format"] == "long_answer"
    exercise = f"{root}/exercises/{written_question['exercise']['id']}"
    attempt = client.post(
        exercise + "/attempts",
        headers=key(profile),
        json={"response": "I would clean its home and feed it daily."},
    )
    assert attempt.status_code == 201 and "ai_suggestion" not in attempt.json()
    revisited = client.post(play, headers=profile, json=position).json()
    assert "ai_suggestion" not in revisited["exercise"]["answer"]
    assert "ai_suggestion" not in client.get(root + "/attempts", headers=profile).json()[0]
    for format, *_, answer in types:
        question = client.post(play, headers=profile, json={"version": 1}).json()
        assert question["item"]["answer_format"] == format
        assert "accepted_answer" not in str(question) and "correct_choices" not in str(question)
        assert question["exam"]["marks"] is None
        exercise = f"{root}/exercises/{question['exercise']['id']}"
        assert client.post(exercise + "/hint", headers=key(profile)).status_code == 404
        if format == "matching":
            assert (
                client.post(
                    exercise + "/attempts", headers=key(profile), json={"response": "t0,t0"}
                ).status_code
                == 422
            )
        attempt = client.post(
            exercise + "/attempts", headers=key(profile), json={"response": answer}
        )
        assert attempt.status_code == 201, attempt.text
        assert "feedback" not in attempt.json()
        if format == "classification":
            active = client.post(play, headers=profile, json={"version": 1, "position": 4}).json()
            assert "feedback" not in active["exercise"]["answer"]
    final = client.post(
        play.removesuffix("/next") + "/exam",
        headers=profile,
        json={"version": 1, "round": 1, "action": "submit"},
    ).json()["exam"]
    assert final["finished"] and final["marks"] == 5 and final["pending_marks"] == 3
    classification = client.post(play, headers=profile, json={"version": 1, "position": 4}).json()
    assert classification["exercise"]["answer"]["feedback"]["correct_response"] == "t0,t1,t0"
    revisited = client.post(play, headers=profile, json=position).json()
    assert revisited["exercise"]["answer"]["ai_suggestion"] == "partial"
    records = client.get(root + "/evidence", headers=parent).json()
    matching = next(row for row in records if row["answer_format"] == "matching")
    assert matching["answer_label"] == "Fish → Swim\nHorse → Gallop"
    written = next(row for row in records if row["answer_format"] == "long_answer")
    assert (
        written["outcome"] == "unassessed"
        and written["ai_suggestion"] == "partial"
        and questions[-1]["rubric"][0] in written["solution_steps"]
    )
    corrected = client.post(
        f"/api/v1/attempts/{written['id']}/corrections",
        headers=key(parent),
        json={
            "expected_revision": 0,
            "outcome": "correct",
            "reason": "Meets both care criteria.",
        },
    )
    assert corrected.status_code == 200, corrected.text
    final = client.post(play, headers=profile, json={"version": 1}).json()["exam"]
    assert final["marks"] == 8 and final["pending_marks"] == 0
