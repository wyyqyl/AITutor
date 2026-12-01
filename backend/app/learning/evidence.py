"""Deterministic, per-question recall scheduling."""

from datetime import UTC, datetime

from fsrs import Card, Rating, Scheduler

ALGORITHM = "fsrs-6.3.3-v1"
SCHEDULER = Scheduler(desired_retention=0.9, enable_fuzzing=False)


def replay(card_id: int, reviews: list[tuple[datetime, int]]) -> Card:
    card = Card(card_id=card_id, due=reviews[0][0].astimezone(UTC))
    for reviewed_at, rating in reviews:
        card, _ = SCHEDULER.review_card(card, Rating(rating), reviewed_at.astimezone(UTC))
    return card
