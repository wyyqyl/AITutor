"""Move child authentication to revocable device sessions."""

from alembic import op

revision = "14"
down_revision = "13"


def upgrade():
    op.execute("""
        ALTER TABLE devices
          ALTER COLUMN uid DROP NOT NULL,
          ADD COLUMN session_nonce uuid,
          ADD COLUMN session_digest bytea UNIQUE,
          ADD COLUMN session_expires_at timestamptz
    """)
    op.execute("ALTER TABLE pairings ADD COLUMN issue_digest bytea UNIQUE")
