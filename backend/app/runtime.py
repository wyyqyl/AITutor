from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Protocol

from app.tutor.gateway import TutorGateway
from app.tutor.homework import HomeworkModel


class Clock(Protocol):
    def now(self) -> datetime: ...


class UtcClock:
    def now(self) -> datetime:
        return datetime.now(UTC)


@dataclass(frozen=True)
class VerifiedIdentity:
    uid: str
    auth_time: datetime
    expires_at: datetime
    verified_email: str | None = None
    unverified_email: str | None = None


class IdentityUnavailable(Exception):
    """The configured identity provider could not complete an operation."""


class IdentityProvider(Protocol):
    async def verified_emails(self, uids: list[str]) -> dict[str, str]: ...

    async def resolve(self, bearer_token: str) -> VerifiedIdentity | None: ...

    async def mint_device_token(self, uid: str) -> str: ...


class DenyAllIdentity:
    async def verified_emails(self, uids: list[str]) -> dict[str, str]:
        raise IdentityUnavailable

    async def resolve(self, bearer_token: str) -> VerifiedIdentity | None:
        return None

    async def mint_device_token(self, uid: str) -> str:
        raise IdentityUnavailable


@dataclass(frozen=True)
class Runtime:
    clock: Clock
    identity: IdentityProvider
    tutor: TutorGateway
    homework: HomeworkModel | None = None


def default_runtime() -> Runtime:
    return Runtime(clock=UtcClock(), identity=DenyAllIdentity(), tutor=TutorGateway())
