import asyncio
from collections import Counter
from dataclasses import dataclass, replace
from time import monotonic

from app.practice_sets import contracts as dto
from app.practice_sets import rules
from app.practice_sets.provider import BATCH_SIZE, DraftContext, draft_logger
from app.practice_sets.skills import FIELDS, distinct_labels
from app.tasks.contracts import validate_words
from app.tutor.external import EvaluationError


@dataclass(frozen=True)
class DraftResult:
    draft: dto.GeneratedSet | None
    targets: dict[dto.QuestionType, int]
    missing: dict[dto.QuestionType, int]


def batches(counts):
    formats = list(counts.elements())
    return [Counter(formats[i : i + BATCH_SIZE]) for i in range(0, len(formats), BATCH_SIZE)]


def exercise_brief(body):
    if body.sentence_practice:
        return (
            "Create fresh questions with different subjects and situations. Treat any examples "
            "in the brief as guidance on the skill, never as questions to repeat. "
            "Ask the pupil to write one complete English sentence per question. "
            "Give a precise instruction, one full sentence as answer and any acceptable variants. "
            "Use no shared passages or rubrics. " + body.prompt
        )
    return body.prompt


async def generate(
    body,
    provider,
    slots,
    *,
    request_id,
    attachments=(),
    names=(),
    skills=(),
    previous=None,
    deadline=None,
) -> DraftResult:
    started_at = monotonic()
    context = DraftContext(
        language=body.language,
        prompt=exercise_brief(body),
        subject=body.subject,
        grade=body.grade,
        difficulty=body.difficulty,
        skills=skills,
        guidance=body.guidance,
        attachments=attachments,
        request_id=request_id,
        background=deadline is not None,
    )
    call_number = 0

    async def ask(stage, draft_context, operation, *args):
        nonlocal call_number
        async with slots:
            call_number += 1
            number = call_number
            started = monotonic()
            draft_logger.info(
                "exercise_draft_model_start request_id=%s call=%d stage=%s counts=%s",
                request_id,
                number,
                stage,
                draft_context.counts,
            )
            try:
                result = await operation(replace(draft_context, call_number=number), *args)
            except EvaluationError as error:
                draft_logger.warning(
                    "exercise_draft_model_failed request_id=%s call=%d stage=%s reason=%s http_status=%s elapsed_ms=%d",
                    request_id,
                    number,
                    stage,
                    error.reason,
                    error.http_status,
                    (monotonic() - started) * 1000,
                )
                raise
            except asyncio.CancelledError:
                draft_logger.warning(
                    "exercise_draft_model_interrupted request_id=%s call=%d stage=%s elapsed_ms=%d",
                    request_id,
                    number,
                    stage,
                    (monotonic() - started) * 1000,
                )
                raise
            draft_logger.info(
                "exercise_draft_model_returned request_id=%s call=%d stage=%s elapsed_ms=%d",
                request_id,
                number,
                stage,
                (monotonic() - started) * 1000,
            )
        return number, result

    counts = Counter(body.counts)
    if body.question_count is not None and body.question_count > counts.total():
        _, plan = await ask(
            "plan", context, provider.plan_counts, dict(counts), body.question_count
        )
        if (
            plan.keys() != counts.keys()
            or any(type(value) is not int or value < counts[kind] for kind, value in plan.items())
            or sum(plan.values()) != body.question_count
        ):
            raise ValueError("Invalid exercise distribution.")
        counts = Counter({kind: plan[kind] for kind in counts})
    targets = dict(counts)
    if body.words:
        counts = counts - Counter({"dictation": len(body.words)})
    if not counts:
        return DraftResult(None, targets, {})

    accepted = list(previous.questions) if previous else []
    passages = list(previous.passages) if previous else []
    title = previous.title if previous else None
    avoid_question = getattr(body, "avoid_question", None)
    seen = {("dictation", rules.comparison_key(word)) for word in body.words}
    seen.update(rules.question_identity(question) for question in accepted)
    used = Counter(question.format for question in accepted)
    repair_checks = set()

    def request(batch, replacement):
        # Only model-authored items go back to the provider for duplicate avoidance.
        previous = ((avoid_question,) if avoid_question else ()) + tuple(
            (q.prompt or q.answer or str(q.calculation.operands))[:200] for q in accepted
        )
        return ask(
            "repair" if replacement else "generate",
            replace(
                context,
                counts=dict(batch),
                previous_questions=previous,
                replacement=replacement,
                repair_checks=tuple(sorted(repair_checks)) if replacement else (),
            ),
            provider.generate,
        )

    def collect(batch, number, result):
        nonlocal title
        if result.subject not in (None, body.subject) or result.language not in (
            None,
            body.language,
        ):
            draft_logger.warning(
                "exercise_draft_batch_ignored request_id=%s call=%d reason=subject_or_language_mismatch questions=%d",
                request_id,
                number,
                len(result.questions),
            )
            return

        def allowed(copy):
            return rules.brief_allowed(copy, names) if attachments else rules.text_allowed(copy)

        if title is None and result.title and allowed(result.title):
            title = result.title
        duplicates = Counter(passage.id for passage in result.passages)
        sources = {
            passage.id: passage
            for passage in result.passages
            if duplicates[passage.id] == 1 and allowed(passage.text)
        }
        pending = batch.copy()
        rejected = Counter()
        for item in result.questions:
            kind = item.format
            if not pending[kind]:
                rejected["unexpected_or_extra_type"] += 1
                continue
            question = (
                item
                if body.guidance
                else item.model_copy(update={"hint": None, "more_hints": [], "explanation": None})
            )
            question = question.model_copy(
                update=distinct_labels(
                    {
                        field: label if label and rules.brief_allowed(label, names) else None
                        for field in FIELDS
                        for label in (getattr(question, field),)
                    }
                )
            )
            if attachments and not allowed(question.model_dump_json(exclude_none=True)):
                rejected["unsafe_reference_output"] += 1
                continue
            try:
                identity = rules.validate_question(question, body.subject, body.grade)
                if kind == "dictation":
                    validate_words([question.answer], body.subject)
            except rules.AnswerRevealed:
                rejected["answer_revealed"] += 1
                repair_checks.add("answer_revealed")
                continue
            except ValueError:
                rejected["invalid_question"] += 1
                continue
            if identity in seen:
                rejected["duplicate_question"] += 1
                continue
            if question.passage_id is not None:
                source = sources.get(question.passage_id)
                if source is None:
                    rejected["invalid_passage"] += 1
                    continue
                shared = next((p for p in passages if p.text == source.text), None)
                if shared is None:
                    if len(passages) == 15:
                        rejected["passage_limit"] += 1
                        continue
                    shared = source.model_copy(update={"id": f"passage_{len(passages) + 1}"})
                    passages.append(shared)
                question = question.model_copy(update={"passage_id": shared.id})
            if avoid_question and rules.comparison_key(
                rules.question_view(question).prompt
            ) == rules.comparison_key(avoid_question):
                rejected["repeated_source_question"] += 1
                continue
            seen.add(identity)
            accepted.append(question)
            pending[kind] -= 1
            used[kind] += 1
        draft_logger.info(
            "exercise_draft_batch request_id=%s call=%d accepted=%s rejected=%s missing=%s title_received=%s title_ready=%s",
            request_id,
            number,
            dict(batch - pending),
            dict(rejected),
            dict(+pending),
            result.title is not None,
            title is not None,
        )

    async def fill(requested, *, replacement=False):
        planned = batches(requested)
        width = 2 if attachments else 1
        for start in range(0, len(planned), width):
            wave = planned[start : start + width]
            calls = [asyncio.create_task(request(batch, replacement)) for batch in wave]
            try:
                await asyncio.gather(*calls, return_exceptions=True)
            finally:
                # Keep the completed responses in order even when the deadline cancels a batch.
                for batch, call in zip(wave, calls, strict=True):
                    if not call.cancelled():
                        try:
                            collect(batch, *call.result())
                        except EvaluationError as error:
                            if error.reason == "invalid_draft_schema":
                                repair_checks.add("schema")

    try:
        budget = None if deadline is None else max(0, deadline - (monotonic() - started_at))
        async with asyncio.timeout(budget):
            await fill(counts - used)
            missing = counts - used
            await fill(missing, replacement=True)
            remaining = counts - used
            if remaining and remaining != missing and remaining.total() <= BATCH_SIZE:
                await fill(remaining, replacement=True)
    except TimeoutError:
        if deadline is None:
            raise
        draft_logger.warning(
            "exercise_draft_deadline request_id=%s calls=%d", request_id, call_number
        )
    if used != counts or not title:
        draft_logger.warning(
            "exercise_draft_incomplete request_id=%s calls=%d missing=%s title_ready=%s",
            request_id,
            call_number,
            dict(counts - used),
            title is not None,
        )
        if deadline is None:
            raise ValueError("The model did not complete the validated exercise.")
    draft = None
    if accepted:
        draft = dto.GeneratedSet(
            title=title or ("Exercise draft" if body.language == "en" else "練習草稿"),
            subject=body.subject,
            language=body.language,
            questions=accepted,
            passages=passages,
        )
    return DraftResult(draft, targets, dict(counts - used))
