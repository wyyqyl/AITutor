"""Distinguish dictation clips that speak punctuation from earlier recordings."""

from alembic import op

revision = "8"
down_revision = "7"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        "ALTER TABLE dictation_audio ADD COLUMN punctuation_names boolean NOT NULL DEFAULT false"
    )
