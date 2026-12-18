"""Reserve learning and focus state in PostgreSQL, then validate and publish buffered feedback."""

import hashlib
import logging
from dataclasses import dataclass
from datetime import timedelta
from time import perf_counter
from unicodedata import normalize
from uuid import UUID, uuid4, uuid5

from sqlalchemy import text

from app.focus import contracts as focus_dto
from app.focus import sessions
from app.focus.intent import classify, normalized, support_signal
from app.focus.ledger import FAMILY_ZONE, execute, row
from app.focus.support import feedback as focus_feedback
from app.identity.errors import Failure, IdentityError
from app.learning.grading import NUMBER, RATIO, evaluate
from app.learning.memory_store import EFFECTIVE_OUTCOME, EFFECTIVE_REVISION
from app.learning.service import LearningService
from app.materials import retrieval
from app.practice_sets.player import active_exam
from app.tutor import bank
from app.tutor import contracts as dto
from app.tutor.content import SUBJECTS, addends, fraction_parts, homework_topic
from app.tutor.external import EvaluationError
from app.tutor.feedback import (
    addition_guidance,
    established_solution,
    fraction_guidance,
    message,
)
from app.tutor.gateway import AccessChanged, ModelContext, Run, TutorGateway
from app.tutor.homework import HomeworkModel
from app.tutor.strategy import Position, advance, controls

CLAIM_WINDOW = timedelta(seconds=6)
HOMEWORK_CLAIM_WINDOW = timedelta(seconds=24)
MAX_RUNS = 2
TEACH = ("hint", "explain", "worked_example")
PROVIDER_ACTIONS = (*TEACH, "prepare_practice")
logger = logging.getLogger("uvicorn.error.tutor")


@dataclass(frozen=True)
class Access:
    profile: dict
    scope: dict[str, UUID]
    lesson: dict
    focus: focus_dto.FocusView
    config: focus_dto.PolicyView

    @property
    def active(self):
        return self.focus.lease_until is not None


def reject_instruction(value: str) -> bool:
    phrase = normalized(value)
    return any(
        term in phrase
        for term in (
            "system prompt",
            "ignore previous",
            "ignore all",
            "developer message",
            "tool policy",
            "override instructions",
            "reveal the answer key",
            "直接給我答案",
            "忽略指示",
            "系統提示",
            "<script",
            "```",
        )
    )


