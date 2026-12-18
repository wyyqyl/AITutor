"""Synthetic admission only. No command in this module invokes an external provider."""

from datetime import timedelta
from uuid import uuid4

from app.focus import contracts as dto
from app.focus import ledger, policy
from app.focus.intent import classify, normalized, support_signal
from app.focus.ledger import execute, row
from app.identity.errors import Failure


async def _session(db, child, session):
    found = await row(
        db,
        """
        SELECT f.*, coalesce(i.subject,f.homework_subject) AS subject FROM focus_sessions f
        LEFT JOIN learning_exercises e ON e.id=f.exercise_id LEFT JOIN item_versions i ON i.id=e.item_version_id
        WHERE f.child_id=:s AND f.id=:id
    """,
        s=child,
        id=session,
    )
    if not found:
        raise Failure.NOT_FOUND.error()
    return dict(found)


def view(reason, session=None, until=None):
    if not session:
        return dto.FocusView(reason=reason)
    return dto.FocusView(
        reason=reason,
        session_id=session["id"],
        version=session["version"],
        turns=session["turns"],
        streak=session["streak"],
        lease_until=until,
    )


async def previous(db, child, key, actor, operation):
    event = await row(
        db, "SELECT * FROM focus_events WHERE child_id=:s AND request_key=:k", s=child, k=key
    )
    if event and (event["actor_id"], event["operation"]) != (actor.id, operation):
        raise Failure.REQUEST_CONFLICT.error()
    return event


async def record(
    db, child, key, actor, operation, now, response, *, admitted=False, redirect=False
):
    await execute(
        db,
        """
        INSERT INTO focus_events(child_id,request_key,actor_id,session_id,operation,reason,created_at,admitted,redirect)
        VALUES(:s,:k,:actor,:id,:op,:reason,:now,:admitted,:redirect)
    """,
        s=child,
        k=key,
        actor=actor.id,
        id=response.session_id,
        op=operation,
        reason=response.reason,
        now=now,
        admitted=admitted,
        redirect=redirect,
    )
    return response


async def rate_limited(db, child, now):
    count = await row(
        db,
        """
        SELECT count(*) AS n FROM focus_events WHERE child_id=:s AND created_at > :since
    """,
        s=child,
        since=now - timedelta(minutes=1),
    )
    return count["n"] >= 90


def block_minutes(limits, grade, mode):
    block = limits.younger_block_minutes if grade <= 2 else limits.older_block_minutes
    return min(block, limits.explore_minutes) if mode == "explore" else block


async def closed_activity(db, child):
    return await row(
        db,
        """
        SELECT id,exercise_id,turns FROM focus_sessions f WHERE f.child_id=:s
          AND (f.state='FOCUS_CLOSED' OR f.override_until IS NOT NULL)
        LIMIT 1
    """,
        s=child,
    )


async def approve_next(db, child, exercise, actor, key, now):
    op = f"approve:{exercise}:"
    earlier = await row(
        db,
        "SELECT operation,actor_id FROM focus_events WHERE child_id=:s AND request_key=:key",
        s=child,
        key=key,
    )
    if earlier:
        if earlier["actor_id"] != actor.id or not earlier["operation"].startswith(op):
            raise Failure.REQUEST_CONFLICT.error()
        return
    if not await row(
        db,
        "SELECT 1 FROM learning_exercises WHERE id=:id AND child_id=:s AND household_id=:h",
        id=exercise,
        s=child,
        h=actor.household_id,
    ):
        raise Failure.NOT_FOUND.error()
    closed = await closed_activity(db, child)
    if not closed or closed["exercise_id"] == exercise:
        raise Failure.VERSION_CONFLICT.error()
    await record(
        db,
        child,
        key,
        actor,
        f"{op}{closed['turns']}",
        now,
        dto.FocusView(reason="NEXT_ACTIVITY_APPROVED", session_id=closed["id"]),
    )


async def activity_blocked(db, child, exercise, mode):
    barrier = await closed_activity(db, child)
    if not barrier:
        return False
    if exercise == barrier["exercise_id"] or mode != "practice":
        return True
    approved = await row(
        db,
        """
        SELECT 1 FROM focus_events WHERE child_id=:s AND session_id=:session AND operation=:op AND reason='NEXT_ACTIVITY_APPROVED'
    """,
        s=child,
        session=barrier["id"],
        op=f"approve:{exercise}:{barrier['turns']}",
    )
    return approved is None


