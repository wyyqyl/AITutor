-- Core PostgreSQL schema. Planning and privacy tables are installed by the same baseline.

-- Identity and shared workspaces

CREATE TABLE households (
    id uuid NOT NULL,
    timezone varchar(64) DEFAULT 'Asia/Hong_Kong'::varchar NOT NULL,
    CONSTRAINT households_pkey PRIMARY KEY (id)
);

CREATE TABLE parent_memberships (
    uid varchar(128) NOT NULL,
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    is_admin boolean DEFAULT false NOT NULL,
    is_owner boolean NOT NULL DEFAULT true,
    email varchar(320),
    revoked_at timestamptz,
    UNIQUE (household_id,id),
    CONSTRAINT parent_memberships_id_key UNIQUE (id),
    CONSTRAINT parent_memberships_pkey PRIMARY KEY (uid)
);

CREATE TABLE parent_access_requests (
    uid varchar(128) NOT NULL,
    id uuid NOT NULL,
    email varchar(320) NOT NULL,
    requested_at timestamptz NOT NULL,
    approved_by uuid,
    approved_at timestamptz,
    CONSTRAINT parent_access_requests_id_key UNIQUE (id),
    CONSTRAINT parent_access_requests_pkey PRIMARY KEY (uid)
);

CREATE TABLE children (
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    alias varchar(48) NOT NULL,
    grade smallint NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    access_version integer DEFAULT 1 NOT NULL,
    avatar varchar(12) NOT NULL DEFAULT 'book'
        CHECK (avatar IN ('book','star','rocket','leaf','music','puzzle')),
    profile_version integer NOT NULL DEFAULT 0,
    CONSTRAINT children_primary_grade CHECK (((grade >= 1) AND (grade <= 6))),
    CONSTRAINT children_household_id_id_key UNIQUE (household_id, id),
    CONSTRAINT children_pkey PRIMARY KEY (id)
);

CREATE TABLE parent_child_grants (
    household_id uuid NOT NULL,
    parent_id uuid NOT NULL,
    child_id uuid NOT NULL,
    PRIMARY KEY (parent_id,child_id),
    FOREIGN KEY (household_id,parent_id) REFERENCES parent_memberships(household_id,id),
    FOREIGN KEY (household_id,child_id) REFERENCES children(household_id,id) ON DELETE CASCADE
);

CREATE TABLE family_invites (
    id uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households(id),
    inviter_id uuid NOT NULL REFERENCES parent_memberships(id),
    email varchar(320) NOT NULL,
    digest bytea NOT NULL UNIQUE,
    children uuid[] NOT NULL,
    expires_at timestamptz NOT NULL,
    closed_at timestamptz
);
CREATE UNIQUE INDEX family_invites_open ON family_invites(household_id,email)
    WHERE closed_at IS NULL;

CREATE TABLE devices (
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    uid varchar(128) NOT NULL,
    created_at timestamptz NOT NULL,
    revoked_at timestamptz,
    scope_parent_id uuid REFERENCES parent_memberships(id),
    CONSTRAINT devices_household_id_child_id_id_key UNIQUE (household_id, child_id, id),
    CONSTRAINT devices_pkey PRIMARY KEY (id),
    CONSTRAINT devices_uid_key UNIQUE (uid)
);

CREATE TABLE pairings (
    code_digest varchar(64) NOT NULL,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    expires_at timestamptz NOT NULL,
    device_id uuid,
    redemption_digest varchar(64),
    revoked_at timestamptz,
    scope_parent_id uuid REFERENCES parent_memberships(id),
    CONSTRAINT pairings_redemption_complete CHECK (((device_id IS NULL) = (redemption_digest IS NULL))),
    CONSTRAINT pairings_pkey PRIMARY KEY (code_digest)
);

CREATE TABLE pairing_rate_limits (
    peer_digest varchar(64) NOT NULL,
    minute timestamptz NOT NULL,
    attempts integer NOT NULL,
    CONSTRAINT pairing_rate_limits_pkey PRIMARY KEY (peer_digest, minute)
);

CREATE TABLE identity_events (
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    target_id uuid NOT NULL,
    kind varchar(32) NOT NULL,
    access_version integer,
    request_idempotency uuid,
    created_at timestamptz NOT NULL,
    CONSTRAINT identity_events_actor_id_target_id_request_idempotency_key UNIQUE (actor_id, target_id, request_idempotency),
    CONSTRAINT identity_events_pkey PRIMARY KEY (id)
);

