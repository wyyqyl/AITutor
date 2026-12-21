from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from uuid import uuid4

from sqlalchemy import create_engine, text
from test_family_access import enter, invite
from test_identity import create_child, issue, key, redeem

from app.settings import Settings

PARENT_ACCESS = "/api/v1/parent-access"
WORKSPACE = "/api/v1/workspace"


def test_administrator_approves_verified_registrations(world):
    client, provider, (owner_uid, other_uid) = world
    engine = create_engine(Settings.from_environment().database_url(), hide_parameters=True)
    assert engine.url.database == "aitutor_identity_test"
    with engine.begin() as connection:
        connection.execute(
            text("UPDATE parent_memberships SET is_admin = true WHERE uid = :uid"),
            {"uid": owner_uid},
        )
    applicant_uid = f"synthetic-applicant-{uuid4()}"
    email = f"{applicant_uid}@example.test"
    applicant = provider.credential(applicant_uid, email=email)
    owner = provider.credential(owner_uid, email="operator@example.test")
    try:
        unverified = provider.credential(applicant_uid)
        refused = client.post(PARENT_ACCESS, headers=unverified)
        assert refused.json()["code"] == "EMAIL_VERIFICATION_REQUIRED"
        signup = provider.credential(applicant_uid, unverified=email)
        requests = f"{PARENT_ACCESS}/requests"
        provider.verified.pop(applicant_uid)
        for _ in range(2):
            assert client.post(requests, headers=signup).status_code == 204
        assert not any(r["email"] == email for r in client.get(requests, headers=owner).json())
        provider.verified[applicant_uid] = email
        assert client.get("/api/v1/me", headers=applicant).status_code == 401
        assert client.get(f"{PARENT_ACCESS}/requests", headers=applicant).status_code == 401
        assert (
            client.get(WORKSPACE, headers=provider.credential(other_uid)).json()["can_approve"]
            is False
        )

        with ThreadPoolExecutor(max_workers=2) as pool:
            responses = list(
                pool.map(lambda _: client.post(PARENT_ACCESS, headers=owner), range(2))
            )
        assert all(response.status_code == 200 for response in responses)
        assert len({response.json()["subject_id"] for response in responses}) == 1
        assert client.get(WORKSPACE, headers=owner).json()["can_approve"] is True
        pending = client.get(f"{PARENT_ACCESS}/requests", headers=owner).json()
        [request] = [record for record in pending if record["email"] == email]
        approval = f"{PARENT_ACCESS}/requests/{request['id']}/approve"
        provider.verified[applicant_uid] = "changed@example.test"
        assert client.post(approval, headers=owner).status_code == 404
        provider.verified[applicant_uid] = email
        stale = provider.credential(owner_uid, age=timedelta(minutes=6))
        assert (
            client.post(approval, headers=provider.credential(other_uid)).json()["code"]
            == "ADMIN_REQUIRED"
        )
        owned = create_child(client, owner, "Synthetic enrollment scope")
        assert (
            client.put(f"{WORKSPACE}/pin", headers=owner, json={"pin": "582741"}).status_code == 204
        )
        device = client.post(f"/api/v1/children/{owned}/workspace", headers=key(owner)).json()
        child = provider.exchange(device)
        grant = client.post(f"{WORKSPACE}/unlock", headers=child, json={"pin": "582741"}).json()
        pin_admin = {**child, "X-Workspace-Unlock": grant["token"]}
        assert client.get(WORKSPACE, headers=pin_admin).json()["can_approve"] is True
        assert any(
            item["id"] == request["id"]
            for item in client.get(f"{PARENT_ACCESS}/requests", headers=pin_admin).json()
        )
        for admin in (stale, pin_admin):
            assert client.post(approval, headers=admin).status_code == 204
        assert client.get(WORKSPACE, headers=applicant).status_code == 401
        assert client.post(PARENT_ACCESS, headers=applicant).status_code == 200
        assert client.get(WORKSPACE, headers=applicant).json()["can_approve"] is False
        assert client.get(f"/api/v1/children/{owned}", headers=applicant).status_code == 404
        assert all(
            item["id"] != request["id"]
            for item in client.get(f"{PARENT_ACCESS}/requests", headers=owner).json()
        )

        link = invite(client, owner, email, owned)
        assert enter(client, applicant, link).status_code == 200
        assert client.get(WORKSPACE, headers=applicant).json()["is_family_owner"] is False
        assert client.get(f"/api/v1/children/{owned}", headers=applicant).status_code == 200
        assert enter(client, applicant, link).status_code == 404

        # A family with a child must stay intact even if it originated from an approval.
        second_email = f"{uuid4()}@example.test"
        second = provider.credential(str(uuid4()), email=second_email)
        assert client.post(requests, headers=second).status_code == 204
        pending = client.get(requests, headers=owner).json()
        [item] = [r for r in pending if r["email"] == second_email]
        assert client.post(f"{requests}/{item['id']}/approve", headers=owner).status_code == 204
        assert client.post(PARENT_ACCESS, headers=second).status_code == 200
        own_child = create_child(client, second, "Synthetic retained child")
        link = invite(client, owner, second_email, owned)
        assert enter(client, second, link).json()["code"] == "PARENT_ALREADY_MEMBER"
        assert client.get(f"/api/v1/children/{own_child}", headers=second).status_code == 200
        assert client.get(f"/api/v1/children/{owned}", headers=second).status_code == 404
    finally:
        with engine.begin() as connection:
            connection.execute(
                text("UPDATE parent_memberships SET is_admin = false WHERE uid = :uid"),
                {"uid": owner_uid},
            )
        engine.dispose()


