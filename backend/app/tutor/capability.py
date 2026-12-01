"""Exact-match provider eligibility. No external model transport ships with the synthetic tutor."""

from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime, timezone
from enum import StrEnum


@dataclass(frozen=True)
class Capability:
    gateway: str
    route: str
    provider: str
    service: str
    endpoint: str
    model_version: str
    account: str
    origin_territory: str
    child_territory: str
    processing_region: str
    storage_region: str
    age_band: str
    modality: str
    data_class: str


@dataclass(frozen=True)
class Approval:
    terms_evidence: str
    account_evidence: str
    retention_evidence: str
    safety_evidence: str
    reviewer: str
    reviewed_at: datetime
    expires_at: datetime

    def is_current(self, now: datetime) -> bool:
        evidence = (
            self.terms_evidence,
            self.account_evidence,
            self.retention_evidence,
            self.safety_evidence,
            self.reviewer,
        )
        return (
            all(entry.strip() for entry in evidence)
            and self.reviewed_at.tzinfo is timezone.utc
            and self.expires_at.tzinfo is timezone.utc
            and self.reviewed_at <= now < self.expires_at
        )


@dataclass(frozen=True)
class Consent:
    subject: str
    capability: Capability
    policy_version: int
    revoked: bool = False


class Denial(StrEnum):
    CAPABILITY_NOT_APPROVED = "capability_not_approved"
    APPROVAL_NOT_CURRENT = "approval_not_current"
    CONSENT_REQUIRED = "consent_required"
    LIVE_DISABLED = "live_disabled"


MOCK_CAPABILITY = Capability(
    gateway="local-mock",
    route="fixture",
    provider="local",
    service="mock-tutor",
    endpoint="in-process",
    model_version="fixture-v1",
    account="development",
    origin_territory="HK",
    child_territory="HK",
    processing_region="local",
    storage_region="local",
    age_band="under-13",
    modality="text",
    data_class="synthetic",
)


def denial(
    capability: Capability,
    subject: str,
    policy_version: int,
    approvals: Mapping[Capability, Approval],
    consent: Consent | None,
    now: datetime,
) -> Denial | None:
    if capability == MOCK_CAPABILITY:
        return None
    approval = approvals.get(capability)
    if approval is None:
        return Denial.CAPABILITY_NOT_APPROVED
    if not approval.is_current(now):
        return Denial.APPROVAL_NOT_CURRENT
    if consent != Consent(subject, capability, policy_version):
        return Denial.CONSENT_REQUIRED
    return Denial.LIVE_DISABLED
