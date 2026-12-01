"""Maintain learning memory in the same child transaction as its source record."""

from collections import defaultdict
from datetime import datetime
from uuid import UUID, uuid5

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncConnection

from app.learning import contracts as dto
from app.learning.evidence import ALGORITHM, SCHEDULER, replay

EFFECTIVE_OUTCOME = "COALESCE(revision.outcome, a.outcome)"
EFFECTIVE_REVISION = """
    LEFT JOIN LATERAL (
        SELECT r.revision, r.outcome, r.reason, r.earned_marks FROM assessment_revisions r
        WHERE r.household_id = a.household_id AND r.attempt_id = a.id
        ORDER BY r.revision DESC LIMIT 1
    ) revision ON true
"""


def effective_marks(maximum):
    return f"""CASE WHEN {maximum} IS NOT NULL THEN CASE WHEN revision.revision IS NULL
        THEN COALESCE(a.earned_marks, CASE a.outcome WHEN 'correct' THEN {maximum} WHEN 'incorrect' THEN 0 END)
        ELSE COALESCE(revision.earned_marks, CASE revision.outcome WHEN 'correct' THEN {maximum} WHEN 'incorrect' THEN 0 END)
        END END"""


LEARNING_DAY = "timezone('Asia/Hong_Kong', CAST(:now AS timestamptz))::date"


def review_access(item_column: str) -> str:
    return f"""NOT EXISTS (
        SELECT 1 FROM practice_set_items i JOIN task_assignments a ON a.practice_id=i.set_id
        JOIN household_tasks t ON t.id=a.task_id
        WHERE i.item_version_id={item_column}
          AND (a.removed_at IS NOT NULL OR NOT t.enabled OR t.deleted_at IS NOT NULL)
    )"""


DUE_CARD = f"""
    c.household_id = :household AND c.child_id = :child AND c.due_at <= :now
    AND {review_access("c.item_version_id")}
    AND NOT EXISTS (
        SELECT 1 FROM learning_exercises e JOIN learning_attempts a ON a.exercise_id = e.id
        WHERE (e.household_id, e.child_id, e.item_version_id) =
              (c.household_id, c.child_id, c.item_version_id)
          AND e.review_due_at = c.due_at AND e.review_day = {LEARNING_DAY}
    )
"""


async def refresh_cards(connection: AsyncConnection, scope: dict[str, UUID]) -> None:
    await connection.execute(
        text("""
        INSERT INTO review_logs (attempt_id, assessment_revision, household_id, reviewed_at, rating, algorithm)
        SELECT a.id, assessment.revision, a.household_id, a.submitted_at,
            CASE WHEN assessment.outcome = 'correct' THEN 3
                 WHEN assessment.outcome IN ('incorrect','partial') THEN 1 END,
            :algorithm
        FROM learning_attempts a
        JOIN recall_items i ON i.item_version_id = a.item_version_id
        JOIN learning_exercises e ON e.id = a.exercise_id
        CROSS JOIN LATERAL (
            SELECT 0 AS revision, a.outcome WHERE a.review_status = 'verified'
            UNION ALL
            SELECT r.revision, r.outcome FROM assessment_revisions r
            WHERE r.household_id = a.household_id AND r.attempt_id = a.id
        ) assessment
        WHERE a.household_id = :household AND a.child_id = :child
            AND a.response_mode = 'typed' AND a.attempt_kind = 'independent'
            AND e.dictation_round IS NULL
            AND (a.fresh OR e.review_due_at IS NOT NULL)
        ON CONFLICT DO NOTHING
    """),
        {**scope, "algorithm": ALGORITHM},
    )
    rows = await connection.execute(
        text("""
        SELECT a.item_version_id, log.reviewed_at, log.rating
        FROM learning_attempts a
        CROSS JOIN LATERAL (
            SELECT r.reviewed_at, r.rating FROM review_logs r
            WHERE r.household_id = a.household_id AND r.attempt_id = a.id
            ORDER BY r.assessment_revision DESC LIMIT 1
        ) log
        WHERE a.household_id = :household AND a.child_id = :child AND log.rating IS NOT NULL
        ORDER BY log.reviewed_at, a.id
    """),
        scope,
    )
    history = defaultdict(list)
    for item, at, rating in rows:
        history[item].append((at, rating))
    await connection.execute(
        text("""
        DELETE FROM review_cards WHERE household_id = :household AND child_id = :child
    """),
        scope,
    )
    for item, reviews in history.items():
        card_id = uuid5(scope["child"], str(item)).int & ((1 << 63) - 1)
        card = replay(card_id, reviews)
        await connection.execute(
            text("""
            INSERT INTO review_cards (household_id, child_id, item_version_id, due_at, algorithm, scheduler, card)
            VALUES (:household, :child, :item, :due, :algorithm, CAST(:scheduler AS jsonb), CAST(:card AS jsonb))
        """),
            {
                **scope,
                "item": item,
                "due": card.due,
                "algorithm": ALGORITHM,
                "scheduler": SCHEDULER.to_json(),
                "card": card.to_json(),
            },
        )


async def review_queue(
    connection: AsyncConnection, scope: dict[str, UUID], now: datetime
) -> dto.ReviewQueueView:
    queue = await connection.execute(
        text(f"""
        SELECT ({DUE_CARD}) AS ready,
               CASE WHEN c.due_at > :now OR ({DUE_CARD}) THEN c.due_at
                    ELSE timezone('Asia/Hong_Kong', ({LEARNING_DAY} + 1)::timestamp)
               END AS available_at
        FROM review_cards c
        WHERE c.household_id = :household AND c.child_id = :child
          AND {review_access("c.item_version_id")}
    """),
        {**scope, "now": now},
    )
    due = queue.mappings().all()
    return dto.ReviewQueueView(
        due_count=sum(row["ready"] for row in due),
        next_due_at=min((row["available_at"] for row in due if not row["ready"]), default=None),
    )
