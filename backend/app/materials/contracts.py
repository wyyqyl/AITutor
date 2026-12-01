from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    HttpUrl,
    StringConstraints,
    field_validator,
    model_validator,
)

from app.focus.contracts import Subject

State = Literal["queued", "processing", "review", "rejected", "failed", "cancelled"]
EntryType = Literal["text", "question", "vocabulary", "scope"]
Text = Annotated[str, StringConstraints(max_length=12000, pattern=r"^[^\x00]*$")]
Tag = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=48, pattern=r"^[^\p{C}]+$"),
]
Title = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=120, pattern=r"^[^\p{C}]+$"),
]
Box = tuple[float, float, float, float]


class Reference(BaseModel):
    model_config = ConfigDict(extra="forbid")
    attribution: Title
    url: HttpUrl | None = None

    @field_validator("url")
    @classmethod
    def passive_https(cls, value):
        if value and (
            value.scheme != "https" or value.username or value.password or len(str(value)) > 1024
        ):
            raise ValueError("Use an HTTPS citation without credentials")
        return value


class Curated(Reference):
    title: Title
    subject: Subject
    excerpt: Annotated[Text, StringConstraints(strip_whitespace=True, max_length=2400)] = ""

    @model_validator(mode="after")
    def has_source(self):
        if not self.excerpt and not self.url:
            raise ValueError("A reference needs a link or a permitted excerpt")
        return self


class PrintedLine(BaseModel):
    text: Text
    region: Box
    score: float = Field(ge=0, le=1)


class Page(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)
    page: int = Field(ge=1, le=100)
    text: Text
    method: Literal["pdf_text", "manual", "ocr"]
    kind: EntryType = "text"
    assessment_date: date | None = None
    # Normalized source region. A full page is used when no finer location is known.
    region: Box = (0, 0, 1, 1)
    printed_lines: list[PrintedLine] = Field(default_factory=list, max_length=500)
    subject: Subject | None = None
    tags: list[Tag] = Field(default_factory=list, max_length=12)
    reference: Reference | None = None


class Material(BaseModel):
    id: UUID
    name: str
    mime: str
    size: int
    state: State
    error: str | None
    version: int
    revision: int
    approved_revision: int | None
    capture_kind: Literal["photo", "ink"] | None = None
    confirmed_revision: int | None = None
    created_at: datetime


class Review(BaseModel):
    material: Material
    pages: list[Page]
    original_excerpt: str | None = None


class Change(BaseModel):
    model_config = ConfigDict(extra="forbid")
    expected_version: int = Field(ge=1)


class Edit(Change):
    pages: list[Page] = Field(min_length=1, max_length=100)


class Source(BaseModel):
    material_id: UUID
    revision: int
    page: int
    name: str
    region: Box
    excerpt: str
    subject: Subject | None = None
    tags: list[Tag] = Field(default_factory=list)
    reference: Reference | None = None


class SourceContext(BaseModel):
    subject: Subject
    goal: Literal["understand", "check_method"]
    status: Literal["found", "missing"]
    # Plain quoted document data, separate from tutor instructions, tool names and state.
    sources: list[Source] = Field(max_length=5)
