import asyncio
from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager
from dataclasses import replace
from pathlib import Path
from typing import Literal
from uuid import uuid4

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, PlainTextResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from starlette.responses import Response
from starlette.types import Scope

from app.database import migration_head, open_engine, schema_ready
from app.focus.routes import router as focus_router
from app.identity.contracts import IdentityProblem
from app.identity.errors import Failure, IdentityError
from app.identity.firebase import FirebaseIdentity, validate_identity_settings
from app.identity.routes import router as identity_router
from app.identity.service import IdentityService
from app.identity.workspaces import PIN_RETRY_SECONDS
from app.learning.assessment import AssessmentModel
from app.learning.routes import router as learning_router
from app.materials.routes import homework_router
from app.materials.routes import router as material_router
from app.practice_sets.provider import GatewayDraftProvider, configured_route
from app.practice_sets.routes import router as practice_sets_router
from app.privacy.routes import router as privacy_router
from app.runtime import IdentityUnavailable, Runtime, default_runtime
from app.settings import Settings
from app.speech import AzureSpeech
from app.tasks.routes import router as tasks_router
from app.tutor.homework import configured_homework
from app.tutor.routes import router as tutor_router

ReadinessCheck = Callable[[], Awaitable[bool]]


class LiveStatus(BaseModel):
    status: Literal["alive"]


class ReadyStatus(BaseModel):
    status: Literal["ready"]


class Problem(BaseModel):
    code: Literal["SERVICE_NOT_READY"]
    message: str
    request_id: str


class FlutterWeb(StaticFiles):
    def __init__(self, directory: Path) -> None:
        super().__init__(directory=directory, html=True, check_dir=False)
        self.index = directory / "index.html"

    async def check_config(self) -> None:
        # Flutter can publish the web directory after the API has started.
        pass

    async def get_response(self, path: str, scope: Scope) -> Response:
        if (
            path == "."
            and scope["method"] in {"GET", "HEAD"}
            and not await asyncio.to_thread(self.index.is_file)
        ):
            return PlainTextResponse("Build the website with flutter build web from app/.", 503)
        response = await super().get_response(path, scope)
        response.headers["Cache-Control"] = "no-cache"
        return response


def create_app(
    *,
    settings: Settings | None = None,
    runtime: Runtime | None = None,
    readiness_check: ReadinessCheck | None = None,
) -> FastAPI:
    configuration = settings or Settings.from_environment()

    @asynccontextmanager
    async def lifespan(application: FastAPI) -> AsyncIterator[None]:
        validate_identity_settings(configuration)
        application.state.runtime = runtime or replace(
            default_runtime(), homework=configured_homework()
        )
        application.state.identity_service = None
        application.state.material_root = configuration.material_root
        application.state.material_uploads = asyncio.Semaphore(2)
        application.state.privacy_maintenance = configuration.privacy_maintenance
        application.state.exercise_push = configuration.exercise_push
        route = configured_route() if runtime is None else None
        application.state.practice_draft_provider = GatewayDraftProvider(route) if route else None
        application.state.exercise_assessment_model = AssessmentModel(route) if route else None
        application.state.review_speech = AzureSpeech.configured() if runtime is None else None
        application.state.review_speech_slots = asyncio.Semaphore(2)
        application.state.practice_draft_slots = asyncio.Semaphore(2)
        application.state.ink_recognition_slots = asyncio.Semaphore(1)
        if readiness_check is not None:
            application.state.readiness = readiness_check
            yield
            return

        head = migration_head()
        engine = open_engine(configuration)

        async def check_database() -> bool:
            return await schema_ready(engine, head)

        application.state.readiness = check_database
        firebase = None
        try:
            if configuration.identity_mode == "firebase" and runtime is None:
                firebase = FirebaseIdentity(configuration)
                application.state.runtime = replace(application.state.runtime, identity=firebase)
            if firebase is not None or (runtime is not None and configuration.identity_key):
                active = application.state.runtime
                application.state.identity_service = IdentityService(
                    engine,
                    active.identity,
                    active.clock,
                    configuration.identity_key,
                )
            yield
        finally:
            if firebase is not None:
                firebase.close()
            await engine.dispose()

    application = FastAPI(title="Personal Learning Companion", version="0.1.0", lifespan=lifespan)

    def identity_problem(failure: Failure, *, request_id: str | None = None) -> JSONResponse:
        status, message = failure.value
        headers = {"Cache-Control": "no-store"}
        if status == 401:
            headers["WWW-Authenticate"] = "Bearer"
        if status == 429:
            headers["Retry-After"] = (
                str(PIN_RETRY_SECONDS) if failure == Failure.PIN_RATE_LIMIT else "60"
            )
        problem = IdentityProblem(
            code=failure.name, message=message, request_id=request_id or str(uuid4())
        )
        return JSONResponse(problem.model_dump(), headers=headers, status_code=status)

    @application.exception_handler(IdentityError)
    async def identity_error(request: Request, error: IdentityError) -> JSONResponse:
        return identity_problem(
            error.failure, request_id=getattr(request.state, "exercise_draft_id", None)
        )

    @application.exception_handler(IdentityUnavailable)
    async def identity_unavailable(request: Request, error: IdentityUnavailable) -> JSONResponse:
        return identity_problem(Failure.IDENTITY_UNAVAILABLE)

    @application.exception_handler(RequestValidationError)
    async def invalid_request(request: Request, error: RequestValidationError) -> JSONResponse:
        return identity_problem(Failure.INVALID_REQUEST)

    application.include_router(identity_router)
    application.include_router(learning_router)
    application.include_router(focus_router)
    application.include_router(material_router)
    application.include_router(homework_router)
    application.include_router(tutor_router)
    application.include_router(tasks_router)
    application.include_router(practice_sets_router)
    application.include_router(privacy_router)

    @application.get("/api/v1/health/live", operation_id="healthLive", tags=["health"])
    async def live() -> LiveStatus:
        return LiveStatus(status="alive")

    @application.get(
        "/api/v1/health/ready",
        operation_id="healthReady",
        tags=["health"],
        response_model=ReadyStatus,
        responses={503: {"model": Problem}},
    )
    async def ready(request: Request) -> ReadyStatus | JSONResponse:
        if await request.app.state.readiness():
            return ReadyStatus(status="ready")
        problem = Problem(
            code="SERVICE_NOT_READY",
            message="Service is temporarily unavailable.",
            request_id=str(uuid4()),
        )
        return JSONResponse(problem.model_dump(), status_code=503)

    if configuration.web_root is not None:
        application.mount("/", FlutterWeb(configuration.web_root), name="web")

    return application


app = create_app()
