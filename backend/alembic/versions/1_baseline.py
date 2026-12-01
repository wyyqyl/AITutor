"""Create the AI Tutor release 1 database."""

from pathlib import Path

from alembic import op

revision = "1"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    schema = Path(__file__).resolve().parent.parent
    for filename in (
        "schema.sql",
        "privacy.sql",
        "practice_sets.sql",
        "homework.sql",
        "practice_exams.sql",
        "tutor_voice.sql",
        "family_tasks.sql",
    ):
        op.execute((schema / filename).read_text(encoding="utf-8"))
    op.execute("""
        INSERT INTO subjects (code,name) VALUES
        ('math','Math'), ('chinese','Chinese'), ('english','English'),
        ('science','Science'), ('other','Other')
    """)
