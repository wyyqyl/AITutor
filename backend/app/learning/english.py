"""Mark saved English questions. All offsets count Unicode code points."""

import re
from difflib import SequenceMatcher
from unicodedata import normalize


def clean(value):
    return normalize("NFC", value).strip().replace("’", "'")


def spelling(word, *, manual=False):
    return dict(
        target=word,
        skill=None,
        held=False,
        modality="spelling",
        context="word",
        prompt="",
        manual=manual,
        spans=[],
        variants=[],
    )


SPELLING_WORD = re.compile(r"[^\W\d_]+(?:['-][^\W\d_]+)*")


def spelling_tokens(entry):
    for match in SPELLING_WORD.finditer(clean(entry).casefold()):
        yield match[0], match.start()


def _affected(changes, start, end):
    return any(
        (change["start"] < end and start < change["end"])
        or (change["start"] == change["end"] and start <= change["start"] <= end)
        for change in changes
    )


def adapt(item, grade, lessons, recent):
    """Choose one affected word. Repeated difficulties take precedence within a sentence."""
    tokens = list(spelling_tokens(item["target"]))
    changes = grade.get("edits", [])
    if grade["status"] == "correct" and len(tokens) != 1:
        return
    choices = []
    for word, start in tokens:
        if changes and not _affected(changes, start, start + len(word)):
            continue
        lesson = lessons.get(word)
        spans = []
        if lesson:
            pattern = lesson["pattern"]
            feature = pattern.replace("_", "[a-z]") + ("$" if "_" in pattern else "")
            for match in re.finditer(feature, word):
                spans.extend(start + match.start() + i for i, c in enumerate(pattern) if c != "_")
        hit = any(_affected(changes, i, i + 1) for i in spans)
        rank = (recent.count(word), hit, bool(lesson), len(word))
        choices.append((rank, word, spans, lesson))
    if not choices:
        return
    rank, word, spans, lesson = max(choices, key=lambda entry: entry[0])
    item["focus_word"] = word
    if lesson and (rank[1] or not changes):
        item.update(skill="spell." + lesson["pattern"], spans=spans, lesson=lesson)
        grade["focus"] = rank[1]


def repeat_word(item):
    """Local fallback uses the original recording or a gap in the assigned sentence."""
    word = item.get("focus_word")
    if not word:
        return None
    result = spelling(word)
    if len(list(spelling_tokens(item["target"]))) == 1:
        return spelling(item["target"])
    result.update(
        context="cloze",
        prompt=SPELLING_WORD.sub(
            lambda match: "___" if match[0].casefold() == word else match[0],
            clean(item["target"]),
        ),
    )
    return result


def draft(item):
    return dict(
        mode=item["context"],
        prompt=item["prompt"],
        answer=item["target"],
        choices=item["choices"] if item["context"] == "choice" else [],
        variants=item["variants"] if item["context"] == "write" else [],
    )


def custom_item(question):
    choices = question.choices
    if question.mode == "order":
        words = question.answer.split()
        choices = words[1:] + words[:1]
    return dict(
        item="custom:" + question.model_dump_json(),
        target=question.answer,
        prompt=question.prompt,
        context=question.mode,
        modality="sentence" if question.mode == "write" else "recognition",
        choices=choices,
        variants=question.variants,
        skill=None,
        held=False,
    )


def passage_tokens(spec, sentences):
    """Within a published version, a token's source start is its stable ID."""
    text = spec.script.text
    end = sentence = paragraph = 0
    sentence_start = text.index(sentences[0])
    sentence_end = sentence_start + len(sentences[0])
    for chunk, value in enumerate(spec.words):
        start = text.index(value, end)
        if start >= sentence_end:
            sentence += 1
            sentence_start = start
            sentence_end = start + len(sentences[sentence])
        if chunk and re.search(
            r"\n\s*\n", text[end:start].replace("\r\n", "\n").replace("\r", "\n")
        ):
            paragraph += 1
        end = start + len(value)
        for match in SPELLING_WORD.finditer(value.replace("’", "'")):
            yield dict(
                word=match[0],
                start=start + match.start(),
                end=start + match.end(),
                paragraph=paragraph,
                sentence=sentence,
                chunk=chunk,
                sentence_start=sentence_start,
                chunk_start=start,
            )


