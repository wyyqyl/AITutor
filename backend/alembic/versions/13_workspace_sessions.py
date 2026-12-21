"""Record when a parent entered the PIN for audited overrides."""

from alembic import op

revision = "13"
down_revision = "12"


def upgrade():
    # Temporary grants must not become permanent, even if already expired.
    op.execute(
        "UPDATE shared_workspaces SET grant_digest=NULL, grant_expires_at=NULL, pin_version=NULL WHERE grant_digest IS NOT NULL"
    )
    op.execute("ALTER TABLE shared_workspaces RENAME COLUMN grant_expires_at TO grant_issued_at")