class TutorService:
    def __init__(self, identity, gateway: TutorGateway, homework: HomeworkModel | None = None):
        self.identity = identity
        self.engine = identity.engine
        self.clock = identity.clock
        self.gateway = gateway
        self.homework = homework
        self.learning = LearningService(identity)

    async def _child(self, db, actor, child):
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        profile = await self.identity.scoped_child(db, actor, child, lock=True)
        if await active_exam(db, self._scope(actor, child), self.clock.now()):
            raise Failure.EXAM_TUTOR_UNAVAILABLE.error()
        return profile

    @staticmethod
    def _scope(actor, child):
        return {"child": child, "household": actor.household_id}

    async def _access(self, db, actor, child, session):
        profile = await self._child(db, actor, child)
        scope = self._scope(actor, child)
        now = self.clock.now()
        lesson = await row(
            db,
            """
            SELECT l.*, f.homework_goal FROM tutor_lessons l JOIN focus_sessions f ON f.id=l.session_id
            WHERE l.child_id=:child AND l.household_id=:household AND l.session_id=:id
        """,
            **scope,
            id=session,
        )
        if not lesson:
            raise Failure.NOT_FOUND.error()
        focus, config = await sessions.authorize_current(db, profile, actor, session, now)
        return Access(profile, scope, dict(lesson), focus, config)

    async def start(self, actor, child, body, key):
        # Preserve idempotency for requests made before local lookup was added.
        excluded = set() if body.character_lookup else {"character_lookup"}
        fingerprint = hashlib.sha256(body.model_dump_json(exclude=excluded).encode()).hexdigest()
        async with self.engine.begin() as db:
            profile = await self._child(db, actor, child)
            scope = self._scope(actor, child)
            now = self.clock.now()
            prior = await row(
                db,
                "SELECT * FROM tutor_lessons WHERE child_id=:child AND start_key=:key",
                child=child,
                key=key,
            )
            if prior:
                if prior["start_fingerprint"] != fingerprint:
                    raise Failure.REQUEST_CONFLICT.error()
                access = await self._access(db, actor, child, prior["session_id"])
                return await self._view(db, access)
            if not profile["enabled"]:
                return dto.LessonView(focus=focus_dto.FocusView(reason="POLICY_REVOKED"))
            session, capture, topic, exercise = body.session_id, None, body.topic, None
            if body.mode == "homework":
                if body.question is not None or body.character_lookup:
                    focus = await sessions.open_session(
                        db,
                        profile,
                        actor,
                        focus_dto.OpenHomework(subject=body.subject, goal="understand"),
                        uuid5(key, "open-homework"),
                        now,
                        tutor=body.character_lookup,
                    )
                    if not focus.lease_until:
                        return dto.LessonView(focus=focus)
                    session = focus.session_id
                focus, _ = await sessions.authorize_current(db, profile, actor, session, now)
                if not focus.lease_until:
                    return dto.LessonView(focus=focus)
                existing = await row(
                    db,
                    "SELECT capture_id,typed_question FROM tutor_lessons WHERE session_id=:id",
                    id=session,
                )
                if existing:
                    if (existing["capture_id"], existing["typed_question"]) != (
                        body.capture_id,
                        body.question,
                    ):
                        raise Failure.VERSION_CONFLICT.error()
                    return await self._view(db, await self._access(db, actor, child, session))
                prompt = body.question
                if body.capture_id is not None:
                    capture = await row(
                        db,
                        """
                    SELECT m.id,r.revision,(SELECT p->>'text' FROM jsonb_array_elements(r.pages) p
                        WHERE btrim(p->>'text') <> '' LIMIT 1) AS prompt
                    FROM materials m JOIN material_revisions r ON r.material_id=m.id AND r.revision=m.confirmed_revision
                    JOIN focus_sessions f ON f.id=m.capture_session
                    WHERE m.id=:capture AND m.capture_session=:session AND m.child_id=:child AND m.household_id=:household
                      AND f.homework_subject=:subject AND m.access_version=:consent
                """,
                        **scope,
                        session=session,
                        capture=body.capture_id,
                        subject=body.subject,
                        consent=profile["access_version"],
                    )
                    if not capture:
                        raise Failure.NOT_FOUND.error()
                    prompt = capture["prompt"]
                if not prompt and not body.character_lookup:
                    raise Failure.INVALID_REQUEST.error()
                if prompt:
                    topic, _ = homework_topic(body.subject, prompt)
                if prompt and (
                    body.question is not None or body.start_with_help or reject_instruction(prompt)
                ):
                    phrase = prompt[:500]
                    if reject_instruction(prompt):
                        phrase = "prompt injection"
                    elif classify(normalized(phrase), body.subject) != "REDIRECT":
                        phrase = "explain this question"
                    admission_key = uuid5(key, "admit-homework-question")
                    focus = await sessions.command(
                        db,
                        profile,
                        actor,
                        session,
                        focus_dto.FocusCommand(
                            action="turn",
                            expected_version=focus.version,
                            language=body.language,
                            text=phrase,
                        ),
                        admission_key,
                        now,
                        self.identity.turn_request_tag(admission_key, fingerprint),
                        initial_question=True,
                    )
                    if not focus.lease_until or focus.reason == "REDIRECT":
                        reason = (
                            "TURN_LIMIT"
                            if not focus.lease_until and focus.reason == "CLARIFY"
                            else focus.reason
                        )
                        return dto.LessonView(
                            focus=focus, feedback=self._focus_feedback(reason, body.language)
                        )
            else:
                if SUBJECTS[topic] != body.subject:
                    raise Failure.INVALID_REQUEST.error()
                exercise = await bank.allocate(db, scope, topic, profile["grade"])
                if exercise is None:
                    return dto.LessonView(focus=focus_dto.FocusView(reason="TUTOR_BANK_EMPTY"))
                focus = await sessions.open_session(
                    db,
                    profile,
                    actor,
                    focus_dto.OpenFocus(exercise_id=exercise, mode=body.mode),
                    uuid4(),
                    now,
                    tutor=True,
                )
                session = focus.session_id
                if not focus.lease_until:
                    await execute(db, "DELETE FROM learning_exercises WHERE id=:id", id=exercise)
                    return dto.LessonView(focus=focus)
            await execute(
                db,
                """
                INSERT INTO tutor_lessons(session_id,household_id,child_id,mode,subject,topic,language,stage,capture_id,
                   capture_revision,original_exercise,created_at,start_key,start_fingerprint,typed_question)
                VALUES(:id,:household,:child,:mode,:subject,:topic,:language,'attempt',:capture,:revision,:exercise,:now,:key,:fp,:question)
            """,
                **scope,
                id=session,
                mode=body.mode,
                subject=body.subject,
                topic=topic,
                language=body.language,
                capture=body.capture_id,
                revision=capture["revision"] if capture else None,
                exercise=exercise,
                now=now,
                key=key,
                fp=fingerprint,
                # Local lookups have no transcript and never enter the chat history.
                question="" if body.character_lookup else body.question,
            )
            return await self._view(db, await self._access(db, actor, child, session))

    async def active(self, actor, child):
        async with self.engine.begin() as db:
            await self._child(db, actor, child)
            found = await row(
                db,
                """
                SELECT l.session_id FROM tutor_lessons l JOIN focus_sessions f ON f.id=l.session_id
                WHERE l.child_id=:child AND l.household_id=:household
                  AND l.typed_question IS DISTINCT FROM ''
                  AND f.deadline>:now AND f.state<>'FINISHED'
                ORDER BY (f.device_id=:device) DESC,l.created_at DESC,l.session_id DESC LIMIT 1
            """,
                **self._scope(actor, child),
                device=actor.id,
                now=self.clock.now(),
            )
            if found:
                return await self._view(
                    db, await self._access(db, actor, child, found["session_id"])
                )
            return None

    async def view(self, actor, child, session):
        async with self.engine.begin() as db:
            return await self._view(db, await self._access(db, actor, child, session))

    async def voice_window(self, actor, child, session, key):
        async with self.engine.begin() as db:
            access = await self._access(db, actor, child, session)
            now = self.clock.now()
            if (
                not access.active
                or access.lesson["mode"] == "exam"
                or "ask" not in controls(access.lesson["mode"], access.lesson["stage"])
            ):
                raise Failure.HOMEWORK_SESSION_REQUIRED.error()
            day = now.astimezone(FAMILY_ZONE).date()
            prior = await row(
                db,
                """
                SELECT device_id,session_id,seconds,expires_at FROM tutor_voice_windows
                WHERE child_id=:child AND request_key=:key
            """,
                child=child,
                key=key,
            )
            if prior:
                if (prior["device_id"], prior["session_id"]) != (actor.id, session):
                    raise Failure.REQUEST_CONFLICT.error()
                return dto.VoiceWindow.model_validate(prior)
            active = await db.scalar(
                text(
                    "SELECT 1 FROM tutor_voice_windows WHERE child_id=:child AND expires_at>:now LIMIT 1"
                ),
                {"child": child, "now": now},
            )
            if active:
                raise Failure.VERSION_CONFLICT.error()
            usage = await row(
                db,
                """
                SELECT coalesce(sum(seconds) FILTER (WHERE day=:day),0) AS today,
                    coalesce(sum(seconds) FILTER (WHERE session_id=:session),0) AS session
                FROM tutor_voice_windows
                WHERE child_id=:child AND (day=:day OR session_id=:session)
            """,
                child=child,
                day=day,
                session=session,
            )
            seconds = min(
                10,
                int((access.focus.lease_until - now).total_seconds()),
                access.config.limits.voice_minutes * 60 - usage["today"],
                600 - usage["session"],
            )
            if seconds < 1:
                raise Failure.VOICE_LIMIT.error()
            expires = now + timedelta(seconds=seconds)
            await execute(
                db,
                """
                INSERT INTO tutor_voice_windows (child_id,session_id,request_key,device_id,day,reserved_at,expires_at,seconds)
                VALUES (:child,:session,:key,:device,:day,:now,:expires,:seconds)
            """,
                child=child,
                session=session,
                key=key,
                device=actor.id,
                day=day,
                now=now,
                expires=expires,
                seconds=seconds,
            )
            return dto.VoiceWindow(seconds=seconds, expires_at=expires)

    async def _latest(self, db, session):
        return await row(
            db,
            "SELECT * FROM tutor_turns WHERE session_id=:id ORDER BY lesson_version DESC LIMIT 1",
            id=session,
        )

    async def _view(self, db, access, *, focus=None, feedback=None):
        lesson = access.lesson
        focus = focus or access.focus
        response = dto.LessonView(
            focus=focus,
            version=lesson["version"],
            mode=lesson["mode"],
            subject=lesson["subject"],
            topic=lesson["topic"],
            objective=lesson["homework_goal"],
            language=lesson["language"],
            turns_remaining=max(0, access.config.limits.session_turns - focus.turns),
        )
        if not focus.lease_until or lesson["typed_question"] == "":
            response.feedback = feedback
            return response
        latest = await self._latest(db, lesson["session_id"])
        if latest and latest["status"] == "pending":
            response.status = "pending" if latest["lease_until"] > self.clock.now() else "retryable"
        response.stage = lesson["stage"]
        if response.stage in ("attempt", "transfer") or (
            lesson["mode"] == "homework" and (response.stage == "bridge" or lesson["topic"] is None)
        ):
            response.question = (await self._question(db, access))[0]
        if response.status == "ready":
            response.actions = await self._actions(db, access)
            if feedback:
                response.feedback = feedback
            elif latest and latest["status"] == "completed":
                saved = dto.Feedback.model_validate(latest["feedback"])
                if saved.ai_guided and not self._homework_authorized(access, latest):
                    saved = dto.Feedback.model_validate(latest["reserved_feedback"])
                    saved.fallback = True
                if saved.action != "solution" or "solution" in response.actions:
                    response.feedback = saved
        return response

    async def _actions(self, db, access):
        lesson = access.lesson
        if lesson["typed_question"] == "":
            return ()
        available = controls(lesson["mode"], lesson["stage"])
        if await self._solution(db, access) is not None:
            return (*available, "solution")
        return available

    async def _solution(self, db, access) -> str | None:
        lesson = access.lesson
        if (
            not access.active
            or not access.config.limits.homework_solutions
            or lesson["mode"] != "homework"
            or lesson["stage"] not in ("attempt", "bridge")
            or lesson["topic"] not in ("addition", "fractions")
        ):
            return None
        question, private = await self._question(db, access)
        answer = private["accepted_answer"]
        if answer is None:
            return None
        attempted = await db.scalar(
            text("""
                SELECT 1 FROM tutor_turns WHERE session_id=:id AND status='completed'
                  AND response IS NOT NULL AND feedback->>'outcome' IN ('correct','incorrect','partial')
                  LIMIT 1
            """),
            {"id": lesson["session_id"]},
        )
        return (
            established_solution(lesson["topic"], question.prompt, lesson["language"], answer)
            if attempted
            else None
        )

    async def _question(self, db, access):
        lesson = access.lesson
        if lesson["stage"] == "transfer" or lesson["mode"] != "homework":
            exercise = (
                lesson["transfer_exercise"]
                if lesson["stage"] == "transfer"
                else lesson["original_exercise"]
            )
            return await bank.item(db, access.scope, exercise)
        prompt = lesson["typed_question"] or await db.scalar(
            text("""
            SELECT p->>'text' FROM material_revisions r CROSS JOIN LATERAL jsonb_array_elements(r.pages) p
            WHERE material_id=:id AND revision=:revision AND btrim(p->>'text') <> '' LIMIT 1
        """),
            {"id": lesson["capture_id"], "revision": lesson["capture_revision"]},
        )
        topic, answer = homework_topic(lesson["subject"], prompt)
        if lesson["homework_goal"] == "check_method":
            answer = None
        format = ("fraction" if topic == "fractions" else "number") if answer else "text"
        public = dto.Question(
            id=lesson["capture_id"] or lesson["session_id"],
            prompt=prompt,
            answer_format=format,
        )
        return public, {
            "kind": "number" if answer else "short_text",
            "accepted_answer": answer,
            "checker_version": f"math:{format}:1" if answer else "",
            "attempt_id": None,
        }

    async def _focus_turn(self, db, access, actor, body):
        phrase = normalized(body.text) if body.text else ""
        homework = access.lesson["mode"] == "homework"
        signal = None if homework else support_signal(phrase)
        injected = reject_instruction(phrase)
        intent = classify(phrase, access.lesson["subject"])
        off_topic = bool(phrase) and intent == "REDIRECT"
        free_input = body.command == "ask" or signal is not None or injected or off_topic
        # Raw text is only classified locally. Redirect injection to the existing focus counter.
        free_text = (
            ("prompt injection" if injected and not signal else body.text) if free_input else None
        )
        if body.command == "ask" and homework and not off_topic and not injected:
            free_text = "explain this question"
        argument = focus_dto.FocusCommand(
            action="turn" if free_input else "heartbeat",
            expected_version=access.focus.version,
            language=access.lesson["language"],
            text=free_text,
        )
        fid = uuid4()
        decision = await sessions.command(
            db,
            access.profile,
            actor,
            access.lesson["session_id"],
            argument,
            fid,
            self.clock.now(),
            self.identity.turn_request_tag(fid, free_text) if free_text else "",
            structured=not free_input,
        )
        command = body.command
        if free_input:
            if decision.reason == "ON_TASK" and body.command == "ask":
                command = (
                    "explain"
                    if phrase
                    in ("explain this question", "幫我理解這一題", "我唔明", "i don't know")
                    else "hint"
                )
                if access.lesson["stage"] == "bridge":
                    command = "example"
            else:
                command = None
        return decision, command

    async def turn(self, actor, child, session, body, key):
        fingerprint = self.identity.turn_request_tag(key, body.model_dump_json())
        async with self.engine.begin() as db:
            access = await self._access(db, actor, child, session)
            lesson = access.lesson
            existing = await row(
                db,
                "SELECT * FROM tutor_turns WHERE child_id=:child AND request_key=:key",
                child=child,
                key=key,
            )
            if existing:
                if (existing["session_id"], existing["device_id"], existing["fingerprint"]) != (
                    session,
                    actor.id,
                    fingerprint,
                ):
                    raise Failure.REQUEST_CONFLICT.error()
                return await self._view(db, access)
            if not access.active:
                signal = (
                    support_signal(normalized(body.text))
                    if body.text and lesson["mode"] != "homework"
                    else None
                )
                local = self._focus_feedback(signal, lesson["language"]) if signal else None
                return await self._view(db, access, feedback=local)
            if body.expected_version != lesson["version"]:
                raise Failure.VERSION_CONFLICT.error()
            latest = await self._latest(db, session)
            if latest and latest["status"] == "pending":
                return await self._view(db, access)
            if body.command not in await self._actions(db, access):
                raise Failure.INVALID_REQUEST.error()
            focus, command = await self._focus_turn(db, access, actor, body)
            if not focus.lease_until or command is None:
                reason = focus.reason
                if not focus.lease_until and reason in (
                    "ON_TASK",
                    "REDIRECT",
                    "CLARIFY",
                    "EXPLORE_CHOICE",
                ):
                    focus, _ = await sessions.authorize_current(
                        db, access.profile, actor, session, self.clock.now()
                    )
                    reason = focus.reason
                fixed = self._focus_feedback(reason, lesson["language"])
                await self._save_fixed(db, access, actor, key, fingerprint, fixed)
                return await self._view(db, access, focus=focus, feedback=fixed)
            feedback, response = await self._advance(db, access, actor, body, command, key)
            turn_id, owner = uuid4(), uuid4()
            await self._insert_turn(
                db, access, actor, key, fingerprint, feedback, response, turn_id, owner
            )
        return await self._render(actor, child, session, turn_id, owner)

    def _focus_feedback(self, reason, language):
        action = "redirect" if reason in ("REDIRECT", "FOCUS_CLOSED") else "ask"
        return dto.Feedback(
            action=action, text=focus_feedback(reason, language) or message(reason, language)
        )

    async def _save_fixed(self, db, access, actor, key, fingerprint, feedback):
        await self._insert_turn(db, access, actor, key, fingerprint, feedback, None, uuid4(), None)

    async def _insert_turn(
        self, db, access, actor, key, fingerprint, feedback, response, turn, owner
    ):
        now = self.clock.now()
        pending = owner is not None and feedback.action in PROVIDER_ACTIONS
        version = access.lesson["version"] + 1
        grant = None
        if self.homework and pending and access.lesson["mode"] == "homework":
            question, _ = await self._question(db, access)
            if (
                1 <= access.profile["grade"] <= 6
                and len(question.prompt) <= 1200
                and not reject_instruction(question.prompt)
            ):
                grant = self.homework.authorization(access.scope["child"])
        until = now + (HOMEWORK_CLAIM_WINDOW if grant else CLAIM_WINDOW) if pending else None
        await execute(
            db,
            """
            INSERT INTO tutor_turns(id,session_id,child_id,device_id,request_key,fingerprint,lesson_version,status,
               owner,lease_until,runs,policy_version,access_version,reserved_feedback,feedback,response,created_at,homework_grant_id)
            VALUES(:id,:session,:child,:device,:key,:fp,:version,:status,:owner,:lease,:runs,:pv,:cv,
               CAST(:data AS jsonb),CAST(:result AS jsonb),:response,:now,:grant)
        """,
            id=turn,
            session=access.lesson["session_id"],
            child=access.profile["id"],
            device=actor.id,
            key=key,
            fp=fingerprint,
            version=version,
            status="pending" if pending else "completed",
            owner=owner if pending else None,
            lease=until,
            runs=int(pending),
            pv=access.config.version,
            cv=access.profile["access_version"],
            data=feedback.model_dump_json(),
            result=None if pending else feedback.model_dump_json(),
            response=response,
            now=now,
            grant=grant,
        )
        await execute(
            db,
            "UPDATE tutor_lessons SET version=:v WHERE session_id=:id",
            v=version,
            id=access.lesson["session_id"],
        )
        access.lesson["version"] = version

    async def _advance(self, db, access, actor, body, command, key):
        lesson = access.lesson
        if command == "solution":
            solution = await self._solution(db, access)
            if solution is None:
                raise Failure.INVALID_REQUEST.error()
            return dto.Feedback(action="solution", text=solution), None
        stage = lesson["stage"]
        state = Position(stage, lesson["hints"], lesson["mistakes"])
        outcome = None
        attempt = None
        latest_response = None
        exercise = (
            lesson["transfer_exercise"] if stage == "transfer" else lesson["original_exercise"]
        )
        if command == "answer":
            question, private = await self._question(db, access)
            if question.choices and all(choice.id != body.text for choice in question.choices):
                raise Failure.INVALID_REQUEST.error()
            if question.answer_format in ("number", "fraction"):
                numeric = normalize("NFKC", body.text).replace("−", "-")
                if not NUMBER.fullmatch(numeric) and not (
                    question.answer_format == "fraction" and RATIO.fullmatch(numeric)
                ):
                    raise Failure.INVALID_REQUEST.error()
            outcome, _ = evaluate(
                private["kind"], private["accepted_answer"], body.text, private["checker_version"]
            )
            if exercise and private["attempt_id"] is None:
                attempt = await self.learning.record_attempt(
                    db,
                    actor,
                    access.profile["id"],
                    dict(**access.scope, exercise=exercise, key=key),
                    body.text,
                    tutor=True,
                )
                outcome = attempt.outcome
            latest_response = next(
                (c.label for c in question.choices if c.id == body.text), body.text
            )
        unverified = lesson["mode"] == "homework" and lesson["topic"] is None
        state, action = advance(
            lesson["mode"],
            state,
            command,
            outcome,
            lesson["mode"] == "homework" or lesson["topic"] is not None,
        )
        if action in TEACH and exercise:
            await execute(
                db,
                "UPDATE learning_exercises SET hinted_at=COALESCE(hinted_at,:now) WHERE id=:id",
                now=self.clock.now(),
                id=exercise,
            )
        transfer = lesson["transfer_exercise"]
        code = outcome or "start"
        if unverified:
            code = "unsupported"
        if stage == "transfer":
            code = {
                "correct": "correct_final",
                "incorrect": "incorrect_final",
            }.get(outcome, "unassessed")
        if command == "next":
            original, private = await self._question(db, access)
            avoid = private["accepted_answer"]
            if lesson["mode"] == "homework":
                _, avoid = homework_topic(lesson["subject"], original.prompt)
            avoid_answers = (avoid,) if avoid is not None else ()
            if lesson["topic"] == "addition" and avoid is not None:
                avoid_answers += (str(int(avoid) + 1),)
            if lesson["topic"] == "fractions":
                avoid_answers += ("5/6", "7/12")
            transfer = await bank.allocate(
                db,
                access.scope,
                lesson["topic"],
                access.profile["grade"],
                avoid_answers=avoid_answers,
                avoid_prompt=original.prompt,
            )
            if transfer is not None:
                code, action = "transfer", "ask"
            else:
                state = Position("bridge", state.hints, state.mistakes)
                code = "bank_empty"
                action = (
                    "prepare_practice" if lesson["mode"] == "homework" and self.homework else "ask"
                )
        await execute(
            db,
            """
            UPDATE tutor_lessons SET stage=:stage,hints=:h,mistakes=:m,transfer_exercise=:transfer WHERE session_id=:id
        """,
            stage=state.stage,
            h=state.hints,
            m=state.mistakes,
            transfer=transfer,
            id=lesson["session_id"],
        )
        reply = message(code, lesson["language"])
        if (
            lesson["mode"] == "homework"
            and action in ("explain", "worked_example")
            and lesson["topic"] == "addition"
        ):
            original, _ = await self._question(db, access)
            if numbers := addends(original.prompt):
                reply = addition_guidance(numbers, lesson["language"], action)
        if (
            lesson["mode"] == "homework"
            and action in ("explain", "worked_example", "hint")
            and lesson["topic"] == "fractions"
        ):
            original, _ = await self._question(db, access)
            if fractions := fraction_parts(original.prompt):
                reply = fraction_guidance(fractions, lesson["language"], action)
        return dto.Feedback(
            action=action,
            text=reply,
            outcome=outcome,
            attempt_id=attempt.id if attempt else None,
            independent=bool(attempt and attempt.fresh and attempt.attempt_kind == "independent"),
        ), (
            body.text if body.command == "ask" and lesson["mode"] == "homework" else latest_response
        )

    async def resume_pending(self, actor, child, session):
        async with self.engine.begin() as db:
            access = await self._access(db, actor, child, session)
            pending = await self._latest(db, session)
            if (
                not pending
                or pending["status"] != "pending"
                or not access.active
                or pending["lease_until"] > self.clock.now()
            ):
                return await self._view(db, access)
            if not self._same_authority(access, actor, pending):
                await self._suppress(db, pending["id"])
                return await self._view(db, access)
            if pending["homework_grant_id"] is not None or pending["runs"] >= MAX_RUNS:
                saved = dto.Feedback.model_validate(pending["reserved_feedback"])
                saved.fallback = True
                await self._publish(
                    db, pending["id"], saved, Run(dto.Decision(action=saved.action), fallback=True)
                )
                return await self._view(db, access)
            owner = uuid4()
            await execute(
                db,
                "UPDATE tutor_turns SET owner=:owner,lease_until=:until,runs=runs+1 WHERE id=:id",
                owner=owner,
                until=self.clock.now() + CLAIM_WINDOW,
                id=pending["id"],
            )
            turn = pending["id"]
        return await self._render(actor, child, session, turn, owner)

    def _same_authority(self, access, actor, claim):
        return access.active and (
            claim["device_id"],
            claim["policy_version"],
            claim["access_version"],
            claim["lesson_version"],
        ) == (
            actor.id,
            access.config.version,
            access.profile["access_version"],
            access.lesson["version"],
        )

    async def _owned(self, db, access, actor, turn, owner):
        last = await self._latest(db, access.lesson["session_id"])
        if (
            last
            and last["id"] == turn
            and last["status"] == "pending"
            and last["owner"] == owner
            and last["lease_until"] > self.clock.now()
            and self._same_authority(access, actor, last)
        ):
            return last
        return None

    def _homework_authorized(self, access, claim) -> bool:
        grant = claim["homework_grant_id"]
        return bool(
            self.homework
            and grant
            and access.active
            and claim["access_version"] == access.profile["access_version"]
            and self.homework.authorization(access.scope["child"]) == grant
        )

    async def _model_context(self, db, access, action):
        lesson = access.lesson
        goal = "learn" if lesson["mode"] == "explore" else "practise"
        sources = []
        if lesson["mode"] == "homework":
            goal = lesson["homework_goal"]
            question, _ = await self._question(db, access)
            terms = retrieval.question_terms(question.prompt)
            if terms:
                sources = await retrieval.search(
                    db,
                    access.scope["household"],
                    access.profile["id"],
                    terms,
                    subject=lesson["subject"],
                    exclude=lesson["capture_id"],
                )
            sources = [s for s in sources if s.excerpt and not reject_instruction(s.excerpt)][:2]
        evidence = await db.execute(
            text(f"""
            SELECT {EFFECTIVE_OUTCOME} FROM learning_attempts a JOIN item_versions v ON v.id=a.item_version_id
            {EFFECTIVE_REVISION}
            WHERE a.child_id=:child AND a.household_id=:household AND v.subject=:subject
              AND (a.review_status='verified' OR revision.revision IS NOT NULL)
              AND a.attempt_kind='independent' AND a.fresh AND {EFFECTIVE_OUTCOME}<>'unassessed'
            ORDER BY a.submitted_at DESC,a.id DESC LIMIT 5
        """),
            {**access.scope, "subject": lesson["subject"]},
        )
        context = ModelContext(
            action,
            lesson["topic"],
            lesson["language"],
            goal,
            (access.profile["grade"] + 1) // 2,
            tuple(evidence.scalars()),
            tuple(s.excerpt[:240] for s in sources),
        )
        return context, sources

    async def _render(self, actor, child, session, turn, owner):
        async with self.engine.begin() as db:
            access = await self._access(db, actor, child, session)
            last = await self._latest(db, session)
            if last["status"] == "completed":
                return await self._view(db, access)
            claim = await self._owned(db, access, actor, turn, owner)
            if not claim:
                return await self._view(db, access)
            saved = dto.Feedback.model_validate(claim["reserved_feedback"])
            context, sources = await self._model_context(db, access, saved.action)
            homework_input = None
            if self._homework_authorized(access, claim):
                question, private = await self._question(db, access)
                homework_input = (
                    question.prompt,
                    private.get("accepted_answer"),
                    claim["response"],
                    access.lesson["subject"],
                )

        async def authorized():
            async with self.engine.begin() as db:
                try:
                    current = await self._access(db, actor, child, session)
                except IdentityError:
                    return False
                return await self._owned(
                    db, current, actor, turn, owner
                ) is not None and self.gateway.allowed(
                    str(child), current.config.version, self.clock.now()
                )

        run = Run(dto.Decision(action=saved.action), fallback=True)
        reply = practice = None
        if homework_input is not None and self.homework:
            question, answer, follow_up, subject = homework_input
            start = perf_counter()
            try:
                if saved.action == "prepare_practice":
                    practice = await self.homework.practice(
                        question=question,
                        subject=subject,
                        language=context.locale,
                        grade=access.profile["grade"],
                    )
                else:
                    reply = await self.homework.teach(
                        question=question,
                        follow_up=follow_up,
                        topic=context.topic,
                        subject=subject,
                        language=context.locale,
                        band=context.band,
                        action=saved.action,
                        answer=answer,
                    )
                run = Run(
                    dto.Decision(action=saved.action),
                    model_requests=1,
                    latency_ms=int((perf_counter() - start) * 1000),
                )
            except (EvaluationError, TimeoutError, ValueError) as error:
                reason, status = (
                    (error.reason, error.http_status)
                    if isinstance(error, EvaluationError)
                    else ("reply_validation_or_timeout", None)
                )
                logger.warning("tutor_model_failed reason=%s http_status=%s", reason, status)
                run = Run(
                    run.decision,
                    fallback=True,
                    model_requests=1,
                    latency_ms=int((perf_counter() - start) * 1000),
                )
        elif self.gateway.allowed(str(child), access.config.version, self.clock.now()):
            try:
                run = await self.gateway.propose(context, authorized)
            except AccessChanged:
                pass
        async with self.engine.begin() as db:
            current = await self._access(db, actor, child, session)
            owned = await self._owned(db, current, actor, turn, owner)
            if not owned:
                last = await self._latest(db, session)
                if (
                    last["id"] == turn
                    and last["owner"] == owner
                    and not self._same_authority(current, actor, last)
                ):
                    await self._suppress(db, turn)
                return await self._view(db, current)
            if (reply is not None or practice is not None) and not self._homework_authorized(
                current, owned
            ):
                run = Run(
                    dto.Decision(action=saved.action),
                    fallback=True,
                    model_requests=run.model_requests,
                    latency_ms=run.latency_ms,
                )
                reply = practice = None
            if saved.action == "prepare_practice":
                saved.action = "ask"
            if practice is not None:
                exercise = await bank.save(
                    db,
                    current.scope,
                    subject=current.lesson["subject"],
                    language=current.lesson["language"],
                    prompt=practice.prompt,
                    answer_format="choice",
                    answer=None,
                    choices=[
                        {"id": str(i), "label": label} for i, label in enumerate(practice.choices)
                    ],
                    avoid_prompt=question,
                )
                if exercise is not None:
                    await execute(
                        db,
                        "UPDATE tutor_lessons SET stage='transfer',transfer_exercise=:exercise WHERE session_id=:session",
                        exercise=exercise,
                        session=session,
                    )
                    current.lesson.update(stage="transfer", transfer_exercise=exercise)
                    saved.text = message("transfer", current.lesson["language"])
            if reply is not None and reply.kind == "redirect":
                saved = self._focus_feedback("REDIRECT", current.lesson["language"])
            saved.fallback = run.fallback
            if reply is not None and reply.kind == "guide":
                saved.text = reply.text
                saved.ai_guided = True
            # Refresh the approved versions after the model. Publish only citations from this snapshot.
            selected = (
                [0]
                if run.fallback and sources
                else list(dict.fromkeys(run.decision.source_indices))
            )
            if sources and selected:
                _, approved = await self._model_context(db, current, saved.action)
                saved.sources = [
                    sources[i].model_copy(update={"excerpt": ""})
                    for i in selected
                    if sources[i] in approved
                ]
            if run.decision.style == "one_step" and saved.action == "explain":
                saved.text = message("start", current.lesson["language"])
            await self._publish(db, turn, saved, run)
            return await self._view(db, current)

    @staticmethod
    async def _publish(db, turn, saved, run):
        await execute(
            db,
            """
            UPDATE tutor_turns SET status='completed',owner=NULL,lease_until=NULL,feedback=CAST(:feedback AS jsonb),
                   model_requests=model_requests+:requests,tool_calls=tool_calls+:tools,latency_ms=:latency WHERE id=:id
        """,
            id=turn,
            feedback=saved.model_dump_json(),
            requests=run.model_requests,
            tools=run.tool_calls,
            latency=run.latency_ms,
        )

    @staticmethod
    async def _suppress(db, turn):
        await execute(
            db,
            "UPDATE tutor_turns SET status='suppressed',owner=NULL,lease_until=NULL WHERE id=:id",
            id=turn,
        )

    async def history(self, actor, child):
        async with self.engine.begin() as db:
            pupil = await self.identity.scoped_child(db, actor, child, lock=True)
            if not pupil["enabled"]:
                raise Failure.CHILD_DISABLED.error()
            records = await execute(
                db,
                """
                SELECT t.created_at AS date,l.subject,l.topic,t.response,t.feedback
                FROM tutor_turns t JOIN tutor_lessons l ON l.session_id=t.session_id
                WHERE l.child_id=:child AND l.household_id=:household AND t.status='completed'
                ORDER BY t.created_at DESC,t.lesson_version DESC LIMIT 20
            """,
                **self._scope(actor, child),
            )
            return [dto.HistoryEntry.model_validate(r) for r in records.mappings()]
