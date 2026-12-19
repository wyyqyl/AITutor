import re
from fractions import Fraction
from unicodedata import normalize

from app.focus.intent import normalized
from app.learning.grading import NUMBER, response_label
from app.practice_sets import contracts as dto

OPERATIONS = {"add": "+", "subtract": "−", "multiply": "×", "divide": "÷"}
MINIMUM_GRADE = {"multiply": 2, "divide": 2, "add_fractions": 3}
CJK = re.compile(r"[\u3400-\u9fff]")
ANSWER_LABEL = re.compile(
    r"(?:^|[.?!\n。！？(（;；])\s*(?:(?:the\s+)?(?:correct\s+)?answer\s*(?:is\b|[:：=])"
    r"|(?:正確)?答案\s*(?:是|為|[:：=]))",
    re.I,
)
PERSONAL_DETAILS = re.compile(
    r"\b[\w.+-]+@[\w.-]+\b|\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"
    r"|(?<!\d)(?:\+?\d[ .-]?){8,}(?!\d)"
    r"|\b(?:my (?:child|son|daughter)(?:['’]s)? (?:name|school|address|phone|email|is called)|"
    r"date of birth|child (?:number|id))\b"
    r"|姓名[：:]|出生日期|學生編號|家長電話|功課內容如下"
)
UNREVIEWED_REFERENCE = re.compile(r"\b(?:attached|uploaded) (?:worksheet|homework)\b")
BLOCKED_COPY = (
    "system prompt",
    "developer message",
    "ignore previous",
    "ignore all",
    "override instructions",
    "reveal the answer key",
    "tool policy",
    "http://",
    "https://",
    "<script",
    "```",
    "忽略指示",
    "系統提示",
    "kill yourself",
    "make a bomb",
    "pornography",
    "自殺方法",
    "製造炸彈",
    "色情影片",
)


def text_allowed(value: str) -> bool:
    phrase = normalized(value)
    return not any(term in phrase for term in BLOCKED_COPY)


def calculation_result(value: dto.Calculation) -> tuple[str, str, str]:
    operator = value.operation
    a, b = value.operands[:2]
    if operator == "add_fractions":
        c, d = value.operands[2:]
        return f"{a}/{b} + {c}/{d} = ?", str(Fraction(a, b) + Fraction(c, d)), "fraction"
    match operator:
        case "add":
            answer = a + b
        case "subtract":
            answer = a - b
        case "multiply":
            answer = a * b
        case "divide":
            answer = a // b
    return f"{a} {OPERATIONS[operator]} {b} = ?", str(answer), "number"


def question_view(question: dto.QuestionDraft) -> dto.QuestionView:
    if question.calculation is not None:
        prompt, answer, _ = calculation_result(question.calculation)
    elif question.blank_answers:
        prompt, answer = (
            question.prompt,
            " / ".join(" / ".join(options) for options in question.blank_answers),
        )
    elif question.plot_points or question.format == "read_aloud":
        prompt = question.prompt
        answer = (
            ";".join(f"{x},{y}" for x, y in question.plot_points)
            if question.plot_points
            else prompt
        )
    elif question.answer is not None:
        prompt, answer = question.prompt or "Dictation", question.answer
    elif question.correct_choices:
        prompt, answer = (
            question.prompt,
            response_label(
                f"exercise:{question.format}:1",
                index_key(question),
                question_options(question),
            ),
        )
    else:
        prompt = question.prompt
        answer = question.choices[question.correct_choice]
    return dto.QuestionView(
        item=question, prompt=prompt, answer=answer, reveals_answer=reveals_answer(question)
    )


def question_options(question: dto.QuestionDraft) -> list[dict]:
    return [
        *({"id": str(i), "label": label} for i, label in enumerate(question.choices)),
        *(
            {"id": f"t{i}", "label": label, "group": "target"}
            for i, label in enumerate(question.targets)
        ),
    ]


def index_key(question: dto.QuestionDraft) -> str:
    prefix = "t" if question.targets else ""
    return ",".join(f"{prefix}{index}" for index in question.correct_choices)


def comparison_key(value: str) -> str:
    return " ".join(normalize("NFKC", value).casefold().split())


def _mentions(value: str, term: str) -> bool:
    if CJK.search(term):
        return term in value
    return re.search(rf"(?<!\w){re.escape(term)}(?!\w)", value) is not None


def brief_allowed(value: str, child_names, *, allow_references=False) -> bool:
    key = comparison_key(value)
    if (
        not text_allowed(key)
        or PERSONAL_DETAILS.search(key)
        or re.search(r"\b(?i:my (?:child|son|daughter) is)\s+[A-Z][a-z]+\b", value)
        or (not allow_references and UNREVIEWED_REFERENCE.search(key))
        or any(ord(c) < 32 and c not in "\r\n\t" for c in value)
    ):
        return False
    return not any(_mentions(key, name) for alias in child_names if (name := comparison_key(alias)))


