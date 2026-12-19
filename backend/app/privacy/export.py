from uuid import UUID

from sqlalchemy import text

from app.identity.service import Actor, IdentityService
from app.privacy.contracts import ChildExport, MaterialFile

CHILD_RECORDS = {
    "attempts": ("learning_attempts", "request_key"),
    "exercises": ("learning_exercises", "open_key"),
    "reviews": ("review_cards", "scheduler"),
    "practice_sets": ("practice_sets", ""),
    "task_assignments": ("task_assignments", ""),
    "homework_provider_grants": ("homework_provider_grants", ""),
    "retention_settings": ("retention_preferences", ""),
}

RELATED_RECORDS = {
    "english": """
        SELECT (to_jsonb(e) - ARRAY['household_id','child_id','actor_id','request_key','request','state'])
               || jsonb_build_object('state', e.state - 'item', 'reason', e.request->'reason',
                    'target',CASE WHEN e.state ? 'grade' AND e.state->>'stage' <> 'cops'
                              THEN e.state->'item'->'target' END)
        FROM english_events e WHERE household_id=:household AND child_id=:child ORDER BY e.seq
    """,
    "tutor_questions": """
        SELECT to_jsonb(v) FROM tutor_bank b JOIN item_versions v ON v.id=b.item_version_id
        JOIN children c ON c.id=b.child_id
        WHERE c.household_id=:household AND c.id=:child
    """,
    "dictation_runs": """
        SELECT to_jsonb(r) FROM dictation_runs r JOIN task_assignments a ON a.id=r.assignment_id
        WHERE a.household_id=:household AND a.child_id=:child
    """,
    "tutor_voice_windows": """
        SELECT to_jsonb(w) - ARRAY['request_key','child_id'] FROM tutor_voice_windows w
        JOIN tutor_lessons l ON l.session_id=w.session_id
        WHERE l.household_id=:household AND l.child_id=:child
    """,
    "practice_exam_runs": """
        SELECT to_jsonb(r) FROM practice_exam_runs r JOIN practice_sets s ON s.id=r.set_id
        WHERE s.household_id=:household AND s.child_id=:child
    """,
    "practice_set_items": """
        SELECT to_jsonb(i) FROM practice_set_items i JOIN practice_sets s ON s.id=i.set_id
        WHERE s.household_id=:household AND s.child_id=:child
    """,
    "assessments": """
        SELECT to_jsonb(r) - ARRAY['household_id','parent_id','request_key']
        FROM assessment_revisions r JOIN learning_attempts a ON (a.household_id,a.id)=(r.household_id,r.attempt_id)
        WHERE a.household_id=:household AND a.child_id=:child
    """,
    "ai_assessments": """
        SELECT to_jsonb(r) FROM exercise_ai_assessments r JOIN learning_attempts a ON a.id=r.attempt_id
        WHERE a.household_id=:household AND a.child_id=:child AND r.outcome IS NOT NULL
    """,
    "devices": """
        SELECT jsonb_build_object('id',id,'created_at',created_at,'revoked_at',revoked_at)
        FROM devices WHERE household_id=:household AND child_id=:child
    """,
    "tutor_sessions": """
        SELECT to_jsonb(l) - ARRAY['household_id','child_id','start_key','start_fingerprint']
        FROM tutor_lessons l WHERE l.household_id=:household AND l.child_id=:child
    """,
    "tutor_history": """
        SELECT jsonb_build_object('session_id',t.session_id,'created_at',t.created_at,
                'response',t.response,'feedback',t.feedback)
        FROM tutor_turns t JOIN tutor_lessons l ON l.session_id=t.session_id
        WHERE l.household_id=:household AND l.child_id=:child AND t.status='completed'
    """,
    "material_revisions": """
        SELECT to_jsonb(r) FROM material_revisions r JOIN materials m ON m.id=r.material_id
        WHERE m.household_id=:household AND m.child_id=:child
    """,
}


async def export_child(identity: IdentityService, actor: Actor, child: UUID) -> ChildExport:
    scope = {"household": actor.household_id, "child": child}
    async with identity.engine.connect() as db:
        await db.execution_options(isolation_level="REPEATABLE READ")
        profile = await identity.scoped_child(db, actor, child)
        records = {}
        for label, (table, field) in CHILD_RECORDS.items():
            records[label] = list(
                (
                    await db.scalars(
                        text(f"""
                    SELECT to_jsonb(t) - ARRAY['household_id','child_id',:field] FROM {table} t
                    WHERE household_id=:household AND child_id=:child
                """),
                        {**scope, "field": field},
                    )
                ).all()
            )
        for assignment in records["task_assignments"]:
            assignment["snapshot"].pop("sentences", None)
        for label, query in RELATED_RECORDS.items():
            records[label] = list((await db.scalars(text(query), scope)).all())
        files = await db.execute(
            text("""
                SELECT id AS material_id,name,mime,size FROM materials
                WHERE household_id=:household AND child_id=:child AND digest NOT LIKE 'ref:%'
                ORDER BY created_at,id
            """),
            scope,
        )
        return ChildExport(
            exported_at=identity.clock.now(),
            child={**profile, "id": str(profile["id"])},
            records=records,
            files=[MaterialFile.model_validate(entry) for entry in files.mappings()],
        )
