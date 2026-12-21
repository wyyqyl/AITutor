import asyncio
from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
from datetime import timedelta
from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text

from app.identity.firebase import FirebaseIdentity, auth
from app.main import create_app
from app.settings import Settings


def test_registration_lookup_only_returns_enabled_verified_adults(monkeypatch):
    provider = object.__new__(FirebaseIdentity)
    provider._app = object()
    uids = ["adult", "disabled", "unverified", "device-child", "missing"]

    def lookup(identifiers, *, app):
        assert app is provider._app
        assert [identifier.uid for identifier in identifiers] == uids
        return SimpleNamespace(
            users=[
                SimpleNamespace(
                    uid=uid,
                    email=f"{uid}@EXAMPLE.test",
                    disabled=uid == "disabled",
                    email_verified=uid != "unverified",
                )
                for uid in uids[:-1]
            ]
        )

    monkeypatch.setattr(auth, "get_users", lookup)
    assert asyncio.run(provider.verified_emails(uids)) == {"adult": "adult@example.test"}


def key(headers=None):
    return {**(headers or {}), "Idempotency-Key": str(uuid4())}


def create_child(client, parent, alias, grade=3, request_headers=None):
    response = client.post(
        "/api/v1/children",
        headers=request_headers or key(parent),
        json={"alias": alias, "grade": grade},
    )
    assert response.status_code == 201, response.text
    return response.json()["id"]


def set_enabled(client, parent, child, enabled):
    path = f"/api/v1/children/{child}"
    saved = client.get(path, headers=parent)
    if saved.status_code != 200:
        return saved
    fields = ("alias", "grade", "avatar", "profile_version")
    return client.put(
        path,
        headers=parent,
        json={**{field: saved.json()[field] for field in fields}, "enabled": enabled},
    )


def issue(client, parent, child, request_headers=None):
    return client.post(f"/api/v1/children/{child}/pairings", headers=request_headers or key(parent))


def redeem(client, code, headers=None):
    return client.post("/api/v1/pairings/redeem", headers=headers or key(), json={"code": code})


def test_two_children_and_two_households_are_scoped(world):
    client, provider, (first, second) = world
    parent, other = provider.credential(first), provider.credential(second)
    assert client.get("/api/v1/me", headers=parent).json()["role"] == "parent"
    assert client.get("/api/v1/me", headers=provider.credential("unapproved")).status_code == 401
    assert (
        client.get(
            "/api/v1/me", headers=provider.credential(first, lifetime=timedelta(0))
        ).status_code
        == 401
    )
    one = create_child(client, parent, "Maple")
    two = create_child(client, parent, "Cedar", grade=5)
    external = create_child(client, other, "Birch")
    devices = []
    for child in (one, two):
        code = issue(client, parent, child).json()["code"]
        result = redeem(client, code)
        assert result.status_code == 200, result.text
        assert result.headers["Cache-Control"] == "no-store"
        assert redeem(client, code).status_code == 404
        devices.append(result.json())
    assert devices[0]["device_id"] != devices[1]["device_id"]
    for child, sibling, device in zip((one, two), (two, one), devices, strict=True):
        auth = provider.exchange(device)
        assert client.get("/api/v1/me", headers=auth).json() == {
            "role": "child",
            "subject_id": device["device_id"],
            "child_id": child,
        }
        assert set(client.get(f"/api/v1/children/{child}", headers=auth).json()) == {
            "id",
            "alias",
            "grade",
            "avatar",
            "enabled",
            "profile_version",
        }
        assert client.get("/api/v1/children", headers=auth).status_code == 403
        assert client.get(f"/api/v1/children/{child}/devices", headers=auth).status_code == 403
        assert issue(client, auth, child).status_code == 403
        assert (
            client.delete(f"/api/v1/devices/{device['device_id']}", headers=key(auth)).status_code
            == 403
        )
        for foreign in (sibling, external):
            assert (
                client.get(f"/api/v1/children/{foreign}?role=parent", headers=auth).status_code
                == 404
            )
    assert {row["id"] for row in client.get("/api/v1/children", headers=parent).json()} == {
        one,
        two,
    }
    assert client.get(f"/api/v1/children/{one}", headers=other).status_code == 404
    assert issue(client, other, one).status_code == 404
    assert set_enabled(client, other, one, False).status_code == 404
    assert (
        client.delete(f"/api/v1/devices/{devices[0]['device_id']}", headers=key(other)).status_code
        == 404
    )


