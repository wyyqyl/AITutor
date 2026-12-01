CREATE TABLE tutor_voice_windows (
    child_id uuid NOT NULL,
    session_id uuid NOT NULL,
    request_key uuid NOT NULL,
    device_id uuid NOT NULL REFERENCES devices(id),
    day date NOT NULL,
    reserved_at timestamptz NOT NULL,
    expires_at timestamptz NOT NULL CHECK (expires_at > reserved_at),
    seconds smallint NOT NULL CHECK (seconds BETWEEN 1 AND 10),
    PRIMARY KEY (child_id, request_key),
    FOREIGN KEY (child_id,session_id) REFERENCES tutor_lessons(child_id,session_id) ON DELETE CASCADE
);
CREATE INDEX tutor_voice_child_day ON tutor_voice_windows (child_id,day);
