from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from app.focus.contracts import Subject, UsageView
from app.learning.interactive import Interaction

ItemKind = Literal["choice", "number", "short_text"]
Outcome = Literal["correct", "partial", "incorrect", "unassessed"]
AISuggestion = Literal["correct", "partial", "incorrect", "uncertain"]
AttemptKind = Literal["independent", "assisted", "demonstrated", "exam"]
ReviewStatus = Literal["verified", "provisional", "needs_review", "corrected"]


class SubjectView(BaseModel):
    code: str
    name: str


class Choice(BaseModel):
    id: str
    label: str
    group: Literal["target"] | None = Field(default=None, exclude_if=lambda value: value is None)


class ItemSource(BaseModel):
    kind: str
    reference: str


class ItemView(BaseModel):
    id: UUID
    item_id: UUID
    version: int
    kind: ItemKind
    language: str
    subject: Subject
    prompt: str
    choices: list[Choice]
    source: ItemSource


PracticeLanguage = Literal["en", "zh-HK"]
SubjectDeck = Literal["chinese", "dictation", "english", "science"]
AudioVoice = Literal["cmn", "yue", "en", "uk"]
ResponseMode = Literal["typed", "paper", "audio_skip"]
AnswerFormat = Literal[
    "number",
    "fraction",
    "choice",
    "quantity",
    "text",
    "dictation",
    "multiple_choice",
    "matching",
    "ordering",
    "word_bank",
    "fill_blanks",
    "classification",
    "long_answer",
    "graph_plotting",
    "drawing",
    "handwriting",
    "read_aloud",
    "spoken_answer",
]
DictationRound = Annotated[int, Field(ge=1, le=2_147_483_647)]


class MathItemView(ItemView):
    answer_format: Literal["number", "fraction", "choice", "quantity"]
    unit: str | None


class MathPracticeView(BaseModel):
    item: MathItemView | None
    completed: int
    total: int
    position: int | None = None


class SubjectItemView(ItemView):
    answer_format: Literal["choice", "text", "dictation"]
    has_hint: bool
    has_solution: bool
    voices: list[AudioVoice]


class SubjectPracticeView(BaseModel):
    item: SubjectItemView | None
    completed: int
    total: int
    position: int | None = None
    dictation_round: DictationRound | None = None


class SolutionView(BaseModel):
    steps: list[str]


class ExerciseOpen(BaseModel):
    model_config = ConfigDict(extra="forbid")
    item_version_id: UUID
    dictation_round: DictationRound | None = None


class ChoiceFeedback(BaseModel):
    correct_response: str
    explanation: str | None = None


class RubricFeedback(BaseModel):
    criterion: str
    marks: int
    maximum: int
    feedback: str


class PlaybackAnswer(BaseModel):
    response: str
    response_mode: ResponseMode
    attempt_kind: AttemptKind
    outcome: Outcome
    recognition_text: str | None = Field(default=None, exclude_if=lambda value: value is None)
    recognition_confidence: float | None = Field(
        default=None, exclude_if=lambda value: value is None
    )
    earned_marks: float | None = Field(default=None, exclude_if=lambda value: value is None)
    ai_suggestion: AISuggestion | None = Field(default=None, exclude_if=lambda value: value is None)
    ai_criteria: list[RubricFeedback] | None = Field(
        default=None, exclude_if=lambda value: not value
    )
    feedback: ChoiceFeedback | None = Field(default=None, exclude_if=lambda value: value is None)


class ExerciseView(BaseModel):
    id: UUID
    item_version_id: UUID
    assisted: bool
    submitted: bool
    answer: PlaybackAnswer | None = Field(default=None, exclude_if=lambda value: value is None)
    draft_response: str | None = Field(default=None, exclude_if=lambda value: value is None)


class HintView(BaseModel):
    text: str
    has_more: bool = Field(default=False, exclude_if=lambda value: not value)


class AttemptSubmit(BaseModel):
    model_config = ConfigDict(extra="forbid")
    response: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=1000)
    ]
    response_mode: ResponseMode = "typed"


class AnswerDraft(BaseModel):
    model_config = ConfigDict(extra="forbid")
    response: Annotated[str, StringConstraints(strip_whitespace=True, max_length=1000)]


class ReviewAnswer(AttemptSubmit):
    exercise_id: UUID


class AttemptView(BaseModel):
    id: UUID
    exercise_id: UUID
    item_version_id: UUID
    response: str
    response_mode: ResponseMode
    checker_version: str
    attempt_kind: AttemptKind
    fresh: bool
    outcome: Outcome
    review_status: ReviewStatus
    revision: int
    submitted_at: datetime
    recognition_text: str | None = Field(default=None, exclude_if=lambda value: value is None)
    recognition_confidence: float | None = Field(
        default=None, exclude_if=lambda value: value is None
    )
    earned_marks: float | None = Field(default=None, exclude_if=lambda value: value is None)
    dictation_round: DictationRound | None = None
    ai_suggestion: AISuggestion | None = Field(default=None, exclude_if=lambda value: value is None)
    ai_criteria: list[RubricFeedback] | None = Field(
        default=None, exclude_if=lambda value: not value
    )
    feedback: ChoiceFeedback | None = Field(default=None, exclude_if=lambda value: value is None)


class AssessmentChange(BaseModel):
    model_config = ConfigDict(extra="forbid")
    expected_revision: Annotated[int, Field(strict=True, ge=0, le=2_147_483_646)]
    outcome: Outcome
    reason: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=250)]
    earned_marks: Annotated[float, Field(ge=0, le=10, multiple_of=0.01)] | None = None


class ReviewQueueView(BaseModel):
    due_count: int
    next_due_at: datetime | None


class EvidenceEntry(AttemptView):
    task_id: UUID | None = None
    task_title: str | None = None
    task_answers: int = 0
    task_correct: int = 0
    task_wrong: int = 0
    question: str
    answer_format: AnswerFormat
    question_type: str | None = None
    choices: list[Choice]
    unit: str | None
    voices: list[AudioVoice]
    solution_steps: list[str]
    original_outcome: Outcome
    answer_label: str
    subject: str
    source_reference: str
    item_version: int
    correction_reason: str | None
    max_marks: int | None = None
    primary_skill: str | None = None
    review_attempts: int = 0
    last_reviewed_at: datetime | None = None
    next_review_at: datetime | None = None
    interaction: Interaction | None = None
    language: str = "en"


class ReviewItemView(ItemView):
    answer_format: AnswerFormat
    unit: str | None
    voices: list[AudioVoice]
    has_hint: bool
    has_solution: bool
    question_type: str | None = None
    has_explanation: bool = False
    interaction: Interaction | None = None


class RecallPracticeView(BaseModel):
    item: ReviewItemView | None = None
    exercise: ExerciseView | None = None


ReportPeriod = Literal["today", "week", "month"]


class SubjectActivity(BaseModel):
    subject: str
    answers: int
    independent: int
    correct: int


class DailyAccuracy(BaseModel):
    independent: int
    correct: int


class SkillActivity(DailyAccuracy):
    skill_id: UUID
    subject: str
    label: str


class ProgressActivity(BaseModel):
    due_count: int
    due_by_subject: dict[str, int]
    daily_answers: dict[date, int]
    daily_accuracy: dict[date, DailyAccuracy]
    subjects: list[SubjectActivity]
    skills: list[SkillActivity] = Field(default_factory=list)
    usage: UsageView | None = None
