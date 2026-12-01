from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints


class IdentityProblem(BaseModel):
    code: str
    message: str
    request_id: str


class ActorView(BaseModel):
    role: Literal["parent", "child"]
    subject_id: UUID
    child_id: UUID | None = None


class InvitationEntry(BaseModel):
    token: Annotated[str, Field(pattern=r"^[A-Za-z0-9_-]{43}$", repr=False)]


class ChildGrants(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    children: Annotated[set[UUID], Field(min_length=1, max_length=100)]


class InviteParent(ChildGrants):
    email: Annotated[str, Field(max_length=320, pattern=r"^[^\s@]+@[^\s@]+\.[^\s@]+$")]


class FamilyInvite(BaseModel):
    id: UUID
    email: str
    children: list[UUID]
    expires_at: datetime


class FamilyInviteLink(BaseModel):
    token: Annotated[str, Field(repr=False)]


class FamilyParent(BaseModel):
    id: UUID
    email: str
    children: list[UUID]


class FamilyAccess(BaseModel):
    parents: list[FamilyParent]
    invitations: list[FamilyInvite]


class ChildCreate(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    alias: Annotated[str, Field(min_length=1, max_length=48)]
    grade: Annotated[int, Field(strict=True, ge=1, le=6)]
    avatar: Literal["book", "star", "rocket", "leaf", "music", "puzzle"] = "book"


class ChildView(BaseModel):
    id: UUID
    alias: str
    grade: int
    avatar: str
    enabled: bool
    profile_version: int


class ChildUpdate(ChildCreate):
    enabled: bool
    profile_version: Annotated[int, Field(strict=True, ge=0, le=2_147_483_646)]


class PairingCode(BaseModel):
    code: str
    expires_at: datetime


class PairingRedeem(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    code: Annotated[
        str, StringConstraints(min_length=43, max_length=43, pattern=r"^[A-Za-z0-9_-]+$")
    ]


class PairingToken(BaseModel):
    device_id: UUID
    custom_token: str


class DeviceView(BaseModel):
    id: UUID
    created_at: datetime
    revoked_at: datetime | None = None
    shared: bool = False


class ParentAccessRequest(BaseModel):
    id: UUID
    email: str
    requested_at: datetime


class WorkspaceOptions(BaseModel):
    can_approve: bool
    pin_configured: bool
    can_unlock: bool
    is_family_owner: bool = False


class WorkspacePin(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    pin: Annotated[str, Field(pattern=r"^[0-9]{6}$", repr=False)]


class WorkspaceGrant(BaseModel):
    token: Annotated[str, Field(repr=False)]
    expires_at: datetime
