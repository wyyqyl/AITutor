"""Create fresh, child-scoped Tutor questions and keep their keys private."""

import json
from random import Random
from uuid import uuid4

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.practice_sets.contracts import Calculation
from app.practice_sets.rules import calculation_result, comparison_key
from app.tutor.contracts import Question


async def allocate(db, scope, topic, grade, *, avoid_answers=(), avoid_prompt=None):
    if topic not in ("addition", "fractions"):
        return None
    rng = Random(uuid4().int)
    for _ in range(20):
        if topic == "addition":
            low, high = (1, 10) if grade == 1 else (12, 89)
            numbers = [rng.randint(low, high), rng.randint(low, high)]
            problem = Calculation(operation="add", operands=numbers)
        else:
            b, d = rng.sample(range(2, 10), 2)
            numbers = [rng.randrange(1, b), b, rng.randrange(1, d), d]
            problem = Calculation(operation="add_fractions", operands=numbers)
        prompt, answer, answer_format = calculation_result(problem)
        if answer not in avoid_answers:
            exercise = await save(
                db,
                scope,
                subject="math",
                language="en",
                prompt=prompt,
                answer_format=answer_format,
                answer=answer,
                avoid_prompt=avoid_prompt,
            )
            if exercise is not None:
                return exercise
    return None


async def save(
    db, scope, *, subject, language, prompt, answer_format, answer, choices=(), avoid_prompt=None
):
    key = comparison_key(prompt)
    if avoid_prompt and key == comparison_key(avoid_prompt):
        return None
    prompts = await db.scalars(
        text("""
            SELECT v.prompt FROM item_versions v JOIN tutor_bank b ON b.item_version_id=v.id
            WHERE b.child_id=:child AND v.subject=:subject
        """),
        {**scope, "subject": subject},
    )
    if any(key == comparison_key(existing) for existing in prompts):
        return None
    item, version, exercise = uuid4(), uuid4(), uuid4()
    await execute(db, "INSERT INTO content_items(id) VALUES (:item)", item=item)
    await execute(
        db,
        """
        INSERT INTO item_versions(id,item_id,version,kind,language,subject,prompt,choices,source_kind,source_reference)
        VALUES (:version,:item,1,:kind,:language,:subject,:prompt,CAST(:choices AS jsonb),'tutor','tutor:practice')
        """,
        version=version,
        item=item,
        kind="choice" if choices else "number",
        language=language,
        subject=subject,
        prompt=prompt,
        choices=json.dumps(list(choices)),
    )
    await execute(
        db,
        """
        INSERT INTO item_answer_keys(item_version_id,accepted_answer,hint,checker_version)
        VALUES (:version,:answer,'',:checker)
        """,
        version=version,
        answer=answer,
        checker="tutor:review" if answer is None else f"math:{answer_format}:1",
    )
    await execute(
        db,
        """
        INSERT INTO tutor_bank(item_version_id,child_id,answer_format)
        VALUES (:version,:child,:format)
        """,
        **scope,
        version=version,
        format=answer_format,
    )
    await execute(
        db,
        """
        INSERT INTO learning_exercises(id,household_id,child_id,item_version_id,open_key)
        VALUES (:exercise,:household,:child,:version,:key)
        """,
        **scope,
        exercise=exercise,
        version=version,
        key=uuid4(),
    )
    return exercise


async def item(db, scope, exercise):
    if not exercise:
        return None
    result = await row(
        db,
        """
        SELECT v.id,v.kind,v.prompt,v.choices,k.accepted_answer,k.checker_version,
               b.answer_format,a.id AS attempt_id
        FROM learning_exercises e JOIN item_versions v ON v.id=e.item_version_id
        JOIN item_answer_keys k ON k.item_version_id=v.id
        JOIN tutor_bank b ON b.item_version_id=v.id AND b.child_id=e.child_id
        LEFT JOIN learning_attempts a ON a.exercise_id=e.id
        WHERE e.household_id=:household AND e.child_id=:child AND e.id=:exercise
        """,
        **scope,
        exercise=exercise,
    )
    if not result:
        return None
    return Question(
        id=result["id"],
        prompt=result["prompt"],
        choices=result["choices"],
        answer_format=result["answer_format"],
    ), result
