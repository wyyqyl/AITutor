import json
from collections import Counter
from pathlib import Path
from uuid import NAMESPACE_URL, UUID, uuid5

import math_fixtures as math_bank
import sqlalchemy as sa
from alembic import op
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.sql.elements import ColumnElement
from subject_fixtures import bank as subject_bank

SAMPLES = json.loads((Path(__file__).parent / "sample_data.json").read_bytes())


def seed_legacy_practice(connection):
    if connection.scalar(sa.text("SELECT 1 FROM math_items LIMIT 1")):
        return
    with Operations.context(MigrationContext.configure(connection)):
        _seed_foundation()
        _seed_math()
        _seed_subject_practice()
        op.execute("""
            INSERT INTO recall_items (item_version_id)
            SELECT v.id FROM item_versions v
            JOIN subject_practice_items c ON c.item_version_id = v.id
            WHERE c.deck IN ('chinese','dictation')
               OR (c.deck='english' AND c.position IN (1,2,3))
            UNION ALL
            SELECT v.id FROM item_versions v
            JOIN math_items m ON m.item_version_id = v.id
            WHERE m.operation = 'multiplication' AND m.band = 2;
        """)


def _insert(table_name: str, **values: object) -> None:
    table = sa.table(table_name, *(sa.column(name) for name in values))
    expressions = {
        name: value if isinstance(value, ColumnElement) else sa.literal(value)
        for name, value in values.items()
    }
    op.execute(table.insert().values(**expressions))


def _jsonb(value: object):
    return sa.cast(op.inline_literal(json.dumps(value)), JSONB)


def _options(labels: tuple[str, ...]) -> list[dict[str, str]]:
    return [{"id": str(index), "label": label} for index, label in enumerate(labels)]


def _publish_item(
    reference: str,
    *,
    kind: str,
    subject: str,
    prompt: str,
    choices: list[dict[str, str]],
    answer: str | None,
    hint: str,
    checker: str,
    language: str = "en",
    source_kind: str = "test_fixture",
) -> UUID:
    item = uuid5(NAMESPACE_URL, reference)
    version = uuid5(item, "1")
    _insert("content_items", id=item)
    _insert(
        "item_versions",
        id=version,
        item_id=item,
        version=1,
        kind=kind,
        language=language,
        subject=subject,
        prompt=prompt,
        choices=_jsonb(choices),
        source_kind=source_kind,
        source_reference=reference,
    )
    _insert(
        "item_answer_keys",
        item_version_id=version,
        accepted_answer=answer,
        hint=hint,
        checker_version=checker,
    )
    return version


def _seed_foundation() -> None:
    for card in SAMPLES["foundation"]:
        _publish_item(
            f"synthetic:learning-domain/{card['code']}",
            kind=card["kind"],
            subject=card["code"].split("-")[0],
            prompt=card["prompt"],
            choices=card["choices"],
            answer=card["answer"],
            hint=card["hint"],
            checker=f"{card['kind']}:1",
            language=card["language"],
        )


def _seed_math() -> None:
    for band, position, seed, problem in math_bank.bank():
        version = _publish_item(
            f"synthetic:math-v1/{band}/{problem.skill}/{position}",
            kind="choice" if problem.format == "choice" else "number",
            subject="math",
            prompt=problem.en.prompt,
            choices=[{"id": key, "label": label} for key, label in problem.choices],
            answer=problem.answer,
            hint=problem.en.hint,
            checker=f"math:{problem.format}:1",
        )
        _insert(
            "math_items",
            item_version_id=version,
            band=band,
            position=position,
            seed=seed,
            operation=problem.operation,
            answer_format=problem.format,
            unit=problem.unit,
            prompt_zh=problem.zh.prompt,
            hint_zh=problem.zh.hint,
            steps_en=_jsonb(problem.en.steps),
            steps_zh=_jsonb(problem.zh.steps),
        )


def _seed_subject_practice() -> None:
    positions: Counter[str] = Counter()
    for card in subject_bank.cards:
        positions[card.deck] += 1
        version = _publish_item(
            f"synthetic:subject-v1/{card.deck}/{card.code}",
            kind="choice" if card.choices else "short_text",
            subject="chinese" if card.deck == "dictation" else card.deck,
            prompt=card.prompt,
            choices=_options(card.choices),
            answer=card.answer,
            hint=card.hint,
            checker=card.checker,
            language="zh-HK" if card.deck in ("chinese", "dictation") else "en",
        )
        zh_options = subject_bank.science_choices_zh.get(card.code)
        _insert(
            "subject_practice_items",
            item_version_id=version,
            deck=card.deck,
            position=positions[card.deck],
            prompt_zh=card.prompt_zh,
            choices_zh=_jsonb(_options(zh_options)) if zh_options is not None else None,
            hint_zh=card.hint_zh or None,
            steps_en=_jsonb(card.steps),
            steps_zh=_jsonb(card.steps_zh),
            variants=_jsonb(card.variants),
            audio=card.audio,
            voice_options=_jsonb(list(subject_bank.audio.get(card.audio or "", {}))),
        )
