import asyncio
import os
from dataclasses import replace
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from learning_fixtures import seed_legacy_practice
from sqlalchemy import create_engine, text

from app.main import create_app
from app.runtime import IdentityUnavailable, VerifiedIdentity, default_runtime
from app.settings import Settings


class FakeClock:
    instant = datetime(2026, 11, 24, 5, 0, tzinfo=UTC)

    def now(self):
        return self.instant


class FakeIdentity:
    def __init__(self, clock):
        self.clock = clock
        self.tokens = {}
        self.verified = {}
        self.fail_mint = False

    def credential(
        self, uid, *, age=timedelta(0), lifetime=timedelta(hours=1), email=None, unverified=None
    ):
        token = str(uuid4())
        now = self.clock.now()
        self.tokens[token] = VerifiedIdentity(uid, now - age, now + lifetime, email, unverified)
        if email:
            self.verified[uid] = email.lower()
        return {"Authorization": f"Bearer {token}"}

    async def resolve(self, token):
        return self.tokens.get(token)

    async def verified_emails(self, uids):
        return {uid: self.verified[uid] for uid in uids if uid in self.verified}

    async def mint_device_token(self, uid):
        if self.fail_mint:
            raise IdentityUnavailable
        return f"fake-custom:{uid}"

    def exchange(self, payload):
        return self.credential(payload["custom_token"].removeprefix("fake-custom:"))


@pytest.fixture
def world(monkeypatch):
    if os.getenv("IDENTITY_TEST_DATABASE") != "1":
        pytest.skip("requires a disposable PostgreSQL identity test database")
    monkeypatch.delenv("FIREBASE_AUTH_EMULATOR_HOST", raising=False)
    settings = replace(
        Settings.from_environment(), identity_key="synthetic-identity-test-key-32-or-more"
    )
    assert (settings.database_host, settings.database_name) == (
        "127.0.0.1",
        "aitutor_identity_test",
    )
    clock = FakeClock()
    provider = FakeIdentity(clock)
    runtime = replace(default_runtime(), identity=provider, clock=clock)
    uids = [f"fake-parent-{uuid4()}" for _ in range(2)]
    engine = create_engine(settings.database_url(), hide_parameters=True)
    try:
        with engine.begin() as connection:
            seed_legacy_practice(connection)
            for uid in uids:
                household = uuid4()
                connection.execute(
                    text("INSERT INTO households (id) VALUES (:id)"), {"id": household}
                )
                connection.execute(
                    text(
                        "INSERT INTO parent_memberships (id, household_id, uid) VALUES (:id, :household, :uid)"
                    ),
                    {"id": uuid4(), "household": household, "uid": uid},
                )
    finally:
        engine.dispose()
    with TestClient(
        create_app(settings=settings, runtime=runtime),
        backend_options={"loop_factory": asyncio.SelectorEventLoop},
        client=(str(uuid4()), 50000),
    ) as client:
        yield client, provider, uids
