import hashlib
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, Query, Request, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import UUID4

from app.identity import access, family_access, workspaces
from app.identity import contracts as dto
from app.identity.errors import Failure
from app.identity.service import SESSION_TTL, Actor, IdentityService, require_family_owner


def no_store(response: Response) -> None:
    response.headers["Cache-Control"] = "no-store"


router = APIRouter(
    prefix="/api/v1",
    tags=["identity"],
    dependencies=[Depends(no_store)],
    responses={
        status: {"model": dto.IdentityProblem} for status in (401, 403, 404, 409, 422, 429, 503)
    },
)
bearer = HTTPBearer(auto_error=False)


def identity_service(request: Request) -> IdentityService:
    service = getattr(request.app.state, "identity_service", None)
    if service is None:
        raise Failure.IDENTITY_UNAVAILABLE.error()
    return service


Service = Annotated[IdentityService, Depends(identity_service)]
RequestKey = Annotated[UUID4, Header(alias="Idempotency-Key")]
PageSize = Annotated[int, Query(ge=1, le=100)]
UNLOCK_HEADER = "X-Workspace-Unlock"
WORKSPACE_COOKIE = "aitutor_workspace"
WORKSPACE_PATH = "/api/v1/workspace/unlock"
WorkspaceSession = Annotated[UUID4 | None, Header(alias="X-Workspace-Session")]


def web_marker(token: str) -> str:
    return "web_" + hashlib.sha256(token.encode()).hexdigest()


def set_device_cookie(request: Request, response: Response, token: str) -> str:
    marker = web_marker(token)
    response.set_cookie(
        marker,
        token,
        max_age=int(SESSION_TTL.total_seconds()),
        path="/api/v1/",
        httponly=True,
        samesite="strict",
        secure=request.url.scheme == "https" or request.headers.get("x-forwarded-proto") == "https",
    )
    return marker


def device_response(request: Request, response: Response, session: dto.PairingToken):
    if request.headers.get("X-Device-Web") == "1":
        session.device_token = set_device_cookie(request, response, session.device_token)
    return session


def bearer_token(
    request: Request,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
) -> str:
    if not credentials or len(credentials.credentials) > 8192:
        raise Failure.AUTH_REQUIRED.error()
    token = credentials.credentials
    if token.startswith("web_"):
        secret = request.cookies.get(token, "")
        if not secret.startswith("ds_") or web_marker(secret) != token:
            raise Failure.AUTH_REQUIRED.error()
        return secret
    return token


BearerToken = Annotated[str, Depends(bearer_token)]


async def signed_in(service: Service, token: BearerToken, request: Request) -> Actor:
    return await service.actor(token, request.headers.get(UNLOCK_HEADER))


SignedIn = Annotated[Actor, Depends(signed_in)]


def parent(actor: SignedIn) -> Actor:
    if actor.role != "parent":
        raise Failure.PARENT_REQUIRED.error()
    return actor


Parent = Annotated[Actor, Depends(parent)]


def family_owner(actor: Parent) -> Actor:
    require_family_owner(actor)
    return actor


FamilyOwner = Annotated[Actor, Depends(family_owner)]


def administrator(actor: Parent) -> Actor:
    if not actor.is_admin:
        raise Failure.ADMIN_REQUIRED.error()
    return actor


Administrator = Annotated[Actor, Depends(administrator)]


@router.get("/me", operation_id="getIdentity")
async def me(
    actor: SignedIn, token: BearerToken, service: Service, request: Request, response: Response
) -> dto.ActorView:
    if token.startswith("ds_"):
        await service.confirm_session(token)
        if request.cookies.get(web_marker(token)) == token:
            set_device_cookie(request, response, token)
    return dto.ActorView(role=actor.role, subject_id=actor.id, child_id=actor.child_id)


