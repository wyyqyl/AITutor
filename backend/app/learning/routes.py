from datetime import date
from pathlib import Path
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Body, Depends, Query, Request, Response
from fastapi.responses import FileResponse

from app.focus.contracts import Subject
from app.identity.contracts import IdentityProblem
from app.identity.routes import PageSize, Parent, RequestKey, Service, SignedIn, no_store
from app.learning import contracts as dto
from app.learning.assessment import assess
from app.learning.ink_recognition import HANDWRITING_CHECKER, assess_ink
from app.learning.service import LearningService

router = APIRouter(
    prefix="/api/v1",
    tags=["learning"],
    dependencies=[Depends(no_store)],
    responses={status: {"model": IdentityProblem} for status in (401, 403, 404, 409, 422, 503)},
)


def _audio_response(audio: Path | bytes) -> Response:
    headers = {"Cache-Control": "no-store"}
    if isinstance(audio, bytes):
        return Response(audio, media_type="audio/wav", headers=headers)
    return FileResponse(audio, media_type="audio/wav", headers=headers)


def learning_service(identity: Service) -> LearningService:
    return LearningService(identity)


Learning = Annotated[LearningService, Depends(learning_service)]
QuestionNumber = Annotated[int, Query(ge=1)]


@router.get("/subjects", operation_id="listSubjects")
async def subjects(actor: SignedIn, service: Learning) -> list[dto.SubjectView]:
    return await service.subjects()


@router.get("/learning/items", operation_id="listLearningItems")
async def items(
    actor: SignedIn, service: Learning, after: UUID | None = None, limit: PageSize = 50
) -> list[dto.ItemView]:
    return await service.items(actor, after, limit)


@router.post("/children/{child_id}/exercises", operation_id="openLearningExercise")
async def open_exercise(
    child_id: UUID,
    exercise: dto.ExerciseOpen,
    actor: SignedIn,
    service: Learning,
    key: RequestKey,
) -> dto.ExerciseView:
    return await service.open_exercise(
        actor, child_id, exercise.item_version_id, key, exercise.dictation_round
    )


@router.get("/children/{child_id}/math/practice", operation_id="getMathPractice")
async def math_practice(
    child_id: UUID,
    actor: SignedIn,
    service: Learning,
    language: dto.PracticeLanguage = "en",
    position: QuestionNumber | None = None,
) -> dto.MathPracticeView:
    return await service.math_practice(actor, child_id, language, position)


@router.get(
    "/children/{child_id}/practice/{deck}",
    operation_id="getSubjectPractice",
    response_model_exclude_defaults=True,
)
async def subject_practice(
    child_id: UUID,
    deck: dto.SubjectDeck,
    actor: SignedIn,
    service: Learning,
    language: dto.PracticeLanguage = "en",
    position: QuestionNumber | None = None,
) -> dto.SubjectPracticeView:
    return await service.subject_practice(actor, child_id, deck, language, position)


@router.put(
    "/children/{child_id}/practice/dictation/rounds/{number}",
    operation_id="startDictationRound",
    status_code=204,
)
async def start_dictation_round(
    child_id: UUID, number: dto.DictationRound, actor: SignedIn, service: Learning
) -> Response:
    await service.start_dictation_round(actor, child_id, number)
    return Response(status_code=204)


