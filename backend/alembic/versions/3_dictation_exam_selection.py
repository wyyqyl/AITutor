"""Allow exams to use a subset of the assigned dictation words."""

from alembic import op

revision = "3"
down_revision = "2"
branch_labels = None
depends_on = None


def upgrade() -> None:
    name = "dictation_run_selection"
    op.drop_constraint(name, "dictation_runs", type_="check")
    op.create_check_constraint(
        name,
        "dictation_runs",
        "word_positions IS NULL OR cardinality(word_positions) BETWEEN 1 AND 50",
    )
