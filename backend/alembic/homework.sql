CREATE TABLE homework_provider_review (
    purpose text PRIMARY KEY CHECK (purpose IN ('child-homework-text','exercise-source-files','exercise-assessment-text')),
    id uuid NOT NULL UNIQUE,
    fingerprint char(64) NOT NULL,
    evidence varchar(200) NOT NULL,
    reviewed_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL CHECK (expires_at > reviewed_at)
);

CREATE TABLE homework_provider_grants (
    child_id uuid NOT NULL,
    household_id uuid NOT NULL,
    id uuid NOT NULL UNIQUE,
    review_id uuid NOT NULL REFERENCES homework_provider_review(id) ON DELETE CASCADE,
    access_version integer NOT NULL CONSTRAINT homework_provider_grants_consent_version_check CHECK (access_version > 0),
    evidence varchar(200) NOT NULL,
    PRIMARY KEY (child_id, review_id),
    FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id) ON DELETE CASCADE
);

CREATE TABLE exercise_ai_assessments (
    attempt_id uuid PRIMARY KEY REFERENCES learning_attempts(id) ON DELETE CASCADE,
    reserved_at timestamptz NOT NULL,
    outcome text CHECK (outcome IN ('correct','partial','incorrect','uncertain'))
);
