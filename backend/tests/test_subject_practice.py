from collections import Counter
from io import BytesIO
from wave import open as open_wave

from subject_fixtures import bank as subject_bank
from test_identity import key
from test_learning import paired, start

from app.learning.grading import evaluate

CARDS = subject_bank.cards


def test_script_variants_and_homophones_are_item_specific():
    assert evaluate("short_text", "晴天", "睛天", "chinese_exact:1")[0] == "incorrect"
    assert evaluate("short_text", "臺階", "台階", "chinese_exact:1")[0] == "incorrect"
    assert evaluate("short_text", "臺階", "台階", "chinese_exact:1", ("台階",))[0] == "correct"
    assert evaluate("short_text", "臺階", "台阶", "chinese_exact:1", ("台階",))[0] == "incorrect"
    assert evaluate("short_text", "bright", "Bright", "english_exact:1")[0] == "correct"
    assert evaluate("short_text", "bright", "brite", "english_exact:1")[0] == "incorrect"


def next_item(client, auth, child, subject, language="en"):
    response = client.get(
        f"/api/v1/children/{child}/practice/{subject}?language={language}", headers=auth
    )
    assert response.status_code == 200, response.text
    card = response.json()["item"]
    if card:
        assert not {"steps", "accepted_answer", "variants", "audio", "transcript"} & card.keys()
    return card


def answer(client, exercise, auth, response, mode="typed", headers=None):
    result = client.post(
        f"{exercise}/attempts",
        headers=headers or key(auth),
        json={"response": response, "response_mode": mode},
    )
    assert result.status_code == 201, result.text
    return result.json()


def test_chinese_recognition_dictation_scope_and_exact_variants(world):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, auth, device = paired(client, identity, parent, "Cloud Sample")
    sibling, sibling_auth, _ = paired(client, identity, parent, "River Sample")
    root = f"/api/v1/children/{child}"
    assert client.get(f"{root}/practice/dictation", headers=sibling_auth).status_code == 404
    assert client.get(f"{root}/practice/dictation", headers=parent).status_code == 403
    recognition = next_item(client, auth, child, "chinese")
    assert {option["label"] for option in recognition["choices"]} == {"晴", "睛", "清", "情"}
    exercise, _ = start(client, child, auth, recognition)
    assert answer(client, exercise, auth, "1")["outcome"] == "incorrect"
    assert next_item(client, auth, child, "chinese")["subject"] == "chinese"

    card = next_item(client, auth, child, "dictation")
    assert card["voices"] == ["cmn", "yue"] and not card["has_hint"] and not card["choices"]
    assert "晴天" not in card["prompt"]
    exercise, opened = start(client, child, auth, card)
    assert client.get(f"{exercise}/solution", headers=auth).status_code == 404
    assert client.post(f"{exercise}/hint", headers=key(auth)).status_code == 404
    assert client.get(f"{exercise}/audio/en", headers=auth).status_code == 404
    assert client.get(f"{exercise}/audio/cmn", headers=sibling_auth).status_code == 404
    sibling_url = f"/api/v1/children/{sibling}/exercises/{opened['id']}/audio/cmn"
    assert client.get(sibling_url, headers=sibling_auth).status_code == 404
    audio = {}
    for voice in card["voices"]:
        clip = client.get(f"{exercise}/audio/{voice}", headers=auth)
        assert clip.status_code == 200
        assert clip.headers["cache-control"] == "no-store"
        assert clip.headers["content-type"] == "audio/wav"
        audio[voice] = clip.content
        with open_wave(BytesIO(clip.content)) as wave:
            assert 0.3 < wave.getnframes() / wave.getframerate() < 10
    assert audio["cmn"] != audio["yue"]
    request = key(auth)
    review = answer(client, exercise, auth, "written_on_paper", "paper", request)
    assert review["outcome"] == "unassessed" and review["review_status"] == "needs_review"
    assert answer(client, exercise, auth, "written_on_paper", "paper", request) == review
    assert client.get(f"{exercise}/solution", headers=auth).json()["steps"][0] == "晴天"

    card = next_item(client, auth, child, "dictation")
    exercise, _ = start(client, child, auth, card)
    written = answer(client, exercise, auth, "台階")
    assert written["outcome"] == "correct" and written["checker_version"] == "chinese_exact:1"
    report = client.get(f"{root}/progress/activity", headers=parent).json()["subjects"]
    assert report == [{"subject": "chinese", "answers": 3, "correct": 1, "independent": 2}]
    assert client.delete(f"/api/v1/devices/{device}", headers=key(parent)).status_code == 204
    assert client.get(f"{exercise}/audio/yue", headers=auth).status_code == 401


def test_english_and_science_decks_record_only_verified_evidence(world):
    client, identity, (uid, _) = world
    parent = identity.credential(uid)
    child, auth, _ = paired(client, identity, parent, "Book Sample")
    observed = Counter()
    for item in (card for card in CARDS if card.deck in ("english", "science")):
        public = next_item(client, auth, child, item.deck, language="zh-HK")
        observed[item.deck] += 1
        if item.deck == "english":
            assert public["prompt"] == item.prompt
        if item.prompt_zh:
            assert public["prompt"] == item.prompt_zh
        exercise, _ = start(client, child, auth, public)
        assert client.get(f"{exercise}/solution", headers=auth).status_code == 404
        if item.code == "vocabulary":
            assert client.post(f"{exercise}/hint?language=zh-HK", headers=key(auth)).json() == {
                "text": item.hint_zh
            }
            result = answer(client, exercise, auth, item.answer)
            assert result["outcome"] == "correct" and result["attempt_kind"] == "assisted"
        elif item.code == "listening":
            result = answer(client, exercise, auth, "audio_unavailable", "audio_skip")
            assert result["outcome"] == "unassessed"
            assert client.get(f"{exercise}/solution", headers=auth).status_code == 404
        else:
            if item.audio:
                assert client.get(f"{exercise}/audio/en", headers=auth).content.startswith(b"RIFF")
            result = answer(client, exercise, auth, item.answer or "A synthetic response.")
            assert result["outcome"] == ("correct" if item.answer else "unassessed")
    for deck, count in observed.items():
        end = client.get(f"/api/v1/children/{child}/practice/{deck}", headers=auth).json()
        assert end == {"item": None, "completed": count, "total": count}
    report = {
        row["subject"]: row
        for row in client.get(f"/api/v1/children/{child}/progress/activity", headers=parent).json()[
            "subjects"
        ]
    }
    assert report["science"] == {
        "subject": "science",
        "answers": 3,
        "independent": 2,
        "correct": 2,
    }
