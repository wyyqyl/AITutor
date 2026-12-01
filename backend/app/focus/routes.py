from uuid import UUID

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, ConfigDict

from app.focus import contracts as dto
from app.focus import ledger, policy, sessions
from app.focus.support import Locale, SupportAction, SupportSignal, feedback, fixed_support
from app.identity.contracts import IdentityProblem
from app.identity.errors import Failure
from app.identity.routes import FreshParent, Parent, RequestKey, Service, SignedIn, no_store

router = APIRouter(
    prefix="/api/v1/children/{child_id}",
    tags=["focus"],
    dependencies=[Depends(no_store)],
    responses={status: {"model": IdentityProblem} for status in (401, 403, 404, 409, 422, 503)},
)


class SupportRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    signal: SupportSignal
    language: Locale = "en"


class SupportView(BaseModel):
    action: SupportAction
    message: str


@router.post("/support", operation_id="getFixedLearningSupport")
async def support(
    child_id: UUID, request: SupportRequest, actor: SignedIn, service: Service
) -> SupportView:
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    async with service.engine.connect() as connection:
        await service.scoped_child(connection, actor, child_id)
    action, message = fixed_support(request.signal, request.language)
    return SupportView(action=action, message=message)


@router.get("/policy", operation_id="getFocusPolicy")
async def get_policy(child_id: UUID, actor: SignedIn, service: Service) -> dto.PolicyView:
    async with service.engine.connect() as db:
        await service.scoped_child(db, actor, child_id)
        return await policy.current(db, child_id)


@router.put("/policy", operation_id="changeFocusPolicy")
async def put_policy(
    child_id: UUID,
    change: dto.PolicyChange,
    actor: FreshParent,
    service: Service,
    key: RequestKey,
) -> dto.PolicyView:
    async with service.engine.begin() as db:
        await service.scoped_child(db, actor, child_id, lock=True)
        service.require_fresh_parent(actor)
        return await policy.change(db, child_id, actor, change, key, service.clock.now())


@router.get("/policy/usage", operation_id="getFocusUsage")
async def get_usage(child_id: UUID, actor: Parent, service: Service) -> dto.UsageView:
    async with service.engine.connect() as db:
        await service.scoped_child(db, actor, child_id)
        return await ledger.usage(db, child_id, service.clock.now())


@router.post("/overrides", operation_id="grantFocusOverride")
async def grant_override(
    child_id: UUID,
    change: dto.OverrideChange,
    actor: FreshParent,
    service: Service,
    key: RequestKey,
) -> dto.OverrideView:
    async with service.engine.begin() as db:
        child = await service.scoped_child(db, actor, child_id, lock=True)
        service.require_fresh_parent(actor)
        if not child["enabled"]:
            raise Failure.CHILD_DISABLED.error()
        return await policy.override(db, child_id, actor, change, key, service.clock.now())


@router.post(
    "/focus/activities/{exercise_id}/approval",
    operation_id="approveNextFocusActivity",
    status_code=204,
)
async def approve_next_activity(
    child_id: UUID, exercise_id: UUID, actor: FreshParent, service: Service, key: RequestKey
) -> Response:
    async with service.engine.begin() as db:
        child = await service.scoped_child(db, actor, child_id, lock=True)
        service.require_fresh_parent(actor)
        if not child["enabled"]:
            raise Failure.CHILD_DISABLED.error()
        await sessions.approve_next(db, child_id, exercise_id, actor, key, service.clock.now())
    return Response(status_code=204, headers={"Cache-Control": "no-store"})


@router.post("/focus/sessions", operation_id="openFocusSession")
async def open_focus(
    child_id: UUID, request: dto.OpenFocus, actor: SignedIn, service: Service, key: RequestKey
) -> dto.FocusView:
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    async with service.engine.begin() as db:
        child = await service.scoped_child(db, actor, child_id, lock=True)
        return await sessions.open_session(db, child, actor, request, key, service.clock.now())


@router.post("/focus/sessions/{session_id}/commands", operation_id="applyFocusCommand")
async def focus_command(
    child_id: UUID,
    session_id: UUID,
    request: dto.FocusCommand,
    actor: SignedIn,
    service: Service,
    key: RequestKey,
) -> dto.FocusView:
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    async with service.engine.begin() as db:
        child = await service.scoped_child(db, actor, child_id, lock=True)
        decision = await sessions.command(
            db,
            child,
            actor,
            session_id,
            request,
            key,
            service.clock.now(),
            service.turn_request_tag(key, request.text) if request.text else "",
        )
    decision.message = feedback(decision.reason, request.language)
    if decision.lease_until:
        decision.actions = ("continue", "pause", "help", "finish")
    elif decision.reason in ("PAUSED", "IDLE", "LEASE_EXPIRED", "POLICY_REVOKED", "BREAK", "HELP"):
        decision.actions = ("resume", "practice", "help", "finish")
    return decision