CREATE TABLE workspace_pins (
    parent_id uuid NOT NULL,
    salt bytea NOT NULL,
    digest bytea NOT NULL,
    version integer NOT NULL,
    failures smallint DEFAULT '0'::smallint NOT NULL,
    window_started_at timestamptz,
    CONSTRAINT workspace_pins_pkey PRIMARY KEY (parent_id)
);

CREATE TABLE shared_workspaces (
    device_id uuid NOT NULL,
    parent_id uuid NOT NULL,
    grant_digest bytea,
    grant_expires_at timestamptz,
    pin_version integer,
    CONSTRAINT shared_workspaces_pkey PRIMARY KEY (device_id)
);

-- Catalogue and learning evidence

CREATE TABLE subjects (
    code varchar(20) NOT NULL,
    name varchar(64) NOT NULL,
    CONSTRAINT subjects_pkey PRIMARY KEY (code)
);

CREATE TABLE content_items (
    id uuid NOT NULL,
    CONSTRAINT content_items_pkey PRIMARY KEY (id)
);

CREATE TABLE item_versions (
    id uuid NOT NULL,
    item_id uuid NOT NULL,
    version integer NOT NULL,
    kind varchar(16) NOT NULL,
    language varchar(16) NOT NULL,
    subject varchar(32) NOT NULL,
    prompt varchar(1702) NOT NULL,
    choices jsonb NOT NULL,
    source_kind varchar(32) NOT NULL,
    source_reference varchar(250) NOT NULL,
    CONSTRAINT item_known_kind CHECK (kind IN ('choice', 'number', 'short_text')),
    CONSTRAINT item_positive_version CHECK ((version > 0)),
    CONSTRAINT item_versions_item_id_version_key UNIQUE (item_id, version),
    CONSTRAINT item_versions_pkey PRIMARY KEY (id)
);

CREATE TABLE item_answer_keys (
    item_version_id uuid NOT NULL,
    accepted_answer varchar(500),
    details jsonb NOT NULL DEFAULT '{}'::jsonb,
    hint varchar(250) NOT NULL,
    checker_version varchar(48) NOT NULL,
    CONSTRAINT item_answer_keys_pkey PRIMARY KEY (item_version_id)
);

CREATE TABLE math_items (
    item_version_id uuid NOT NULL,
    band smallint NOT NULL,
    "position" smallint NOT NULL,
    seed integer NOT NULL,
    operation varchar(24) NOT NULL,
    answer_format varchar(12) NOT NULL,
    unit varchar(12),
    prompt_zh varchar(500) NOT NULL,
    hint_zh varchar(250) NOT NULL,
    steps_en jsonb NOT NULL,
    steps_zh jsonb NOT NULL,
    CONSTRAINT math_answer_format CHECK (answer_format IN ('choice', 'number', 'fraction', 'quantity')),
    CONSTRAINT math_bank_position CHECK (band BETWEEN 1 AND 3 AND "position" > 0),
    CONSTRAINT math_items_band_position_key UNIQUE (band, "position"),
    CONSTRAINT math_items_pkey PRIMARY KEY (item_version_id)
);

CREATE TABLE subject_practice_items (
    item_version_id uuid NOT NULL,
    deck varchar(16) NOT NULL,
    "position" smallint NOT NULL,
    prompt_zh varchar(500),
    choices_zh jsonb,
    hint_zh varchar(250),
    steps_en jsonb NOT NULL,
    steps_zh jsonb NOT NULL,
    variants jsonb NOT NULL,
    audio varchar(8),
    voice_options jsonb NOT NULL,
    CONSTRAINT subject_deck_position CHECK (deck IN ('chinese', 'dictation', 'english', 'science') AND "position" > 0),
    CONSTRAINT subject_practice_items_deck_position_key UNIQUE (deck, "position"),
    CONSTRAINT subject_practice_items_pkey PRIMARY KEY (item_version_id)
);

CREATE TABLE dictation_rounds (
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    number integer NOT NULL,
    started_at timestamptz NOT NULL,
    CONSTRAINT dictation_round_positive CHECK ((number > 0)),
    CONSTRAINT dictation_rounds_pkey PRIMARY KEY (household_id, child_id, number)
);

