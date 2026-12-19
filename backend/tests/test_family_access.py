from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from uuid import uuid4

from test_identity import create_child, issue, key, redeem

API = "/api/v1"
ACCESS = f"{API}/family/access"
INVITES = f"{API}/family/invitations"
ENTRY = f"{API}/parent-access"
WORKSPACE = f"{API}/workspace"


def invite(client, owner, email, *children):
    answer = client.post(INVITES, headers=owner, json={"email": email, "children": children})
    assert answer.status_code == 201, answer.text
    return answer.json()["token"]


def enter(client, credential, token):
    return client.post(ENTRY, headers=credential, json={"token": token})


def test_invite_matches_verified_email_and_is_single_use(world):
    client, provider, (owner_uid, other_uid) = world
    owner = provider.credential(owner_uid)
    child = create_child(client, owner, "Synthetic child")
    email = "other-parent@example.test"
    applicant_uid = str(uuid4())
    applicant = provider.credential(applicant_uid, email=email)
    assert client.post(ENTRY, headers=applicant).json()["code"] == "PARENT_APPROVAL_REQUIRED"

    original = invite(client, owner, email, child)
    replacement = invite(client, owner, email.upper(), child)
    state = client.get(ACCESS, headers=owner).json()
    assert len(state["invitations"]) == 1
    assert state["invitations"][0]["children"] == [child]
    assert "token" not in state["invitations"][0]
    assert enter(client, applicant, original).json()["code"] == "INVITATION_UNAVAILABLE"
    wrong = provider.credential(str(uuid4()), email="wrong@example.test")
    assert enter(client, wrong, replacement).json()["code"] == "INVITATION_EMAIL_MISMATCH"
    unverified = provider.credential(applicant_uid)
    assert enter(client, unverified, replacement).json()["code"] == "EMAIL_VERIFICATION_REQUIRED"
    already_registered = provider.credential(other_uid, email=email)
    assert enter(client, already_registered, replacement).json()["code"] == "PARENT_ALREADY_MEMBER"
    assert client.get(f"{API}/children/{child}", headers=already_registered).status_code == 404

    pending = state["invitations"][0]["id"]
    assert client.delete(f"{INVITES}/{pending}", headers=already_registered).status_code == 204
    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = list(pool.map(lambda _: enter(client, applicant, replacement), range(2)))
    assert sorted(response.status_code for response in outcomes) == [200, 404]
    assert client.post(ENTRY, headers=applicant).status_code == 200
    assert client.get(ACCESS, headers=owner).json()["invitations"] == []

    expired_email = "expiring@example.test"
    expired = invite(client, owner, expired_email, child)
    provider.clock.instant += timedelta(days=7)
    assert (
        enter(client, provider.credential(str(uuid4()), email=expired_email), expired).json()[
            "code"
        ]
        == "INVITATION_UNAVAILABLE"
    )
    owner = provider.credential(owner_uid)
    cancelled = invite(client, owner, expired_email, child)
    [pending] = client.get(ACCESS, headers=owner).json()["invitations"]
    assert client.delete(f"{INVITES}/{pending['id']}", headers=owner).status_code == 204
    assert (
        enter(client, provider.credential(str(uuid4()), email=expired_email), cancelled).json()[
            "code"
        ]
        == "INVITATION_UNAVAILABLE"
    )


