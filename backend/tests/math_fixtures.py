"""Generate synthetic maths questions for tests."""

import json
from dataclasses import dataclass
from fractions import Fraction
from pathlib import Path
from random import Random
from typing import Literal

Format = Literal["number", "fraction", "choice", "quantity"]
_TEMPLATES = json.loads(Path(__file__).with_name("sample_data.json").read_bytes())["math_templates"]
SKILLS = {
    "subtraction": "Subtract whole numbers",
    "multiplication": "Multiply whole numbers",
    "division": "Divide whole numbers",
    "fractions": "Add fractions",
    "decimals": "Add decimals",
    "units": "Convert metric lengths",
    "math_word_problems": "Model a word problem",
}
BANDS = (
    ("addition", "place_value", "subtraction", "math_word_problems"),
    ("addition", "multiplication", "division", "fractions", "place_value", "math_word_problems"),
    ("multiplication", "fractions", "decimals", "units", "place_value", "math_word_problems"),
)
ROUNDS = 4


@dataclass(frozen=True)
class Copy:
    prompt: str
    hint: str
    steps: tuple[str, ...]


@dataclass(frozen=True)
class Problem:
    skill: str
    operation: str
    format: Format
    answer: str
    en: Copy
    zh: Copy
    choices: tuple[tuple[str, str], ...] = ()

    @property
    def unit(self) -> str | None:
        return self.answer.split()[1] if self.format == "quantity" else None


def _decimal(tenths: int) -> str:
    return f"{tenths // 10}.{tenths % 10}"


def _translated(rule: str, **values: int | str) -> tuple[Copy, Copy]:
    templates = _TEMPLATES[rule]
    en, zh = (
        Copy(
            template["prompt"].format_map(values),
            template["hint"],
            tuple(step.format_map(values) for step in template["steps"]),
        )
        for template in (templates["en"], templates["zh-HK"])
    )
    return en, zh


def generate(band: int, skill: str, seed: int) -> Problem:
    if not 1 <= band <= len(BANDS) or skill not in BANDS[band - 1]:
        raise ValueError("Unsupported grade band or skill")
    rng = Random(seed)
    if skill == "place_value":
        place = 10**band
        digit = rng.randint(2, 9)
        value = digit * place
        given = value + rng.randrange(place)
        options = [value, digit, value * 10, value // 10]
        if band == 1:
            options[-1] = value + 10
        rng.shuffle(options)
        en, zh = _translated(skill, given=given, digit=digit, place=place, value=value)
        return Problem(
            skill,
            "place_value",
            "choice",
            str(options.index(value)),
            en,
            zh,
            tuple((str(index), str(option)) for index, option in enumerate(options)),
        )
    if skill == "fractions":
        d = rng.randint(3, 12)
        a, b = rng.sample(range(1, d), 2)
        larger = d if band == 2 else d * rng.randint(2, 4)
        left = a * (larger // d)
        result = Fraction(a, d) + Fraction(b, larger)
        calculation = f"{left}/{larger} + {b}/{larger} = {left + b}/{larger} = {result}"
        en, zh = _translated(
            skill, a=a, b=b, d=d, larger=larger, left=left, calculation=calculation
        )
        return Problem(skill, "add", "fraction", str(result), en, zh)
    if skill == "decimals":
        a, b = (rng.randint(11, 99) for _ in range(2))
        decimal_a, decimal_b, result = _decimal(a), _decimal(b), _decimal(a + b)
        en, zh = _translated(
            skill,
            a=a,
            b=b,
            decimal_a=decimal_a,
            decimal_b=decimal_b,
            total=a + b,
            calculation=f"{decimal_a} + {decimal_b} = {result}",
        )
        return Problem(skill, "add", "number", result, en, zh)
    if skill == "units":
        tenths = rng.randint(11, 99)
        cm = tenths * 10
        metres = _decimal(tenths)
        en, zh = _translated(skill, metres=metres, cm=cm, calculation=f"{metres} × 100 = {cm}")
        return Problem(skill, "convert_length", "quantity", f"{cm} cm", en, zh)

    a, b = (rng.randint(11, 39 if band == 1 else 99) for _ in range(2))
    operation = skill
    if skill == "math_word_problems":
        operation = ("addition", "multiplication", "division")[band - 1]
    if operation == "addition":
        sign, result = "+", a + b
    elif operation == "subtraction":
        sign, a, b = "−", max(a, b), min(a, b)
        result = a - b
    elif operation == "multiplication":
        a, b = rng.randint(2, 9), rng.randint(2, 9 if band == 2 else 19)
        sign, result = "×", a * b
    else:
        b, result = rng.randint(2, 9), rng.randint(2, 12 if band == 3 else 9)
        a, sign = b * result, "÷"
    equation = f"{a} {sign} {b}"
    prompts = (
        _TEMPLATES["word_problems"][operation]
        if skill == "math_word_problems"
        else _TEMPLATES["equation"]
    )
    hints = _TEMPLATES["operation_hints"][operation]
    if operation == "addition":
        working = f"{a // 10 * 10} + {b // 10 * 10} + {a % 10} + {b % 10} = {result}"
    elif operation == "subtraction":
        working = f"{b} + {result} = {a}"
    elif operation == "multiplication":
        working = " + ".join([str(b)] * a) + f" = {result}"
    else:
        working = f"{b} × {result} = {a}"
    steps = (working, f"{equation} = {result}")
    values = {"a": a, "b": b, "equation": equation}
    return Problem(
        skill,
        operation,
        "number",
        str(result),
        Copy(prompts["en"].format_map(values), hints["en"], steps),
        Copy(prompts["zh-HK"].format_map(values), hints["zh-HK"], steps),
    )


def bank():
    for band, skills in enumerate(BANDS, 1):
        seen: set[str] = set()
        for index, skill in enumerate(skills * ROUNDS):
            seed = band * 100_000 + index * 100
            for offset in range(100):
                problem = generate(band, skill, seed + offset)
                if problem.en.prompt not in seen:
                    seen.add(problem.en.prompt)
                    yield band, index + 1, seed + offset, problem
                    break
            else:
                raise ValueError("Could not produce distinct prompts for the seed bank")
