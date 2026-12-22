import re
from datetime import date, datetime
from typing import Annotated, Literal
from unicodedata import normalize
from uuid import UUID

from pydantic import BaseModel, Field, StringConstraints, model_validator

from app.learning.contracts import AudioVoice
from app.learning.english import SPELLING_WORD
from app.practice_sets import contracts as practice

Kind = Literal["practice", "dictation"]
Voice = AudioVoice
Mode = Literal["learn", "practice", "exam"]
MAX_DICTATION_ENTRY_LENGTH = {"chinese": 48, "english": 160}
MAX_PASSAGE_LENGTH = practice.MAX_QUESTIONS * (MAX_DICTATION_ENTRY_LENGTH["english"] + 2)
DictationEntry = Annotated[
    str,
    StringConstraints(
        strip_whitespace=True, min_length=1, max_length=max(MAX_DICTATION_ENTRY_LENGTH.values())
    ),
]
Words = Annotated[list[DictationEntry], Field(max_length=practice.MAX_QUESTIONS)]
ExamMinutes = Annotated[int, Field(strict=True, ge=5, le=60)]
DICTATION_VOICES = {"chinese": ("yue", "cmn"), "english": ("en", "uk")}
DICTATION_LETTERS = {
    "english": r"[A-Za-z\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u024f\u1e00-\u1eff]",
    "chinese": r"[\u3400-\u9fff]",
}


def dictation_language(words):
    value = normalize("NFKC", "\n".join(words))
    languages = [
        language for language, letters in DICTATION_LETTERS.items() if re.search(letters, value)
    ]
    return "mixed" if len(languages) > 1 else next(iter(languages), None)


def validate_words(words, subject, *, max_length=None):
    if subject not in DICTATION_LETTERS:
        raise ValueError("Choose Chinese or English for dictation.")
    letters = DICTATION_LETTERS[subject]
    punctuation = """ .,!?:;，。！？、：；…‘’“”'"()-—–「」『』《》"""
    entry = re.compile(rf"(?:{letters}|[0-9{re.escape(punctuation)}])+")
    keys = [normalize("NFKC", word) for word in words]
    if len({key.casefold() for key in keys}) != len(keys) or any(
        len(word) > (max_length or MAX_DICTATION_ENTRY_LENGTH[subject])
        or not entry.fullmatch(key)
        or not re.search(letters, key)
        for word, key in zip(words, keys, strict=True)
    ):
        raise ValueError("Enter distinct entries in the selected language, one per line.")


EnglishPack = Literal["spelling", "custom"]


class SentenceQuestion(practice.Input):
    mode: Literal["write", "fill", "choice", "order"]
    prompt: practice.Prompt
    answer: practice.Answer
    choices: list[practice.Choice] = Field(default_factory=list, max_length=4)
    variants: list[practice.Answer] = Field(default_factory=list, max_length=5)

    @model_validator(mode="after")
    def valid(self):
        if self.prompt.casefold() == self.answer.casefold():
            raise ValueError("Keep the answer out of the prompt.")
        if self.mode == "choice":
            if (
                len(set(self.choices)) != len(self.choices)
                or len(self.choices) < 2
                or self.answer not in self.choices
            ):
                raise ValueError("Give distinct choices including the correct answer.")
        elif self.choices:
            raise ValueError("Only choice questions have options.")
        if self.mode == "order" and len(set(self.answer.split())) < 2:
            raise ValueError("Enter a sentence to reorder.")
        if self.mode != "write" and self.variants:
            raise ValueError("Only written sentences have alternatives.")
        return self


PassageStage = Literal[
    "checkup", "choice", "letters", "word", "phrase", "cloze", "sentence", "passage"
]


class PassageOptions(practice.Input):
    start: PassageStage = "checkup"
    repetitions: int = Field(default=2, strict=True, ge=1, le=5)
    seconds_per_character: int = Field(default=2, strict=True, ge=1, le=30)
    rate: Literal[0.6, 0.8, 1.0] = 0.8
    punctuation: bool = True


