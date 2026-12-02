import json
import re
from decimal import ROUND_HALF_UP, Decimal
from fractions import Fraction
from unicodedata import normalize

from app.learning.contracts import ItemKind, Outcome, ReviewStatus
from app.learning.interactive import ink_paths, plot_points

NUMBER = re.compile(r"-?[0-9]{1,24}(?:\.[0-9]{1,12})?")
RATIO = re.compile(r"-?[0-9]{1,24}\s*/\s*[0-9]{1,24}")
LENGTH = re.compile(r"(-?[0-9]{1,24}(?:\.[0-9]{1,12})?)\s*(cm|m|厘米|米)?")
TO_CENTIMETRES = {"cm": 1, "厘米": 1, "m": 100, "米": 100}
MATH_CHARACTERS = str.maketrans("０１２３４５６７８９．／－−", "0123456789./--")
INDEXED_CHECKERS = {
    f"exercise:{kind}:1"
    for kind in (
        "multiple_choice",
        "matching",
        "ordering",
        "word_bank",
        "classification",
        "select_text",
        "label_diagram",
    )
}
BLANK_CHECKER = "exercise:fill_blanks:1"
SET_CHECKERS = {"exercise:multiple_choice:1", "exercise:select_text:1"}
INK_CHECKERS = {"exercise:drawing:1", "exercise:handwriting:1"}
GRAPH_CHECKER = "exercise:graph_plotting:1"


def _rational(value: str) -> Fraction | None:
    if NUMBER.fullmatch(value):
        return Fraction(value)
    if RATIO.fullmatch(value):
        numerator, denominator = map(int, value.split("/"))
        if denominator != 0:
            return Fraction(numerator, denominator)
    return None


def _math_matches(checker: str, expected: str, response: str) -> bool:
    response = response.translate(MATH_CHARACTERS).strip().lower()
    if checker == "math:choice:1":
        return response == expected
    if checker == "math:number:1":
        return NUMBER.fullmatch(response) is not None and Decimal(response) == Decimal(expected)
    if checker == "math:fraction:1":
        return _rational(response) == Fraction(expected)
    if checker == "math:quantity:1":
        target, unit = expected.split()
        match = LENGTH.fullmatch(response)
        if match:
            number, entered_unit = match.groups()
            # A conversion exercise asks for a value in a specific unit.
            return TO_CENTIMETRES[entered_unit or unit] == TO_CENTIMETRES[unit] and Fraction(
                number
            ) == Fraction(target)
        return False
    raise ValueError("Unrecognized maths checker version")


def evaluate(
    kind: ItemKind,
    expected: str | None,
    response: str,
    checker: str = "",
    variants: tuple[str, ...] = (),
) -> tuple[Outcome, ReviewStatus]:
    if expected is None or checker in INK_CHECKERS | {
        "exercise:spoken_answer:1",
        "exercise:long_answer:1",
    }:
        return "unassessed", "needs_review"
    if checker.startswith("math:"):
        correct = _math_matches(checker, expected, response)
    elif checker in INDEXED_CHECKERS:
        if checker in SET_CHECKERS:
            correct = sorted(response.split(",")) == sorted(expected.split(","))
        else:
            correct = response == expected
    elif checker == BLANK_CHECKER:
        matches = _blank_matches(expected, response)
        correct = bool(matches) and all(matches)
    elif checker == GRAPH_CHECKER:
        correct = set(response.split(";")) == set(expected.split(";"))
    elif checker == "exercise:read_aloud:1":
        correct = bool(spoken_text(response)) and spoken_text(response) == spoken_text(expected)
    elif checker == "chinese_exact:1":
        correct = normalize("NFC", response) in (expected, *variants)
    elif checker == "english_exact:1":
        correct = response.isascii() and response.lower() == expected
    elif checker == "text_exact:1":
        correct = text_key(response) in {text_key(value) for value in (expected, *variants)}
    elif kind == "short_text":
        return "unassessed", "needs_review"
    elif kind == "number":
        correct = NUMBER.fullmatch(response) is not None and Decimal(response) == Decimal(expected)
    else:
        correct = response == expected
    return ("correct" if correct else "incorrect"), "verified"


