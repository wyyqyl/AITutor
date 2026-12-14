"""Cache selected words separately from the parent's complete dictation clips."""

from alembic import op

revision = "9"
down_revision = "8"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE dictation_review_audio (
            task_id uuid NOT NULL REFERENCES household_tasks(id) ON DELETE CASCADE,
            task_version integer NOT NULL,
            voice varchar(4) NOT NULL CHECK (voice IN ('cmn','yue','en','uk')),
            word varchar(160) NOT NULL,
            attempts smallint NOT NULL DEFAULT 1 CHECK (attempts BETWEEN 1 AND 2),
            retry_after timestamptz NOT NULL,
            wav bytea CHECK (octet_length(wav) BETWEEN 44 AND 1000000),
            PRIMARY KEY (task_id,task_version,voice,word)
        )
    """)