class PassageScript(PassageOptions):
    text: str = Field(
        min_length=1,
        max_length=MAX_PASSAGE_LENGTH,
    )
    targets: list[DictationEntry] = Field(
        default_factory=list, max_length=4 * practice.MAX_QUESTIONS
    )

    def validate_chunks(self, chunks):
        # Only whitespace can fall outside a reviewed chunk. Repeated spans stay in order.
        remaining = self.text.lstrip()
        vocabulary = set()
        for chunk in chunks:
            validate_words([chunk], "english")
            if not remaining.startswith(chunk) or (
                len(remaining) > len(chunk) and not remaining[len(chunk)].isspace()
            ):
                raise ValueError("Check the chunk boundaries against the passage.")
            remaining = remaining[len(chunk) :].lstrip()
            vocabulary.update(SPELLING_WORD.findall(chunk.replace("’", "'")))
        if remaining or not chunks or not set(self.targets) <= vocabulary:
            raise ValueError("Review the passage and its selected words.")
        validate_words(self.targets, "english")
        if not self.targets and self.start not in ("phrase", "sentence", "passage"):
            raise ValueError("Select vocabulary for word practice.")


class TaskInput(practice.Input):
    script: PassageScript | None = None
    sentences: list[SentenceQuestion] = Field(
        default_factory=list, max_length=practice.MAX_QUESTIONS
    )
    english_pack: EnglishPack | None = None
    title: practice.Title
    subject: practice.Subject
    kind: Kind
    patterns: bool = Field(
        default_factory=lambda data: (
            data.get("subject") == "english"
            and data.get("kind") == "dictation"
            and not data.get("script")
        )
    )
    language: practice.ExerciseLanguage = "en"
    instructions: Annotated[str, StringConstraints(strip_whitespace=True, max_length=1200)] = ""
    questions: list[practice.QuestionDraft] = Field(
        default_factory=list, max_length=practice.MAX_QUESTIONS
    )
    passages: practice.Passages = Field(default_factory=list)
    grade: practice.Grade | None = None
    shuffle_options: bool = False
    exam_minutes: ExamMinutes | None = None
    words: Words = Field(default_factory=list)
    voice: Voice | None = None
    dictation_date: date | None = None
    enabled: bool = True
    version: int = Field(default=0, ge=0)

    @model_validator(mode="after")
    def type_fields(self):
        if self.script:
            if (
                self.subject != "english"
                or (self.kind != "dictation" and self.english_pack != "spelling")
                or self.patterns
            ):
                raise ValueError("Passages use English dictation or parent reading.")
            self.script.validate_chunks(self.words)
        if bool(self.sentences) != (self.english_pack == "custom"):
            raise ValueError("Add questions to a custom sentence pack.")
        if self.english_pack:
            if (
                self.kind != "practice"
                or self.subject != "english"
                or self.questions
                or self.passages
                or self.exam_minutes
                or self.voice
                or self.patterns
                or bool(self.words) != (self.english_pack == "spelling")
            ):
                raise ValueError("Invalid English pack.")
            if self.words and not self.script:
                validate_words(self.words, "english")
            return self
        if self.patterns and (self.subject != "english" or self.kind != "dictation"):
            raise ValueError("Choose English dictation.")
        match self.kind:
            case "practice":
                valid = self.questions and not self.words and self.voice is None
            case "dictation":
                valid = (
                    self.words
                    and not self.questions
                    and not self.passages
                    and self.exam_minutes is None
                    and self.subject in DICTATION_VOICES
                    and (self.voice is None or self.voice in DICTATION_VOICES[self.subject])
                )
        if not valid:
            raise ValueError("Add the content for this task type.")
        if self.kind == "dictation":
            self.voice = self.voice or DICTATION_VOICES[self.subject][0]
        dictation = self.words or [
            question.answer for question in self.questions if question.format == "dictation"
        ]
        if dictation and not self.script:
            validate_words(dictation, self.subject)
        for index, question in enumerate(self.questions):
            if question.audio_script:
                validate_words([question.audio_script], self.audio_subject(index), max_length=160)
        return self

    def audio_subject(self, index):
        if self.kind == "dictation" or self.questions[index].format == "dictation":
            return self.subject
        return "chinese" if self.language.startswith("zh") else "english"

    def sentence_chunks(self):
        sentences = []
        current = ""
        end = 0
        for chunk in self.words:
            start = self.script.text.index(chunk, end)
            gap = self.script.text[end:start]
            end = start + len(chunk)
            joined = current + gap + chunk if current else chunk
            if current and (
                "\n" in gap
                or "\r" in gap
                or len(joined) > MAX_DICTATION_ENTRY_LENGTH["english"]
                or re.search(r"""[.!?]["'”’)]*$""", current)
            ):
                sentences.append(current)
                current = chunk
            else:
                current = joined
        return [*sentences, current]

    def spoken_words(self):
        if self.kind == "dictation":
            clips = list(self.words)
            if self.script:
                for text in [*self.script.targets, *self.sentence_chunks()]:
                    if text not in clips:
                        clips.append(text)
            return dict(enumerate(clips))
        return {
            index: question.audio_script or question.answer
            for index, question in enumerate(self.questions)
            if question.format in {"dictation", "listening"}
        }