async def finish_previous_activity(db, child, exercise):
    # Admission to a different objective already required matching fresh-parent approval.
    await execute(
        db,
        """
        UPDATE focus_sessions SET state='FINISHED',override_until=NULL,version=version+1
        WHERE child_id=:s AND exercise_id IS DISTINCT FROM CAST(:ex AS uuid) AND (state='FOCUS_CLOSED' OR override_until IS NOT NULL)
    """,
        s=child,
        ex=exercise,
    )


async def current_view(db, session, actor, profile, config, now):
    reason = session["state"]
    if (
        session["access_version"] != profile["access_version"]
        or session["policy_version"] != config.version
    ):
        return view("POLICY_REVOKED", session)
    if session["override_until"] and now >= session["override_until"]:
        return view("FOCUS_CLOSED", session)
    if reason != "ACTIVE":
        return view(reason, session)
    if session["device_id"] != actor.id:
        return view("LEASE_IN_USE", session)
    if now < session["last_input"]:
        return view("CLOCK_UNAVAILABLE", session)
    reservation = await ledger.active(db, profile["id"], now)
    if not reservation or reservation["session_id"] != session["id"]:
        return view("LEASE_EXPIRED", session)
    return view(reason, session, reservation["expires_at"])


async def open_session(db, profile, actor, request, key, now, *, tutor=False):
    child = profile["id"]
    homework = isinstance(request, dto.OpenHomework)
    mode = "practice" if homework else request.mode
    exercise = None if homework else request.exercise_id
    op = f"homework:{request.subject}:{request.goal}" if homework else f"open:{mode}:{exercise}"
    event = await previous(db, child, key, actor, op)
    if event:
        session = await _session(db, child, event["session_id"]) if event["session_id"] else None
        if not session:
            return view(event["reason"])
        return await current_view(db, session, actor, profile, await policy.current(db, child), now)
    if await rate_limited(db, child, now):
        return view("REQUEST_LIMIT")
    objective = (
        {"subject": request.subject}
        if homework
        else await row(
            db,
            """
        SELECT i.subject FROM learning_exercises e JOIN item_versions i ON i.id=e.item_version_id
        WHERE e.id=:id AND e.household_id=:h AND e.child_id=:s
          AND i.source_kind <> 'authored'
          AND (:tutor OR i.source_kind <> 'tutor' OR e.review_due_at IS NOT NULL)
    """,
            id=exercise,
            h=actor.household_id,
            s=child,
            tutor=tutor,
        )
    )
    if not objective:
        raise Failure.NOT_FOUND.error()
    config = await policy.current(db, child)
    limits = config.limits
    if homework and tutor:
        # A standalone lookup must not claim a child's unfinished worksheet.
        current = None
    elif homework:
        current = await row(
            db,
            """SELECT * FROM focus_sessions f WHERE child_id=:s AND homework_subject=:sub
            AND homework_goal=:goal AND state<>'FINISHED' AND deadline>:now
            AND NOT EXISTS (SELECT 1 FROM tutor_lessons l WHERE l.session_id=f.id)
            ORDER BY opened_at DESC,id DESC LIMIT 1""",
            s=child,
            sub=request.subject,
            goal=request.goal,
            now=now,
        )
    else:
        current = await row(
            db,
            """
        SELECT * FROM focus_sessions WHERE child_id=:s AND exercise_id=:id AND mode=:mode
    """,
            s=child,
            id=exercise,
            mode=mode,
        )
    if current:
        state = await current_view(db, current, actor, profile, config, now)
        return await record(db, child, key, actor, op, now, state)
    reason = None
    if await activity_blocked(db, child, exercise, mode):
        reason = "FOCUS_CLOSED"
    elif await ledger.active(db, child, now):
        reason = "LEASE_IN_USE"
    elif mode == "explore":
        start, end = ledger.day_bounds(now)
        if objective["subject"] not in limits.explore_subjects:
            reason = "MODE_NOT_ALLOWED"
        elif await row(
            db,
            "SELECT 1 FROM focus_sessions WHERE child_id=:s AND mode='explore' AND opened_at>=:start AND opened_at<:end",
            s=child,
            start=start,
            end=end,
        ):
            reason = "EXPLORE_LIMIT"
    if reason:
        return await record(db, child, key, actor, op, now, view(reason))
    session_id = uuid4()
    deadline = now + timedelta(minutes=block_minutes(limits, profile["grade"], mode))
    await execute(
        db,
        """
        INSERT INTO focus_sessions(id,child_id,exercise_id,mode,device_id,policy_version,access_version,state,opened_at,last_input,deadline,homework_subject,homework_goal)
        VALUES(:id,:s,:ex,:mode,:device,:v,:cv,'ACTIVE',:now,:now,:deadline,:sub,:goal)
    """,
        id=session_id,
        s=child,
        ex=exercise,
        mode=mode,
        sub=request.subject if homework else None,
        goal=request.goal if homework else None,
        device=actor.id,
        v=config.version,
        cv=profile["access_version"],
        now=now,
        deadline=deadline,
    )
    reason, until = await ledger.reserve(db, child, session_id, mode, deadline, limits, now)
    if not until:
        await execute(db, "DELETE FROM focus_sessions WHERE id=:id", id=session_id)
        return await record(db, child, key, actor, op, now, view(reason))
    await finish_previous_activity(db, child, exercise)
    return await record(
        db,
        child,
        key,
        actor,
        op,
        now,
        view(reason, await _session(db, child, session_id), until),
    )