def test_browser_reload_rechecks_the_original_workspace_grant(world):
    client, provider, (uid, _) = world
    parent = provider.credential(uid)
    pin = {"pin": "582741"}
    assert client.put(f"{WORKSPACE}/pin", headers=parent, json=pin).status_code == 204
    child = create_child(client, parent, "Synthetic shared child")
    path = f"/api/v1/children/{child}/workspace"
    opened = client.post(path, headers=key(parent)).json()
    shared = provider.exchange(opened)
    other = provider.exchange(client.post(path, headers=key(parent)).json())
    unlock = f"{WORKSPACE}/unlock"
    tab = {**shared, "X-Workspace-Session": str(uuid4())}
    assert client.get(unlock, headers=tab).status_code == 403
    issued = client.post(unlock, headers=tab, json=pin)
    cookie = issued.headers["set-cookie"].lower()
    assert "httponly" in cookie and "samesite=strict" in cookie and f"path={unlock}" in cookie
    assert client.get("/api/v1/me", headers=shared).json()["role"] == "child"
    for invalid in (shared, {**tab, "X-Workspace-Session": str(uuid4())}, {**tab, **other}):
        assert client.get(unlock, headers=invalid).json()["code"] == "WORKSPACE_LOCKED"
    provider.clock.instant += timedelta(days=120)
    assert client.get(unlock, headers=tab).status_code == 401
    shared = provider.exchange(opened)
    tab.update(shared)
    resumed = client.get(unlock, headers=tab)
    assert resumed.status_code == 200 and resumed.json() == issued.json()
    assert "set-cookie" not in resumed.headers and resumed.headers["cache-control"] == "no-store"
    assert (
        client.delete(
            unlock, headers={**shared, "X-Workspace-Unlock": resumed.json()["token"]}
        ).status_code
        == 204
    )
    assert client.get(unlock, headers=tab).status_code == 403
    assert client.post(unlock, headers=tab, json=pin).status_code == 200
    assert (
        client.put(
            f"{WORKSPACE}/pin",
            headers=provider.credential(uid, age=timedelta(days=120)),
            json={"pin": "734825"},
        ).status_code
        == 204
    )
    assert client.get(unlock, headers=tab).status_code == 403


