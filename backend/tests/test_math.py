import re
from dataclasses import asdict
from fractions import Fraction
from hashlib import sha256
from json import dumps
from random import Random

import pytest
from math_fixtures import BANDS, ROUNDS, bank, generate
from test_identity import key
from test_learning import paired, start, submit

from app.learning.grading import evaluate


def test_seeded_generation_and_exact_arithmetic():
    random = Random(396)
    seen = list(bank())
    assert seen == list(bank())
    published = [(band, position, seed, asdict(item)) for band, position, seed, item in seen]
    assert sha256(dumps(published, sort_keys=True).encode()).hexdigest() == (
        "96901c9a06a5750326dc6e9805d7e2c9f69952daa6605bcf67a6f17d8cadfdb1"
    )
    assert len(seen) == len({(band, p.en.prompt) for band, _, _, p in seen})
    assert len(seen) == ROUNDS * sum(map(len, BANDS))
    for band, skills in enumerate(BANDS, 1):
        for _ in range(150):
            for skill in skills:
                seed = random.randrange(1_000_000)
                problem = generate(band, skill, seed)
                assert problem == generate(band, skill, seed)
                assert len(problem.en.hint) <= 250 and len(problem.zh.hint) <= 250
                a, *rest = re.findall(r"[0-9]+(?:\.[0-9]+)?", problem.en.prompt)
                if skill == "place_value":
                    digit, number = int(a), int(rest[0])
                    assert digit == number // 10**band
                    choices = dict(problem.choices)
                    assert len(set(choices.values())) == 4
                    assert int(choices[problem.answer]) == digit * 10**band
                    continue
                if problem.format == "fraction":
                    expected = Fraction(int(a), int(rest[0])) + Fraction(int(rest[1]), int(rest[2]))
                elif problem.format == "quantity":
                    assert Fraction(problem.answer.split()[0]) == 100 * Fraction(a)
                    continue
                else:
                    left, right = Fraction(a), Fraction(rest[0])
                    expected = {
                        "addition": left + right,
                        "add": left + right,
                        "subtraction": left - right,
                        "multiplication": left * right,
                        "division": left / right,
                    }[problem.operation]
                assert Fraction(problem.answer) == expected


@pytest.mark.parametrize(
    ("fmt", "expected", "raw", "correct"),
    [
        ("number", "0.3", "0.300", True),
        ("number", "0.3", "0.300000000001", False),
        ("number", "15", "12 + 3", False),
        ("number", "2", "2e0", False),
        ("number", "2", "²", False),
        ("fraction", "3/4", "6 / 8", True),
        ("fraction", "3/4", "０．７５", True),
        ("fraction", "3/4", "3/0", False),
        ("fraction", "3/4", "3/4/1", False),
        ("fraction", "3/4", "9" * 80 + "/12", False),
        ("quantity", "160 cm", "160", True),
        ("quantity", "160 cm", "160 厘米", True),
        ("quantity", "160 cm", "160.0 CM", True),
        ("quantity", "160 cm", "160 m", False),
        ("quantity", "160 cm", "1.6 m", False),
        ("quantity", "160 cm", "160 kg", False),
    ],
)
def test_bounded_answer_formats(fmt, expected, raw, correct):
    outcome, status = evaluate("number", expected, raw, f"math:{fmt}:1")
    assert (outcome, status) == ("correct" if correct else "incorrect", "verified")


def test_scoped_math_practice_records_and_post_attempt_steps(world):
    client, provider, (uid, other_uid) = world
    parent, outsider = provider.credential(uid), provider.credential(other_uid)
    child, auth, device = paired(client, provider, parent, "Paper Kite")
    sibling, sibling_auth, _ = paired(client, provider, parent, "Cloud Kite")
    path = f"/api/v1/children/{child}/math/practice"
    assert client.get(path).status_code == 401
    assert client.get(path, headers=parent).status_code == 403
    assert client.get(path, headers=outsider).status_code == 403
    assert client.get(path, headers=sibling_auth).status_code == 404
    assert client.get(path, headers=auth, params={"language": "invalid"}).status_code == 422
    report = client.get(path, headers=auth).json()
    item = report["item"]
    problem = next(problem for band, pos, _, problem in bank() if band == 2 and pos == 1)
    assert report["completed"] == 0 and report["total"] == 24
    assert item["prompt"] == problem.en.prompt and item["answer_format"] == "number"
    assert not {"accepted_answer", "hint", "steps", "seed"} & item.keys()
    translated = client.get(f"{path}?language=zh-HK", headers=auth).json()["item"]
    assert translated["id"] == item["id"] and translated["prompt"] == problem.zh.prompt

    exercise, opened = start(client, child, auth, item)
    assert start(client, child, auth, item)[1] == opened
    assert client.get(f"{exercise}/solution", headers=auth).status_code == 404
    assert client.post(f"{exercise}/hint?language=zh-HK", headers=key(auth)).json() == {
        "text": problem.zh.hint
    }
    assert client.get(f"{exercise}/solution", headers=auth).status_code == 404
    request = key(auth)
    result = submit(client, exercise, request, problem.answer).json()
    assert (result["outcome"], result["attempt_kind"]) == ("correct", "assisted")
    assert submit(client, exercise, request, problem.answer).json() == result
    assert client.get(f"{exercise}/solution?language=zh-HK", headers=auth).json() == {
        "steps": list(problem.zh.steps)
    }
    assert client.get(f"{exercise}/solution", headers=sibling_auth).status_code == 404
    assert client.get(f"{exercise}/solution", headers=parent).status_code == 403
    assert (
        client.get(
            f"/api/v1/children/{sibling}/exercises/{opened['id']}/solution", headers=sibling_auth
        ).status_code
        == 404
    )
    next_item = client.get(path, headers=auth).json()
    assert next_item["completed"] == 1 and next_item["item"]["id"] != item["id"]
    assert (
        client.get(f"/api/v1/children/{child}/progress/activity", headers=parent).json()[
            "subjects"
        ][0]["correct"]
        == 0
    )
    assert client.delete(f"/api/v1/devices/{device}", headers=key(parent)).status_code == 204
    assert client.get(path, headers=auth).status_code == 401


def test_math_cannot_open_another_grade_and_bank_finishes(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    beginner, auth, _ = paired(client, provider, parent, "Grade 1", grade=1)
    older, older_auth, _ = paired(client, provider, parent, "Grade 6", grade=6)
    path = f"/api/v1/children/{beginner}/math/practice"
    older_item = client.get(f"/api/v1/children/{older}/math/practice", headers=older_auth).json()[
        "item"
    ]
    assert (
        client.post(
            f"/api/v1/children/{beginner}/exercises",
            headers=key(auth),
            json={"item_version_id": older_item["id"]},
        ).status_code
        == 404
    )
    beginner_bank = [problem for band, _, _, problem in bank() if band == 1]
    for completed, problem in enumerate(beginner_bank):
        result = client.get(path, headers=auth).json()
        assert result["completed"] == completed and result["item"]["prompt"] == problem.en.prompt
        exercise, _ = start(client, beginner, auth, result["item"])
        answer = submit(client, exercise, key(auth), problem.answer).json()
        assert answer["outcome"] == "correct" and answer["fresh"] is True
    assert client.get(path, headers=auth).json() == {
        "item": None,
        "position": None,
        "completed": len(beginner_bank),
        "total": len(beginner_bank),
    }