CREATE TABLE learning_exercises (
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    item_version_id uuid NOT NULL,
    open_key uuid NOT NULL,
    hinted_at timestamptz,
    review_due_at timestamptz,
    review_day date,
    dictation_round integer,
    CONSTRAINT exercise_review_slot CHECK (((review_due_at IS NULL) = (review_day IS NULL))),
    CONSTRAINT exercise_single_mode CHECK (((dictation_round IS NULL) OR (review_due_at IS NULL))),
    CONSTRAINT learning_exercises_household_id_child_id_id_item_version__key UNIQUE (household_id, child_id, id, item_version_id),
    CONSTRAINT learning_exercises_household_id_child_id_open_key_key UNIQUE (household_id, child_id, open_key),
    CONSTRAINT learning_exercises_pkey PRIMARY KEY (id)
);

CREATE TABLE learning_attempts (
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    exercise_id uuid NOT NULL,
    item_version_id uuid NOT NULL,
    request_key uuid NOT NULL,
    response varchar(500) NOT NULL,
    attempt_kind varchar(16) NOT NULL,
    fresh boolean NOT NULL,
    outcome varchar(12) NOT NULL,
    review_status varchar(16) NOT NULL,
    checker_version varchar(48) NOT NULL,
    submitted_at timestamptz NOT NULL,
    response_mode varchar(12) DEFAULT 'typed'::varchar NOT NULL,
    CONSTRAINT attempt_base_assessment CHECK (
        (outcome = 'unassessed' AND review_status = 'needs_review') OR
        (outcome IN ('correct', 'incorrect') AND review_status = 'verified')
    ),
    CONSTRAINT attempt_known_kind CHECK (attempt_kind IN ('independent', 'assisted', 'demonstrated', 'exam')),
    CONSTRAINT known_response_mode CHECK (response_mode IN ('typed', 'paper', 'audio_skip')),
    CONSTRAINT learning_attempts_exercise_id_key UNIQUE (exercise_id),
    CONSTRAINT learning_attempts_household_id_id_key UNIQUE (household_id, id),
    CONSTRAINT learning_attempts_household_id_child_id_request_key_key UNIQUE (household_id, child_id, request_key),
    CONSTRAINT learning_attempts_pkey PRIMARY KEY (id)
);

CREATE TABLE assessment_revisions (
    attempt_id uuid NOT NULL,
    revision integer NOT NULL,
    household_id uuid NOT NULL,
    parent_id uuid NOT NULL,
    request_key uuid NOT NULL,
    outcome varchar(12) NOT NULL,
    reason varchar(250) NOT NULL,
    created_at timestamptz NOT NULL,
    CONSTRAINT assessment_known_outcome CHECK (outcome IN ('correct', 'partial', 'incorrect', 'unassessed')),
    CONSTRAINT positive_assessment_revision CHECK ((revision > 0)),
    CONSTRAINT assessment_revisions_attempt_id_request_key_key UNIQUE (attempt_id, request_key),
    CONSTRAINT assessment_revisions_pkey PRIMARY KEY (attempt_id, revision)
);

CREATE TABLE recall_items (
    item_version_id uuid NOT NULL,
    CONSTRAINT recall_items_pkey PRIMARY KEY (item_version_id)
);

CREATE TABLE review_cards (
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    item_version_id uuid NOT NULL,
    due_at timestamptz NOT NULL,
    algorithm varchar(32) NOT NULL,
    scheduler jsonb NOT NULL,
    card jsonb NOT NULL,
    CONSTRAINT review_cards_pkey PRIMARY KEY (household_id, child_id, item_version_id)
);

CREATE TABLE review_logs (
    attempt_id uuid NOT NULL,
    assessment_revision integer NOT NULL,
    household_id uuid NOT NULL,
    reviewed_at timestamptz NOT NULL,
    rating smallint,
    algorithm varchar(32) NOT NULL,
    CONSTRAINT review_observed_rating CHECK ((rating = ANY (ARRAY[1, 3]))),
    CONSTRAINT review_logs_pkey PRIMARY KEY (attempt_id, assessment_revision)
);

CREATE TABLE review_open_requests (
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    request_key uuid NOT NULL,
    exercise_id uuid NOT NULL,
    item_version_id uuid NOT NULL,
    CONSTRAINT review_open_requests_pkey PRIMARY KEY (household_id, child_id, request_key)
);

-- Focus and session policy