def test_reauth_idempotency_revocation_and_disable(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    stale = provider.credential(uid, age=timedelta(minutes=5))
    create_key = key(parent)
    child = create_child(client, parent, "Willow", request_headers=create_key)
    assert create_child(client, parent, "Willow", request_headers=create_key) == child
    assert (
        client.post(
            "/api/v1/children", headers=create_key, json={"alias": "Pine", "grade": 3}
        ).status_code
        == 409
    )
    issue_key = key(stale)
    code = issue(client, stale, child, issue_key).json()
    assert issue(client, parent, child, issue_key).json() == code
    recovery = key()
    assert len(code["code"]) == 8 and code["code"].isdigit()
    for invalid in ("1234567", "123456789", "1234567x", "x" * 43, 12345678):
        assert redeem(client, invalid).status_code == 422
    paired = redeem(client, code["code"], recovery).json()
    assert redeem(client, code["code"], recovery).json() == paired
    auth = provider.exchange(paired)
    target = f"/api/v1/devices/{paired['device_id']}"
    assert client.delete(target, headers=key(stale)).status_code == 204
    assert client.delete(target, headers=key(parent)).status_code == 204
    assert client.delete(target, headers=key(parent)).status_code == 204
    assert client.get("/api/v1/me", headers=auth).status_code == 401
    assert redeem(client, code["code"], recovery).status_code == 404
    again = redeem(client, issue(client, parent, child).json()["code"]).json()
    pending = issue(client, parent, child).json()["code"]
    assert set_enabled(client, parent, child, False).json()["enabled"] is False
    assert client.get("/api/v1/me", headers=provider.exchange(again)).status_code == 401
    assert issue(client, parent, child).json()["code"] == "CHILD_DISABLED"
    assert set_enabled(client, parent, child, True).status_code == 200
    assert client.get("/api/v1/me", headers=provider.exchange(again)).status_code == 200
    assert redeem(client, pending).status_code == 404


def test_concurrent_redemption_expiry_and_rate_limit(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    child = create_child(client, parent, "Ash")
    code = issue(client, parent, child).json()["code"]

    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = list(pool.map(lambda _: redeem(client, code), range(2)))
    assert sorted(r.status_code for r in outcomes) == [200, 404]
    assert len(client.get(f"/api/v1/children/{child}/devices", headers=parent).json()) == 1
    expired = issue(client, parent, child).json()["code"]
    provider.clock.instant += timedelta(minutes=5)
    assert redeem(client, expired).status_code == 404
    secret = "do-not-echo-test-input"
    bad = redeem(client, secret)
    assert bad.status_code == 422 and secret not in bad.text
    for _ in range(5):
        assert redeem(client, expired).status_code == 404
    limited = redeem(client, expired, {**key(), "X-Forwarded-For": "1.2.3.4"})
    assert limited.status_code == 429 and limited.headers["Retry-After"] == "60"


def test_global_pairing_limit_across_clients(world, monkeypatch):
    client, provider, _ = world
    monkeypatch.setattr("app.identity.service.MAX_GLOBAL_ATTEMPTS", 2)
    provider.clock.instant += timedelta(days=33)
    service = client.app.state.identity_service
    client.portal.call(service.admit_pairing_attempt, "first")
    client.portal.call(service.admit_pairing_attempt, "second")
    assert redeem(client, "12345678").status_code == 429


def test_legacy_device_migrates_once_and_keeps_its_access(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    child = create_child(client, parent, "Synthetic migration")
    device = uuid4()
    legacy_uid = f"device-{device.hex}"
    legacy = provider.credential(legacy_uid)
    engine = create_engine(Settings.from_environment().database_url(), hide_parameters=True)
    try:
        with engine.begin() as db:
            db.execute(
                text("""
                INSERT INTO devices (id, household_id, child_id, uid, created_at)
                SELECT :id, household_id, id, :uid, :now FROM children WHERE id=:child
            """),
                dict(id=device, uid=legacy_uid, now=provider.clock.now(), child=child),
            )
    finally:
        engine.dispose()
    path = "/api/v1/device-session"
    assert client.post(path, headers=parent).status_code == 403
    session = client.post(path, headers=legacy).json()
    assert session["device_id"] == str(device)
    assert client.post(path, headers=legacy).json() == session
    local = provider.exchange(session)
    assert client.get("/api/v1/me", headers=local).json()["child_id"] == child
    assert client.get("/api/v1/me", headers=legacy).status_code == 401
    assert client.post(path, headers=legacy).status_code == 401
    assert client.post(path, headers=local).status_code == 403
    assert client.post("/api/v1/parent-access", headers=local).status_code == 401
    provider.clock.instant += timedelta(days=300)
    assert client.get("/api/v1/me", headers=local).status_code == 200
    provider.clock.instant += timedelta(days=366)
    assert client.get("/api/v1/me", headers=local).status_code == 401


def test_browser_pairing_requires_cookie_and_marker_and_logout_ends_session(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    child = create_child(client, parent, "Synthetic web")
    first = issue(client, parent, child).json()["code"]
    code = issue(client, parent, child).json()["code"]
    assert redeem(client, first).status_code == 404
    request = {**key(), "X-Device-Web": "1"}
    response = redeem(client, code, request)
    cookie = response.headers["set-cookie"].lower()
    assert "httponly" in cookie and "samesite=strict" in cookie and "ds_" not in response.text
    session = response.json()
    marker = provider.exchange(session)
    path = "/api/v1/me"
    assert client.get(path).status_code == 401
    assert client.get(path, headers=marker).json()["child_id"] == child
    secret = client.cookies[session["device_token"]]
    client.cookies.clear()
    assert client.get(path, headers=marker).status_code == 401
    native = {"Authorization": f"Bearer {secret}"}
    assert client.delete("/api/v1/device-session", headers=native).status_code == 204
    assert client.get(path, headers=native).status_code == 401
    assert redeem(client, code, request).status_code == 404


def test_pairing_collision_and_leading_zero(world, monkeypatch):
    client, provider, uids = world
    parents = [provider.credential(uid) for uid in uids]
    service = client.app.state.identity_service
    # Isolate the forced all-zero code from previous runs on the same database.
    monkeypatch.setattr(service, "_key", uuid4().hex.encode())
    digest = service._digest

    def collide(purpose, *parts):
        if purpose == "pairing" and parts[-1] == "0":
            return bytes(32)
        return digest(purpose, *parts)

    monkeypatch.setattr(service, "_digest", collide)
    children = [create_child(client, p, "Synthetic code") for p in parents]
    keys = [key(p) for p in parents]
    codes = [
        issue(client, p, c, k).json()["code"]
        for p, c, k in zip(parents, children, keys, strict=True)
    ]
    assert codes[0] == "00000000" and codes[1] != codes[0]
    assert issue(client, parents[1], children[1], keys[1]).json()["code"] == codes[1]
    for child, code in zip(children, codes, strict=True):
        auth = provider.exchange(redeem(client, code).json())
        assert client.get("/api/v1/me", headers=auth).json()["child_id"] == child


def test_disallowed_emulator_cannot_start(monkeypatch):
    monkeypatch.setenv("FIREBASE_AUTH_EMULATOR_HOST", "127.0.0.1:19099")
    settings = replace(
        Settings.from_environment(),
        database_host="127.0.0.1",
        database_name="aitutor_identity_test",
        identity_mode="firebase",
        identity_key="synthetic-identity-test-key-32-or-more",
    )
    for mode in ("firebase", "disabled", "emulator"):
        with (
            pytest.raises(RuntimeError, match="Remove FIREBASE_AUTH_EMULATOR_HOST"),
            TestClient(create_app(settings=replace(settings, identity_mode=mode))),
        ):
            pass


def test_default_identity_is_closed(monkeypatch):
    monkeypatch.delenv("FIREBASE_AUTH_EMULATOR_HOST", raising=False)
    settings = replace(
        Settings.from_environment(), identity_mode="disabled", identity_key="unused-key"
    )
    with TestClient(create_app(settings=settings)) as client:
        assert (
            client.get("/api/v1/me", headers={"Authorization": "Bearer arbitrary"}).status_code
            == 503
        )
        assert redeem(client, "01234567").status_code == 503
