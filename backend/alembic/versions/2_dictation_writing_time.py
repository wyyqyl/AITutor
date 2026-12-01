"""Allow up to 30 seconds per character in dictation."""

from alembic import op

revision = "2"
down_revision = "1"
branch_labels = None
depends_on = None


def upgrade() -> None:
    name = "dictation_runs_seconds_per_character_check"
    op.drop_constraint(name, "dictation_runs", type_="check")
    op.create_check_constraint(name, "dictation_runs", "seconds_per_character BETWEEN 1 AND 30")