CREATE TABLE focus_policies (
    child_id uuid NOT NULL,
    version integer NOT NULL,
    settings jsonb NOT NULL,
    parent_id uuid NOT NULL,
    request_key uuid NOT NULL,
    created_at timestamptz NOT NULL,
    CONSTRAINT focus_policies_version_check CHECK ((version > 0)),
    CONSTRAINT focus_policies_pkey PRIMARY KEY (child_id, version),
    CONSTRAINT focus_policies_child_id_request_key_key UNIQUE (child_id, request_key)
);

CREATE TABLE focus_sessions (
    id uuid NOT NULL,
    child_id uuid NOT NULL,
    exercise_id uuid,
    mode text NOT NULL,
    device_id uuid NOT NULL,
    policy_version integer NOT NULL,
    access_version integer NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    state text NOT NULL,
    opened_at timestamptz NOT NULL,
    last_input timestamptz NOT NULL,
    deadline timestamptz NOT NULL,
    override_until timestamptz,
    turns integer DEFAULT 0 NOT NULL,
    streak integer DEFAULT 0 NOT NULL,
    homework_subject text,
    homework_goal text,
    CONSTRAINT focus_objective CHECK ((((exercise_id IS NOT NULL) AND (homework_subject IS NULL) AND (homework_goal IS NULL)) OR ((exercise_id IS NULL) AND (homework_subject IS NOT NULL) AND (homework_goal IS NOT NULL) AND (mode = 'practice'::text)))),
    CONSTRAINT focus_sessions_homework_goal_check CHECK ((homework_goal = ANY (ARRAY['understand'::text, 'check_method'::text]))),
    CONSTRAINT focus_sessions_mode_check CHECK ((mode = ANY (ARRAY['practice'::text, 'explore'::text, 'game'::text]))),
    CONSTRAINT focus_sessions_pkey PRIMARY KEY (id),
    CONSTRAINT focus_sessions_child_id_exercise_id_mode_key UNIQUE (child_id, exercise_id, mode),
    CONSTRAINT focus_sessions_child_id_id_key UNIQUE (child_id, id)
);

CREATE TABLE focus_segments (
    id bigint NOT NULL,
    child_id uuid NOT NULL,
    session_id uuid NOT NULL,
    day date NOT NULL,
    started_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    ended_at timestamptz,
    CONSTRAINT focus_segments_check CHECK (((expires_at > started_at) AND (expires_at <= (started_at + '00:00:30'::interval)))),
    CONSTRAINT focus_segments_check1 CHECK (((ended_at >= started_at) AND (ended_at <= expires_at))),
    CONSTRAINT focus_segments_pkey PRIMARY KEY (id)
);

CREATE TABLE focus_events (
    child_id uuid NOT NULL,
    request_key uuid NOT NULL,
    actor_id uuid NOT NULL,
    session_id uuid,
    operation text NOT NULL,
    reason text NOT NULL,
    admitted boolean DEFAULT false NOT NULL,
    redirect boolean DEFAULT false NOT NULL,
    created_at timestamptz NOT NULL,
    CONSTRAINT focus_events_pkey PRIMARY KEY (child_id, request_key)
);

CREATE TABLE focus_overrides (
    child_id uuid NOT NULL,
    session_id uuid NOT NULL,
    parent_id uuid NOT NULL,
    request_key uuid NOT NULL,
    starts_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL,
    policy_version integer NOT NULL,
    CONSTRAINT focus_overrides_check CHECK (((expires_at > starts_at) AND (expires_at <= (starts_at + '00:15:00'::interval)))),
    CONSTRAINT focus_overrides_pkey PRIMARY KEY (child_id, request_key)
);

-- Materials and processing jobs

CREATE TABLE materials (
    id uuid NOT NULL,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    name text NOT NULL,
    mime text NOT NULL,
    digest char(64) NOT NULL,
    size integer NOT NULL,
    created_at timestamptz NOT NULL,
    access_version integer NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    revision integer DEFAULT 0 NOT NULL,
    approved_revision integer,
    capture_session uuid,
    capture_kind text,
    confirmed_revision integer,
    CONSTRAINT capture_consistency CHECK (((capture_kind IS NULL) = (capture_session IS NULL))),
    CONSTRAINT materials_capture_kind_check CHECK ((capture_kind = ANY (ARRAY['photo'::text, 'ink'::text]))),
    CONSTRAINT materials_size_check CHECK (((size >= 1) AND (size <= 26214400))),
    CONSTRAINT materials_pkey PRIMARY KEY (id)
);