@router.post("/device-session", operation_id="migrateDeviceSession")
async def migrate_device_session(
    actor: SignedIn, service: Service, token: BearerToken, request: Request, response: Response
) -> dto.PairingToken:
    if actor.role != "child" or token.startswith("ds_"):
        raise Failure.CHILD_REQUIRED.error()
    async with service.engine.begin() as db:
        session = await service.start_session(db, actor.id, legacy=True)
    return device_response(request, response, session)


@router.delete("/device-session", operation_id="endDeviceSession", status_code=204)
async def end_device_session(token: BearerToken, service: Service, response: Response) -> None:
    if not token.startswith("ds_"):
        raise Failure.CHILD_REQUIRED.error()
    await service.end_session(token)
    response.delete_cookie(web_marker(token), path="/api/v1/", httponly=True, samesite="strict")


@router.post("/parent-access", operation_id="requestParentAccess")
async def request_parent_access(
    service: Service, token: BearerToken, invitation: dto.InvitationEntry | None = None
) -> dto.ActorView:
    return await access.request_entry(service, token, invitation.token if invitation else None)


@router.get("/family/access", operation_id="getFamilyAccess")
async def get_family_access(actor: FamilyOwner, service: Service) -> dto.FamilyAccess:
    return await family_access.overview(service, actor)


@router.post("/family/invitations", operation_id="inviteParent", status_code=201)
async def invite_parent(
    body: dto.InviteParent, actor: FamilyOwner, service: Service
) -> dto.FamilyInviteLink:
    return await family_access.invite(service, actor, body)


@router.delete(
    "/family/invitations/{invitation}", operation_id="cancelParentInvitation", status_code=204
)
async def cancel_invitation(invitation: UUID, actor: FamilyOwner, service: Service) -> None:
    await family_access.cancel(service, actor, invitation)


@router.put("/family/parents/{member}", operation_id="updateParentGrants", status_code=204)
async def change_parent(
    member: UUID, body: dto.ChildGrants, actor: FamilyOwner, service: Service
) -> None:
    await family_access.change(service, actor, member, body)


@router.delete("/family/parents/{member}", operation_id="revokeFamilyParent", status_code=204)
async def remove_parent(member: UUID, actor: FamilyOwner, service: Service) -> None:
    await family_access.change(service, actor, member, None)


@router.post("/parent-access/requests", operation_id="registerParent", status_code=204)
async def register_parent(service: Service, token: BearerToken) -> None:
    await access.register(service, token)


@router.get("/parent-access/requests", operation_id="pendingParentAccess")
async def parent_access_requests(
    actor: Administrator, service: Service
) -> list[dto.ParentAccessRequest]:
    return await access.pending(service)


@router.post(
    "/parent-access/requests/{request_id}/approve",
    operation_id="approveParentAccess",
    status_code=204,
)
async def approve_parent_access(request_id: UUID, actor: Administrator, service: Service) -> None:
    await access.approve(service, actor, request_id)


@router.get("/workspace", operation_id="getWorkspaceOptions")
async def workspace_options(actor: SignedIn, service: Service) -> dto.WorkspaceOptions:
    return await workspaces.options(service, actor)


@router.get("/workspace/children", operation_id="listChildWorkspaces")
async def child_workspaces(
    actor: SignedIn, service: Service, after: UUID | None = None, limit: PageSize = 100
) -> list[dto.ChildView]:
    return await workspaces.children(service, actor, after, limit)


@router.post("/children/{child_id}/workspace", operation_id="openChildWorkspace")
async def open_child_workspace(
    child_id: UUID,
    actor: SignedIn,
    service: Service,
    key: RequestKey,
    request: Request,
    response: Response,
) -> dto.PairingToken:
    return device_response(
        request, response, await workspaces.open_child(service, actor, child_id, key)
    )


@router.put("/workspace/pin", operation_id="setWorkspacePin", status_code=204)
async def set_workspace_pin(
    request: Request, body: dto.WorkspacePin, actor: Parent, service: Service
) -> None:
    await workspaces.set_pin(service, actor, body.pin, request.headers.get(UNLOCK_HEADER, ""))


