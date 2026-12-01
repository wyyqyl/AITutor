import json
import re
from uuid import uuid5

from pydantic import TypeAdapter, ValidationError

from app.focus.ledger import execute
from app.identity.errors import Failure
from app.practice_sets.contracts import SkillLabel
from app.practice_sets.rules import brief_allowed, comparison_key

LIMIT = 15
FIELDS = ("primary_skill", "secondary_skill")
LABEL = TypeAdapter(SkillLabel)
TERMS = re.compile(r"[\u3400-\u9fff]|[^\W\d_]+", re.UNICODE)


def skill_id(household, subject, label):
    return uuid5(household, f"exercise-skill:{subject}:{comparison_key(label)}") if label else None


async def shortlist(db, household, body, names):
    terms = set(TERMS.findall(comparison_key(body.prompt)))
    result = await execute(
        db,
        "SELECT label, grade FROM exercise_skills WHERE household_id=:household AND subject=:subject",
        household=household,
        subject=body.subject,
    )
    ranked = sorted(
        ((label, grade) for label, grade in result if brief_allowed(label, names)),
        key=lambda item: (
            -len(terms.intersection(TERMS.findall(comparison_key(item[0])))),
            abs(item[1] - body.grade) if item[1] is not None else 6,
            comparison_key(item[0]),
        ),
    )
    return tuple(label for label, _ in ranked[:LIMIT])


def model_labels(item, candidates):
    labels = {}
    for field in FIELDS:
        value = item.get(field)
        if type(value) is int and 1 <= value <= len(candidates):
            value = candidates[value - 1]
        try:
            labels[field] = LABEL.validate_python(value) if value is not None else None
        except ValidationError:
            labels[field] = None
    return {**item, **distinct_labels(labels)}


def distinct_labels(labels):
    primary, secondary = (labels[field] for field in FIELDS)
    if not primary or (secondary and comparison_key(primary) == comparison_key(secondary)):
        secondary = None
    return dict(primary_skill=primary, secondary_skill=secondary)


async def save_labels(db, household, body):
    labels = {
        comparison_key(label): " ".join(label.split())
        for question in body.questions
        for field in FIELDS
        if (label := getattr(question, field)) is not None
    }
    if not labels:
        return body
    aliases = await execute(db, "SELECT alias FROM children WHERE household_id=:id", id=household)
    names = list(aliases.scalars())
    if any(not brief_allowed(label, names) for label in labels.values()):
        raise Failure.PRACTICE_SKILL_PRIVATE.error()
    saved = await execute(
        db,
        """
        INSERT INTO exercise_skills (id,household_id,subject,label,normalized_label,grade)
        SELECT CAST(tag.id AS uuid),:household,:subject,tag.label,tag.key,:grade
        FROM jsonb_to_recordset(CAST(:labels AS jsonb)) AS tag(id text,label text,key text)
        ORDER BY tag.key
        ON CONFLICT (household_id,subject,normalized_label) DO UPDATE
        SET grade=COALESCE(EXCLUDED.grade,exercise_skills.grade)
        RETURNING normalized_label,label
        """,
        household=household,
        subject=body.subject,
        grade=body.grade,
        labels=json.dumps(
            [
                {"id": str(skill_id(household, body.subject, label)), "label": label, "key": key}
                for key, label in labels.items()
            ]
        ),
    )
    canonical = {key: label for key, label in saved}
    return body.model_copy(
        update={
            "questions": [
                question.model_copy(
                    update=distinct_labels(
                        {
                            field: canonical[comparison_key(label)] if label else None
                            for field in FIELDS
                            for label in (getattr(question, field),)
                        }
                    )
                )
                for question in body.questions
            ]
        }
    )
