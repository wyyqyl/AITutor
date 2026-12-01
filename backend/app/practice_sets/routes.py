from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends

from app.identity.contracts import IdentityProblem
from app.identity.routes import Service, SignedIn, no_store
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
) -> dto.AssignedPractice:
    return await service.next(actor, child, practice, body.version, body.position)


@router.post("/{practice}/exam", operation_id="updateAssignedExam")
async def exam_action(
    child: UUID, practice: UUID, actor: SignedIn, service: Sets, body: dto.ExamAction
) -> dto.AssignedPractice:
    return await service.next(actor, child, practice, body.version, body.position, action=body)