class AudioIssue(BaseModel):
    position: int
    voice: Voice


class TaskView(TaskInput):
    id: UUID
    audio_ready: int = 0
    audio_total: int = 0
    audio_issues: list[AudioIssue] = Field(default_factory=list)
    audio_clips: list[AudioIssue] = Field(default_factory=list)
    reviewed: bool = True


class LibraryTask(TaskView):
    can_edit: bool
    assigned_child_ids: list[UUID]
    minimum_grade: int


class AIDraft(practice.Input):
    sentence_practice: bool = False
    prompt: practice.Brief
    avoid_question: practice.Prompt | None = None
    language: practice.ExerciseLanguage = "en"
    subject: practice.Subject
    grade: practice.Grade
    difficulty: Literal["easy", "medium", "hard", "mixed", "challenging"] = "mixed"
    counts: dict[
        practice.QuestionType, Annotated[int, Field(strict=True, ge=1, le=practice.MAX_QUESTIONS)]
    ] = Field(min_length=1)
    words: Words = Field(default_factory=list)
    exam_minutes: ExamMinutes | None = None
    question_count: Annotated[int, Field(strict=True, ge=1, le=practice.MAX_QUESTIONS)] | None = (
        None
    )
    guidance: bool = False
    shuffle_options: bool = False

    @model_validator(mode="after")
    def distribution(self):
        if self.sentence_practice and (
            self.subject != "english"
            or self.language != "en"
            or self.exam_minutes
            or set(self.counts) != {"short_answer"}
            or self.guidance
            or self.shuffle_options
        ):
            raise ValueError("Use written answers for English sentence practice.")
        total = sum(self.counts.values())
        if total > practice.MAX_QUESTIONS:
            raise ValueError("Choose a valid number of questions.")
        if "dictation" in self.counts and self.subject not in DICTATION_VOICES:
            raise ValueError("Select question types for this subject.")
        if self.question_count is not None and self.question_count < total:
            raise ValueError("The total must cover the selected formats and dictation words.")
        if self.words:
            if len(self.words) > self.counts.get("dictation", 0):
                raise ValueError("The word list must fit within the requested dictation count.")
            validate_words(self.words, self.subject)
        return self


class ExercisePrompt(practice.Input):
    text: str


class DraftImport(practice.Input):
    draft: AIDraft
    response: str = Field(min_length=2, max_length=200_000)


class DraftAttachment(practice.Input):
    mime: Literal["image/jpeg", "image/png", "application/pdf", "text/plain"]
    data: str


class AttachmentInput(practice.Input):
    attachments: list[DraftAttachment] = Field(min_length=1, max_length=6)
    references_are_non_personal: Literal[True]


class AttachedDraft(AIDraft, AttachmentInput):
    pass


class DraftNotice(practice.Input):
    installation_id: Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9_-]{16,128}$")]
    language: Literal["en", "zh-HK"] = "en"


