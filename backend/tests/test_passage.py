from base64 import b64encode
from datetime import timedelta
from io import BytesIO
from types import SimpleNamespace
from wave import open as wave_open

from sqlalchemy import create_engine, text
from test_english import family, turn
from test_identity import key

from app.learning import english
from app.settings import Settings
from app.tasks import audio, contracts, dictation
from app.tasks import english as rounds

CHUNKS = ["Mia painted", "a boat.", "Mia painted", "a boat.", "She didn't stop."]
SOURCE = "Mia painted a boat. Mia painted a boat.\n\nShe didn't stop."
SCRIPT = dict(text=SOURCE, targets=["painted", "boat"], repetitions=3, punctuation=False)
TASK = dict(kind="dictation", words=CHUNKS, voice="uk", script=SCRIPT)


def test_previous_reviews_only_this_round_and_preserves_draft(world):
    client, parent, root, profile, assign = family(world)
    url = assign(**TASK) + "/english"
    first = turn(client, profile, url, "open", practice_stage="passage")
    checked = turn(client, profile, url, "submit", first, response="Mia paint")
    fixed = turn(client, profile, url, "revise", checked, response=CHUNKS[0])
    second = turn(client, profile, url, "next", fixed)
    turn(client, profile, url, "pause", second, response="a bo")
    other = turn(client, profile, url, "open", practice_stage="word")
    turn(client, profile, url, "submit", other, response="test")
    current = turn(client, profile, url, "open", practice_stage="passage")
    replay = url + "/" + first["prompt_id"] + "/audio"
    assert client.post(replay, headers=key(profile)).status_code == 409
    previous = turn(client, profile, url, "previous", current, review_position=1)
    assert previous["prompt_id"] == first["prompt_id"] and previous["audio"]
    assert previous["original"] == "Mia paint" and previous["revised"] == CHUNKS[0]
    assert (
        client.post(url + "/" + other["prompt_id"] + "/audio", headers=key(profile)).status_code
        == 409
    )
    headers = key(profile)
    for _ in range(2):
        assert client.post(replay, headers=headers).status_code == 200
    for position in (2, 3):
        body = dict(
            action="previous",
            review_position=position,
            prompt_id=current["prompt_id"],
            revision=current["revision"],
        )
        assert client.post(url, headers=key(profile), json=body).status_code == 409
    resumed = turn(client, profile, url, "open", practice_stage="passage")
    assert resumed["draft"] == "a bo" and resumed["revision"] == current["revision"]
    third = turn(client, profile, url, "skip", resumed)
    assert client.post(replay, headers=key(profile)).status_code == 409
    skipped = turn(client, profile, url, "previous", third, review_position=2)
    assert skipped["target"] is None and skipped["audio"]
    history = client.get(root + "/english", headers=parent).json()
    assert len(history) == 2
    assert {r["prompt_id"]: r["plays"] for r in history} == {
        first["prompt_id"]: 1,
        other["prompt_id"]: 0,
    }


def test_preview_speaks_only_validated_parent_text_without_saving(world):
    client, parent, root, profile, _ = family(world)
    path = "/api/v1/tasks/dictation/preview-audio"
    body = dict(word="A boat.", voice="uk", punctuation=True)
    calls = []

    async def speak(voice, word):
        calls.append((voice, word))
        buffer = BytesIO()
        with wave_open(buffer, "wb") as wav:
            wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
            wav.writeframes(bytes(320))
        return buffer.getvalue()

    assert client.post(path, headers=parent, json=body).is_error
    client.app.state.review_speech = SimpleNamespace(synthesize=speak)
    assert client.post(path, headers=profile, json=body).is_error
    for word in ("Synthetic listener", "A 紙", "a" * 161):
        assert client.post(path, headers=parent, json={**body, "word": word}).is_error
    response = client.post(path, headers=parent, json=body)
    assert response.content.startswith(b"RIFF") and "no-store" in response.headers["cache-control"]
    assert client.post(
        path, headers=parent, json={**body, "voice": "en", "punctuation": False}
    ).is_success
    assert calls == [("uk", audio.speak_punctuation("uk", "A boat.")), ("en", "A boat.")]
    assert not client.get(root + "/english", headers=parent).json()