CREATE TABLE material_revisions (
    material_id uuid NOT NULL,
    revision integer NOT NULL,
    pages jsonb NOT NULL,
    created_at timestamptz NOT NULL,
    parent_approved boolean DEFAULT false NOT NULL,
    CONSTRAINT material_revisions_pkey PRIMARY KEY (material_id, revision)
);

CREATE TABLE material_jobs (
    material_id uuid NOT NULL,
    state text NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    available_at timestamptz NOT NULL,
    lease uuid,
    expires_at timestamptz,
    error text,
    CONSTRAINT material_jobs_check CHECK (((state = 'processing'::text) = (lease IS NOT NULL))),
    CONSTRAINT material_jobs_check1 CHECK (((lease IS NULL) = (expires_at IS NULL))),
    CONSTRAINT material_jobs_state_check CHECK ((state = ANY (ARRAY['queued'::text, 'processing'::text, 'review'::text, 'rejected'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT material_jobs_pkey PRIMARY KEY (material_id)
);

CREATE TABLE material_requests (
    child_id uuid NOT NULL,
    key uuid NOT NULL,
    material_id uuid NOT NULL,
    fingerprint text NOT NULL,
    CONSTRAINT material_requests_pkey PRIMARY KEY (child_id, key)
);

CREATE TABLE material_previews (
    material_id uuid NOT NULL,
    page integer NOT NULL,
    jpeg bytea NOT NULL,
    CONSTRAINT material_previews_pkey PRIMARY KEY (material_id, page)
);

CREATE TABLE material_outbox (
    material_id uuid NOT NULL,
    version integer NOT NULL,
    event text NOT NULL,
    created_at timestamptz NOT NULL,
    CONSTRAINT material_outbox_pkey PRIMARY KEY (material_id, version)
);

-- Tutor

CREATE TABLE tutor_bank (
    item_version_id uuid PRIMARY KEY,
    child_id uuid NOT NULL REFERENCES children(id),
    answer_format text NOT NULL CHECK (answer_format IN ('number', 'fraction', 'choice')),
    prompt_zh text,
    choices_zh jsonb,
    steps_en jsonb NOT NULL DEFAULT '[]'::jsonb,
    steps_zh jsonb NOT NULL DEFAULT '[]'::jsonb
);

CREATE TABLE tutor_lessons (
    session_id uuid NOT NULL,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    mode text NOT NULL,
    subject text NOT NULL,
    topic varchar(48),
    language text NOT NULL,
    stage text NOT NULL,
    capture_id uuid,
    capture_revision integer,
    original_exercise uuid,
    transfer_exercise uuid,
    hints integer DEFAULT 0 NOT NULL,
    mistakes integer DEFAULT 0 NOT NULL,
    version integer DEFAULT 1 NOT NULL,
    created_at timestamptz NOT NULL,
    start_key uuid NOT NULL,
    start_fingerprint char(64) NOT NULL,
    typed_question varchar(1200),
    CONSTRAINT tutor_homework_anchor CHECK ((((mode = 'homework'::text) = ((capture_id IS NOT NULL) OR (typed_question IS NOT NULL))) AND ((capture_id IS NULL) OR (typed_question IS NULL)))),
    CONSTRAINT tutor_lessons_check1 CHECK (((capture_id IS NULL) = (capture_revision IS NULL))),
    CONSTRAINT tutor_lessons_check2 CHECK (((mode = 'homework'::text) = (original_exercise IS NULL))),
    CONSTRAINT tutor_lessons_check3 CHECK (((stage <> 'transfer'::text) OR (transfer_exercise IS NOT NULL))),
    CONSTRAINT tutor_lessons_language_check CHECK ((language = ANY (ARRAY['en'::text, 'zh-HK'::text]))),
    CONSTRAINT tutor_lessons_mode_check CHECK ((mode = ANY (ARRAY['homework'::text, 'practice'::text, 'explore'::text]))),
    CONSTRAINT tutor_lessons_stage_check CHECK ((stage = ANY (ARRAY['attempt'::text, 'bridge'::text, 'transfer'::text, 'complete'::text]))),
    CONSTRAINT tutor_lessons_pkey PRIMARY KEY (session_id),
    CONSTRAINT tutor_lessons_child_id_session_id_key UNIQUE (child_id, session_id),
    CONSTRAINT tutor_lessons_child_id_start_key_key UNIQUE (child_id, start_key)
);

CREATE TABLE tutor_turns (
    homework_grant_id uuid,
    id uuid NOT NULL,
    session_id uuid NOT NULL,
    child_id uuid NOT NULL,
    device_id uuid NOT NULL,
    request_key uuid NOT NULL,
    fingerprint char(64) NOT NULL,
    lesson_version integer NOT NULL,
    status text NOT NULL,
    owner uuid,
    lease_until timestamptz,
    runs integer NOT NULL,
    policy_version integer NOT NULL,
    access_version integer NOT NULL,
    reserved_feedback jsonb NOT NULL,
    feedback jsonb,
    response text,
    created_at timestamptz NOT NULL,
    model_requests integer DEFAULT 0 NOT NULL,
    tool_calls integer DEFAULT 0 NOT NULL,
    latency_ms integer DEFAULT 0 NOT NULL,
    CONSTRAINT tutor_turns_check CHECK (((status = 'pending'::text) = ((owner IS NOT NULL) AND (lease_until IS NOT NULL)))),
    CONSTRAINT tutor_turns_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'completed'::text, 'suppressed'::text]))),
    CONSTRAINT tutor_turns_pkey PRIMARY KEY (id),
    CONSTRAINT tutor_turns_session_id_lesson_version_key UNIQUE (session_id, lesson_version),
    CONSTRAINT tutor_turns_child_id_request_key_key UNIQUE (child_id, request_key)
);