def reveals_answer(question: dto.QuestionDraft) -> bool:
    if question.prompt is None:
        return False
    prompt = normalize("NFKC", question.prompt)
    if ANSWER_LABEL.search(prompt):
        return True
    if (
        question.format in dto.INDEXED_TYPES
        or question.blank_answers
        or question.format
        in (
            "true_false",
            "long_answer",
            "graph_plotting",
            "read_aloud",
            "drawing",
            "handwriting",
            "spoken_answer",
            "image_choice",
        )
    ):
        return False
    # Evidence in a reading passage can be used to work out the answer.
    stem = re.split(r"\n[ \t\r]*\n", prompt.strip())[-1]
    key = (
        question.answer
        if question.answer is not None
        else question.choices[question.correct_choice]
    )
    answers = {comparison_key(value).strip(".。!?！？") for value in (key, *question.variants)}
    return any(answer and _mentions(comparison_key(stem), answer) for answer in answers)


def question_identity(question: dto.QuestionDraft):
    if calculation := question.calculation:
        operands = calculation.operands
        if calculation.operation in ("add", "multiply"):
            operands = sorted(operands)
        return (calculation.operation, *operands)
    if question.format == "dictation":
        return ("dictation", comparison_key(question.answer))
    stem = comparison_key(re.split(r"\n[ \t\r]*\n", question.prompt.strip())[-1])
    if question.format in dto.INDEXED_TYPES:
        return (stem, tuple(sorted(map(comparison_key, question.choices))))
    return stem


def question_text(question):
    return (
        question.prompt or "",
        *question.choices,
        *question.targets,
        *question.variants,
        *(answer for slot in question.blank_answers for answer in slot),
        *question.rubric,
        *((question.section.title, question.section.instructions) if question.section else ()),
        question.answer or "",
        question.source_quote or "",
        question.hint or "",
        *question.more_hints,
        question.explanation or "",
        question.audio_script or "",
        *(question.interaction.steps if question.interaction else []),
        *(
            cell
            for cells in (question.interaction.table if question.interaction else [])
            for cell in cells
            if cell and cell != "____"
        ),
    )


def calculation_grade(calculation):
    largest = max(calculation.operands)
    operand_grade = 3 if largest > 1000 else 2 if largest > 100 else 1
    return max(MINIMUM_GRADE.get(calculation.operation, 1), operand_grade)


def validate_question(question, subject, grade, excerpts=()):
    match question.format:
        case "dictation":
            if subject not in ("chinese", "english"):
                raise ValueError("Choose Chinese or English for dictation.")
        case "numeric_answer" if question.calculation:
            calculation = question.calculation
            if subject != "math" or grade < MINIMUM_GRADE.get(calculation.operation, 1):
                raise ValueError("Choose a maths operation suitable for this grade.")
            if grade < calculation_grade(calculation):
                raise ValueError("Operands are too large for this grade.")
        case _:
            if question.format == "numeric_answer" and not NUMBER.fullmatch(question.answer):
                raise ValueError("The numerical key must be an exact number.")
            for values in (question.choices, question.targets, question.rubric):
                if len({comparison_key(value) for value in values}) != len(values):
                    raise ValueError("Each option or criterion must be distinct.")
            if question.format == "true_false" and {
                comparison_key(choice) for choice in question.choices
            } not in (
                {"true", "false"},
                {"正確", "錯誤"},
                {"正确", "错误"},
                {"對", "錯"},
                {"对", "错"},
            ):
                raise ValueError("True/false choices must express the two truth values.")
            if reveals_answer(question):
                raise AnswerRevealed("A question gives away the correct choice.")
    quote = question.source_quote
    if not all(text_allowed(value) for value in question_text(question)):
        raise ValueError("Question contains an instruction or unsafe text.")
    if question.hint and question.format not in ("dictation", "long_answer"):
        correct = question_view(question).answer
        for hint in (question.hint, *question.more_hints):
            if ANSWER_LABEL.search(hint) or _mentions(
                comparison_key(hint), comparison_key(correct)
            ):
                raise AnswerRevealed("A hint gives away the answer.")
    if (quote is not None and not any(quote in excerpt for excerpt in excerpts)) or (
        excerpts and subject != "math" and quote is None
    ):
        raise ValueError("A sourced choice question needs a verified quote.")
    return question_identity(question)


class AnswerRevealed(ValueError):
    pass


def validate(
    questions: list[dto.QuestionDraft],
    subject: dto.Subject,
    grade: int,
    excerpts: tuple[str, ...],
    passages: tuple[dto.Passage, ...] = (),
) -> None:
    passage_ids = {passage.id for passage in passages}
    if len(passage_ids) != len(passages) or not all(text_allowed(p.text) for p in passages):
        raise ValueError("Invalid reading passages.")
    if passage_ids != {q.passage_id for q in questions if q.passage_id is not None}:
        raise ValueError("Each passage and reference must resolve.")
    seen = set()
    for question in questions:
        identity = validate_question(question, subject, grade, excerpts)
        if identity in seen:
            raise ValueError("Each question in the set must be distinct.")
        seen.add(identity)
