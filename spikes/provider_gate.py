"""Standalone smoke of the provider gate used by the tutor."""

from collections.abc import Callable, Mapping
from datetime import datetime

from backend.app.tutor.capability import MOCK_CAPABILITY as MOCK_CAPABILITY
from backend.app.tutor.capability import Approval as Approval
from backend.app.tutor.capability import Capability as Capability
from backend.app.tutor.capability import Consent as Consent
from backend.app.tutor.capability import Denial as Denial
from backend.app.tutor.capability import denial

def run_fixture(
    capability: Capability,
    subject: str,
    policy_version: int,
    approvals: Mapping[Capability, Approval],
    consent: Consent | None,
    clock: Callable[[], datetime],
    local_mock: Callable[[], str],
) -> str | Denial:
    blocked = denial(capability, subject, policy_version, approvals, consent, clock())
    return blocked if blocked is not None else local_mock()
