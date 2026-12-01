"""Store earned marks and bounded AI rubric suggestions."""

from alembic import op

revision = "6"
down_revision = "5"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        "ALTER TABLE learning_attempts ADD COLUMN earned_marks numeric(5,2) CHECK (earned_marks >= 0)"
    )
    op.drop_constraint("attempt_base_assessment", "learning_attempts", type_="check")
    op.create_check_constraint(
        "attempt_base_assessment",
        "learning_attempts",
        """
        (outcome = 'unassessed' AND review_status = 'needs_review') OR
        (outcome IN ('correct','partial','incorrect') AND review_status = 'verified')
    """,
    )
    op.execute(
        "ALTER TABLE assessment_revisions ADD COLUMN earned_marks numeric(5,2) CHECK (earned_marks >= 0)"
    )
    op.execute("ALTER TABLE exercise_ai_assessments ADD COLUMN criteria jsonb")
