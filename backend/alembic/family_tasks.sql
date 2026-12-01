CREATE TABLE household_tasks (
    id uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households(id),
    title varchar(120) NOT NULL,
    subject varchar(32) NOT NULL REFERENCES subjects(code),
    kind varchar(12) NOT NULL CHECK (kind IN ('practice','dictation')),
    body jsonb NOT NULL,
    version integer NOT NULL DEFAULT 1,
    enabled boolean NOT NULL DEFAULT true,
    reviewed boolean NOT NULL DEFAULT true,
    deleted_at timestamptz,
    created_at timestamptz NOT NULL,
    created_by uuid REFERENCES parent_memberships(id),
    UNIQUE (household_id,id)
);
CREATE INDEX household_tasks_list ON household_tasks (household_id,created_at DESC,id);

CREATE TABLE task_assignments (
    id uuid PRIMARY KEY,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    task_id uuid NOT NULL,
    task_version integer NOT NULL,
    snapshot jsonb NOT NULL,
    practice_id uuid REFERENCES practice_sets(id) ON DELETE CASCADE,
    assigned_at timestamptz NOT NULL,
    due_on date,
    removed_at timestamptz,
    completed_at timestamptz,
    FOREIGN KEY (household_id,child_id) REFERENCES children(household_id,id) ON DELETE CASCADE,
    FOREIGN KEY (household_id,task_id) REFERENCES household_tasks(household_id,id),
    CONSTRAINT task_assignments_household_id_child_id_task_id_task_versi_key
        UNIQUE (household_id,child_id,task_id,task_version)
);
CREATE INDEX task_assignments_child ON task_assignments(child_id,assigned_at DESC);
CREATE UNIQUE INDEX task_assignment_practice ON task_assignments(practice_id) WHERE practice_id IS NOT NULL;

CREATE TABLE dictation_runs (
    id uuid PRIMARY KEY,
    assignment_id uuid NOT NULL REFERENCES task_assignments(id) ON DELETE CASCADE,
    mode varchar(8) NOT NULL CHECK (mode IN ('learn','practice','exam')),
    voice varchar(4) NOT NULL CHECK (voice IN ('en','uk','cmn','yue')),
    position integer NOT NULL DEFAULT 0,
    repetitions smallint NOT NULL CHECK (repetitions BETWEEN 1 AND 5),
    seconds_per_character smallint NOT NULL CHECK (seconds_per_character BETWEEN 1 AND 10),
    started_at timestamptz NOT NULL,
    advance_at timestamptz,
    finished_at timestamptz,
    paused_seconds double precision,
    word_positions integer[],
    CONSTRAINT dictation_run_selection CHECK (
        word_positions IS NULL OR (mode <> 'exam' AND cardinality(word_positions) BETWEEN 1 AND 50)
    )
);
CREATE INDEX dictation_run_assignment ON dictation_runs(assignment_id,mode,started_at DESC);

CREATE TABLE dictation_audio (
    task_id uuid NOT NULL REFERENCES household_tasks(id) ON DELETE CASCADE,
    task_version integer NOT NULL,
    position integer NOT NULL,
    voice varchar(4) NOT NULL CHECK (voice IN ('cmn','yue','en','uk')),
    word varchar(160) NOT NULL,
    failed boolean NOT NULL DEFAULT false,
    lease_until timestamptz,
    wav bytea CHECK (octet_length(wav) BETWEEN 44 AND 1000000),
    seconds real CHECK (seconds > 0 AND seconds <= 30),
    CHECK ((wav IS NULL) = (seconds IS NULL)),
    PRIMARY KEY (task_id,task_version,position,voice)
);
CREATE INDEX dictation_audio_pending ON dictation_audio(lease_until,task_id,task_version)
    WHERE wav IS NULL AND NOT failed;

CREATE TABLE household_drafts (
    household_id uuid NOT NULL REFERENCES households(id),
    request_key uuid NOT NULL,
    fingerprint char(64) NOT NULL,
    reserved_at timestamptz NOT NULL,
    lease_until timestamptz NOT NULL,
    attempts smallint NOT NULL DEFAULT 1 CHECK (attempts BETWEEN 1 AND 2),
    task_id uuid REFERENCES household_tasks(id),
    PRIMARY KEY (household_id,request_key)
);

CREATE TABLE exercise_draft_jobs (
    id uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    parent_id uuid NOT NULL REFERENCES parent_memberships(id) ON DELETE CASCADE,
    fingerprint char(64) NOT NULL,
    subject varchar(32) NOT NULL REFERENCES subjects(code),
    state text NOT NULL CHECK (state IN ('queued','running','complete','partial','failed','closed')),
    version integer NOT NULL DEFAULT 1,
    claims integer NOT NULL DEFAULT 0,
    requested integer NOT NULL CHECK (requested BETWEEN 1 AND 50),
    saved integer NOT NULL DEFAULT 0 CHECK (saved BETWEEN 0 AND requested),
    input jsonb,
    targets jsonb,
    notification jsonb,
    task_id uuid,
    task_version integer,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    lease_until timestamptz,
    FOREIGN KEY (household_id,task_id) REFERENCES household_tasks(household_id,id) ON DELETE CASCADE
);
CREATE INDEX exercise_generation_household ON exercise_draft_jobs(household_id,updated_at DESC);
CREATE INDEX exercise_generation_pending ON exercise_draft_jobs(updated_at)
    WHERE state IN ('queued','running');
