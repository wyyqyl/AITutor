import unittest
from dataclasses import replace
from datetime import datetime, timedelta, timezone
from unittest.mock import Mock, patch

from spikes.provider_gate import Approval, Consent, Denial, MOCK_CAPABILITY, run_fixture


class ProviderGateSpikeTest(unittest.TestCase):
    def setUp(self) -> None:
        self.now = datetime(2026, 11, 24, tzinfo=timezone.utc)
        self.route = replace(
            MOCK_CAPABILITY, gateway="fixture-gateway", route="fixture-upstream",
            provider="fixture-provider", service="fixture-cloud", endpoint="fixture-endpoint",
            account="fixture-account", processing_region="fixture-region",
            storage_region="fixture-region", data_class="child-text",
        )
        self.approval = Approval(
            terms_evidence="fixture terms", account_evidence="fixture account",
            retention_evidence="fixture retention", safety_evidence="fixture safety",
            reviewer="synthetic reviewer", reviewed_at=self.now - timedelta(days=1),
            expires_at=self.now + timedelta(days=1),
        )
        self.consent = Consent("synthetic-p2", self.route, policy_version=1)
        self.local_mock = Mock(return_value="Try one new example.")
        socket = patch("socket.socket", side_effect=AssertionError("socket attempted"))
        self.socket = socket.start()
        self.addCleanup(socket.stop)
        self.addCleanup(self.socket.assert_not_called)

    def run_request(self, route, approvals, consent, policy_version=1):
        return run_fixture(
            route, "synthetic-p2", policy_version, approvals, consent,
            lambda: self.now, self.local_mock,
        )

    def test_empty_registry_denies_external_route(self):
        self.assertIs(self.run_request(self.route, {}, None), Denial.CAPABILITY_NOT_APPROVED)
        self.local_mock.assert_not_called()

    def test_expired_approval_denies_at_the_expiry_boundary(self):
        expired = replace(self.approval, expires_at=self.now)
        self.assertIs(
            self.run_request(self.route, {self.route: expired}, self.consent),
            Denial.APPROVAL_NOT_CURRENT,
        )
        self.local_mock.assert_not_called()

    def test_missing_retention_evidence_denies_route(self):
        incomplete = replace(self.approval, retention_evidence="")
        self.assertIs(
            self.run_request(self.route, {self.route: incomplete}, self.consent),
            Denial.APPROVAL_NOT_CURRENT,
        )
        self.local_mock.assert_not_called()

    def test_changed_capability_does_not_inherit_approval(self):
        for change in (
            {"modality": "vision"}, {"child_territory": "SG"},
            {"storage_region": "another-region"}, {"model_version": "unreviewed"},
            {"data_class": "audio"}, {"route": "fallback"},
        ):
            with self.subTest(change=change):
                route = replace(self.route, **change)
                self.assertIs(
                    self.run_request(route, {self.route: self.approval}, self.consent),
                    Denial.CAPABILITY_NOT_APPROVED,
                )
        self.local_mock.assert_not_called()

    def test_revoked_or_out_of_scope_consent_denies_route(self):
        for consent in (
            None, replace(self.consent, revoked=True),
            replace(self.consent, subject="synthetic-p4"), replace(self.consent, policy_version=0),
        ):
            with self.subTest(consent=consent):
                self.assertIs(
                    self.run_request(self.route, {self.route: self.approval}, consent),
                    Denial.CONSENT_REQUIRED,
                )
        self.local_mock.assert_not_called()

    def test_current_approval_and_consent_cannot_enable_live_calls(self):
        self.assertIs(
            self.run_request(self.route, {self.route: self.approval}, self.consent),
            Denial.LIVE_DISABLED,
        )
        self.local_mock.assert_not_called()

    def test_exact_synthetic_route_uses_mock_once(self):
        self.assertEqual(
            self.run_request(MOCK_CAPABILITY, {}, None),
            "Try one new example.",
        )
        self.local_mock.assert_called_once_with()

    def test_mock_route_does_not_accept_child_data(self):
        non_synthetic = replace(MOCK_CAPABILITY, data_class="child-text")
        self.assertIs(self.run_request(non_synthetic, {}, None), Denial.CAPABILITY_NOT_APPROVED)
        self.local_mock.assert_not_called()