@router.post("/workspace/unlock", operation_id="unlockParentWorkspace")
async def unlock_parent_workspace(
    body: dto.WorkspacePin,
    actor: SignedIn,
    service: Service,
    request: Request,
    response: Response,
    session: WorkspaceSession = None,
) -> dto.WorkspaceGrant:
    if actor.role != "child":
        raise Failure.CHILD_REQUIRED.error()
    grant = await workspaces.unlock_parent(service, actor, body.pin)
    if session is not None:
        response.set_cookie(
            WORKSPACE_COOKIE,
            f"{session}.{grant.token}",
            max_age=365 * 24 * 60 * 60,
            path=WORKSPACE_PATH,
            httponly=True,
            secure=request.url.scheme == "https"
            or request.headers.get("x-forwarded-proto") == "https",
            samesite="strict",
        )
    return grant


@router.get("/workspace/unlock", operation_id="resumeParentWorkspace")
async def resume_parent_workspace(
    request: Request, token: BearerToken, service: Service, session: WorkspaceSession = None
) -> dto.WorkspaceGrant:
    marker, _, grant = request.cookies.get(WORKSPACE_COOKIE, "").partition(".")
    if session is None or marker != str(session) or not grant:
        raise Failure.WORKSPACE_LOCKED.error()
    await service.actor(token, grant)
    return dto.WorkspaceGrant(token=grant)


@router.delete("/workspace/unlock", operation_id="lockParentWorkspace", status_code=204)
async def lock_parent_workspace(
    request: Request, response: Response, actor: Parent, service: Service
) -> None:
    await workspaces.lock_parent(service, actor, request.headers.get(UNLOCK_HEADER, ""))
    response.delete_cookie(WORKSPACE_COOKIE, path=WORKSPACE_PATH, httponly=True, samesite="strict")


@router.get("/children", operation_id="listChildren")
async def list_children(
    actor: Parent, service: Service, after: UUID | None = None, limit: PageSize = 50
) -> list[dto.ChildView]:
    return await service.list_children(actor, after, limit)


@router.post("/children", operation_id="createChild", status_code=201)
async def create_child(
    child: dto.ChildCreate, actor: Parent, service: Service, key: RequestKey
) -> dto.ChildView:
    return await service.create_child(actor, child, key)


@router.get("/children/{child_id}", operation_id="getChild")
async def get_child(child_id: UUID, actor: SignedIn, service: Service) -> dto.ChildView:
    return await service.get_child(actor, child_id)


@router.put("/children/{child_id}", operation_id="updateChild")
async def update_child(
    child_id: UUID,
    change: dto.ChildUpdate,
    actor: Parent,
    service: Service,
) -> dto.ChildView:
    return await service.update_child(actor, child_id, change)


@router.post("/children/{child_id}/pairings", operation_id="issuePairing", status_code=201)
async def issue_pairing(
    child_id: UUID, actor: Parent, service: Service, key: RequestKey
) -> dto.PairingCode:
    return await service.issue_pairing(actor, child_id, key)


@router.post("/pairings/redeem", operation_id="redeemPairing")
async def redeem(
    request: Request,
    response: Response,
    pairing: dto.PairingRedeem,
    service: Service,
    key: RequestKey,
) -> dto.PairingToken:
    await service.admit_pairing_attempt(request.client.host if request.client else "")
    return device_response(request, response, await service.redeem(pairing.code, key))


@router.get("/children/{child_id}/devices", operation_id="listDevices")
async def list_devices(
    child_id: UUID,
    actor: Parent,
    service: Service,
    after: UUID | None = None,
    limit: PageSize = 50,
) -> list[dto.DeviceView]:
    return await service.list_devices(actor, child_id, after, limit)


@router.delete("/devices/{device_id}", operation_id="revokeDevice", status_code=204)
async def revoke_device(device_id: UUID, actor: Parent, service: Service, key: RequestKey) -> None:
    await service.revoke_device(actor, device_id)