@router.get(
    "/children/{child_id}/exercises/{exercise_id}/audio/{voice}",
    operation_id="getPracticeAudio",
    response_class=FileResponse,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def practice_audio(
    child_id: UUID,
    exercise_id: UUID,
    voice: dto.AudioVoice,
    actor: SignedIn,
    service: Learning,
) -> FileResponse:
    path = await service.practice_audio(actor, child_id, exercise_id, voice)
    return _audio_response(path)


@router.get("/children/{child_id}/exercises/{exercise_id}/solution", operation_id="getMathSolution")
async def solution(
    child_id: UUID,
    exercise_id: UUID,
    actor: SignedIn,
    service: Learning,
    language: dto.PracticeLanguage = "en",
) -> dto.SolutionView:
    return await service.solution(actor, child_id, exercise_id, language)


@router.post("/children/{child_id}/exercises/{exercise_id}/hint", operation_id="getLearningHint")
async def hint(
    child_id: UUID,
    exercise_id: UUID,
    actor: SignedIn,
    service: Learning,
    key: RequestKey,
    language: dto.PracticeLanguage = "en",
    level: Annotated[int, Query(ge=1, le=3)] = 1,
) -> dto.HintView:
    return await service.hint(actor, child_id, exercise_id, language, level)


@router.post(
    "/children/{child_id}/exercises/{exercise_id}/attempts",
    operation_id="submitLearningAttempt",
    status_code=201,
    response_model_exclude_defaults=True,
)
async def submit(
    child_id: UUID,
    exercise_id: UUID,
    answer: dto.AttemptSubmit,
    request: Request,
    background: BackgroundTasks,
    actor: SignedIn,
    service: Learning,
    key: RequestKey,
) -> dto.AttemptView:
    receipt = await service.submit(
        actor, child_id, exercise_id, key, answer.response, answer.response_mode
    )
    model = request.app.state.exercise_assessment_model
    if receipt.checker_version == HANDWRITING_CHECKER and answer.response_mode == "typed":
        args = (
            service.identity,
            request.app.state.ink_recognition_slots,
            actor,
            child_id,
            receipt.id,
        )
        if receipt.attempt_kind == "exam":
            background.add_task(assess_ink, *args)
        elif result := await assess_ink(*args):
            receipt.ai_suggestion, receipt.recognition_text, receipt.recognition_confidence = result
    elif model and receipt.outcome == "unassessed" and answer.response_mode == "typed":
        args = (service.identity, model, actor, child_id, receipt.id)
        if receipt.attempt_kind == "exam":
            background.add_task(assess, *args)
        elif result := await assess(*args):
            receipt.ai_suggestion = result[0]
            receipt.ai_criteria = [dto.RubricFeedback.model_validate(value) for value in result[1]]
    return receipt


@router.put(
    "/children/{child_id}/exercises/{exercise_id}/answer-draft",
    operation_id="saveLearningAnswerDraft",
    status_code=204,
)
async def save_answer_draft(
    child_id: UUID, exercise_id: UUID, answer: dto.AnswerDraft, actor: SignedIn, service: Learning
) -> Response:
    await service.save_answer_draft(actor, child_id, exercise_id, answer.response)
    return Response(status_code=204)


@router.get(
    "/children/{child_id}/attempts",
    operation_id="listLearningAttempts",
    response_model_exclude_defaults=True,
)
async def attempts(
    child_id: UUID,
    actor: SignedIn,
    service: Learning,
    after: UUID | None = None,
    limit: PageSize = 50,
) -> list[dto.AttemptView]:
    return await service.attempts(actor, child_id, after, limit)


@router.get("/children/{child_id}/evidence", operation_id="getParentEvidence")
async def parent_evidence(
    child_id: UUID,
    actor: Parent,
    service: Learning,
    before: UUID | None = None,
    limit: PageSize = 10,
    language: dto.PracticeLanguage = "en",
    group: Annotated[str | None, Query(max_length=100)] = None,
    independent: bool = False,
    period: dto.ReportPeriod | None = None,
    on_date: Annotated[date | None, Query(alias="date")] = None,
    subject: Subject | None = None,
    outcome: dto.Outcome | None = None,
) -> list[dto.EvidenceEntry]:
    return await service.evidence(
        actor,
        child_id,
        before,
        limit,
        language,
        group=group,
        independent=independent,
        period=period,
        on_date=on_date,
        subject=subject,
        outcome=outcome,
    )


@router.get(
    "/children/{child_id}/evidence/{attempt_id}/audio/{voice}",
    operation_id="getParentEvidenceAudio",
    response_class=FileResponse,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def evidence_audio(
    child_id: UUID, attempt_id: UUID, voice: dto.AudioVoice, actor: Parent, service: Learning
) -> FileResponse:
    path = await service.evidence_audio(actor, child_id, attempt_id, voice)
    return _audio_response(path)


@router.get("/children/{child_id}/progress/activity", operation_id="getProgressActivity")
async def progress_activity(
    child_id: UUID,
    actor: SignedIn,
    service: Learning,
    period: dto.ReportPeriod = "today",
    on_date: Annotated[date | None, Query(alias="date")] = None,
) -> dto.ProgressActivity:
    return await service.progress_activity(actor, child_id, period, on_date)


@router.get("/children/{child_id}/reviews/queue", operation_id="getReviewQueue")
async def review_queue(child_id: UUID, actor: SignedIn, service: Learning) -> dto.ReviewQueueView:
    return await service.review_queue(actor, child_id)


@router.get("/children/{child_id}/reviews/questions", operation_id="listDueReviewQuestions")
async def due_review_questions(
    child_id: UUID,
    actor: Parent,
    service: Learning,
    subject: Subject,
    language: dto.PracticeLanguage = "en",
) -> list[dto.ReviewItemView]:
    return await service.due_review_questions(actor, child_id, subject, language)


@router.get(
    "/children/{child_id}/reviews/questions/{item}/audio/{voice}",
    operation_id="getParentDueQuestionAudio",
    response_class=FileResponse,
    responses={200: {"content": {"audio/wav": {"schema": {"type": "string", "format": "binary"}}}}},
)
async def due_review_audio(
    child_id: UUID, item: UUID, voice: dto.AudioVoice, actor: Parent, service: Learning
) -> FileResponse:
    return _audio_response(await service.due_review_audio(actor, child_id, item, voice))


@router.post("/children/{child_id}/reviews/next", operation_id="openDueReview")
async def next_review(
    child_id: UUID,
    actor: SignedIn,
    service: Learning,
    key: RequestKey,
    language: dto.PracticeLanguage = "en",
) -> dto.RecallPracticeView:
    return await service.open_review(actor, child_id, key, language)


@router.post(
    "/attempts/{attempt_id}/corrections",
    operation_id="correctLearningAttempt",
    response_model_exclude_defaults=True,
)
async def correct(
    attempt_id: UUID,
    change: dto.AssessmentChange,
    actor: Parent,
    service: Learning,
    key: RequestKey,
) -> dto.AttemptView:
    return await service.correct(actor, attempt_id, change, key)


@router.post("/children/{child_id}/reviews/open", operation_id="openReviewBatch")
async def open_reviews(
    child_id: UUID, actor: SignedIn, service: Learning, language: dto.PracticeLanguage = "en"
) -> list[dto.RecallPracticeView]:
    return await service.open_reviews(actor, child_id, language)


@router.post("/children/{child_id}/reviews/submit", operation_id="submitReviewBatch")
async def submit_reviews(
    child_id: UUID,
    actor: SignedIn,
    service: Learning,
    key: RequestKey,
    answers: Annotated[list[dto.ReviewAnswer], Body(min_length=1)],
) -> list[dto.AttemptView]:
    return await service.submit_reviews(actor, child_id, key, answers)
