from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, JsonValue, StringConstraints

Days = Annotated[int, Field(ge=1, le=365)]


class RetentionChange(BaseModel):
    model_config = ConfigDict(extra="forbid")

    capture_days: Days = 30
    transcript_days: Days = 90
    version: Annotated[int, Field(ge=0)] = 0


class RetentionView(RetentionChange):
    automatic_cleanup: bool


class DeleteChild(BaseModel):
    model_config = ConfigDict(extra="forbid")

    confirmation: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=48)
    ]


class DeletionReceipt(BaseModel):
    state: Literal["queued", "complete"]
    deleted_at: datetime


class MaterialFile(BaseModel):
    material_id: UUID
    name: str
    mime: str
    size: int


class ChildExport(BaseModel):
    format_version: Literal[1] = 1
    exported_at: datetime
    child: dict[str, JsonValue]
    records: dict[str, list[dict[str, JsonValue]]]
    files: list[MaterialFile]
