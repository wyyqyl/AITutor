CREATE TABLE practice_sets (
    id uuid PRIMARY KEY,
    household_id uuid NOT NULL,
    child_id uuid NOT NULL,
    subject varchar(32) NOT NULL REFERENCES subjects(code),
    language varchar(16) NOT NULL CHECK (language IN ('en', 'zh-HK', 'zh-Hans')),
    title varchar(120) NOT NULL,
    questions jsonb NOT NULL,
    version integer NOT NULL CHECK (version > 0),
    created_at timestamptz NOT NULL,
    approved_at timestamptz NOT NULL,
    exam_minutes smallint CHECK (exam_minutes BETWEEN 5 AND 60),
    FOREIGN KEY (household_id, child_id) REFERENCES children(household_id, id) ON DELETE CASCADE
);
CREATE INDEX practice_sets_child ON practice_sets (child_id, created_at DESC, id);

CREATE TRIGGER immutable_row BEFORE UPDATE ON practice_sets
FOR EACH ROW EXECUTE FUNCTION refuse_learning_update();

CREATE TABLE exercise_skills (
    id uuid PRIMARY KEY,
    household_id uuid NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    subject varchar(32) NOT NULL REFERENCES subjects(code),
    label varchar(64) NOT NULL,
    normalized_label text NOT NULL,
    grade smallint CHECK (grade BETWEEN 1 AND 6),
    UNIQUE (household_id, subject, normalized_label)
);

CREATE TABLE practice_set_items (
    set_id uuid NOT NULL REFERENCES practice_sets(id) ON DELETE CASCADE,
    position smallint NOT NULL CHECK (position BETWEEN 1 AND 50),
    marks smallint NOT NULL DEFAULT 1 CHECK (marks BETWEEN 1 AND 10),
    item_version_id uuid NOT NULL UNIQUE REFERENCES item_versions(id),
    primary_skill_id uuid REFERENCES exercise_skills(id),
    secondary_skill_id uuid REFERENCES exercise_skills(id),
    PRIMARY KEY (set_id, position),
    CHECK (secondary_skill_id IS NULL OR
           (primary_skill_id IS NOT NULL AND primary_skill_id <> secondary_skill_id))
);
