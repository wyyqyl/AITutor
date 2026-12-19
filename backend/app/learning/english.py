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


def plan(spec):
    if spec.words:
        return [spelling(word, manual=bool(spec.english_pack)) for word in spec.words]
    return [custom_item(question) for question in spec.sentences]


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


def mark(item, raw):
    if raw is None:
        return dict(status="unknown")
    target = clean(item["target"])
    given = clean(raw)
    if item["modality"] == "spelling":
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
