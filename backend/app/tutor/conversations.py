"""Child history projected from existing, retention-managed tutor lessons."""

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.identity.errors import Failure
from app.tutor import contracts as dto

# Historical guidance uses the reviewed copy when the provider's live grant is unavailable.
SUMMARY = """
    SELECT l.session_id AS id,l.subject,l.topic,
        COALESCE(last.created_at,l.created_at) AS updated_at,last.preview
    FROM tutor_lessons l JOIN focus_sessions f ON f.id=l.session_id
    LEFT JOIN LATERAL (
        SELECT t.created_at, CASE WHEN t.feedback->>'ai_guided'='true'
            THEN t.reserved_feedback->>'text'
            WHEN t.feedback->>'action'<>'solution' THEN t.feedback->>'text' END AS preview
        FROM tutor_turns t WHERE t.session_id=l.session_id AND t.status='completed'
        ORDER BY t.lesson_version DESC LIMIT 1
    ) last ON true
    WHERE l.household_id=:household AND l.child_id=:child AND l.mode='homework'
      AND f.access_version=:access_version
      AND (l.typed_question<>'' OR l.capture_id IS NOT NULL OR last.created_at IS NOT NULL)
"""


async def listing(tutor, actor, child, before, before_id, limit):
    async with tutor.engine.begin() as db:
        profile = await tutor._child(db, actor, child)
        if not profile["enabled"]:
            raise Failure.CHILD_DISABLED.error()
        scope = tutor._scope(actor, child)
        records = await execute(
            db,
            f"""
            SELECT * FROM ({SUMMARY}) chats
            WHERE CAST(:before AS timestamptz) IS NULL OR (updated_at,id)<(:before,:before_id)
            ORDER BY updated_at DESC,id DESC LIMIT :limit
            """,
            **scope,
            access_version=profile["access_version"],
            before=before,
            before_id=before_id,
            limit=limit,
        )
        return [dto.ConversationSummary.model_validate(r) for r in records.mappings()]


async def detail(tutor, actor, child, session):
    async with tutor.engine.begin() as db:
        access = await tutor._access(db, actor, child, session)
        if not access.profile["enabled"]:
            raise Failure.CHILD_DISABLED.error()
        summary = await row(
            db,
            f"SELECT * FROM ({SUMMARY}) chats WHERE id=:id",
            **access.scope,
            id=session,
            access_version=access.profile["access_version"],
        )
        if not summary:
            raise Failure.NOT_FOUND.error()
        lesson = access.lesson
        question = lesson["typed_question"] or await db.scalar(
            text("""
                SELECT p->>'text' FROM material_revisions r
                CROSS JOIN LATERAL jsonb_array_elements(r.pages) p
                WHERE material_id=:id AND revision=:revision AND btrim(p->>'text') <> '' LIMIT 1
            """),
            {"id": lesson["capture_id"], "revision": lesson["capture_revision"]},
        )
        results = await execute(
            db,
            """
            SELECT lesson_version AS version,response,feedback,reserved_feedback,homework_grant_id,access_version
            FROM tutor_turns WHERE session_id=:id AND status IN ('completed','pending')
            ORDER BY lesson_version
            """,
            id=session,
        )
        turns = []
        for record in results.mappings():
            feedback = record["feedback"]
            if (
                feedback
                and feedback["action"] == "solution"
                and not access.config.limits.homework_solutions
            ):
                continue
            if (
                feedback
                and feedback.get("ai_guided")
                and not tutor._homework_authorized(access, record)
            ):
                feedback = {**record["reserved_feedback"], "fallback": True}
            turns.append(
                dto.ConversationTurn(
                    version=record["version"], response=record["response"], feedback=feedback
                )
            )
        attachments = []
        if lesson["capture_id"]:
            files = await execute(
                db,
                """
                SELECT m.id,m.name,m.mime,(SELECT count(*) FROM material_previews p
                    WHERE p.material_id=m.id) AS pages
                FROM materials m JOIN material_jobs j ON j.material_id=m.id
                WHERE m.capture_session=:id AND m.id=:capture AND m.child_id=:child AND m.household_id=:household
                  AND m.access_version=:access_version AND j.state='review'
                ORDER BY m.created_at,m.id
                """,
                **access.scope,
                id=session,
                capture=lesson["capture_id"],
                access_version=access.profile["access_version"],
            )
            attachments = [dto.ConversationAttachment.model_validate(r) for r in files.mappings()]
        return dto.Conversation(
            summary=dto.ConversationSummary.model_validate(summary),
            lesson=await tutor._view(db, access),
            question=question,
            attachments=attachments,
            turns=turns,
        )