ALTER TABLE focus_segments ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME focus_segments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

-- Indexes

CREATE UNIQUE INDEX capture_file_dedupe ON materials (capture_session, capture_kind, digest) WHERE (capture_session IS NOT NULL);

CREATE UNIQUE INDEX focus_one_reservation ON focus_segments (child_id) WHERE (ended_at IS NULL);

CREATE INDEX focus_recent_events ON focus_events (child_id, created_at);

CREATE INDEX focus_usage_day ON focus_segments (child_id, day);

CREATE INDEX learning_attempts_child_id ON learning_attempts (household_id, child_id, id);

CREATE UNIQUE INDEX learning_exercise_dictation ON learning_exercises (household_id, child_id, dictation_round, item_version_id) WHERE (dictation_round IS NOT NULL);

CREATE UNIQUE INDEX learning_exercise_practice ON learning_exercises (household_id, child_id, item_version_id) WHERE ((review_due_at IS NULL) AND (dictation_round IS NULL));

CREATE UNIQUE INDEX learning_exercise_review ON learning_exercises (household_id, child_id, item_version_id, review_due_at, review_day) WHERE (review_due_at IS NOT NULL);

CREATE UNIQUE INDEX material_file_dedupe ON materials (child_id, digest) WHERE (capture_session IS NULL);

CREATE INDEX material_jobs_due ON material_jobs (available_at) WHERE (state = 'queued'::text);

CREATE INDEX materials_child ON materials (child_id, id);

CREATE UNIQUE INDEX one_installation_administrator ON parent_memberships (is_admin) WHERE is_admin;

CREATE INDEX pairing_rate_minute ON pairing_rate_limits (minute);

CREATE INDEX pairings_child_scope ON pairings (household_id, child_id);

CREATE INDEX review_cards_due ON review_cards (household_id, child_id, due_at);

CREATE INDEX tutor_history ON tutor_turns (child_id, created_at DESC);

CREATE UNIQUE INDEX tutor_pending ON tutor_turns (session_id) WHERE (status = 'pending'::text);

-- Foreign keys

ALTER TABLE ONLY assessment_revisions
    ADD CONSTRAINT assessment_revisions_household_id_attempt_id_fkey FOREIGN KEY (household_id, attempt_id) REFERENCES learning_attempts(household_id, id);

ALTER TABLE ONLY assessment_revisions
    ADD CONSTRAINT assessment_revisions_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES parent_memberships(id);

ALTER TABLE ONLY devices
    ADD CONSTRAINT devices_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY dictation_rounds
    ADD CONSTRAINT dictation_rounds_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY learning_exercises
    ADD CONSTRAINT exercise_dictation_round FOREIGN KEY (household_id, child_id, dictation_round) REFERENCES dictation_rounds(household_id, child_id, number);

ALTER TABLE ONLY focus_events
    ADD CONSTRAINT focus_events_session_id_fkey FOREIGN KEY (session_id) REFERENCES focus_sessions(id);

