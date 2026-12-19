"""Materialise any named sentence packs before removing template lookups."""

import json
from pathlib import Path

from alembic import context, op
from sqlalchemy import text

revision = "12"
down_revision = "11"


def upgrade():
    db = op.get_bind()
    packs = None
    # Deleting a task leaves its assignment snapshots in place for history.
    for table, field, retained in (
        ("household_tasks", "body", "deleted_at IS NULL"),
        (
            "task_assignments",
            "snapshot",
            """removed_at IS NULL AND EXISTS (
                SELECT 1 FROM household_tasks t
                WHERE t.household_id = task_assignments.household_id
                  AND t.id = task_assignments.task_id AND t.deleted_at IS NULL
            )""",
        ),
    ):
        name = f"{field}->>'english_pack'"
        names = db.scalars(
            text(f"""SELECT DISTINCT {name} FROM {table}
                     WHERE {retained} AND {name} NOT IN ('custom','spelling')""")
        ).all()
        if names and packs is None:
            path = context.get_x_argument(as_dictionary=True).get("sentence_packs")
            if not path:
                raise RuntimeError(
                    "Named English packs need their original questions. "
                    "See docs/DEPLOYMENT.md for the revision 12 export."
                )
            packs = json.loads(Path(path).read_text(encoding="utf-8-sig"))
        for pack in names:
            questions = packs[pack]
            if not questions or not all(
                q["prompt"] and q["answer"] and q["mode"] for q in questions
            ):
                raise ValueError("Incomplete sentence pack export")
            db.execute(
                text(f"""UPDATE {table} SET {field} = {field} || CAST(:data AS jsonb)
                      WHERE {retained} AND {name} = :pack"""),
                dict(data=json.dumps(dict(english_pack="custom", sentences=questions)), pack=pack),
            )
