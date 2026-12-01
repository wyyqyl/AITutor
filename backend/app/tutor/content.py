"""Recognize arithmetic the server can solve independently."""

import re
import unicodedata
from fractions import Fraction

from app.tutor.contracts import Topic

SUBJECTS = {"addition": "math", "fractions": "math"}

_ADDENDS = re.compile(
    r"(?:find |calculate |計算\s*)?([0-9]{1,3})\s*\+\s*([0-9]{1,3})(?:\s*=)?\s*[?.。]?"
)
_SEEDS = re.compile(r"how do i add ([0-9]{1,3}) and ([0-9]{1,3})(?: seeds)?\??")
_FRACTIONS = re.compile(
    r"(?:find |calculate |計算\s*)?(\d{1,2})\s*/\s*(\d{1,2})\s*\+\s*"
    r"(\d{1,2})\s*/\s*(\d{1,2})(?:\s*=)?\s*[?.。]?"
)


def addends(question: str) -> tuple[int, int] | None:
    normalized = unicodedata.normalize("NFKC", question).casefold().strip()
    if match := _ADDENDS.fullmatch(normalized) or _SEEDS.fullmatch(normalized):
        a, b = match.groups()
        return int(a), int(b)
    return None


def homework_topic(subject: str, question: str) -> tuple[Topic | None, str | None]:
    if subject == "math":
        if numbers := addends(question):
            return "addition", str(sum(numbers))
        if numbers := fraction_parts(question):
            a, b, c, d = numbers
            total = Fraction(a, b) + Fraction(c, d)
            return "fractions", f"{total.numerator}/{total.denominator}"
    return None, None


def fraction_parts(question: str) -> tuple[int, int, int, int] | None:
    normalized = unicodedata.normalize("NFKC", question).casefold().strip()
    if match := _FRACTIONS.fullmatch(normalized):
        a, b, c, d = (int(n) for n in match.groups())
        if 0 < a < b <= 24 and 0 < c < d <= 24:
            return a, b, c, d
    return None
