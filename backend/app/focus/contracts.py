from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StrictBool, StringConstraints, model_validator

from app.focus.support import Locale


class StrictInput(BaseModel):
    model_config = ConfigDict(extra="forbid")


Minutes = Annotated[int, Field(strict=True, ge=0, le=1440)]
Count = Annotated[int, Field(strict=True, ge=1, le=100)]
Mode = Literal["practice", "explore", "game"]
Subject = Literal["math", "chinese", "english", "science", "other"]


class Limits(StrictInput):
    daily_ai_minutes: Minutes = 30
    session_turns: Count = 20
    redirect_limit: Count = 3
    younger_block_minutes: Minutes = 8
    older_block_minutes: Minutes = 12
    voice_minutes: Minutes = 10
    explore_minutes: Minutes = 5
    explore_subjects: list[Subject] = Field(default_factory=list, max_length=4)
    game_minutes: Minutes = 10
    homework_solutions: StrictBool = False


class PolicyView(BaseModel):
    version: int
    limits: Limits


class PolicyChange(StrictInput):
    expected_version: Annotated[int, Field(strict=True, ge=0)]
    limits: Limits


class OpenFocus(StrictInput):
    exercise_id: UUID
    mode: Mode = "practice"


class OpenHomework(StrictInput):
    subject: Subject
    goal: Literal["understand", "check_method"]


class FocusCommand(StrictInput):
    language: Locale = "en"
    action: Literal["heartbeat", "pause", "resume", "finish", "turn"]
    expected_version: Annotated[int, Field(strict=True, ge=1)]
    modality: Literal["text", "voice", "photo", "tool"] = "text"
    text: (
        Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]
        | None
    ) = None

    @model_validator(mode="after")
    def check_text(self):
        if (self.action == "turn") != (self.text is not None):
            raise ValueError("Only a turn takes text")
        return self


class FocusView(BaseModel):
    reason: str
    session_id: UUID | None = None
    version: int | None = None
    lease_until: datetime | None = None
    turns: int = 0
    streak: int = 0
    message: str | None = None
    actions: tuple[str, ...] = ("practice", "help", "finish")


class OverrideChange(StrictInput):
    session_id: UUID
    duration_minutes: Annotated[int, Field(strict=True, ge=1, le=15)]


class OverrideView(BaseModel):
    expires_at: datetime


class UsageView(BaseModel):
    ai_seconds: int
    game_seconds: int
    admitted_turns: int
    redirects: int
    recent_reasons: list[str]