def test_pin_keeps_current_device_and_revokes_other_grants(world):
    client, provider, (uid, foreign_uid) = world
    parent = provider.credential(uid)
    stale_parent = provider.credential(uid, age=timedelta(minutes=6))
    foreign = provider.credential(foreign_uid)
    child = create_child(client, parent, "Synthetic shared child")
    second = create_child(client, parent, "Synthetic sibling")
    path = f"/api/v1/children/{child}/workspace"
    first_key = key(stale_parent)
    assert client.post(path, headers=key(foreign)).status_code == 404
    assert (
        client.put(f"{WORKSPACE}/pin", headers=stale_parent, json={"pin": "582741"}).status_code
        == 204
    )
    opened = client.post(path, headers=first_key).json()
    assert client.post(path, headers=first_key).json()["device_id"] == opened["device_id"]
    shared = provider.exchange(opened)
    sibling = provider.exchange(
        client.post(f"/api/v1/children/{second}/workspace", headers=key(parent)).json()
    )
    standalone = provider.exchange(
        redeem(client, issue(client, parent, child).json()["code"]).json()
    )
    assert client.get(WORKSPACE, headers=shared).json()["can_unlock"] is True
    assert client.get(WORKSPACE, headers=standalone).json()["can_unlock"] is False
    assert client.get("/api/v1/children", headers=shared).status_code == 403
    assert client.post(path, headers=key(shared)).status_code == 200
    assert (
        client.post(f"{WORKSPACE}/unlock", headers=standalone, json={"pin": "582741"}).status_code
        == 403
    )
    assert client.put(f"{WORKSPACE}/pin", headers=shared, json={"pin": "582741"}).status_code == 403

    for _ in range(5):
        assert (
            client.post(f"{WORKSPACE}/unlock", headers=shared, json={"pin": "000000"}).json()[
                "code"
            ]
            == "INCORRECT_PIN"
        )
    assert (
        client.post(f"{WORKSPACE}/unlock", headers=sibling, json={"pin": "582741"}).status_code
        == 429
    )
    provider.clock.instant += timedelta(seconds=5)

    def unlock():
        result = client.post(f"{WORKSPACE}/unlock", headers=shared, json={"pin": "582741"})
        assert result.status_code == 200
        return {**shared, "X-Workspace-Unlock": result.json()["token"]}

    parent_on_shared = unlock()
    assert client.get("/api/v1/me", headers=parent_on_shared).json()["role"] == "parent"
    assert client.get("/api/v1/children", headers=parent_on_shared).status_code == 200
    assert client.get(f"{PARENT_ACCESS}/requests", headers=parent_on_shared).status_code == 403
    assert issue(client, parent_on_shared, child).status_code == 201
    for wrong in (sibling, standalone):
        assert (
            client.get("/api/v1/me", headers={**parent_on_shared, **wrong}).json()["code"]
            == "WORKSPACE_LOCKED"
        )
    provider.clock.instant += timedelta(minutes=5)
    assert client.get("/api/v1/children", headers=parent_on_shared).status_code == 200
    assert issue(client, parent_on_shared, child).status_code == 201
    override = client.post(
        f"/api/v1/children/{child}/overrides",
        headers=key(parent_on_shared),
        json={"session_id": str(uuid4()), "duration_minutes": 1},
    )
    assert override.json()["code"] == "REAUTH_REQUIRED"
    assert client.delete(f"{WORKSPACE}/unlock", headers=parent_on_shared).status_code == 204
    assert client.get("/api/v1/me", headers=parent_on_shared).json()["code"] == "WORKSPACE_LOCKED"
    assert client.get("/api/v1/me", headers=shared).json()["role"] == "child"

    old_unlock = unlock()
    other = client.post(f"{WORKSPACE}/unlock", headers=sibling, json={"pin": "582741"}).json()
    sibling_grant = {**sibling, "X-Workspace-Unlock": other["token"]}
    provider.clock.instant += timedelta(minutes=30)
    assert (
        client.put(f"{WORKSPACE}/pin", headers=old_unlock, json={"pin": "734825"}).status_code
        == 204
    )
    assert client.get("/api/v1/me", headers=old_unlock).json()["role"] == "parent"
    assert client.get("/api/v1/me", headers=sibling_grant).json()["code"] == "WORKSPACE_LOCKED"
    assert (
        client.post(f"{WORKSPACE}/unlock", headers=shared, json={"pin": "582741"}).json()["code"]
        == "INCORRECT_PIN"
    )
    result = client.post(f"{WORKSPACE}/unlock", headers=shared, json={"pin": "734825"})
    token = result.json()["token"]
    assert client.get("/api/v1/me", headers=old_unlock).json()["code"] == "WORKSPACE_LOCKED"
    assert (
        client.delete(
            f"/api/v1/devices/{opened['device_id']}",
            headers=key({**shared, "X-Workspace-Unlock": token}),
        ).status_code
        == 204
    )
    assert (
        client.get("/api/v1/me", headers={**shared, "X-Workspace-Unlock": token}).status_code == 401
    )


