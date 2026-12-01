CREATE TABLE retention_preferences (
    child_id uuid PRIMARY KEY,
    household_id uuid NOT NULL,
    capture_days smallint NOT NULL CHECK (capture_days BETWEEN 1 AND 365),
    transcript_days smallint NOT NULL CHECK (transcript_days BETWEEN 1 AND 365),
    version integer NOT NULL CHECK (version > 0),
    FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id) ON DELETE CASCADE
);

CREATE TABLE child_deletions (
    child_id uuid PRIMARY KEY,
    household_id uuid NOT NULL,
    deleted_at timestamptz NOT NULL,
    files_removed_at timestamptz,
    retry_at timestamptz NOT NULL
);
CREATE INDEX child_deletions_pending ON child_deletions (retry_at) WHERE files_removed_at IS NULL;

CREATE TABLE expired_material_files (
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    digest char(64) NOT NULL CHECK (digest ~ '^[[:xdigit:]]{64}$'),
    PRIMARY KEY (child_id, digest),
    FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id) ON DELETE CASCADE
);