def test_scan_keeps_numbering_and_flags_without_recording_evidence(world, monkeypatch):
    client, parent, root, profile, _ = family(world)
    client.app.state.practice_draft_provider = SimpleNamespace(route=object())
    path = "/api/v1/tasks/dictation/read-words"
    body = dict(
        paper_rows=4,
        words=[],
        references_are_non_personal=True,
        attachments=[dict(mime="image/png", data=b64encode(b"\x89PNG\r\n\x1a\nfixture").decode())],
    )
    reply = '{"rows":[{"number":4,"status":"crossed_out","response":"bote."},{"number":1,"status":"observed","response":"bote."},{"number":3,"status":"unclear"}]}'

    async def complete(route, request, timeout):
        assert "crossed_out" in request["messages"][0]["content"]
        assert "Synthetic listener" not in str(request)
        return reply

    monkeypatch.setattr(dictation, "complete", complete)
    assert client.post(path, headers=profile, json=body).is_error
    result = client.post(path, headers=parent, json=body)
    rows = result.json()["rows"]
    assert [r["number"] for r in rows] == [4, 1, 3]
    assert rows[0]["response"] == rows[1]["response"] == "bote."
    assert rows[0]["status"] == "crossed_out" and rows[2]["response"] is None
    valid = reply
    for replacement in ('"number":1', '"number":5'):
        reply = valid.replace('"number":4', replacement)
        assert client.post(path, headers=parent, json=body).is_error
    reply = '{"rows":[{"number":2,"status":"observed","response":"Synthetic listener"}]}'
    assert client.post(path, headers=parent, json=body).is_error
    assert not client.get(root + "/english", headers=parent).json()


def test_shuffled_paper_practice_and_exam_keep_audio_and_marking_in_run_order(world, monkeypatch):
    client, parent, root, profile, assign = family(world)
    path = assign(**TASK)
    base = path + "/dictation"
    monkeypatch.setattr(dictation, "sample", lambda items, count: list(reversed(items)))
    with create_engine(Settings.from_environment().database_url()).begin() as db:
        db.execute(
            text(
                "UPDATE dictation_audio SET wav=:wav WHERE position=4 AND task_id=(SELECT task_id FROM task_assignments WHERE id=:a)"
            ),
            dict(wav=b"z" * 128, a=path.split("/")[-1]),
        )
    practice = dict(mode="practice", random_order=True, positions=[0, 4])
    headers = key(profile)
    first = client.post(base, headers=headers, json=practice).json()
    assert client.post(base, headers=headers, json=practice).json() == first
    run = base + "/" + first["id"]
    assert client.get(run + "/reveal/0", headers=profile).json()["word"] == CHUNKS[4]
    assert client.get(run + "/audio/0", headers=profile).content == b"z" * 128
    for i in range(2):
        assert client.post(run + "/next", headers=profile, json=dict(position=i)).status_code == 200
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None
    exam = client.post(base, headers=key(profile), json=dict(mode="exam", random_order=True)).json()
    assert exam["word"] is None and exam["total"] == len(CHUNKS)
    monkeypatch.setattr(dictation, "sample", lambda *_: None)
    restart = client.post(base, headers=key(profile), json=dict(mode="exam")).json()
    run = base + "/" + restart["id"]
    assert client.get(run + "/audio/0", headers=profile).content == b"z" * 128
    assert client.get(run + "/reveal/0", headers=profile).status_code == 404
    for i in range(len(CHUNKS)):
        world[1].clock.instant += timedelta(minutes=1)
        assert client.post(run + "/next", headers=profile, json=dict(position=i)).status_code == 200
    [saved] = client.get(root + "/tasks", headers=parent).json()
    assert saved["completed_at"] and saved["paper_chunks"] == CHUNKS[::-1]
    assert "painted" not in client.get(root + "/tasks", headers=profile).text
    paper = dict(
        assignment_id=saved["id"],
        confirmed=True,
        rows=[dict(target=w, status="observed", response=w) for w in CHUNKS[::-1]],
    )
    assert client.post(root + "/english/paper", headers=key(parent), json=paper).status_code == 204
    records = client.get(root + "/english", headers=parent).json()
    assert [r["judgement"]["words"][0]["chunk"] for r in records] == list(range(5))


