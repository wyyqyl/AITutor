from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, Request

from app.identity.contracts import IdentityProblem
from app.identity.routes import Service, SignedIn, no_store
from app.learning.assessment import assess
from app.learning.ink_recognition import HANDWRITING_CHECKER, assess_ink
from app.practice_sets import contracts as dto
from app.practice_sets.service import PracticeSets

router = APIRouter(
    prefix="/api/v1/children/{child}/practice-sets",
    tags=["practice sets"],
    dependencies=[Depends(no_store)],
    responses={
        status: {"model": IdentityProblem} for status in (401, 403, 404, 409, 422, 429, 503)
    },
)


def sets(identity: Service) -> PracticeSets:
    return PracticeSets(identity)


Sets = Annotated[PracticeSets, Depends(sets)]


@router.post("/{practice}/next", operation_id="openAssignedPractice")
async def next_question(
    child: UUID,
    practice: UUID,
    actor: SignedIn,
    service: Sets,
    body: dto.PlaySet,
    request: Request,
    background: BackgroundTasks,
) -> dto.AssignedPractice:
    return await _play(child, practice, actor, service, body, request, background)


@router.post("/{practice}/exam", operation_id="updateAssignedExam")
async def exam_action(
    child: UUID,
    practice: UUID,
    actor: SignedIn,
    service: Sets,
    body: dto.ExamAction,
    request: Request,
    background: BackgroundTasks,
) -> dto.AssignedPractice:
    return await _play(child, practice, actor, service, body, request, background, action=body)


async def _play(child, practice, actor, service, body, request, background, *, action=None):
    attempts = []
    result = await service.next(
        actor, child, practice, body.version, body.position, action=action, assessments=attempts
    )
    model = request.app.state.exercise_assessment_model
    for attempt, checker in attempts:
        if checker == HANDWRITING_CHECKER:
            background.add_task(
                assess_ink,
                service.identity,
                request.app.state.ink_recognition_slots,
                actor,
                child,
                attempt,
            )
        elif model:
            background.add_task(assess, service.identity, model, actor, child, attempt)
    return result