def cloze_plan(spec, sentences, tokens, legacy):
    first = {}
    for token in tokens:
        first.setdefault(token["word"], token)
    groups = {}
    for word in spec.script.targets:
        token = first[word]
        groups.setdefault(word if legacy else token["sentence"], []).append(token)
    items = []
    for group in groups.values():
        group.sort(key=lambda t: t["start"])
        for i in range(0, len(group), 2):
            gaps = group[i : i + 2]
            sentence = gaps[0]["sentence"]
            prompt = sentences[sentence]
            start = gaps[0]["sentence_start"]
            for token in reversed(gaps):
                prompt = prompt[: token["start"] - start] + "___" + prompt[token["end"] - start :]
            item = spelling("\n".join(t["word"] for t in gaps), manual=bool(spec.english_pack))
            item.update(context="cloze", prompt=prompt, cued=True, tokens=gaps)
            if not legacy:
                item["gaps"] = len(gaps)
            items.append(item)
    return items


def passage_plan(spec, stage, checkup_order, legacy=False):
    script = spec.script
    clips = list(spec.spoken_words().values())
    manual = bool(spec.english_pack)
    sentences = spec.sentence_chunks()
    tokens = list(passage_tokens(spec, sentences))
    if stage == "cloze":
        return cloze_plan(spec, sentences, tokens, legacy)
    if stage == "passage":
        targets = spec.words
    elif stage == "sentence":
        targets = list(dict.fromkeys(sentences))
    elif stage == "phrase":
        targets = list(dict.fromkeys(spec.words))
    elif stage == "checkup":
        targets = [script.targets[i] for i in checkup_order]
    else:
        targets = script.targets
    items = []
    for index, target in enumerate(targets):
        item = spelling(target, manual=manual)
        item.update(context=stage)
        if stage == "sentence":
            number = sentences.index(target)
            item["tokens"] = [t for t in tokens if t["sentence"] == number]
        elif stage in ("phrase", "passage"):
            number = index if stage == "passage" else spec.words.index(target)
            item["tokens"] = [t for t in tokens if t["chunk"] == number]
        else:
            item["tokens"] = [next(t for t in tokens if t["word"] == target)]
        if stage == "letters":
            gap = re.search("[aeiou]{1,2}", target, re.I)
            a, b = gap.span() if gap else (0, 1)
            item["prompt"] = target[:a] + "_" * (b - a) + target[b:]
            item["spans"] = list(range(a, b))
        elif stage == "choice":
            i = len(target) // 2
            distractor = target[:i] + target[i] + target[i:]
            if len(target) > 3:
                distractor = target[:i] + target[i + 1 :]
            item["choices"] = sorted([target, distractor])
        if not manual:
            item["clip"] = index if stage == "passage" else clips.index(target)
        items.append(item)
    return items


def plan(spec, stage=None, *, checkup_order=None, legacy=False):
    if spec.script:
        return passage_plan(spec, stage or "passage", checkup_order, legacy)
    if spec.words:
        return [spelling(word, manual=bool(spec.english_pack)) for word in spec.words]
    return [custom_item(question) for question in spec.sentences]


def token_results(item, grade):
    for i, token in enumerate(item.get("tokens", [])):
        status = grade["status"]
        if status == "miss":
            if "gaps" in grade:
                status = grade["gaps"][i]["status"]
            elif item["context"] in ("sentence", "passage", "phrase"):
                start = (
                    token["offset"]
                    if "offset" in token
                    else token["start"]
                    - token["sentence_start" if item["context"] == "sentence" else "chunk_start"]
                )
                if not any(
                    e["start"] < start + len(token["word"]) and start < e["end"]
                    for e in grade.get("edits", [])
                ):
                    status = "correct"
        yield dict(**token, status=status)


