"""Typed view of the frozen sample subject catalogue."""

import json
from dataclasses import dataclass
from pathlib import Path

from pydantic import TypeAdapter


@dataclass(frozen=True)
class Card:
    deck: str
    code: str
    skill: str
    prompt: str
    checker: str = "short_text:1"
    choices: tuple[str, ...] = ()
    answer: str | None = None
    hint: str = ""
    hint_zh: str = ""
    prompt_zh: str | None = None
    steps: tuple[str, ...] = ()
    steps_zh: tuple[str, ...] = ()
    variants: tuple[str, ...] = ()
    audio: str | None = None


@dataclass(frozen=True)
class SubjectBank:
    skills: dict[str, tuple[str, str]]
    audio: dict[str, dict[str, str]]
    science_choices_zh: dict[str, tuple[str, ...]]
    cards: tuple[Card, ...]


bank = TypeAdapter(SubjectBank).validate_python(
    json.loads((Path(__file__).parent / "sample_data.json").read_bytes())["subject_practice"]
)