def test_parent_grants_cover_library_child_records_and_shared_devices(world):
    client, provider, (owner_uid, _) = world
    owner = provider.credential(owner_uid)
    first = create_child(client, owner, "Synthetic first")
    second = create_child(client, owner, "Synthetic second")
    first_route, second_route = (f"{API}/children/{child}" for child in (first, second))
    email = "scoped-parent@example.test"
    delegate = provider.credential(str(uuid4()), email=email)
    response = enter(client, delegate, invite(client, owner, email, first))
    assert response.status_code == 200, response.text
    member = f"{API}/family/parents/{response.json()['subject_id']}"
    assert client.get(ACCESS, headers=delegate).json()["code"] == "FAMILY_OWNER_REQUIRED"
    assert not client.get(WORKSPACE, headers=delegate).json()["is_family_owner"]
    assert client.get("/api/v1/parent-access/requests", headers=delegate).status_code == 403
    for path in (f"{API}/children", f"{WORKSPACE}/children"):
        assert [row["id"] for row in client.get(path, headers=delegate).json()] == [first]
    for suffix in ("", "/devices", "/tasks", "/progress/activity", "/evidence"):
        assert client.get(first_route + suffix, headers=delegate).status_code == 200
        assert client.get(second_route + suffix, headers=delegate).status_code == 404
    assert (
        client.post(
            f"{API}/children",
            headers=key(delegate),
            json={
                "alias": "Another child",
                "grade": 3,
            },
        ).status_code
        == 403
    )
    profile = client.get(first_route, headers=delegate).json()
    editable = {
        field: profile[field]
        for field in ("alias", "grade", "avatar", "enabled", "profile_version")
    }
    editable["alias"] = "Updated synthetic child"
    assert client.put(first_route, headers=delegate, json=editable).status_code == 200
    assert client.put(second_route, headers=delegate, json=editable).status_code == 404
    assert client.get(first_route + "/privacy/export", headers=delegate).status_code == 403

    library = f"{API}/tasks"
    exercise = {
        "kind": "practice",
        "subject": "math",
        "title": "Addition recap",
        "questions": [
            {"format": "numeric_answer", "calculation": {"operation": "add", "operands": [4, 6]}}
        ],
    }
    template = client.post(library, headers=key(owner), json=exercise).json()
    task = f"{library}/{template['id']}"

    def assign(path, actor, *children):
        return client.post(
            path + "/assignments",
            headers=actor,
            json={
                "version": template["version"],
                "children": children,
            },
        )

    assigned = assign(task, owner, second).json()[0]
    assert assign(task, delegate, first, second).status_code == 404
    assert assign(task, delegate, first).status_code == 200
    listed = client.get(task + "/assignments", headers=delegate).json()
    assert [record["child_id"] for record in listed] == [first]
    locked_assignment = f"{task}/assignments/{assigned['id']}"
    assert (
        client.put(
            locked_assignment,
            headers=delegate,
            json={
                "child_id": first,
                "due_on": None,
            },
        ).status_code
        == 404
    )
    assert client.delete(locked_assignment, headers=delegate).status_code == 404
    scoped = client.get(library, headers=delegate).json()[0]
    assert not scoped["can_edit"]
    assert scoped["assigned_child_ids"] == [first]
    assert set(client.get(library, headers=owner).json()[0]["assigned_child_ids"]) == {
        first,
        second,
    }
    assert scoped["minimum_grade"] == 1
    assert (
        client.delete(f"{task}/assignments/{listed[0]['id']}", headers=delegate).status_code == 204
    )
    assert client.get(library, headers=delegate).json()[0]["assigned_child_ids"] == []
    assert assign(task, delegate, first).status_code == 200
    assert client.delete(task, headers=delegate).status_code == 403
    own = client.post(library, headers=key(delegate), json=exercise)
    assert own.status_code == 201, own.text
    authored = f"{library}/{own.json()['id']}"
    revise = {**exercise, "title": "Updated recap", "version": own.json()["version"]}
    updated = client.put(authored, headers=delegate, json=revise)
    assert updated.status_code == 200, updated.text
    assert (
        client.post(
            authored + "/assignments",
            headers=owner,
            json={
                "version": updated.json()["version"],
                "children": [second],
            },
        ).status_code
        == 200
    )
    assert client.put(authored, headers=delegate, json=revise).status_code == 403
    assert client.delete(authored, headers=delegate).status_code == 403

    assert (
        client.put(f"{WORKSPACE}/pin", headers=delegate, json={"pin": "582741"}).status_code == 204
    )
    device = client.post(first_route + "/workspace", headers=key(delegate))
    assert device.status_code == 200, device.text
    child = provider.exchange(device.json())
    grant = client.post(f"{WORKSPACE}/unlock", headers=child, json={"pin": "582741"}).json()
    pin_parent = {**child, "X-Workspace-Unlock": grant["token"]}
    assert client.get(first_route, headers=pin_parent).status_code == 200
    assert client.get(second_route, headers=pin_parent).status_code == 404
    assert client.post(second_route + "/workspace", headers=key(child)).status_code == 404
    pairing = issue(client, delegate, first).json()["code"]
    issued = redeem(client, pairing)
    assert issued.status_code == 200, issued.text
    paired = provider.exchange(issued.json())
    assert client.post(second_route + "/workspace", headers=key(paired)).status_code == 404
    pending_pairing = issue(client, delegate, first).json()["code"]

    updated = client.put(member, headers=owner, json={"children": [second]})
    assert updated.status_code == 204, updated.text
    assert client.get(first_route, headers=delegate).status_code == 404
    assert client.get(second_route, headers=delegate).status_code == 200
    assert client.get(f"{API}/me", headers=pin_parent).status_code == 401
    assert client.get(f"{API}/me", headers=paired).status_code == 401
    assert redeem(client, pending_pairing).status_code == 404
    assert client.delete(member, headers=owner).status_code == 204
    assert client.post(ENTRY, headers=delegate).status_code == 401
    assert client.get(second_route, headers=delegate).status_code == 401
    assert len(client.get(task + "/assignments", headers=owner).json()) == 2
    assert client.get(ACCESS, headers=owner).json()["parents"] == []
    assert enter(client, delegate, invite(client, owner, email, first)).status_code == 200
    assert client.get(first_route, headers=delegate).status_code == 200
    assert client.get(f"{API}/me", headers=pin_parent).status_code == 401
