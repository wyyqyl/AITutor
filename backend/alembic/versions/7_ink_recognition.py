"""Keep handwriting suggestions and full multi-part answers."""

from alembic import op

revision = "7"
down_revision = "6"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("ALTER TABLE item_answer_keys ALTER COLUMN accepted_answer TYPE text")
    op.execute("ALTER TABLE learning_attempts ALTER COLUMN response TYPE varchar(1000)")
    op.execute("ALTER TABLE learning_exercises ALTER COLUMN draft_response TYPE varchar(1000)")
    op.execute(
        "ALTER TABLE exercise_ai_assessments ADD COLUMN source text NOT NULL DEFAULT 'model' CHECK (source IN ('model','ink'))"
    )
    op.execute("ALTER TABLE exercise_ai_assessments ADD COLUMN transcript varchar(120)")
    op.execute(
        "ALTER TABLE exercise_ai_assessments ADD COLUMN confidence real CHECK (confidence BETWEEN 0 AND 1)"
    )
