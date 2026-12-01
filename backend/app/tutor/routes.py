from datetime import datetime
from uuid import UUID, uuid5

from fastapi import APIRouter, Depends, Request

from app.identity.errors import Failure
from app.identity.routes import PageSize, Parent, RequestKey, Service, SignedIn, no_store
from app.tutor import contracts as dto
from app.tutor import conversations
from app.tutor.service import TutorService

router = APIRouter(
    prefix="/api/v1/children/{child_id}/tutor", tags=["tutor"], dependencies=[Depends(no_store)]
)


def _tutor(request: Request, service: Service) -> TutorService:
    runtime = request.app.state.runtime
    return TutorService(service, runtime.tutor, runtime.homework)


@router.post("/lessons", operation_id="startTutorLesson")
async def start(
    child_id: UUID,
    body: dto.StartLesson,
    request: Request,
    actor: SignedIn,
    key: RequestKey,
    service: Service,
) -> dto.LessonView:
    tutor = _tutor(request, service)
    lesson = await tutor.start(actor, child_id, body, key)
    if (
        (body.question is not None or body.start_with_help)
        and lesson.version == 1
        and lesson.focus.session_id is not None
        and "explain" in lesson.actions
    ):
        return await tutor.turn(
            actor,
            child_id,
            lesson.focus.session_id,
            dto.Turn(command="explain", expected_version=1),
            uuid5(key, "first-explanation"),
        )
    return lesson


@router.get("/lessons/active", operation_id="activeTutorLesson")
async def active(
    child_id: UUID, request: Request, actor: SignedIn, service: Service
) -> dto.LessonView | None:
    return await _tutor(request, service).active(actor, child_id)


@router.get("/lessons/{session_id}", operation_id="getTutorLesson")
async def view(
    child_id: UUID, session_id: UUID, request: Request, actor: SignedIn, service: Service
) -> dto.LessonView:
    return await _tutor(request, service).view(actor, child_id, session_id)


@router.post("/lessons/{session_id}/turns", operation_id="submitTutorTurn")
async def turn(
    child_id: UUID,
    session_id: UUID,
    body: dto.Turn,
    request: Request,
    actor: SignedIn,
    key: RequestKey,
    service: Service,
) -> dto.LessonView:
    return await _tutor(request, service).turn(actor, child_id, session_id, body, key)


@router.post("/lessons/{session_id}/recover", operation_id="recoverTutorTurn")
async def recover(
    child_id: UUID, session_id: UUID, request: Request, actor: SignedIn, service: Service
) -> dto.LessonView:
    return await _tutor(request, service).resume_pending(actor, child_id, session_id)


@router.get("/history", operation_id="getTutorHistory")
async def history(
    child_id: UUID, request: Request, actor: Parent, service: Service
) -> list[dto.HistoryEntry]:
    return await _tutor(request, service).history(actor, child_id)


@router.get("/conversations", operation_id="listTutorConversations")
async def list_conversations(
    child_id: UUID,
    request: Request,
    actor: SignedIn,
    service: Service,
    before: datetime | None = None,
    before_id: UUID | None = None,
    limit: PageSize = 20,
) -> list[dto.ConversationSummary]:
    if (before is None) != (before_id is None) or (before and before.utcoffset() is None):
        raise Failure.INVALID_REQUEST.error()
    return await conversations.listing(
        _tutor(request, service), actor, child_id, before, before_id, limit
    )


@router.get("/conversations/{session_id}", operation_id="getTutorConversation")
async def conversation(
    child_id: UUID, session_id: UUID, request: Request, actor: SignedIn, service: Service
) -> dto.Conversation:
    return await conversations.detail(_tutor(request, service), actor, child_id, session_id)


@router.post("/lessons/{session_id}/voice", operation_id="reserveTutorVoice")
async def voice(
    child_id: UUID,
    session_id: UUID,
    request: Request,
    actor: SignedIn,
    service: Service,
    key: RequestKey,
) -> dto.VoiceWindow:
    return await _tutor(request, service).voice_window(actor, child_id, session_id, key)
