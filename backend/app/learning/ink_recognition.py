"""Suggest a local transcription of submitted ink without assigning a grade."""

import asyncio
import os
from pathlib import Path
from subprocess import TimeoutExpired
from tempfile import TemporaryDirectory

from PIL import Image, ImageDraw

from app.focus.ledger import execute, row
from app.identity.errors import IdentityError
from app.learning.grading import text_key
from app.learning.interactive import ink_paths
from app.materials.jobs import extract_pages
from app.practice_sets.player import can_play

HANDWRITING_CHECKER = "exercise:handwriting:1"


def recognize(response):
    paths = ink_paths(response)
    if not paths:
        return None
    image = Image.new("RGB", (432, 232), "white")
    pen = ImageDraw.Draw(image)
    for path in paths:
        pixels = [(16 + x * 400 / 31, 16 + y * 200 / 31) for x, y in path]
        pen.line(pixels, fill="black", width=5, joint="curve")
        for x, y in pixels:
            pen.ellipse((x - 2, y - 2, x + 2, y + 2), fill="black")
    with TemporaryDirectory(prefix="aitutor-ink-") as directory:
        path = Path(directory) / "ink.png"
        image.save(path)
        pages = extract_pages(path, "image/png", timeout=10)
    lines = pages[0]["printed_lines"] if pages else []
    text = " ".join(line["text"] for line in lines).strip()
    if not 0 < len(text) <= 120:
        return None
    return text, min(line["score"] for line in lines)


async def assess_ink(identity, slots, actor, child, attempt):
    if not os.getenv("MATERIAL_OCR_MODELS"):
        return None
    scope = {"household": actor.household_id, "child": child, "attempt": attempt}
    try:
        async with identity.engine.begin() as db:
            await identity.scoped_child(db, actor, child, lock=True)
            item = await row(
                db,
                """
                SELECT a.item_version_id,a.response,k.accepted_answer,r.attempt_id,r.transcript,r.confidence,r.outcome
                FROM learning_attempts a JOIN item_answer_keys k ON k.item_version_id=a.item_version_id
                LEFT JOIN exercise_ai_assessments r ON r.attempt_id=a.id
                WHERE a.id=:attempt AND a.household_id=:household AND a.child_id=:child AND a.checker_version=:checker
                  AND NOT EXISTS (SELECT 1 FROM assessment_revisions c WHERE c.attempt_id=a.id)
            """,
                **scope,
                checker=HANDWRITING_CHECKER,
            )
            if item is None or not await can_play(db, scope, item=item["item_version_id"]):
                return None
            if item["attempt_id"] is not None:
                return (
                    (item["outcome"], item["transcript"], item["confidence"])
                    if item["transcript"]
                    else None
                )
            await execute(
                db,
                "INSERT INTO exercise_ai_assessments(attempt_id,reserved_at,source) VALUES (:attempt,:now,'ink')",
                **scope,
                now=identity.clock.now(),
            )

        async with slots:
            result = await asyncio.to_thread(recognize, item["response"])
        if result is None:
            return None
        transcript, confidence = result
        outcome = (
            "correct"
            if confidence >= 0.9 and text_key(transcript) == text_key(item["accepted_answer"])
            else "uncertain"
        )
        async with identity.engine.begin() as db:
            await identity.scoped_child(db, actor, child, lock=True)
            if not await can_play(db, scope, item=item["item_version_id"]):
                return None
            updated = await execute(
                db,
                """
                UPDATE exercise_ai_assessments SET transcript=:transcript,confidence=:confidence,outcome=:outcome
                WHERE attempt_id=:attempt AND NOT EXISTS (SELECT 1 FROM assessment_revisions c WHERE c.attempt_id=:attempt)
            """,
                **scope,
                transcript=transcript,
                confidence=confidence,
                outcome=outcome,
            )
            return (outcome, transcript, confidence) if updated.rowcount else None
    except (IdentityError, OSError, TimeoutExpired, ValueError):
        return None
