CREATE TABLE practice_exam_runs (
    set_id uuid PRIMARY KEY REFERENCES practice_sets(id) ON DELETE CASCADE,
    started_at timestamptz NOT NULL,
    deadline timestamptz NOT NULL CHECK (deadline > started_at),
    finished_at timestamptz CHECK (finished_at >= started_at)
);