class DraftJobCreate(AIDraft):
    attachments: list[DraftAttachment] = Field(default_factory=list, max_length=6)
    references_are_non_personal: Literal[True] | None = None
    notification: DraftNotice | None = None

    @model_validator(mode="after")
    def background_draft(self):
        if self.attachments and self.references_are_non_personal is not True:
            raise ValueError("Use non-personal references.")
        return self


class DraftJobRetry(practice.Input):
    version: practice.Version
    notification: DraftNotice | None = None


class DraftJobView(BaseModel):
    id: UUID
    task_id: UUID | None
    subject: practice.Subject
    state: Literal["queued", "running", "complete", "partial", "failed"]
    version: int
    requested: int
    saved: int
    can_retry: bool
    notify: bool


class DraftJobsView(BaseModel):
    jobs: list[DraftJobView]
    notifications_available: bool


class DictationReferences(AttachmentInput):
    passage: bool = False
    paper_rows: int | None = Field(None, strict=True, ge=1, le=practice.MAX_QUESTIONS)
    subject: Literal["chinese", "english"] | None = None
    words: Words = Field(default_factory=list)


class ScannedRow(practice.Input):
    number: int = Field(strict=True, ge=1, le=practice.MAX_QUESTIONS)
    status: Literal["observed", "blank", "unclear", "crossed_out"]
    response: DictationEntry | None = None


class PaperTranscription(practice.Input):
    rows: list[ScannedRow] = Field(min_length=1, max_length=practice.MAX_QUESTIONS)


class PassagePreview(practice.Input):
    word: DictationEntry
    voice: Literal["en", "uk"]
    punctuation: bool


class PassageTranscription(practice.Input):
    words: list[Annotated[str, StringConstraints(min_length=1, max_length=MAX_PASSAGE_LENGTH)]] = (
        Field(max_length=practice.MAX_QUESTIONS)
    )


class DictationWords(BaseModel):
    words: Words


class PdfPreview(BaseModel):
    image: str
    pages: int


class Assign(practice.Input):
    version: practice.Version
    children: Annotated[list[UUID], Field(min_length=1, max_length=20)]
    due_on: date | None = None


class AssignmentEdit(practice.Input):
    child_id: UUID
    due_on: date | None = None


class Assignment(BaseModel):
    paper_chunks: Words = Field(default_factory=list)
    minimum_grade: int = 1
    english_pack: EnglishPack | None = None
    id: UUID
    task_id: UUID
    task_version: int
    child_id: UUID
    title: str
    kind: Kind
    subject: practice.Subject
    instructions: str = ""
    practice_id: UUID | None = None
    exam_minutes: int | None = None
    completed_at: datetime | None = None
    due_on: date | None = None
    assigned_at: datetime | None = None
    dictation_date: date | None = None
    voices: list[Voice] = Field(default_factory=list)


DictationIndex = Annotated[int, Field(strict=True, ge=0, lt=practice.MAX_QUESTIONS)]


DictationPositions = Annotated[
    list[DictationIndex], Field(min_length=1, max_length=practice.MAX_QUESTIONS)
]


class DictationSetup(BaseModel):
    passage: PassageOptions | None = None
    stages: list[PassageStage] | None = None
    words: Words = Field(default_factory=list)
    total: int
    exam_active: bool


class DictationOptions(practice.Input):
    voice: Voice | None = None
    repetitions: Annotated[int, Field(strict=True, ge=1, le=5)] = 2
    seconds_per_character: Annotated[int, Field(strict=True, ge=1, le=30)] = 2


class DictationStart(DictationOptions):
    mode: Mode
    random_order: bool = False
    positions: DictationPositions | None = None


class DictationPosition(practice.Input):
    position: DictationIndex


class ReviewAudio(DictationPosition):
    start: Annotated[int, Field(strict=True, ge=0, lt=160)]
    length: Annotated[int, Field(strict=True, ge=1, le=160)]
    voice: Voice


class DictationUpdateOptions(DictationOptions, DictationPosition):
    pass


class DictationPause(DictationPosition):
    paused: bool


class DictationView(BaseModel):
    id: UUID
    mode: Mode
    voice: Voice
    position: int
    total: int
    repetitions: int
    pause_seconds: int
    seconds_left: float | None
    word: str | None
    finished: bool
    paused: bool = False