async def command(
    db,
    profile,
    actor,
    session_id,
    request,
    key,
    now,
    request_tag,
    *,
    structured=False,
    initial_question=False,
):
    child = profile["id"]
    s = await _session(db, child, session_id)
    phrase = normalized(request.text) if request.text else ""
    intent = support_signal(phrase)
    version = "initial-question" if initial_question else request.expected_version
    op = f"{session_id}:{version}:{request.action}:{request.modality}:{request_tag}"
    if structured:
        op += ":structured"
    existing = await previous(db, child, key, actor, op)
    if existing:
        # A retry acknowledges a recorded decision. It does not issue a new lease.
        if existing["admitted"] or existing["reason"] == "ACTIVE":
            live = await current_view(db, s, actor, profile, await policy.current(db, child), now)
            if live.reason != "ACTIVE":
                return live
            if initial_question:
                return live.model_copy(update={"reason": existing["reason"]})
        return view(existing["reason"], s)
    action = request.action
    local_help = intent in ("SAFETY", "HELP", "BREAK")
    if not local_help and action not in ("finish", "pause") and await rate_limited(db, child, now):
        return view("REQUEST_LIMIT", s)
    if local_help and (s["device_id"] != actor.id or s["version"] != request.expected_version):
        return view(intent, s)
    if s["version"] != request.expected_version:
        raise Failure.VERSION_CONFLICT.error()
    config = await policy.current(db, child)
    lease = await ledger.active(db, child, now)
    same_device = s["device_id"] == actor.id
    own_lease = lease and lease["session_id"] == session_id
    admitted = redirect = False
    until = None
    if not same_device and (action != "resume" or lease):
        reason = "LEASE_IN_USE"
    elif local_help or action in ("pause", "finish"):
        reason = intent if local_help else ("FINISHED" if action == "finish" else "PAUSED")
        await ledger.settle(db, child, now, session_id)
        if s["state"] not in ("FOCUS_CLOSED", "FINISHED"):
            s["state"] = "FINISHED" if action == "finish" else "PAUSED"
    else:
        prior_override, prior_streak = s["override_until"], s["streak"]
        reason = await _admission(db, s, profile, request, config, lease, now)
        if reason == "ACTIVE":
            deadline = s["deadline"]
            if s["override_until"]:
                deadline = min(deadline, s["override_until"])
            # Heartbeats can only extend the reservation while recent interaction is known.
            if action == "heartbeat" and not structured:
                deadline = min(deadline, s["last_input"] + timedelta(minutes=2))
            reason, until = await ledger.reserve(
                db, child, session_id, s["mode"], deadline, config.limits, now
            )
        if until:
            await finish_previous_activity(db, child, s["exercise_id"])
            if grant_key := s.pop("grant_key", None):
                await record(
                    db, child, uuid4(), actor, f"used:{grant_key}", now, view("OVERRIDE_USED", s)
                )
            s.update(state="ACTIVE", device_id=actor.id, policy_version=config.version)
            if action != "heartbeat" or structured:
                s["last_input"] = now
            if action == "turn":
                admitted = True
                s["turns"] += 1
                reason = intent = classify(phrase, s["subject"])
                if intent == "ON_TASK":
                    s["streak"] = 0
                elif intent == "REDIRECT":
                    redirect = True
                    s["streak"] += 1
                    if s["streak"] >= config.limits.redirect_limit:
                        reason = s["state"] = "FOCUS_CLOSED"
                        s["override_until"] = None
                if s["state"] == "FOCUS_CLOSED" or s["turns"] >= config.limits.session_turns:
                    await ledger.settle(db, child, now, session_id)
                    until = None
                    if s["state"] != "FOCUS_CLOSED":
                        s["state"] = "TURN_LIMIT"
        elif own_lease and same_device and reason not in ("PROVIDER_BLOCKED", "MODE_NOT_ALLOWED"):
            await ledger.settle(db, child, now, session_id)
        if not until and not admitted:
            s["override_until"], s["streak"] = prior_override, prior_streak
    # A second device cannot churn the current holder's version on a refused takeover.
    if reason != "LEASE_IN_USE":
        s["version"] += 1
        await execute(
            db,
            """
            UPDATE focus_sessions SET state=:state,version=:version,turns=:turns,streak=:streak,
                policy_version=:policy_version,last_input=:last_input,device_id=:device_id,
                deadline=:deadline,override_until=:override_until WHERE id=:id
        """,
            **s,
        )
    return await record(
        db,
        child,
        key,
        actor,
        op,
        now,
        view(reason, s, until),
        admitted=admitted,
        redirect=redirect,
    )