def test_random_typed_practice_keeps_order_on_resume_and_separates_ordered_work(world, monkeypatch):
    client, _, root, profile, assign = family(world)
    path = assign(**TASK)
    url = path + "/english"
    monkeypatch.setattr(dictation, "sample", lambda items, count: list(reversed(items)))
    first = turn(client, profile, url, "open", practice_stage="sentence", random_order=True)
    assert first["total"] == 2
    result = turn(client, profile, url, "submit", first, response=CHUNKS[-1])
    assert result["status"] == "correct"
    current = turn(client, profile, url, "open", practice_stage="passage", random_order=True)
    turn(client, profile, url, "pause", current, response="She")
    ordered = turn(client, profile, url, "open", practice_stage="passage")
    assert ordered["draft"] is None and ordered["prompt_id"] != current["prompt_id"]
    turn(client, profile, url, "skip", ordered)
    current = turn(client, profile, url, "open", practice_stage="passage", random_order=True)
    assert current["draft"] == "She"
    for word in CHUNKS[::-1]:
        result = turn(client, profile, url, "submit", current, response=word)
        assert result["status"] == "correct"
        current = turn(client, profile, url, "next", result)
    assert current["stage"] == "done"
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"]


def test_sentence_splits_hide_duplicate_drills_but_only_passage_keeps_repeats():
    def readings(chunks):
        spec = contracts.TaskInput(
            title="Story",
            subject="english",
            kind="dictation",
            words=chunks,
            script=dict(text=" ".join(chunks), start="sentence"),
        )
        return [
            [item["target"] for item in english.plan(spec, stage)]
            for stage in dictation.passage_stages(spec)
        ]

    sentences = ["Mia painted a boat.", "She didn't stop."]
    assert readings(sentences) == [sentences, sentences]
    assert readings(sentences * 2) == [sentences, sentences * 2]
    assert readings(CHUNKS) == [["Mia painted", "a boat.", "She didn't stop."], sentences, CHUNKS]


def test_duplicate_phrase_start_and_unfinished_drill_are_reachable_as_sentences(world, monkeypatch):
    client, _, root, profile, assign = family(world)
    sentences = ["Mia painted a boat.", "She didn't stop."]
    path = assign(
        kind="dictation",
        words=sentences,
        script=dict(text=" ".join(sentences), start="phrase"),
    )
    url = path + "/english"
    with monkeypatch.context() as legacy:
        legacy.setattr(dictation, "passage_stages", lambda _: ["phrase", "sentence", "passage"])
        ready = turn(client, profile, url, "open", practice_stage="phrase")
        turn(client, profile, url, "pause", ready, response="Mia")
    setup = client.get(path + "/dictation", headers=profile).json()
    assert setup["stages"] == ["sentence", "passage"] and setup["passage"]["start"] == "sentence"
    resumed = turn(client, profile, url, "open", practice_stage="sentence")
    assert resumed["draft"] == "Mia" and resumed["prompt_id"] == ready["prompt_id"]
    for _ in sentences:
        answer = turn(client, profile, url, "unknown", resumed)
        resumed = turn(client, profile, url, "next", answer)
    assert resumed["stage"] == "done"
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None
    assert turn(client, profile, url, "open", practice_stage="phrase")["context"] == "sentence"


def test_cloze_keeps_legacy_order_and_unicode_source_positions():
    source = "She didn’t stop.\r\n\r\nShe didn’t stop."
    spec = contracts.TaskInput(
        title="Story",
        subject="english",
        kind="dictation",
        words=["She didn’t stop."] * 2,
        script=dict(text=source, targets=["stop", "didn't", "She"]),
    )
    assert [i["target"] for i in english.plan(spec, "cloze", legacy=True)] == spec.script.targets
    pair, last = english.plan(spec, "cloze")
    assert pair["prompt"] == "___ ___ stop." and last["prompt"] == "She didn’t ___."
    assert [g["status"] for g in english.mark(pair, "She\ndidn’t")["gaps"]] == ["correct"] * 2
    assert [g["status"] for g in english.mark(pair, None)["gaps"]] == ["unknown"] * 2
    second = english.plan(spec, "passage")[1]["tokens"][1]
    assert second["paragraph"] == 1 and source[second["start"] : second["end"]] == "didn’t"