ALTER TABLE ONLY focus_events
    ADD CONSTRAINT focus_events_child_id_fkey FOREIGN KEY (child_id) REFERENCES children(id);

ALTER TABLE ONLY focus_overrides
    ADD CONSTRAINT focus_overrides_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES parent_memberships(id);

ALTER TABLE ONLY focus_overrides
    ADD CONSTRAINT focus_overrides_child_id_session_id_fkey FOREIGN KEY (child_id, session_id) REFERENCES focus_sessions(child_id, id);

ALTER TABLE ONLY focus_policies
    ADD CONSTRAINT focus_policies_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES parent_memberships(id);

ALTER TABLE ONLY focus_policies
    ADD CONSTRAINT focus_policies_child_id_fkey FOREIGN KEY (child_id) REFERENCES children(id);

ALTER TABLE ONLY focus_segments
    ADD CONSTRAINT focus_segments_child_id_session_id_fkey FOREIGN KEY (child_id, session_id) REFERENCES focus_sessions(child_id, id);

ALTER TABLE ONLY focus_sessions
    ADD CONSTRAINT focus_sessions_device_id_fkey FOREIGN KEY (device_id) REFERENCES devices(id);

ALTER TABLE ONLY focus_sessions
    ADD CONSTRAINT focus_sessions_exercise_id_fkey FOREIGN KEY (exercise_id) REFERENCES learning_exercises(id);

ALTER TABLE ONLY focus_sessions
    ADD CONSTRAINT focus_sessions_homework_subject_fkey FOREIGN KEY (homework_subject) REFERENCES subjects(code);

ALTER TABLE ONLY focus_sessions
    ADD CONSTRAINT focus_sessions_child_id_fkey FOREIGN KEY (child_id) REFERENCES children(id);

ALTER TABLE ONLY identity_events
    ADD CONSTRAINT identity_events_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id);

ALTER TABLE ONLY item_answer_keys
    ADD CONSTRAINT item_answer_keys_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES item_versions(id);

ALTER TABLE ONLY item_versions
    ADD CONSTRAINT item_versions_item_id_fkey FOREIGN KEY (item_id) REFERENCES content_items(id);

ALTER TABLE ONLY item_versions
    ADD CONSTRAINT item_versions_subject_fkey FOREIGN KEY (subject) REFERENCES subjects(code);

ALTER TABLE ONLY learning_attempts
    ADD CONSTRAINT learning_attempts_household_id_child_id_exercise_id_item_fkey FOREIGN KEY (household_id, child_id, exercise_id, item_version_id) REFERENCES learning_exercises(household_id, child_id, id, item_version_id);

ALTER TABLE ONLY learning_exercises
    ADD CONSTRAINT learning_exercises_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY learning_exercises
    ADD CONSTRAINT learning_exercises_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES item_versions(id);

ALTER TABLE ONLY material_jobs
    ADD CONSTRAINT material_jobs_material_id_fkey FOREIGN KEY (material_id) REFERENCES materials(id);

ALTER TABLE ONLY material_outbox
    ADD CONSTRAINT material_outbox_material_id_fkey FOREIGN KEY (material_id) REFERENCES materials(id);

ALTER TABLE ONLY material_previews
    ADD CONSTRAINT material_previews_material_id_fkey FOREIGN KEY (material_id) REFERENCES materials(id);

ALTER TABLE ONLY material_requests
    ADD CONSTRAINT material_requests_material_id_fkey FOREIGN KEY (material_id) REFERENCES materials(id);

ALTER TABLE ONLY material_requests
    ADD CONSTRAINT material_requests_child_id_fkey FOREIGN KEY (child_id) REFERENCES children(id);

ALTER TABLE ONLY material_revisions
    ADD CONSTRAINT material_revisions_material_id_fkey FOREIGN KEY (material_id) REFERENCES materials(id);

ALTER TABLE ONLY materials
    ADD CONSTRAINT materials_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY materials
    ADD CONSTRAINT materials_id_approved_revision_fkey FOREIGN KEY (id, approved_revision) REFERENCES material_revisions(material_id, revision);

ALTER TABLE ONLY materials
    ADD CONSTRAINT materials_child_id_capture_session_fkey FOREIGN KEY (child_id, capture_session) REFERENCES focus_sessions(child_id, id);

ALTER TABLE ONLY math_items
    ADD CONSTRAINT math_items_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES item_versions(id);