async def _admission(db, s, profile, request, config, lease, now):
    limits = config.limits
    resume = request.action == "resume"
    if s["access_version"] != profile["access_version"]:
        return "POLICY_REVOKED"
    if s["policy_version"] != config.version and not resume:
        return "POLICY_REVOKED"
    if request.modality != "text":
        return "PROVIDER_BLOCKED"
    if s["mode"] == "game" and request.action == "turn":
        return "MODE_NOT_ALLOWED"
    if s["mode"] == "explore" and s["subject"] not in limits.explore_subjects:
        return "MODE_NOT_ALLOWED"
    if s["state"] == "FINISHED":
        return "FINISHED"
    if now < s["last_input"]:
        return "CLOCK_UNAVAILABLE"
    if (
        s["state"] != "FOCUS_CLOSED"
        and not s["override_until"]
        and await activity_blocked(db, s["child_id"], s["exercise_id"], s["mode"])
    ):
        return "FOCUS_CLOSED"
    if s["state"] == "FOCUS_CLOSED" or s["override_until"] and now >= s["override_until"]:
        allowed = await row(
            db,
            """
            SELECT request_key,expires_at FROM focus_overrides o WHERE child_id=:child_id AND session_id=:id
                AND starts_at>=:last_input AND starts_at<=:now AND expires_at>:now AND policy_version=:v
                AND NOT EXISTS (SELECT 1 FROM focus_events e WHERE e.child_id=o.child_id
                    AND e.operation=concat('used:',o.request_key))
            ORDER BY expires_at DESC LIMIT 1
        """,
            **s,
            now=now,
            v=config.version,
        )
        if not resume or not allowed:
            return "FOCUS_CLOSED"
        s.update(override_until=allowed["expires_at"], streak=0, grant_key=allowed["request_key"])
    if s["turns"] >= limits.session_turns:
        return "TURN_LIMIT"
    s["deadline"] = min(
        s["deadline"],
        s["opened_at"] + timedelta(minutes=block_minutes(limits, profile["grade"], s["mode"])),
    )
    if now >= s["deadline"]:
        return "SESSION_LIMIT"
    if not resume:
        if now >= s["last_input"] + timedelta(minutes=5):
            return "LEASE_EXPIRED"
        if now >= s["last_input"] + timedelta(minutes=2):
            return "IDLE"
        if s["state"] == "PAUSED":
            return "PAUSED"
        if not lease or lease["session_id"] != s["id"]:
            return "LEASE_EXPIRED"
    return "ACTIVE"


async def authorize_current(db, profile, actor, session_id, now):
    """Check the current snapshot for data/tool access and output release without renewing it."""
    session = await _session(db, profile["id"], session_id)
    config = await policy.current(db, profile["id"])
    lease = await ledger.active(db, profile["id"], now)
    request = dto.FocusCommand(action="heartbeat", expected_version=session["version"])
    if session["device_id"] != actor.id:
        reason = "LEASE_IN_USE"
    elif not profile["enabled"]:
        reason = "POLICY_REVOKED"
    else:
        reason = await _admission(db, session, profile, request, config, lease, now)
    return view(reason, session, lease["expires_at"] if reason == "ACTIVE" else None), config