def test_mark_passage():
    item = dict(target="Mia painted a boat after lunch.", context="passage", modality="spelling")
    for response, kind in (
        ("Mia painted boat after lunch.", "omitted"),
        ("Mia painted a a boat after lunch.", "duplicated"),
        ("Mia painted a big boat after lunch.", "inserted"),
        ("Mia painted a boat lunch after.", "transposed"),
        ("Mia painted a bote after lunch.", "substituted"),
    ):
        grade = english.mark(item, response)
        assert [edit["kind"] for edit in grade["edits"]] == [kind]
        assert grade["status"] == "miss"
    grade = english.mark(item, "mia painted a boat after lunch")
    assert not grade["capitals"] and not grade["punctuation"] and not grade["edits"]


def test_passage_attachments_keep_repeats_for_review(world, monkeypatch):
    client, parent, *_ = family(world)
    client.app.state.practice_draft_provider = SimpleNamespace(route=object())

    async def complete(route, request, timeout):
        assert "repetition" in request["messages"][0]["content"]
        return '{"words":["A boat.","A boat.","A [?] bird."]}'

    monkeypatch.setattr(dictation, "complete", complete)
    response = client.post(
        "/api/v1/tasks/dictation/read-words",
        headers=parent,
        json=dict(
            passage=True,
            words=[],
            references_are_non_personal=True,
            attachments=[dict(mime="text/plain", data=b64encode(b"A boat.").decode())],
        ),
    )
    assert response.json() == {"words": ["A boat.", "A boat.", "A [?] bird."]}