def comparisons(spec, token, used):
    """Prefer fresh reviewed recordings. A printed frame can reuse the word clip."""
    word = token["word"]
    clips = list(spec.spoken_words().values())
    result = []
    for context, frames in (
        ("phrase", ["the word ___", "the spelling of ___"]),
        ("sentence", ["Can you spell ___?", "I can write ___."]),
    ):
        candidates = [
            item
            for item in passage_plan(spec, context, None)
            if item["target"].casefold() not in used
            and (
                2 <= len(item["tokens"]) <= 4 and item["target"] not in spec.sentence_chunks()
                if context == "phrase"
                else len(item["tokens"]) >= 3
            )
            and any(t["word"] == word for t in item["tokens"])
        ]
        if candidates:
            item = min(candidates, key=lambda item: len(item["tokens"]))
        else:
            frame = next((f for f in frames if f.replace("___", word).casefold() not in used), None)
            if frame is None or word not in clips:
                return []
            item = spelling(frame.replace("___", word))
            item.update(
                context=context,
                prompt=frame,
                clip=clips.index(word),
                tokens=[dict(token, offset=frame.index("___"))],
            )
        item.update(cued=True, comparison=True)
        result.append(item)
        used.add(item["target"].casefold())
    return result


def probe(item):
    if item["held"] or not (lesson := item.get("lesson")):
        return None
    result = spelling(lesson["related"])
    result.update(context="cloze", prompt=lesson["clue"], skill=item["skill"], held=True)
    return result


def edits(expected, actual):
    if len(expected) == len(actual):
        differences = [i for i, (x, y) in enumerate(zip(expected, actual, strict=True)) if x != y]
        if len(differences) == 2 and differences[1] == differences[0] + 1:
            start = differences[0]
            if expected[start : start + 2] == actual[start : start + 2][::-1]:
                return [
                    dict(
                        kind="transposition",
                        start=start,
                        end=start + 2,
                        actual=actual[start : start + 2],
                    )
                ]
    return [
        dict(
            kind={"delete": "missing", "insert": "extra", "replace": "different"}[op],
            start=a,
            end=b,
            actual=actual[c:d],
        )
        for op, a, b, c, d in SequenceMatcher(None, expected, actual, autojunk=False).get_opcodes()
        if op != "equal"
    ]


def passage_mark(target, given):
    """Align whole words before comparing letters inside a replacement."""
    token = re.compile(r"[^\W_]+(?:['-][^\W_]+)*")
    source = list(token.finditer(target))
    expected = [m[0].casefold() for m in source]
    actual = [word.casefold() for word in token.findall(given)]
    differences = []
    uncertain = False

    def add(kind, i, j, value):
        start = source[i].start() if i < len(source) else len(target)
        end = source[j - 1].end() if j > i else start
        differences.append(
            dict(kind=kind, start=start, end=end, actual=value, expected=target[start:end])
        )

    changes = [
        op
        for op in SequenceMatcher(None, expected, actual, autojunk=False).get_opcodes()
        if op[0] != "equal"
    ]
    if (
        len(changes) == 2
        and {op[0] for op in changes} == {"insert", "delete"}
        and sorted(expected) == sorted(actual)
    ):
        i, j = changes[0][1], changes[1][2]
        add("transposed", i, j, " ".join(actual[i:j]))
    else:
        for op, a, b, c, d in changes:
            if op == "replace":
                uncertain |= b - a != d - c or b - a > 1
                while a < b and c < d:
                    add("substituted", a, a + 1, actual[c])
                    differences[-1]["letters"] = edits(expected[a], actual[c])
                    a += 1
                    c += 1
            for i in range(a, b):
                add("omitted", i, i + 1, "")
            for i in range(c, d):
                repeated = (i > 0 and actual[i - 1] == actual[i]) or (
                    i + 1 < len(actual) and actual[i + 1] == actual[i]
                )
                add("duplicated" if repeated else "inserted", b, b, actual[i])

    capitals = None
    punctuation = re.findall(r"[^\w\s]", target) == re.findall(r"[^\w\s]", given)
    if expected == actual:
        capitals = token.findall(target) == token.findall(given)
        punctuation = " ".join(target.split()).casefold() == " ".join(given.split()).casefold()
    return dict(
        status="pending"
        if uncertain
        else "correct"
        if not differences and capitals and punctuation
        else "miss",
        edits=differences,
        capitals=capitals,
        punctuation=punctuation,
        occurrences=len(expected),
        distinct=len(set(expected)),
    )


