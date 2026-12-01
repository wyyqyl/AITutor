"""Persist the latest unsubmitted answer for an exercise."""

from alembic import op

revision = "5"
down_revision = "4"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TABLE learning_exercises ADD COLUMN draft_response varchar(500)")