ALTER TABLE ONLY pairings
    ADD CONSTRAINT pairings_household_id_child_id_device_id_fkey FOREIGN KEY (household_id, child_id, device_id) REFERENCES devices(household_id, child_id, id);

ALTER TABLE ONLY pairings
    ADD CONSTRAINT pairings_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY parent_access_requests
    ADD CONSTRAINT parent_access_requests_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES parent_memberships(id);

ALTER TABLE ONLY parent_memberships
    ADD CONSTRAINT parent_memberships_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id);

ALTER TABLE ONLY recall_items
    ADD CONSTRAINT recall_items_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES item_versions(id);

ALTER TABLE ONLY review_cards
    ADD CONSTRAINT review_cards_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY review_cards
    ADD CONSTRAINT review_cards_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES recall_items(item_version_id);

ALTER TABLE ONLY review_logs
    ADD CONSTRAINT review_logs_household_id_attempt_id_fkey FOREIGN KEY (household_id, attempt_id) REFERENCES learning_attempts(household_id, id);

ALTER TABLE ONLY review_open_requests
    ADD CONSTRAINT review_open_requests_household_id_child_id_exercise_id_i_fkey FOREIGN KEY (household_id, child_id, exercise_id, item_version_id) REFERENCES learning_exercises(household_id, child_id, id, item_version_id);

ALTER TABLE ONLY shared_workspaces
    ADD CONSTRAINT shared_workspaces_device_id_fkey FOREIGN KEY (device_id) REFERENCES devices(id);

ALTER TABLE ONLY shared_workspaces
    ADD CONSTRAINT shared_workspaces_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES parent_memberships(id);

ALTER TABLE ONLY children
    ADD CONSTRAINT children_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id);

ALTER TABLE ONLY subject_practice_items
    ADD CONSTRAINT subject_practice_items_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES item_versions(id);

ALTER TABLE ONLY tutor_bank
    ADD CONSTRAINT tutor_bank_item_version_id_fkey FOREIGN KEY (item_version_id) REFERENCES item_versions(id);

ALTER TABLE ONLY tutor_lessons
    ADD CONSTRAINT tutor_lessons_capture_id_capture_revision_fkey FOREIGN KEY (capture_id, capture_revision) REFERENCES material_revisions(material_id, revision);

ALTER TABLE ONLY tutor_lessons
    ADD CONSTRAINT tutor_lessons_household_id_child_id_fkey FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id);

ALTER TABLE ONLY tutor_lessons
    ADD CONSTRAINT tutor_lessons_original_exercise_fkey FOREIGN KEY (original_exercise) REFERENCES learning_exercises(id);

ALTER TABLE ONLY tutor_lessons
    ADD CONSTRAINT tutor_lessons_child_id_session_id_fkey FOREIGN KEY (child_id, session_id) REFERENCES focus_sessions(child_id, id);

ALTER TABLE ONLY tutor_lessons
    ADD CONSTRAINT tutor_lessons_subject_fkey FOREIGN KEY (subject) REFERENCES subjects(code);

ALTER TABLE ONLY tutor_lessons
    ADD CONSTRAINT tutor_lessons_transfer_exercise_fkey FOREIGN KEY (transfer_exercise) REFERENCES learning_exercises(id);

ALTER TABLE ONLY tutor_turns
    ADD CONSTRAINT tutor_turns_device_id_fkey FOREIGN KEY (device_id) REFERENCES devices(id);

ALTER TABLE ONLY tutor_turns
    ADD CONSTRAINT tutor_turns_child_id_session_id_fkey FOREIGN KEY (child_id, session_id) REFERENCES tutor_lessons(child_id, session_id);

ALTER TABLE ONLY workspace_pins
    ADD CONSTRAINT workspace_pins_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES parent_memberships(id);

-- Publication and learning-record guards

CREATE FUNCTION refuse_learning_update() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
        BEGIN
            RAISE EXCEPTION 'Create a revision to change a learning record' USING ERRCODE = '23514';
        END;
        $$;

-- Record triggers

CREATE TRIGGER immutable_row BEFORE UPDATE ON assessment_revisions FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON item_answer_keys FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON item_versions FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON learning_attempts FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON math_items FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON review_logs FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON subject_practice_items FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TRIGGER immutable_row BEFORE UPDATE ON tutor_bank FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();