def test_long_drill_keeps_the_next_batch_linked_to_its_source(world):
    client, _, root, profile, assign = family(world)
    targets = ["word" + chr(97 + i // 26) + chr(97 + i % 26) for i in range(51)]
    chunks = [" ".join(targets[i : i + 10]) for i in range(0, len(targets), 10)]
    path = assign(
        kind="dictation", words=chunks, script=dict(text="\n".join(chunks), targets=targets)
    )
    url = path + "/english"
    current = turn(client, profile, url, "open", practice_stage="word")
    assert current["batches"] == 2 and current["batch"] == 1 and current["total"] == 50
    for _ in range(50):
        current = turn(client, profile, url, "skip", current)
    assert current["batch"] == 2 and current["position"] == current["total"] == 1
    turn(client, profile, url, "pause", current, response="wo")
    resumed = turn(client, profile, url, "open", practice_stage="word")
    assert resumed["draft"] == "wo" and resumed["batch"] == 2
    checked = turn(client, profile, url, "submit", resumed, response=targets[-1])
    assert checked["status"] == "correct"
    assert turn(client, profile, url, "next", checked)["stage"] == "done"
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None


def test_quick_check_samples_once_per_round_and_uses_the_whole_result(world, monkeypatch):
    client, _, _, profile, assign = family(world)
    targets = "one two three four five six seven eight nine ten eleven twelve".split()
    source = " ".join(targets) + " extra."
    path = assign(kind="dictation", words=[source], script=dict(text=source, targets=targets))
    url = path + "/english"
    orders = [list(range(11, 1, -1)), list(range(10))]

    def draw(population, k):
        assert list(population) == list(range(12)) and k == 10
        return orders.pop(0)

    monkeypatch.setattr(rounds, "sample", draw)
    current = turn(client, profile, url, "open", practice_stage="checkup")
    assert current["total"] == 10 and current["target"] is None
    for position, target in enumerate(reversed(targets[2:]), 1):
        if position == 4:
            turn(client, profile, url, "pause", current, response="ni")
            current = turn(client, profile, url, "open", practice_stage="checkup")
            assert current["draft"] == "ni"
        assert current["position"] == position
        clip = url + "/" + current["prompt_id"] + "/audio"
        assert client.post(clip, headers=key(profile)).status_code == 200
        result = turn(
            client, profile, url, "submit", current, response=target if position <= 8 else "x"
        )
        assert result["target"] == target
        if position < 10:
            assert result["suggested"] is None
        current = turn(client, profile, url, "next", result)
    assert current["stage"] == "done" and current["suggested"] == "sentence"
    again = turn(client, profile, url, "open", practice_stage="checkup")
    assert turn(client, profile, url, "unknown", again)["target"] == "one"
    assert not orders


def test_missing_letters_keeps_the_typed_answer_and_accepts_the_gap_or_word(world):
    client, parent, root, profile, assign = family(world)
    source = "My sister painted a boat."
    path = assign(
        kind="dictation",
        words=[source],
        script=dict(text=source, targets=["sister", "painted", "boat"]),
    )
    url = path + "/english"
    first = turn(client, profile, url, "open", practice_stage="letters")
    assert first["prompt"] == "s_ster" and first["target"] is None
    correct = turn(client, profile, url, "submit", first, response="i")
    assert correct["status"] == "correct" and correct["original"] == "i"
    assert correct["target"] == "sister" and correct["highlight"] == [1]
    second = turn(client, profile, url, "next", correct)
    miss = turn(client, profile, url, "submit", second, response="ei")
    assert miss["status"] == "miss" and miss["highlight"] == [1]
    fixed = turn(client, profile, url, "revise", miss, response="AI")
    assert fixed["status"] == "correct" and fixed["original"] == "ei"
    third = turn(client, profile, url, "next", fixed)
    assert turn(client, profile, url, "submit", third, response="boat")["status"] == "correct"
    records = client.get(root + "/english", headers=parent).json()
    assert records[-1]["original"] == "i" and records[-1]["status"] == "correct"
    assert not any(record["independent"] for record in records)


def test_passage_stages_resume_and_exam(world, monkeypatch):
    client, parent, root, profile, assign = family(world)
    path = assign(**TASK)
    url = path + "/english"
    setup = client.get(path + "/dictation", headers=profile).json()
    assert setup["words"] == CHUNKS and setup["passage"]["repetitions"] == 3
    assert "phrase" in setup["stages"]
    assert "targets" not in setup["passage"]
    assert "painted" not in client.get(root + "/tasks", headers=profile).text
    monkeypatch.setattr(rounds, "sample", lambda population, k: list(population)[:k])
    first = turn(client, profile, url, "open", practice_stage="checkup")
    assert first["audio"] and "painted" not in str(first)
    for target in SCRIPT["targets"]:
        clip = url + "/" + first["prompt_id"] + "/audio"
        assert (
            client.post(clip, params={"readings": 3, "rate": 0.8}, headers=key(profile)).status_code
            == 200
        )
        result = turn(client, profile, url, "submit", first, response=target)
        first = turn(client, profile, url, "next", result)
    assert first["stage"] == "done" and first["suggested"] == "phrase"
    assert client.get(root + "/tasks", headers=profile).json()[0]["completed_at"] is None
    for stage in setup["stages"][1:]:
        ready = turn(client, profile, url, "open", practice_stage=stage)
        assert ready["context"] == stage and ready["target"] is None
        assert ready["audio"] == (stage != "cloze")
        if stage == "choice":
            assert "painted" in ready["choices"]
        elif stage == "cloze":
            assert ready["prompt"] == "Mia ___ a ___."
            assert ready["gaps"] == 2 and ready["gap_results"] == []
            turn(client, profile, url, "pause", ready, response="painted a\nboat")
            ready = turn(client, profile, url, "open", practice_stage=stage)
            assert ready["draft"] == "painted a\nboat"
            result = turn(client, profile, url, "submit", ready, response=ready["draft"])
            assert result["status"] == "miss" and result["target"] == "painted\nboat"
            assert result["gap_results"] == ["miss", "correct"]
            fixed = turn(client, profile, url, "revise", result, response="painted\nboat")
            assert fixed["gap_results"] == ["correct", "correct"]
            [cloze, *_] = client.get(root + "/english", headers=parent).json()
            assert [(t["word"], t["status"]) for t in cloze["judgement"]["words"]] == [
                ("painted", "miss"),
                ("boat", "correct"),
            ]
        elif stage == "letters":
            assert ready["prompt"] == "p__nted"
            turn(client, profile, url, "pause", ready, response="pa")
    assert turn(client, profile, url, "open", practice_stage="letters")["draft"] == "pa"
    first = turn(client, profile, url, "open", practice_stage="sentence")
    turn(client, profile, url, "submit", first, response="Mia painted boat.")
    records = client.get(root + "/english", headers=parent).json()
    assert records[0]["judgement"]["edits"][0]["expected"] == "a"
    assert all(not r["independent"] for r in records)
    assert records[-1]["plays"] == 1 and records[-1]["readings"] == 3
    exam = client.post(path + "/dictation", headers=key(profile), json={"mode": "exam"})
    assert exam.status_code == 200 and "painted" not in exam.text
    assert exam.json()["repetitions"] == 3
    assert client.get(path + "/dictation", headers=profile).json() == dict(
        words=[], total=5, exam_active=True
    )
    blocked = client.post(
        url, headers=key(profile), json=dict(action="open", practice_stage="cloze")
    )
    assert blocked.json()["code"] == "EXAM_IN_PROGRESS"


def test_word_recall_and_optional_comparisons_resume_in_place(world):
    client, parent, root, profile, assign = family(world)
    path = assign(**TASK)
    url = path + "/english"
    setup = client.get(path + "/dictation?include_words=false", headers=profile).json()
    assert not setup["words"] and setup["total"] == 5

    def answer(current, response):
        clip = url + "/" + current["prompt_id"] + "/audio"
        assert client.post(clip, headers=key(profile)).status_code == 200
        return turn(client, profile, url, "submit", current, response=response)

    answer(turn(client, profile, url, "open", practice_stage="word"), "painted")
    current = turn(client, profile, url, "open", practice_stage="sentence")
    missed = answer(current, "Mia paynted a boat.")
    assert missed["compare"] and not missed["suggested"]
    history = client.get(root + "/english", headers=parent).json()
    sentence, isolated = history
    assert isolated["independent"] and isolated["word"]["attempts"] == 1
    mia, painted, _, boat = sentence["judgement"]["words"]
    assert mia["independent"] and not painted["independent"] and boat["independent"]
    assert painted["target_id"] == isolated["target_id"] and painted["counts"]["practice"] == 1
    assert painted["start"] == 4 and painted["status"] == "miss"
    phrase = turn(client, profile, url, "compare", missed)
    assert phrase["context"] == "phrase" and "painted" not in str(phrase)
    exported = client.get(root + "/privacy/export", headers=parent).json()["records"]["english"]
    assert "Can you spell" not in str(exported)
    turn(client, profile, url, "pause", phrase, response="Mia")
    resumed = turn(client, profile, url, "open", practice_stage="sentence")
    assert resumed["draft"] == "Mia" and resumed["total"] == 4
    fresh = turn(client, profile, url, "next", answer(resumed, "Mia painted"))
    assert fresh["context"] == "sentence" and fresh["prompt"] == "Can you spell ___?"
    assert "painted" not in str(fresh)
    back = turn(client, profile, url, "next", answer(fresh, "Can you spell painted?"))
    assert back["position"] == back["total"] == 4 and not back["comparison"]
    assert answer(back, CHUNKS[-1])["status"] == "correct"
    history = client.get(root + "/english", headers=parent).json()
    assert not any(r["independent"] for r in history[1:3])
    assert history[0]["judgement"]["words"][1]["paragraph"] == 1
    assert history[0]["judgement"]["words"][1]["word"] == "didn't"
    assert history[1]["judgement"]["words"][0]["status"] == "correct"


def test_revealing_one_chunk_does_not_expose_unseen_vocabulary(world):
    client, parent, root, profile, assign = family(world)
    path = assign(**TASK)
    base = path + "/dictation"
    run = client.post(base, headers=key(profile), json=dict(mode="practice")).json()
    assert (
        client.get(base + "/" + run["id"] + "/reveal/0", headers=profile).json()["word"]
        == CHUNKS[0]
    )
    url = path + "/english"
    current = turn(client, profile, url, "open", practice_stage="word")
    for word in SCRIPT["targets"]:
        assert (
            client.post(
                url + "/" + current["prompt_id"] + "/audio", headers=key(profile)
            ).status_code
            == 200
        )
        checked = turn(client, profile, url, "submit", current, response=word)
        current = turn(client, profile, url, "next", checked)
    boat, painted = client.get(root + "/english", headers=parent).json()
    assert "seen" in painted["support"] and boat["independent"]


def test_passage_repeats_remain_one_attempt_across_midnight(world):
    client, _, root, profile, assign = family(world)
    _, provider, (uid, _) = world
    path = assign(**TASK)
    url = path + "/english"
    current = turn(client, profile, url, "open", practice_stage="passage")
    for i, target in enumerate(CHUNKS):
        if i == 2:
            provider.clock.instant += timedelta(days=1)
            profile = provider.exchange(
                client.post(root + "/workspace", headers=key(provider.credential(uid))).json()
            )
        clip = url + "/" + current["prompt_id"] + "/audio"
        assert client.post(clip, headers=key(profile)).status_code == 200
        checked = turn(client, profile, url, "submit", current, response=target)
        assert checked["status"] == "correct" and not checked["audio"]
        assert client.post(clip, headers=key(profile)).status_code == 409
        current = turn(client, profile, url, "next", checked)
    history = client.get(root + "/english", headers=provider.credential(uid)).json()
    attempts = [r for r in history if r["target"] == "Mia painted"]
    assert len(attempts) == 2 and attempts[0]["word"]["attempts"] == 1
    assert not attempts[0]["independent"] and attempts[1]["independent"]
    later, first = [r["judgement"]["words"][1] for r in attempts]
    assert first["start"] != later["start"] and later["sentence"] == 1
    assert later["target_id"] == first["target_id"] and first["counts"]["attempts"] == 1


def test_passage_paper_scope_and_replay(world):
    client, parent, root, profile, assign = family(world)
    path = assign(**TASK)
    other = family(world)[3]
    assert client.get(path + "/dictation", headers=other).status_code in (403, 404)
    url = path + "/english"
    current = turn(client, profile, url, "open", practice_stage="word")
    clip = url + "/" + current["prompt_id"] + "/audio"
    for _ in range(2):
        headers = key(profile)
        for _ in range(2):
            assert (
                client.post(clip, headers=headers, params=dict(rate=0.6, readings=2)).status_code
                == 200
            )
    turn(client, profile, url, "submit", current, response="painted")
    [record] = client.get(root + "/english", headers=parent).json()
    assert record["plays"] == 2 and record["readings"] == 2 and "replay" in record["support"]
    assert not record["independent"]
    assign(
        kind="practice",
        exam_minutes=5,
        questions=[
            dict(
                format="single_choice",
                prompt="Pick a colour.",
                choices=["Red", "Boat", "Book"],
                correct_choice=0,
            )
        ],
    )
    exam = next(
        task for task in client.get(root + "/tasks", headers=profile).json() if task["exam_minutes"]
    )
    assert (
        client.post(
            root + "/practice-sets/" + exam["practice_id"] + "/next",
            headers=profile,
            json=dict(version=1),
        ).status_code
        == 200
    )
    assert client.get(path + "/dictation", headers=profile).json()["code"] == "EXAM_IN_PROGRESS"
    assert client.post(clip, headers=key(profile)).json()["code"] == "EXAM_IN_PROGRESS"


def test_versioned_passage_cache_and_parent_reading(world):
    client, parent, root, profile, assign = family(world)
    path = assign(**TASK)
    [assignment] = client.get(root + "/tasks", headers=profile).json()
    task = assignment["task_id"]
    body = dict(**TASK, title="Revised", version=1, subject="english")
    url = "/api/v1/tasks/" + task
    assert client.put(url, headers=parent, json={**body, "words": CHUNKS[1:]}).status_code == 422
    assert client.put(url, headers=parent, json={**body, "script": None}).status_code == 422
    body["script"] = {**SCRIPT, "text": SOURCE.replace("stop", "sing")}
    body["words"] = [*CHUNKS[:-1], "She didn't sing."]
    saved = client.put(url, headers=parent, json=body).json()
    assert saved["version"] == 2 and saved["audio_ready"] == saved["audio_total"] - 2
    assert client.get(path + "/dictation", headers=profile).json()["words"] == CHUNKS
    with create_engine(Settings.from_environment().database_url()).begin() as db:
        assert not db.scalar(
            text("SELECT bool_or(punctuation_names) FROM dictation_audio WHERE task_id=:task"),
            dict(task=task),
        )
    engine = client.app.state.identity_service.engine
    clock = world[1].clock
    broken = True

    async def speak(voice, word):
        assert word == "She didn't sing."
        if broken:
            return b""
        buffer = BytesIO()
        with wave_open(buffer, "wb") as wav:
            wav.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
            wav.writeframes(bytes(320))
        return buffer.getvalue()

    def prepare():
        for _ in range(2):
            assert client.portal.call(
                audio.run_one, engine, SimpleNamespace(synthesize=speak), clock
            )

    prepare()
    broken = False
    retried = client.post(url + "/audio/2/retry", headers=parent).json()
    assert retried["audio_ready"] == saved["audio_ready"] and not retried["audio_issues"]
    prepare()
    manual = (
        assign(kind="practice", english_pack="spelling", words=CHUNKS, script=SCRIPT) + "/english"
    )
    current = turn(client, profile, manual, "open")
    for chunk in CHUNKS:
        assert current["manual"] and not current["audio"]
        marked = turn(client, profile, manual, "submit", current, response=chunk)
        assert marked["status"] == "correct"
        current = turn(client, profile, manual, "next", marked)
    assert current["stage"] == "done"
    [completed] = [
        a for a in client.get(root + "/tasks", headers=parent).json() if a["completed_at"]
    ]
    assert completed["paper_chunks"] == CHUNKS
    assert "painted" not in client.get(root + "/tasks", headers=profile).text
    paper = dict(
        assignment_id=completed["id"],
        school_percent=87.5,
        confirmed=True,
        rows=[dict(target=word, status="observed", response=word) for word in CHUNKS],
    )
    url = root + "/english/paper"
    for percent in [-1, 101, True]:
        assert (
            client.post(
                url, headers=key(parent), json={**paper, "school_percent": percent}
            ).status_code
            == 422
        )
    assert client.post(
        url, headers=key(parent), json={**paper, "rows": paper["rows"][1:]}
    ).status_code in (400, 422)
    headers = key(parent)
    for _ in range(2):
        assert client.post(url, headers=headers, json=paper).status_code == 204
    history = client.get(root + "/english", headers=parent).json()
    assert len([entry for entry in history if entry["source"] == "paper"]) == len(CHUNKS)
    assert history[0]["judgement"]["occurrences"] == 3
    [summary] = [entry for entry in history if entry["paper_title"]]
    assert summary["school_percent"] == 87.5
    assert summary["paper_words"] == 11 and summary["paper_distinct"] == 7
    assert summary["status"] == "correct" and not summary["independent"]
    correction = dict(
        revision=summary["revision"],
        status="transcribed",
        response="Mia paynted",
        reason="Checked the paper",
    )
    assert (
        client.post(
            root + "/english/" + summary["prompt_id"] + "/correction",
            headers=key(parent),
            json=correction,
        ).status_code
        == 204
    )
    changed = next(
        r for r in client.get(root + "/english", headers=parent).json() if r["paper_title"]
    )
    assert [t["status"] for t in changed["judgement"]["words"]] == ["correct", "miss"]
    assert turn(client, profile, manual, "open")["stage"] == "ready"
    assert all(not r["independent"] for r in client.get(root + "/english", headers=parent).json())
