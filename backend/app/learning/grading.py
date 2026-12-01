import re
from decimal import Decimal
from fractions import Fraction
from unicodedata import normalize

from app.learning.contracts import ItemKind, Outcome, ReviewStatus

NUMBER = re.compile(r"-?[0-9]{1,24}(?:\.[0-9]{1,12})?")
RATIO = re.compile(r"-?[0-9]{1,24}\s*/\s*[0-9]{1,24}")
LENGTH = re.compile(r"(-?[0-9]{1,24}(?:\.[0-9]{1,12})?)\s*(cm|m|厘米|米)?")
TO_CENTIMETRES = {"cm": 1, "厘米": 1, "m": 100, "米": 100}
MATH_CHARACTERS = str.maketrans("０１２３４５６７８９．／－−", "0123456789./--")
INDEXED_CHECKERS = {
    f"exercise:{kind}:1"
    for kind in ("multiple_choice", "matching", "ordering", "word_bank", "classification")
}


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
    if expected is None or checker == "exercise:long_answer:1":
        return "unassessed", "needs_review"
    if checker.startswith("math:"):
        correct = _math_matches(checker, expected, response)
    elif checker in INDEXED_CHECKERS:
        if checker == "exercise:multiple_choice:1":
            correct = sorted(response.split(",")) == sorted(expected.split(","))
        else:
            correct = response == expected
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


def valid_indexed_response(checker: str, response: str, prompt: str, choices: list[dict]) -> bool:
    indices = response.split(",")
    options = [choice["id"] for choice in choices if not choice.get("group")]
    targets = [choice["id"] for choice in choices if choice.get("group") == "target"]
    if not set(indices) <= set(targets or options):
        return False
    if checker == "exercise:multiple_choice:1":
        return len(indices) == len(set(indices))
    if checker == "exercise:word_bank:1":
        return len(indices) == prompt.rsplit("\n\n", 1)[-1].count("____")
    if checker in ("exercise:ordering:1", "exercise:matching:1"):
        return len(indices) == len(options) and len(indices) == len(set(indices))
    return len(indices) == len(options)


def complete_draft(item):
    response = item["draft_response"]
    checker = item["checker_version"]
    return bool(response) and (
        checker not in INDEXED_CHECKERS
        or valid_indexed_response(checker, response, item["prompt"], item["choices"])
    )


def response_label(checker: str, response: str, choices: list[dict]) -> str:
    labels = {choice["id"]: choice["label"] for choice in choices}
    if checker not in INDEXED_CHECKERS:
        return labels.get(response, response)
    answers = [labels.get(part, part) for part in response.split(",")]
    if checker in ("exercise:matching:1", "exercise:classification:1"):
        items = [choice["label"] for choice in choices if not choice.get("group")]
        return "\n".join(f"{item} → {answer}" for item, answer in zip(items, answers, strict=False))
    delimiter = " → " if checker == "exercise:ordering:1" else " · "
    return delimiter.join(answers)
