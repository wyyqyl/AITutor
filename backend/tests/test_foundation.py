from dataclasses import replace
from datetime import UTC, datetime
from uuid import UUID

from fastapi.testclient import TestClient

from app.main import create_app
from app.openapi_snapshot import SNAPSHOT, snapshot
from app.runtime import DenyAllIdentity, Runtime
from app.settings import Settings
from app.tutor.gateway import ModelContext, TutorGateway


def test_live_and_ready() -> None:
    async def ready() -> bool:
        return True

    with TestClient(create_app(readiness_check=ready)) as client:
        assert client.get("/api/v1/health/live").json() == {"status": "alive"}
        response = client.get("/api/v1/health/ready")
        assert response.status_code == 200
        assert response.json() == {"status": "ready"}


def test_unready_response_hides_infrastructure_details() -> None:
    async def not_ready() -> bool:
        return False

    with TestClient(create_app(readiness_check=not_ready)) as client:
        assert client.get("/api/v1/health/live").status_code == 200
        response = client.get("/api/v1/health/ready")
        assert response.status_code == 503
        problem = response.json()
        assert problem == {
            "code": "SERVICE_NOT_READY",
            "message": "Service is temporarily unavailable.",
            "request_id": str(UUID(problem["request_id"])),
        }


def test_web_build_can_be_added_after_api_startup(tmp_path) -> None:
    async def ready() -> bool:
        return True

    web = tmp_path / "web"
    settings = replace(Settings.from_environment(), web_root=web)
    with TestClient(create_app(settings=settings, readiness_check=ready)) as client:
        assert client.get("/").status_code == 503
        assert client.post("/").status_code == 405
        assert client.get("/api/v1/health/ready").json() == {"status": "ready"}

        config = web / "assets" / "assets" / "firebase.json"
        config.parent.mkdir(parents=True)
        config.write_text("{}", encoding="utf-8")
        (web / "index.html").write_text("<title>AI Tutor</title>", encoding="utf-8")

        index = client.get("/")
        assert index.status_code == 200 and "AI Tutor" in index.text
        assert index.headers["Cache-Control"] == "no-cache"
        asset = client.get("/assets/assets/firebase.json")
        assert asset.status_code == 200 and asset.headers["Cache-Control"] == "no-cache"


def test_fake_clock_model_and_default_deny_identity(monkeypatch) -> None:
    import asyncio
    import socket

    class FixedClock:
        def now(self) -> datetime:
            return datetime(2026, 11, 24, tzinfo=UTC)

    def forbid_network(*args, **kwargs):
        raise AssertionError("The foundation must not open an outbound connection")

    async def exercise() -> None:
        monkeypatch.setattr(socket, "create_connection", forbid_network)
        runtime = Runtime(FixedClock(), DenyAllIdentity(), TutorGateway())
        assert runtime.clock.now() == datetime(2026, 11, 24, tzinfo=UTC)
        assert await runtime.identity.resolve("fixture-token") is None

        async def authorized():
            return True

        result = await runtime.tutor.propose(
            ModelContext("hint", "addition", "en", "understand", 2, (), ()), authorized
        )
        assert result.decision.action == "hint" and result.fallback
        assert result.model_requests == result.tool_calls == 0

    asyncio.run(exercise())


def test_snapshot_matches_api() -> None:
    assert SNAPSHOT.read_text(encoding="utf-8") == snapshot()
