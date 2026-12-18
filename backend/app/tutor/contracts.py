from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

from app.focus.contracts import FocusView, Subject
from app.focus.support import Locale
from app.learning.contracts import AnswerFormat, Choice, Outcome
from app.materials.contracts import Source

Mode = Literal["homework", "practice", "explore", "exam"]
Topic = Literal["addition", "fractions"]
Command = Literal["answer", "hint", "explain", "next", "ask", "example", "solution"]
Action = Literal[
    "ask",
    "hint",
    "explain",
    "worked_example",
    "prepare_practice",
    "check",
    "redirect",
    "finish",
    "needs_review",
    "solution",
]
Stage = Literal["attempt", "bridge", "transfer", "complete"]
Answer = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=500, pattern=r"^[^\x00]*$"),
]


class StartLesson(BaseModel):
    model_config = ConfigDict(extra="forbid")
    mode: Literal["homework", "practice", "explore"]
    subject: Subject
    language: Locale = "en"
    topic: Topic | None = None
    session_id: UUID | None = None
    capture_id: UUID | None = None
    question: (
        Annotated[
            str,
            StringConstraints(
                strip_whitespace=True, min_length=1, max_length=1200, pattern=r"^[^\x00]*$"
            ),
        ]
        | None
    ) = None
    start_with_help: bool = False
    character_lookup: bool = False

    @model_validator(mode="after")
    def objective(self):
        if self.character_lookup:
            if (
                self.mode != "homework"
                or self.subject != "chinese"
                or self.start_with_help
                or any((self.question, self.topic, self.capture_id, self.session_id))
            ):
                raise ValueError("Character lookup requires a separate Chinese session")
            return self
        if self.mode == "homework":
            capture = (
                self.session_id is not None
                and self.capture_id is not None
                and self.question is None
            )
            typed = (
                self.question is not None and self.session_id is None and self.capture_id is None
            )
            if not (capture or typed) or self.topic is not None:
                raise ValueError("Select a confirmed homework question")
        elif (
            not self.topic
            or self.session_id
            or self.capture_id
            or self.question
            or self.start_with_help
        ):
            raise ValueError("Select a verified learning topic")
        return self


class Turn(BaseModel):
    model_config = ConfigDict(extra="forbid")
    expected_version: int = Field(strict=True, ge=1)
    command: Command
    text: Answer | None = None

    @model_validator(mode="after")
    def input(self):
        if (self.command in ("answer", "ask")) != (self.text is not None):
            raise ValueError("Only an answer or a question takes text")
        return self


class Decision(BaseModel):
    """A bounded model suggestion. The application owns both the copy and the transition."""

    model_config = ConfigDict(extra="forbid")
    action: Action
    style: Literal["standard", "one_step"] = "standard"
    source_indices: list[Annotated[int, Field(strict=True, ge=0)]] = Field(
        default_factory=list, max_length=2
    )


class Feedback(BaseModel):
    action: Action
    text: str
    outcome: Outcome | None = None
    sources: list[Source] = Field(default_factory=list, max_length=5)
    attempt_id: UUID | None = None
    independent: bool = False
    fallback: bool = False
    ai_guided: bool = False


class Question(BaseModel):
    id: UUID
    prompt: str
    answer_format: AnswerFormat
    choices: list[Choice] = Field(default_factory=list)


class LessonView(BaseModel):
    focus: FocusView
    version: int | None = None
    mode: Mode | None = None
    subject: Subject | None = None
    topic: Topic | None = None
    objective: Literal["understand", "check_method"] | None = None
    language: Locale | None = None
    stage: Stage | None = None
    question: Question | None = None
    actions: tuple[Command, ...] = ()
    status: Literal["ready", "pending", "retryable"] = "ready"
    feedback: Feedback | None = None
    turns_remaining: int | None = None


class HistoryEntry(BaseModel):
    date: datetime
    subject: Subject
    topic: Topic | None
    response: str | None
    feedback: Feedback


class ConversationSummary(BaseModel):
    id: UUID
    subject: Subject
    topic: Topic | None
    updated_at: datetime
    preview: str | None


class ConversationAttachment(BaseModel):
    id: UUID
    name: str
    mime: str
    pages: int


class ConversationTurn(BaseModel):
    version: int
    response: str | None
    feedback: Feedback | None


class Conversation(BaseModel):
    summary: ConversationSummary
    lesson: LessonView
    question: str | None
    attachments: list[ConversationAttachment]
    turns: list[ConversationTurn]


class VoiceWindow(BaseModel):
    seconds: int
    expires_at: datetime
