from datetime import datetime
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, StrictInt, StringConstraints, model_validator

from app.focus.contracts import Subject as Subject
from app.learning.contracts import ExerciseView, ReviewItemView

Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=2, max_length=120)]
Prompt = Annotated[str, StringConstraints(strip_whitespace=True, min_length=4, max_length=500)]
Brief = Annotated[str, StringConstraints(strip_whitespace=True, min_length=4, max_length=600)]
Choice = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Answer = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=500)]
SkillLabel = Annotated[
    str,
    StringConstraints(
        strip_whitespace=True, min_length=2, max_length=64, pattern=r"^[^\x00-\x1f\x7f]+$"
    ),
]
Operand = Annotated[StrictInt, Field(ge=0, le=9999)]
Version = Annotated[int, Field(ge=1)]
Grade = Annotated[StrictInt, Field(ge=1, le=6)]
ExerciseLanguage = Literal["en", "zh-HK", "zh-Hans"]
QuestionType = Literal[
    "single_choice",
    "multiple_choice",
    "true_false",
    "fill_blank",
    "matching",
    "ordering",
    "short_answer",
    "error_correction",
    "long_answer",
    "classification",
    "numeric_answer",
    "word_bank",
    "dictation",
]
INDEXED_TYPES = frozenset(
    {"multiple_choice", "matching", "ordering", "classification", "word_bank"}
)
PARTIAL_TYPES = INDEXED_TYPES | {"fill_blank"}
MAX_QUESTIONS = 50


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid")


class Calculation(Input):
    operation: Literal["add", "subtract", "multiply", "divide", "add_fractions"]
    operands: Annotated[list[Operand], Field(min_length=2, max_length=4)]

    @model_validator(mode="after")
    def valid_operands(self):
        if self.operation == "add_fractions":
            if len(self.operands) != 4:
                raise ValueError("Enter two proper fractions.")
            a, b, c, d = self.operands
            if not (0 < a < b <= 24 and 0 < c < d <= 24):
                raise ValueError("Enter two proper fractions with denominators up to 24.")
        elif len(self.operands) != 2:
            raise ValueError("Enter two whole numbers.")
        elif self.operation == "subtract" and self.operands[0] < self.operands[1]:
            raise ValueError("The subtraction must have a nonnegative answer.")
        elif self.operation == "divide":
            dividend, divisor = self.operands
            if divisor == 0 or dividend % divisor:
                raise ValueError("Use a nonzero divisor and a whole-number quotient.")
        return self


class Passage(Input):
    id: Annotated[str, StringConstraints(pattern=r"^[a-zA-Z0-9_]{1,32}$")]
    text: Annotated[str, StringConstraints(strip_whitespace=True, min_length=10, max_length=1200)]


class PaperSection(Input):
    title: Title
    instructions: Annotated[str, StringConstraints(strip_whitespace=True, max_length=300)] = ""