def test_children_switch_directly_within_household_without_parent_access(world):
    client, provider, (uid, other_uid) = world
    parent = provider.credential(uid)
    first = create_child(client, parent, "Synthetic first switcher")
    second = create_child(client, parent, "Synthetic second switcher")
    disabled = create_child(client, parent, "Synthetic disabled switcher")
    foreign = create_child(client, provider.credential(other_uid), "Synthetic foreign switcher")
    profile = client.get(f"/api/v1/children/{disabled}", headers=parent).json()
    profile.pop("id")
    assert (
        client.put(
            f"/api/v1/children/{disabled}", headers=parent, json={**profile, "enabled": False}
        ).status_code
        == 200
    )
    first_path, second_path = [f"/api/v1/children/{child}/workspace" for child in (first, second)]
    first_key, second_key = key(parent), key(parent)
    original_first = client.post(first_path, headers=first_key).json()
    original_second = client.post(second_path, headers=second_key).json()
    child_auth = provider.exchange(original_first)
    listing = client.get(WORKSPACE + "/children", headers=child_auth)
    assert listing.status_code == 200 and listing.headers["cache-control"] == "no-store"
    assert {item["id"] for item in listing.json()} == {first, second}
    assert client.get("/api/v1/children", headers=child_auth).status_code == 403
    assert client.get(f"/api/v1/children/{second}", headers=child_auth).status_code == 404
    for _ in range(3):
        switched = client.post(
            second_path, headers={**child_auth, "Idempotency-Key": second_key["Idempotency-Key"]}
        )
        assert switched.status_code == 200, switched.text
        assert switched.json()["device_id"] == original_second["device_id"]
        sibling = provider.exchange(switched.json())
        assert client.get("/api/v1/me", headers=sibling).json()["role"] == "child"
        assert client.get("/api/v1/children", headers=sibling).status_code == 403
        back = client.post(
            first_path, headers={**sibling, "Idempotency-Key": first_key["Idempotency-Key"]}
        )
        assert back.json()["device_id"] == original_first["device_id"]
    assert len(client.get(f"/api/v1/children/{first}/devices", headers=parent).json()) == 1
    assert len(client.get(f"/api/v1/children/{second}/devices", headers=parent).json()) == 1
    assert (
        client.post(f"/api/v1/children/{foreign}/workspace", headers=key(child_auth)).status_code
        == 404
    )
    assert (
        client.post(f"/api/v1/children/{disabled}/workspace", headers=key(child_auth)).json()[
            "code"
        ]
        == "CHILD_DISABLED"
    )
    paired = provider.exchange(redeem(client, issue(client, parent, first).json()["code"]).json())
    standalone_key = key(paired)
    standalone = client.post(second_path, headers=standalone_key)
    assert standalone.status_code == 200, standalone.text
    standalone_auth = provider.exchange(standalone.json())
    assert client.get(WORKSPACE, headers=standalone_auth).json()["can_unlock"] is False
    assert (
        client.post(
            WORKSPACE + "/unlock", headers=standalone_auth, json={"pin": "582741"}
        ).status_code
        == 403
    )
    assert (
        client.post(second_path, headers=standalone_key).json()["device_id"]
        == standalone.json()["device_id"]
    )
    assert (
        client.delete(
            f"/api/v1/devices/{standalone.json()['device_id']}", headers=key(parent)
        ).status_code
        == 204
    )
    assert client.get(WORKSPACE + "/children", headers=standalone_auth).status_code == 401
    assert (
        client.post(second_path, headers=standalone_key).json()["code"]
        == "WORKSPACE_DEVICE_REVOKED"
    )
