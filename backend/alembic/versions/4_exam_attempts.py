"""Support independent timed paper attempts and saved review flags."""

from alembic import op

revision = "4"
down_revision = "3"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        "ALTER TABLE practice_exam_runs ADD COLUMN round integer NOT NULL DEFAULT 1 CHECK (round > 0)"
    )
    op.execute("ALTER TABLE practice_exam_runs ADD COLUMN flagged integer[] NOT NULL DEFAULT '{}'")
    op.drop_constraint("practice_exam_runs_pkey", "practice_exam_runs", type_="primary")
    op.create_primary_key("practice_exam_runs_pkey", "practice_exam_runs", ["set_id", "round"])
    op.execute(
        "ALTER TABLE learning_exercises ADD COLUMN exam_round integer NOT NULL DEFAULT 1 CHECK (exam_round > 0)"
    )
    op.drop_index("learning_exercise_practice", table_name="learning_exercises")
    op.execute("""CREATE UNIQUE INDEX learning_exercise_practice ON learning_exercises
        (household_id, child_id, item_version_id, exam_round)
        WHERE review_due_at IS NULL AND dictation_round IS NULL""")