def text_key(value: str) -> str:
    return " ".join(normalize("NFC", value).casefold().split())


def spoken_text(value):
    normalized = normalize("NFKC", value).casefold().replace("'", "").replace("’", "")
    return re.findall(r"[\u3400-\u9fff]|[a-z0-9\u00c0-\u024f\u1e00-\u1eff]+", normalized)


def valid_indexed_response(checker: str, response: str, prompt: str, choices: list[dict]) -> bool:
    indices = response.split(",")
    options = [choice["id"] for choice in choices if not choice.get("group")]
    targets = [choice["id"] for choice in choices if choice.get("group") == "target"]
    if not set(indices) <= set(targets or options):
        return False
    if checker in SET_CHECKERS:
        return len(indices) == len(set(indices))
    if checker == "exercise:word_bank:1":
        return len(indices) == prompt.rsplit("\n\n", 1)[-1].count("____")
    if checker in ("exercise:ordering:1", "exercise:matching:1", "exercise:label_diagram:1"):
        return len(indices) == len(options) and len(indices) == len(set(indices))
    return len(indices) == len(options)


def complete_draft(item):
    response = item["draft_response"]
    checker = item["checker_version"]
    if checker == BLANK_CHECKER:
        return valid_blanks(response, item["accepted_answer"])
    if checker in INK_CHECKERS:
        return bool(ink_paths(response))
    if checker == GRAPH_CHECKER:
        return bool(plot_points(response, (item["interaction"] or {}).get("grid")))
    return bool(response) and (
        checker not in INDEXED_CHECKERS
        or valid_indexed_response(checker, response, item["prompt"], item["choices"])
    )


def _blank_values(value):
    try:
        values = json.loads(value or "null")
    except ValueError:
        return []
    return (
        values if isinstance(values, list) and all(isinstance(item, str) for item in values) else []
    )


def valid_blanks(response, expected):
    values = _blank_values(response)
    return (
        bool(values and expected)
        and len(values) == len(json.loads(expected))
        and all(0 < len(value.strip()) <= 120 for value in values)
    )


def _blank_matches(expected, response):
    answers, values = json.loads(expected), _blank_values(response)
    if len(answers) != len(values):
        return []
    return [
        text_key(value) in {text_key(option) for option in options}
        for value, options in zip(values, answers, strict=True)
    ]


def partial_marks(checker, expected, response, marks, weights):
    extra = 0
    if checker == BLANK_CHECKER:
        parts = _blank_matches(expected, response)
    elif checker in INDEXED_CHECKERS:
        keys, values = expected.split(","), response.split(",")
        if checker in SET_CHECKERS:
            parts = [key in values for key in keys]
            extra = len(set(values) - set(keys))
        else:
            parts = [key == value for key, value in zip(keys, values, strict=True)]
    else:
        return Decimal(0)
    if not parts:
        return Decimal(0)
    average = Decimal(marks) / len(parts)
    weights = weights or [average] * len(parts)
    earned = max(
        Decimal(0),
        sum(weight for weight, match in zip(weights, parts, strict=True) if match)
        - average * extra,
    )
    return earned.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def response_label(checker: str, response: str, choices: list[dict]) -> str:
    if checker == BLANK_CHECKER:
        return " / ".join(
            " / ".join(option) if isinstance(option, list) else option
            for option in json.loads(response)
        )
    labels = {choice["id"]: choice["label"] for choice in choices}
    if checker not in INDEXED_CHECKERS:
        return labels.get(response, response)
    answers = [labels.get(part, part) for part in response.split(",")]
    if checker in ("exercise:matching:1", "exercise:classification:1", "exercise:label_diagram:1"):
        items = [choice["label"] for choice in choices if not choice.get("group")]
        return "\n".join(f"{item} → {answer}" for item, answer in zip(items, answers, strict=False))
    delimiter = " → " if checker == "exercise:ordering:1" else " · "
    return delimiter.join(answers)
