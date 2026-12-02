"""Bounded visual and ink data shared by authoring, playback, and grading."""

import re
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, StrictInt, StringConstraints

Coordinate = Annotated[StrictInt, Field(ge=0, le=20)]
Point = tuple[Coordinate, Coordinate]
Path = Annotated[list[Point], Field(min_length=2, max_length=20)]
Cell = Annotated[str, StringConstraints(strip_whitespace=True, max_length=80)]
Row = Annotated[list[Cell], Field(min_length=2, max_length=5)]
Step = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
GridLimit = Annotated[StrictInt, Field(ge=2, le=12)]


class Figure(BaseModel):
    model_config = ConfigDict(extra="forbid")
    paths: list[Path] = Field(min_length=1, max_length=12)


class Interaction(BaseModel):
    model_config = ConfigDict(extra="forbid")
    table: list[Row] = Field(default_factory=list, max_length=7)
    steps: list[Step] = Field(default_factory=list, max_length=4)
    figures: list[Figure] = Field(default_factory=list, max_length=4)
    hotspots: list[Point] = Field(default_factory=list, max_length=8)
    grid: tuple[GridLimit, GridLimit] | None = None


INK = re.compile(r"(?:[0-9a-v]{2})+(?:\|(?:[0-9a-v]{2})+)*\Z")
PLOT = re.compile(r"\d{1,2},\d{1,2}(?:;\d{1,2},\d{1,2}){0,7}\Z")


def ink_paths(value):
    if not value or len(value) > 500 or not INK.fullmatch(value):
        return []
    return [
        [(int(stroke[i], 32), int(stroke[i + 1], 32)) for i in range(0, len(stroke), 2)]
        for stroke in value.split("|")
    ]


def plot_points(value, grid):
    if not value or not PLOT.fullmatch(value) or not grid:
        return set()
    points = {tuple(map(int, point.split(","))) for point in value.split(";")}
    return points if all(x <= grid[0] and y <= grid[1] for x, y in points) else set()
