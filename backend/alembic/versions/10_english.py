"""Append-only English practice and parent observations."""

from alembic import op

revision = "10"
down_revision = "9"


def upgrade():
    op.execute("""
        CREATE TABLE english_events (
          seq bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
          household_id uuid NOT NULL, child_id uuid NOT NULL,
          assignment_id uuid REFERENCES task_assignments(id) ON DELETE CASCADE,
          prompt_id uuid NOT NULL, target_id uuid NOT NULL, skill text,
          actor_id uuid NOT NULL, request_key uuid NOT NULL, request jsonb NOT NULL,
          action text NOT NULL, state jsonb NOT NULL,
          recorded_at timestamptz NOT NULL, study_day date NOT NULL,
          FOREIGN KEY (household_id,child_id) REFERENCES children(household_id,id) ON DELETE CASCADE,
          UNIQUE(child_id,actor_id,request_key)
        );
        CREATE INDEX english_by_target ON english_events(child_id,target_id,recorded_at);
        CREATE INDEX english_by_skill ON english_events(child_id,skill,study_day);
        CREATE INDEX english_by_assignment ON english_events(assignment_id,seq DESC);
        CREATE INDEX english_by_prompt ON english_events(prompt_id,seq DESC);
    """)