def mark(item, raw):
    if item.get("gaps"):
        answers = raw.split("\n") if raw is not None else []
        results = [
            mark(spelling(t["word"]), answers[i] if i < len(answers) else None)
            for i, t in enumerate(item["tokens"])
        ]
        return dict(
            status="unknown"
            if raw is None
            else "correct"
            if all(g["status"] == "correct" for g in results)
            else "miss",
            gaps=results,
        )
    if raw is None:
        return dict(status="unknown")
    target = clean(item["target"])
    given = clean(raw)
    if item["context"] in ("phrase", "sentence", "passage"):
        return passage_mark(target, given)
    if item["modality"] == "spelling":
        if item["context"] == "letters":
            prompt = item["prompt"]
            width = prompt.count("_")
            if len(given) <= width and len(given) < len(target):
                given = prompt.replace("_" * width, given)
        expected = target.casefold()
        actual = given.casefold()
        changes = edits(expected, actual)
        return dict(
            status="miss" if changes else "correct",
            edits=changes,
            focus=any(
                e["kind"] != "transposition"
                and any(e["start"] <= i < e["end"] for i in item.get("spans", []))
                for e in changes
            ),
        )
    if item["context"] in ("choice", "fill"):
        return dict(status="correct" if given == target else "miss", grammar=given == target)

    def words(value):
        return re.findall(r"[^\W_]+", value.casefold())

    def letters(value):
        return re.findall(r"[^\W_]+", value)

    def marks(value):
        return re.findall(r"[^\w\s]", value)

    keys = [re.sub(r"\s+", " ", clean(s)) for s in [target, *item.get("variants", [])]]
    match = next((s for s in keys if words(s) == words(given)), None)
    if match:
        capitals = letters(given) == letters(match)
        punctuation = any(
            marks(s) == marks(given) and words(s) == words(given) for s in keys
        ) and re.sub(r"\s+", " ", given).casefold() in [s.casefold() for s in keys]
        return dict(
            status="correct" if capitals and punctuation else "miss",
            grammar=True,
            meaning=True,
            complete=True,
            capitals=capitals,
            punctuation=punctuation,
        )
    # A different wording may also be valid. Leave it for parent review.
    return dict(status="pending")


def hint(item, grade):
    if item["modality"] == "spelling":
        if grade and (word := item.get("focus_word")):
            if (lesson := item.get("lesson")) and grade.get("focus"):
                pattern = lesson["pattern"]
                if "_" in pattern:
                    return f'In "{word}", look for "{pattern[0]}" and the final "e" with one letter between them.'
                if len(pattern) == 2 and pattern[0] == pattern[1]:
                    return f'Use a double "{pattern[0]}" in "{word}".'
                return f'In "{word}", keep the letters "{pattern}" together in that order.'
            return f'Check the letters in "{word}" from left to right.'
        return "Check the letters in order."
    return "Check the subject, verb and end mark."


def summary(rows, skill=False):
    eligible = [
        x for x in rows if x["independent"] and x["status"] in ("miss", "correct", "unknown")
    ]
    days = {x["day"] for x in eligible}
    items = {x["target_id"] for x in eligible}
    recent = eligible[-5:]
    hits = [x for x in recent if x["status"] == "correct"]
    state = "unknown" if not eligible else "learning"
    if any(
        x["status"] != "correct"
        and any(y["status"] == "correct" and y["context"] == x["context"] for y in recent[:i])
        and len(
            {
                y["day"]
                for y in recent[i + 1 :]
                if y["status"] == "correct" and y["context"] == x["context"]
            }
        )
        < 2
        for i, x in enumerate(recent)
    ):
        state = "unstable"
    elif (
        len(hits) >= 4
        and len({x["day"] for x in hits}) >= 2
        and any(x["delayed"] for x in hits)
        and (
            not skill
            or (len(items) >= 5 and any(x["held"] and x["status"] == "correct" for x in eligible))
        )
    ):
        state = "mastered"
    if (
        len({x["context"] for x in recent}) > 1
        and hits
        and len(hits) < len(recent)
        and state != "unstable"
    ):
        state = "check_again"
    if skill and eligible and (len(items) < 5 or len(days) < 2):
        state = "limited"
    return dict(
        state=state,
        attempts=len(eligible),
        correct=sum(x["status"] == "correct" for x in eligible),
        items=len(items),
        days=len(days),
        practice=sum(
            not x["independent"] and x["status"] in ("correct", "miss", "unknown") for x in rows
        ),
        delayed=sum(x["delayed"] and x["status"] == "correct" for x in eligible),
    )
