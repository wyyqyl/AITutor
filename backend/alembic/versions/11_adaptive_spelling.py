"""Prepare spelling material once per saved English dictation version."""

from alembic import op

revision = "11"
down_revision = "10"


def upgrade():
    op.execute("""
        CREATE TABLE dictation_spelling (
            task_id uuid NOT NULL REFERENCES household_tasks(id) ON DELETE CASCADE,
            task_version integer NOT NULL,
            attempts smallint NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 2),
            retry_after timestamptz,
            lessons jsonb,
            PRIMARY KEY (task_id, task_version)
        );
        CREATE INDEX dictation_spelling_pending ON dictation_spelling(retry_after)
            WHERE lessons IS NULL AND attempts < 2;
    """)