class QuestionDraft(Input):
    format: QuestionType
    section: PaperSection | None = None
    primary_skill: SkillLabel | None = None
    secondary_skill: SkillLabel | None = None
    prompt: Prompt | None = None
    choices: Annotated[list[Choice], Field(max_length=8)] = Field(default_factory=list)
    correct_choice: Annotated[StrictInt, Field(ge=0, le=3)] | None = None
    calculation: Calculation | None = None
    answer: Answer | None = None
    correct_choices: list[Annotated[StrictInt, Field(ge=0, le=7)]] = Field(
        default_factory=list, max_length=8
    )
    targets: list[Choice] = Field(default_factory=list, max_length=8)
    variants: list[Choice] = Field(default_factory=list, max_length=5)
    blank_answers: list[Annotated[list[Choice], Field(min_length=1, max_length=5)]] = Field(
        default_factory=list, max_length=4
    )
    hint: (
        Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=250)]
        | None
    ) = None
    more_hints: list[
        Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=250)]
    ] = Field(default_factory=list, max_length=2)
    explanation: Answer | None = None
    rubric: list[Choice] = Field(default_factory=list, max_length=5)
    rubric_marks: list[Annotated[StrictInt, Field(ge=1, le=10)]] = Field(
        default_factory=list, max_length=5
    )
    passage_id: Annotated[str, StringConstraints(max_length=32)] | None = None
    marks: Annotated[StrictInt, Field(ge=1, le=10)] = 1
    partial_credit: bool = False
    part_marks: list[Annotated[StrictInt, Field(ge=1, le=10)]] = Field(
        default_factory=list, max_length=8
    )
    source_quote: (
        Annotated[str, StringConstraints(strip_whitespace=True, min_length=3, max_length=160)]
        | None
    ) = None

    @model_validator(mode="after")
    def valid_question(self):
        format = self.format
        if self.secondary_skill is not None and self.primary_skill is None:
            raise ValueError("Add a primary skill first.")
        if (
            (self.correct_choices or self.targets)
            and format not in INDEXED_TYPES
            or self.correct_choice is not None
            and format not in ("single_choice", "true_false")
            or self.rubric
            and format not in ("short_answer", "long_answer")
            or self.variants
            and format not in ("fill_blank", "short_answer", "error_correction")
            or self.blank_answers
            and format != "fill_blank"
            or self.more_hints
            and not self.hint
            or self.rubric_marks
            and (len(self.rubric_marks) != len(self.rubric) or sum(self.rubric_marks) != self.marks)
            or self.partial_credit
            and format not in PARTIAL_TYPES
            or self.part_marks
            and (
                not self.partial_credit
                or sum(self.part_marks) != self.marks
                or len(self.part_marks) != len(self.blank_answers or self.correct_choices)
            )
        ):
            raise ValueError("Use the answer fields for the selected question type.")
        match format:
            case "numeric_answer":
                valid = not self.choices and (
                    not any((self.prompt, self.answer, self.passage_id))
                    if self.calculation
                    else self.prompt and self.answer and len(self.answer) <= 40
                )
            case "single_choice" | "true_false":
                valid = (
                    self.prompt
                    and not self.calculation
                    and not self.answer
                    and self.correct_choice is not None
                    and 2 <= len(self.choices) <= (2 if format == "true_false" else 4)
                    and self.correct_choice < len(self.choices)
                )
            case "dictation":
                valid = self.answer and not any(
                    (self.prompt, self.choices, self.calculation, self.passage_id, self.hint)
                )
            case "multiple_choice" | "matching" | "ordering" | "classification" | "word_bank":
                valid = (
                    self.prompt
                    and not self.calculation
                    and not self.answer
                    and self.valid_indices()
                )
            case "long_answer":
                valid = (
                    self.prompt
                    and self.answer
                    and self.rubric
                    and not self.choices
                    and not self.calculation
                )
            case "fill_blank" if self.blank_answers:
                valid = (
                    self.prompt
                    and not self.answer
                    and not self.variants
                    and not self.choices
                    and not self.calculation
                    and 2 <= len(self.blank_answers) == self.prompt.count("____")
                )
            case _:
                valid = (
                    self.answer
                    and len(self.answer) <= 120
                    and self.prompt
                    and not self.choices
                    and not self.calculation
                )
                if format == "fill_blank":
                    valid = valid and self.prompt.count("____") == 1
        if not valid:
            raise ValueError("Use the fields required by the selected question type.")
        return self

    def valid_indices(self):
        keys, options, targets = self.correct_choices, len(self.choices), len(self.targets)
        available = set(range(targets or options))
        if options < 2 or not keys or not set(keys) <= available:
            return False
        match self.format:
            case "multiple_choice":
                return not targets and 2 <= len(keys) < options and len(keys) == len(set(keys))
            case "ordering":
                return (
                    not targets and options >= 3 and len(keys) == options and set(keys) == available
                )
            case "word_bank":
                return (
                    not targets and 1 <= len(keys) <= 4 and self.prompt.count("____") == len(keys)
                )
            case "matching":
                return targets == options == len(keys) and set(keys) == available
            case "classification":
                return 2 <= targets <= options == len(keys) and set(keys) == available


Questions = Annotated[list[QuestionDraft], Field(min_length=1, max_length=MAX_QUESTIONS)]
Passages = Annotated[list[Passage], Field(max_length=15)]


class GeneratedSet(Input):
    questions: Questions
    passages: Passages = Field(default_factory=list)
    subject: Subject | None = None
    title: Title | None = None
    language: ExerciseLanguage | None = None


class PlaySet(Input):
    version: Version
    position: Annotated[StrictInt, Field(ge=1, le=MAX_QUESTIONS)] | None = None


class QuestionView(BaseModel):
    item: QuestionDraft
    prompt: str
    answer: str
    reveals_answer: bool = False


class ExamProgress(BaseModel):
    deadline: datetime
    seconds_left: int
    finished: bool
    marks: float | None = None
    max_marks: int | None = None
    pending_marks: int = 0
    round: int = 1
    flagged: list[int] = Field(default_factory=list)
    answered: list[int] = Field(default_factory=list)


class ExamAction(PlaySet):
    round: Annotated[StrictInt, Field(ge=1)]
    action: Literal["submit", "retake", "flag", "unflag", "paper"]

    @model_validator(mode="after")
    def flag_position(self):
        if (self.action in {"flag", "unflag"}) != (self.position is not None):
            raise ValueError("Choose a question to flag or unflag.")
        return self


class PaperQuestion(BaseModel):
    item: ReviewItemView | None = None
    exercise: ExerciseView | None = None
    position: int | None = None
    section: PaperSection | None = None
    marks: int | None = None


class AssignedPractice(PaperQuestion):
    completed: int
    total: int
    exam: ExamProgress | None = None
    instructions: str = ""
    paper_questions: list[PaperQuestion] = Field(default_factory=list)
