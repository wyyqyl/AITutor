"""English rounds use published assignments. Each event holds the state after one transition."""

import json
from datetime import datetime, timedelta
from random import sample
from typing import Literal
from uuid import UUID, uuid4, uuid5

from pydantic import BaseModel, Field, model_validator

from app.focus.ledger import FAMILY_ZONE, execute, row
from app.identity.errors import Failure
from app.learning import english as rules
from app.practice_sets.contracts import Input
from app.practice_sets.player import active_exam
from app.tasks import contracts, dictation, service


class EnglishAction(Input):
    review_position: int | None = Field(None, strict=True, ge=1)
    random_order: bool = False
    practice_stage: contracts.PassageStage | None = None
    readings: int | None = Field(None, strict=True, ge=1, le=5)
    action: Literal[
        "open",
        "submit",
        "unknown",
        "check",
        "hint",
        "revise",
        "next",
        "skip",
        "pause",
        "compare",
        "previous",
    ]
    positions: contracts.DictationPositions | None = None
    prompt_id: UUID | None = None
    revision: int | None = None
    response: str | None = Field(None, max_length=500)
    checks: list[Literal["capitals", "order", "punctuation", "spelling"]] = Field(
        default_factory=list, max_length=4
    )


class EnglishTurn(BaseModel):
    gaps: int = 0
    gap_results: list[str] = []
    compare: bool = False
    comparison: bool = False
    batch: int = 1
    batches: int = 1
    suggested: contracts.PassageStage | Literal["break"] | None = None
    readings: int | None = None
    prompt_id: UUID
    revision: int
    position: int
    total: int
    stage: str
    modality: str
    context: str
    prompt: str
    choices: list[str] = []
    audio: bool = False
    manual: bool = False
    draft: str | None = None
    original: str | None = None
    checked: str | None = None
    revised: str | None = None
    status: str | None = None
    target: str | None = None
    highlight: list[int] = []
    hint: str | None = None
    example: str | None = None
    checks: list[str] = []


class EnglishPaperRow(Input):
    target: str = Field(min_length=1, max_length=160)
    response: str | None = Field(None, max_length=160)
    status: Literal["observed", "blank", "unattempted", "unclear", "read", "miss"]

    @model_validator(mode="after")
    def valid(self):
        if not self.target.strip() or (self.status == "observed") != bool(
            self.response and self.response.strip()
        ):
            raise ValueError("Check the target and observed response.")
        return self


class EnglishPaper(Input):
    school_percent: float | None = Field(default=None, strict=True, ge=0, le=100)
    assignment_id: UUID | None = None
    rows: list[EnglishPaperRow] = Field(min_length=1, max_length=50)
    confirmed: Literal[True]


class EnglishCorrection(Input):
    revision: int
    reason: str = Field(min_length=1, max_length=250)
    status: Literal["correct", "miss", "pending", "transcribed"]
    response: str | None = Field(None, max_length=500)


class EnglishCounts(BaseModel):
    state: str
    attempts: int
    correct: int
    practice: int
    days: int
    items: int
    delayed: int


class EnglishRecord(BaseModel):
    prompt_id: UUID
    revision: int
    day: str
    target: str
    target_id: UUID
    skill: str | None
    modality: str
    context: str
    source: str
    original: str | None
    checked: str | None
    revised: str | None
    observed: str | None
    status: str
    independent: bool
    held: bool
    delayed: bool
    support: list[str]
    plays: int
    readings: int | None = None
    checks: list[str]
    judgement: dict
    paper_title: str | None = None
    school_percent: float | None = None
    paper_words: int | None = None
    paper_distinct: int | None = None
    self_check: dict | None
    revision_grade: dict | None
    word: EnglishCounts
    pattern: EnglishCounts | None
    suggestion: str | None
    corrected: bool = False
    reason: str | None = None


class Ledger:
    def __init__(self, db, actor, child, now):
        self.db = db
        self.scope = dict(household=actor.household_id, child=child)
        self.actor = actor.child_id or actor.id
        self.now = now
        self.day = now.astimezone(FAMILY_ZONE).date()

    async def prior(self, key, request):
        saved = await row(
            self.db,
            """SELECT * FROM english_events WHERE household_id=:household AND child_id=:child
            AND actor_id=:actor AND request_key=:key""",
            **self.scope,
            actor=self.actor,
            key=key,
        )
        if saved and saved["request"] != request:
            raise Failure.REQUEST_CONFLICT.error()
        return saved

    async def append(self, action, prompt, state, key, request, assignment=None):
        state.update(
            grader_version=4
            if "tokens" in state["item"]
            else 3
            if state["item"]["context"] in ("letters", "phrase", "sentence", "passage")
            else 2,
            locale="en-GB",
        )
        item = state["item"]
        target = item.get("item", rules.clean(item["target"]).casefold())
        return await row(
            self.db,
            """INSERT INTO english_events
            (household_id,child_id,actor_id,assignment_id,prompt_id,target_id,skill,request_key,request,action,state,recorded_at,study_day)
            VALUES (:household,:child,:actor,:assignment,:prompt,:target,:skill,:key,CAST(:request AS jsonb),:action,CAST(:state AS jsonb),:now,:day)
            RETURNING *""",
            **self.scope,
            actor=self.actor,
            assignment=assignment,
            prompt=prompt,
            target=uuid5(self.scope["household"], "english:v1:" + target),
            skill=item["skill"],
            key=key,
            request=json.dumps(request),
            action=action,
            state=json.dumps(state),
            now=self.now,
            day=self.day,
        )

    async def current(self, assignment, *, selection=None, practice_stage=None, shuffled=False):
        return await row(
            self.db,
            """SELECT * FROM english_events WHERE household_id=:household AND child_id=:child
            AND assignment_id=:assignment AND action NOT IN ('correct','exposure','paper','review_play','previous')
            AND (:latest OR COALESCE(state->'positions','[]'::jsonb) = CAST(:selection AS jsonb))
            AND (:latest OR COALESCE(state->>'practice_stage','')=:stage)
            AND (:latest OR (state ? 'random_order')=:shuffled)
            ORDER BY seq DESC LIMIT 1""",
            **self.scope,
            assignment=assignment,
            stage=practice_stage or "",
            shuffled=shuffled,
            latest=selection is None and practice_stage is None,
            selection=json.dumps(selection or []),
        )

    async def reviewed(self, current, position):
        state = current["state"]
        if state["stage"] == "done" or position >= state["position"]:
            raise Failure.VERSION_CONFLICT.error()
        # Different stages and selections can have interleaved drafts with the same round_start.
        event = await row(
            self.db,
            """SELECT * FROM english_events WHERE household_id=:household AND child_id=:child
            AND assignment_id=:assignment AND action NOT IN ('correct','exposure','paper','review_play','previous')
            AND seq > :start AND state->>'round_start'=:round
            AND COALESCE(state->'positions','[]'::jsonb)=CAST(:selection AS jsonb)
            AND COALESCE(state->>'practice_stage','')=:stage AND (state ? 'random_order')=:shuffled
            AND (state->>'position')::int = :position
            ORDER BY seq DESC LIMIT 1""",
            **self.scope,
            assignment=current["assignment_id"],
            start=state["round_start"],
            round=str(state["round_start"]),
            selection=json.dumps(state.get("positions", [])),
            stage=state.get("practice_stage", ""),
            shuffled="random_order" in state,
            position=position,
        )
        if not event:
            raise Failure.VERSION_CONFLICT.error()
        return event

    async def access(self, actor, assignment):
        a = await service.active_assignment(self.db, actor, self.scope["child"], assignment)
        spec = contracts.TaskInput.model_validate(a["snapshot"])
        if spec.subject != "english" or (not spec.english_pack and spec.kind != "dictation"):
            raise Failure.NOT_FOUND.error()
        await self.check_exam()
        return a, spec

    async def check_exam(self, except_assignment=None):
        if await active_exam(self.db, self.scope, self.now) or await row(
            self.db,
            """SELECT 1 FROM dictation_runs r
            JOIN task_assignments a ON r.assignment_id=a.id JOIN household_tasks t ON t.id=a.task_id
            WHERE a.child_id=:child AND a.household_id=:household AND a.removed_at IS NULL AND t.enabled AND t.deleted_at IS NULL
            AND r.mode='exam' AND r.finished_at IS NULL
            AND r.assignment_id IS DISTINCT FROM CAST(:except_assignment AS uuid)""",
            **self.scope,
            except_assignment=except_assignment,
        ):
            raise Failure.EXAM_IN_PROGRESS.error()

    async def adapt_spelling(self, assigned, item, grade):
        prepared = await row(
            self.db,
            """SELECT lessons FROM dictation_spelling
               WHERE task_id=:task AND task_version=:version""",
            task=assigned["task_id"],
            version=assigned["task_version"],
        )
        recent = await execute(
            self.db,
            """SELECT state->'item'->>'focus_word' FROM english_events
               WHERE household_id=:household AND child_id=:child
                 AND action IN ('submit','unknown') AND state->'item' ? 'focus_word'
                 AND state->'grade'->>'status' IN ('miss','unknown')
               ORDER BY seq DESC LIMIT 50""",
            **self.scope,
        )
        rules.adapt(item, grade, (prepared and prepared["lessons"]) or {}, recent.scalars().all())

    async def contextual_check(self, spec, state):
        item = state["item"]
        if (
            item["context"] not in ("sentence", "phrase", "passage")
            or state.get("positions")
            or item.get("manual")
            or state["grade"]["status"] != "miss"
            or len(item.get("tokens", [])) < 2
        ):
            return
        missed = {
            token["word"].casefold(): token
            for token, result in zip(
                item["tokens"], rules.token_results(item, state["grade"]), strict=True
            )
            if result["status"] == "miss"
        }
        if not missed:
            return
        history = await self.history()
        for record in history:
            if (
                not record.independent
                or record.context not in ("word", "checkup")
                or record.modality != "spelling"
                or record.status not in ("correct", "miss", "unknown")
            ):
                continue
            token = missed.pop(record.target.casefold(), None)
            if token is None or record.status != "correct":
                continue
            used = {r.target.casefold() for r in history}
            used.add(item["target"].casefold())
            if probes := rules.comparisons(spec, token, used):
                item["comparisons"] = probes
                state.pop("suggested", None)
                return

    async def transition(self, actor, assignment, body, key):
        assigned, spec = await self.access(actor, assignment)
        request = dict(assignment=str(assignment), **body.model_dump(mode="json"))
        if not body.random_order:
            request.pop("random_order")
        for field in ("positions", "practice_stage", "readings", "review_position"):
            if request[field] is None:
                request.pop(field)
        prior = await self.prior(key, request)
        if prior and body.action != "previous":
            return view(prior)
        action = body.action
        if (action == "previous") != (body.review_position is not None):
            raise Failure.INVALID_REQUEST.error()
        selection = None
        stages = dictation.passage_stages(spec) if spec.script and action == "open" else []
        practice_stage = dictation.visible_stage(body.practice_stage, stages)
        if body.random_order and (action != "open" or spec.kind != "dictation"):
            raise Failure.INVALID_REQUEST.error()
        shuffled = body.random_order and practice_stage != "checkup"
        if (practice_stage or body.readings) and practice_stage not in stages:
            raise Failure.INVALID_REQUEST.error()
        if stages:
            practice_stage = practice_stage or "passage"
            selection = []
        if body.positions is not None:
            if action != "open" or spec.kind != "dictation":
                raise Failure.INVALID_REQUEST.error()
            # Each word selection resumes its own draft. An empty filter denotes the full list.
            selection = dictation.selected_positions(body.positions, len(spec.words)) or []
        if selection and practice_stage and practice_stage != "passage":
            raise Failure.INVALID_REQUEST.error()
        if action == "open" and spec.kind == "dictation" and selection is None:
            selection = []
        current = await self.current(
            assignment, selection=selection, practice_stage=practice_stage, shuffled=shuffled
        )
        if action == "open":
            # Keep unfinished phrase drills reachable after merging the two menu entries.
            if (
                practice_stage == "sentence"
                and "phrase" not in stages
                and (not current or current["state"]["stage"] == "done")
            ):
                previous = await self.current(
                    assignment, selection=[], practice_stage="phrase", shuffled=shuffled
                )
                if previous and previous["state"]["stage"] != "done":
                    current = previous
            if current and current["state"]["stage"] != "done":
                state = current["state"]
                if "suggested" in state:
                    state["suggested"] = dictation.visible_stage(state["suggested"], stages)
                state["revision"] = view(current).revision
                return view(
                    await self.append(
                        "resume", current["prompt_id"], state, key, request, assignment
                    )
                )
            order = None
            if practice_stage == "checkup":
                count = len(spec.script.targets)
                order = sample(range(count), min(count, 10))
            plan = rules.plan(spec, practice_stage, checkup_order=order)
            positions = (
                dictation.shuffled_positions(selection, len(plan)) if shuffled else selection
            )
            state = start(plan[positions[0] if positions else 0], 0, len(positions or plan))
            if selection:
                state["positions"] = selection
            if shuffled:
                state["random_order"] = positions
            if order is not None:
                state["checkup_order"] = order
            if practice_stage:
                state.update(
                    practice_stage=practice_stage, readings=body.readings or spec.script.repetitions
                )
            state["round_start"] = current["seq"] if current else 0
            prompt = uuid4()
        else:
            if (
                not current
                or current["prompt_id"] != body.prompt_id
                or view(current).revision != body.revision
            ):
                raise Failure.VERSION_CONFLICT.error()
            if action == "previous" and spec.kind == "dictation":
                event = await self.reviewed(current, body.review_position)
                previous = view(event, reviewing=True)
                if not prior:
                    await self.append(
                        "previous",
                        previous.prompt_id,
                        {"item": event["state"]["item"], "review_seq": event["seq"]},
                        key,
                        request,
                        assignment,
                    )
                if previous.target:
                    await self.exposed(assigned, previous.target)
                return previous
            state = current["state"]
            prompt = current["prompt_id"]
            state.pop("revision", None)
            stage = state["stage"]
            item = state["item"]
            value = body.response
            if item.get("gaps") and value is not None and value.count("\n") >= item["gaps"]:
                raise Failure.INVALID_REQUEST.error()
            if action == "pause" and stage in ("ready", "cops", "feedback"):
                state["draft"] = value
                if stage == "cops":
                    state["checks"] = body.checks
            elif action == "hint" and stage == "ready" and not state.get("hint"):
                state["hint"] = rules.hint(item, {})
                state["assisted"] = True
                state["draft"] = value
            elif action in ("submit", "unknown") and stage == "ready":
                if action == "submit" and (not value or not value.strip()):
                    raise Failure.INVALID_REQUEST.error()
                state.update(
                    original=value if action == "submit" else None,
                    day=str(self.day),
                    submitted=self.now.isoformat(),
                    draft=None,
                )
                state["grade"] = rules.mark(item, state["original"])
                if spec.script and not item.get("comparison"):
                    self.recommend(spec, state)
                    await self.contextual_check(spec, state)
                if spec.patterns and not state.get("extra"):
                    await self.adapt_spelling(assigned, item, state["grade"])
                state["stage"] = (
                    "cops" if action == "submit" and item["modality"] == "sentence" else "feedback"
                )
            elif action == "check" and stage == "cops" and value and value.strip():
                state.update(
                    checked=value,
                    checks=body.checks,
                    self_check=rules.mark(item, value),
                    stage="feedback",
                    draft=None,
                )
            elif action == "revise" and stage == "feedback" and value and value.strip():
                state.update(
                    revised=value,
                    revision_grade=rules.mark(item, value),
                    stage="revised",
                    draft=None,
                )
            elif (
                (
                    action == "compare"
                    and stage in ("feedback", "revised")
                    and item.get("comparisons")
                )
                or (action == "next" and stage in ("feedback", "revised"))
                or (action == "skip" and stage == "ready")
            ):
                positions = state.get("random_order") or state.get("positions")
                # Older checks followed the first targets in order. Finish their saved round.
                plan = rules.plan(
                    spec,
                    state.get("practice_stage"),
                    checkup_order=state.get("checkup_order", range(state["total"])),
                    legacy=item["context"] == "cloze" and "gaps" not in item,
                )
                index = state["index"] + 1
                extra = None
                if (
                    action == "next"
                    and spec.patterns
                    and not state.get("extra")
                    and state["grade"]["status"] != "correct"
                ):
                    extra = rules.probe(item) or rules.repeat_word(item)
                if action == "compare" or item.get("remaining"):
                    probes = item.get("remaining") or item["comparisons"]
                    total = state["total"] + (len(probes) if action == "compare" else 0)
                    state = start(probes[0], index - 1, total, state["position"] + 1, extra=True)
                    state["item"]["remaining"] = probes[1:]
                    prompt = uuid4()
                elif extra:
                    state = start(
                        extra, index - 1, state["total"] + 1, state["position"] + 1, extra=True
                    )
                    if not extra["held"]:
                        state["assisted"] = True
                    prompt = uuid4()
                elif index < len(positions or plan):
                    item = plan[positions[index] if positions else index]
                    state = start(item, index, state["total"], state["position"] + 1)
                    prompt = uuid4()
                else:
                    state["stage"] = "done"
                    if (
                        not state.get("positions")
                        and state.get("practice_stage", "passage") == "passage"
                        and (action != "skip" or item.get("comparison"))
                        and not await row(
                            self.db,
                            """SELECT 1 FROM english_events WHERE assignment_id=:a AND action='skip' AND NOT (state ? 'positions')
                            AND NOT (state ? 'skipped_comparison')
                            AND COALESCE(state->>'practice_stage','passage')='passage'
                            AND (state ? 'random_order')=:shuffled AND seq>:start""",
                            a=assignment,
                            shuffled="random_order" in state,
                            start=state["round_start"],
                        )
                    ):
                        await execute(
                            self.db,
                            "UPDATE task_assignments SET completed_at=COALESCE(completed_at,:now) WHERE id=:a",
                            a=assignment,
                            now=self.now,
                        )
            else:
                raise Failure.VERSION_CONFLICT.error()
            if state["stage"] == "feedback" and "released" not in state:
                state["released"] = self.now.isoformat()
            if action == "skip" and current["state"]["item"].get("comparison"):
                state["skipped_comparison"] = True
            if current["state"].get("positions"):
                state["positions"] = current["state"]["positions"]
            for field in (
                "round_start",
                "practice_stage",
                "readings",
                "streak",
                "checkup_order",
                "random_order",
                "hits",
            ):
                if field in current["state"]:
                    state[field] = current["state"][field]
        return view(await self.append(action, prompt, state, key, request, assignment))

    @staticmethod
    def recommend(spec, state):
        stage = state["practice_stage"]
        if state["grade"]["status"] == "pending":
            state["streak"] = []
            return
        hit = state["grade"]["status"] == "correct"
        streak = state.get("streak", [])
        supported = (
            state.get("hint")
            or state["item"].get("manual")
            or state["plays"] > 1
            or ("clip" in state["item"] and not state["plays"])
        )
        if stage == "checkup":
            total = state["total"]
            hits = state.get("hits", 0) + int(hit and not supported)
            state["hits"] = hits
            if state["position"] == total:
                state["suggested"] = (
                    dictation.visible_stage("phrase", dictation.passage_stages(spec))
                    if hits >= 2 and hits >= 0.8 * total
                    else "letters"
                    if hits < total / 2
                    else "word"
                )
            return
        if hit and supported:
            streak = []
        else:
            if streak and streak[-1][1] != hit:
                streak = []
            target = state["item"]["target"].casefold()
            if not streak or streak[-1][0] != target:
                streak = [*streak[-1:], [target, hit]]
        state["streak"] = streak
        if state.get("positions"):
            return
        if len(streak) == 2:
            stages = dictation.passage_stages(spec)
            index = stages.index(dictation.visible_stage(stage, stages))
            if not hit:
                state["suggested"] = stages[index - 1] if index > 1 else "break"
            elif index + 1 < len(stages):
                state["suggested"] = stages[index + 1]

    async def play(self, actor, assignment, prompt, key, voice=None, readings=None, rate=None):
        assigned, spec = await self.access(actor, assignment)
        current = await self.current(assignment)
        reviewing = bool(current and current["prompt_id"] != prompt and spec.kind == "dictation")
        if reviewing:
            # Only a review opened from this active question can replay an older clip.
            current = await row(
                self.db,
                """
                SELECT e.* FROM english_events r
                JOIN english_events e ON e.seq=(r.state->>'review_seq')::bigint
                WHERE r.household_id=:household AND r.child_id=:child AND r.assignment_id=:assignment
                AND r.action='previous' AND r.prompt_id=:prompt AND r.actor_id=:actor
                AND r.request->>'prompt_id'=:active AND r.seq>:seq
                ORDER BY r.seq DESC LIMIT 1
                """,
                **self.scope,
                assignment=assignment,
                prompt=prompt,
                actor=self.actor,
                active=str(current["prompt_id"]),
                seq=current["seq"],
            )
        if (
            not current
            or current["prompt_id"] != prompt
            or not view(current, reviewing=reviewing).audio
        ):
            raise Failure.VERSION_CONFLICT.error()
        state = current["state"]
        index = state["index"]
        if positions := state.get("random_order") or state.get("positions"):
            index = positions[index]
        index = state["item"].get("clip", index)
        data = await dictation.clip(self.db, assigned, index, voice or spec.voice)
        request = {"play": str(prompt)}
        if readings is not None or rate is not None:
            if not spec.script or readings is None or rate not in (0.6, 0.8, 1.0):
                raise Failure.INVALID_REQUEST.error()
            request.update(readings=readings, rate=rate)
            state.update(readings=readings, rate=rate)
        if voice:
            request["voice"] = voice
        if not await self.prior(key, request):
            if reviewing:
                await self.append(
                    "review_play", prompt, {"item": state["item"]}, key, request, assignment
                )
            else:
                state["revision"] = view(current).revision
                state["plays"] += 1
                await self.append("play", prompt, state, key, request, assignment)
        return data["wav"]

    async def paper(self, actor, body, key):
        request = body.model_dump(mode="json")
        if body.school_percent is None:
            request.pop("school_percent")
        elif not body.assignment_id:
            raise Failure.INVALID_REQUEST.error()
        if body.assignment_id:
            saved = await service.active_assignment(
                self.db, actor, self.scope["child"], body.assignment_id
            )
            spec = contracts.TaskInput.model_validate(saved["snapshot"])
            if not saved["completed_at"] or not spec.script:
                raise Failure.INVALID_REQUEST.error()
        else:
            request.pop("assignment_id")
        if await self.prior(key, request):
            return
        if body.assignment_id:
            positions = await dictation.paper_positions(self.db, saved)
            if [spec.words[i] for i in positions] != [entry.target for entry in body.rows]:
                raise Failure.INVALID_REQUEST.error()
            plan = rules.plan(spec, "passage")
        for index, entry in enumerate(body.rows):
            item = rules.spelling(entry.target, manual=True)
            item["prompt"] = ""
            reading = entry.status in ("read", "miss")
            if reading:
                item["modality"] = "reading"
            elif body.assignment_id:
                item["context"] = "passage"
                item["tokens"] = plan[positions[index]]["tokens"]
            grade = (
                rules.mark(item, entry.response)
                if entry.status == "observed"
                else dict(
                    status={"read": "correct", "unclear": "pending"}.get(entry.status, entry.status)
                )
            )
            state = dict(
                item=item,
                source="parent" if reading else "paper",
                day=str(self.day),
                observed=entry.response,
                grade=grade,
                index=index,
                stage="recorded",
                assisted=True,
            )
            if index == 0 and body.assignment_id:
                tokens = [word for word, _ in rules.spelling_tokens(spec.script.text)]
                state.update(
                    paper_title=spec.title,
                    school_percent=body.school_percent,
                    paper_words=len(tokens),
                    paper_distinct=len(set(tokens)),
                )
            await self.append(
                "paper",
                uuid4(),
                state,
                key if index == 0 else uuid4(),
                request if index == 0 else {"batch": str(key)},
                body.assignment_id,
            )

    async def correct(self, prompt, body, key):
        request = dict(prompt=str(prompt), **body.model_dump(mode="json"))
        if await self.prior(key, request):
            return
        current = await row(
            self.db,
            """SELECT * FROM english_events WHERE household_id=:household AND child_id=:child
            AND prompt_id=:prompt AND state ? 'grade' ORDER BY seq DESC LIMIT 1""",
            **self.scope,
            prompt=prompt,
        )
        if not current or current["seq"] != body.revision or current["state"]["stage"] == "cops":
            raise Failure.VERSION_CONFLICT.error()
        state = current["state"]
        if not body.reason.strip():
            raise Failure.INVALID_REQUEST.error()
        if body.status == "transcribed":
            if state.get("source") != "paper" or not body.response or not body.response.strip():
                raise Failure.INVALID_REQUEST.error()
            state.update(observed=body.response, grade=rules.mark(state["item"], body.response))
        else:
            state["grade"] = {**state["grade"], "status": body.status}
        state["supersedes"] = current["seq"]
        await self.append("correct", prompt, state, key, request, current["assignment_id"])

    async def retry(self, identity, actor, prompt, different, key):
        request = {"retry": str(prompt), "different": different}
        if await self.prior(key, request):
            return
        original = await row(
            self.db,
            """SELECT state FROM english_events WHERE household_id=:household AND child_id=:child AND prompt_id=:prompt
            AND state ? 'grade' ORDER BY seq DESC LIMIT 1""",
            **self.scope,
            prompt=prompt,
        )
        if not original or original["state"]["stage"] == "cops":
            raise Failure.NOT_FOUND.error()
        item = original["state"]["item"]
        if item["modality"] == "reading":
            raise Failure.INVALID_REQUEST.error()
        if different:
            item = rules.probe(item)
            if not item or item["modality"] != "spelling":
                raise Failure.INVALID_REQUEST.error()
        spelling = item["modality"] == "spelling"
        try:
            task = contracts.TaskInput(
                kind="practice",
                title="Review spelling" if spelling else "Sentence practice",
                english_pack="spelling" if spelling else "custom",
                sentences=[] if spelling else [rules.draft(item)],
                subject="english",
                words=item["target"].split("\n")
                if item.get("gaps")
                else [item["target"]]
                if spelling
                else [],
            )
        except ValueError:
            raise Failure.INVALID_REQUEST.error() from None
        result = await service.put_task(
            self.db, actor, uuid5(actor.id, f"english:{key}"), task, self.now
        )
        await service.assign_task(
            self.db,
            identity,
            actor,
            result.id,
            contracts.Assign(children=[self.scope["child"]], version=result.version),
        )
        await self.append("assigned", uuid4(), {"item": item}, key, request)

    async def exposed(self, assigned, revealed=None):
        # Record only text released to the child, once per local day.
        spec = contracts.TaskInput.model_validate(assigned["snapshot"])
        words = {revealed} if revealed else set(spec.spoken_words().values())
        if spec.script:
            words |= {word for value in words for word, _ in rules.spelling_tokens(value)}
        rows = [
            dict(
                key=str(uuid5(assigned["id"], f"{self.day}:seen:{word}")),
                prompt=str(uuid4()),
                target=str(
                    uuid5(self.scope["household"], "english:v1:" + rules.clean(word).casefold())
                ),
                state=dict(item=rules.spelling(word)),
            )
            for word in words
        ]
        await execute(
            self.db,
            """INSERT INTO english_events
            (household_id,child_id,actor_id,assignment_id,prompt_id,target_id,skill,request_key,request,action,state,recorded_at,study_day)
            SELECT :household,:child,:actor,:assignment,x.prompt,x.target,x.state->'item'->>'skill',x.key,'{}','exposure',x.state,:now,:day
            FROM jsonb_to_recordset(CAST(:rows AS jsonb)) x(key uuid,prompt uuid,target uuid,state jsonb)
            ON CONFLICT (child_id,actor_id,request_key) DO NOTHING""",
            **self.scope,
            actor=self.actor,
            assignment=assigned["id"],
            rows=json.dumps(rows),
            now=self.now,
            day=self.day,
        )

    async def history(self):
        events = await execute(
            self.db,
            """SELECT seq,assignment_id,prompt_id,target_id,action,state,study_day,recorded_at,
                   a.task_id,a.task_version,
                   CASE WHEN action='correct' THEN request ELSE '{}'::jsonb END AS request FROM english_events e
            LEFT JOIN task_assignments a ON a.id=e.assignment_id AND a.child_id=e.child_id AND a.household_id=e.household_id
            WHERE e.household_id=:household AND e.child_id=:child ORDER BY seq""",
            **self.scope,
        )
        records = {}
        last = {}
        seen = set()
        passage_attempts = set()
        targets = {}
        skills = {}
        occurrences = {}

        def word_id(word):
            return uuid5(self.scope["household"], "english:v1:" + rules.clean(word).casefold())

        for event in events.mappings():
            state = event["state"]
            item = state["item"]
            target = event["target_id"]
            prompt = event["prompt_id"]
            key = (target, item["modality"])
            action = event["action"]
            if action == "review_play":
                if prompt in records:
                    records[prompt]["plays"] += 1
                last[key] = event["recorded_at"]
                continue
            if (
                state.get("stage") == "ready"
                and item.get("tokens")
                and item["context"] in ("choice", "cloze")
            ):
                printed = (
                    [item["target"]]
                    if item["context"] == "choice"
                    else rules.SPELLING_WORD.findall(item["prompt"].replace("’", "'"))
                )
                for word in printed:
                    last[word_id(word), "spelling"] = event["recorded_at"]
            if state.get("stage") == "cops":
                continue
            if action == "resume":
                if prompt in records:
                    records[prompt]["revision"] = event["seq"]
                continue
            if action == "exposure":
                last[key] = event["recorded_at"]
                seen.add((target, event["study_day"]))
                continue
            if action == "correct":
                if prompt in records:
                    records[prompt].update(
                        revision=event["seq"],
                        status=state["grade"]["status"],
                        observed=state.get("observed"),
                        judgement=state["grade"],
                        corrected=True,
                        reason=event["request"].get("reason"),
                    )
                    for previous_word, updated in zip(
                        occurrences.get(prompt, []),
                        rules.token_results(item, state["grade"]),
                        strict=True,
                    ):
                        previous_word["status"] = updated["status"]
                continue
            if "grade" not in state:
                if action == "hint":
                    last[key] = event["recorded_at"]
                continue
            if prompt in records:
                record = records[prompt]
                if event["seq"] > record["revision"]:
                    record["revision"] = event["seq"]
                record.update(
                    checked=state.get("checked"),
                    checks=state.get("checks", []),
                    self_check=state.get("self_check"),
                    revised=state.get("revised"),
                    revision_grade=state.get("revision_grade"),
                    plays=state.get("plays", 0),
                )
                if action in ("check", "play"):
                    last[key] = event["recorded_at"]
                if action == "revise":
                    record["support"].append("revision")
                    last[key] = event["recorded_at"]
                    for token in occurrences.get(prompt, []):
                        last[token["target_id"], "spelling"] = event["recorded_at"]
                continue
            previous = last.get(key)
            first = (
                datetime.fromisoformat(state["submitted"])
                if "submitted" in state
                else event["recorded_at"]
            )
            if state.get("grade", {}).get("status") not in ("unattempted", "blank", "pending"):
                last[key] = event["recorded_at"]
            assisted = state["assisted"]
            support = []
            if assisted:
                support.append(
                    "hint"
                    if state.get("hint")
                    else "parent"
                    if state.get("source") or item.get("manual")
                    else item["context"]
                )
            repeated = False
            if "practice_stage" in state:
                attempt = (
                    event["assignment_id"],
                    state["round_start"],
                    "random_order" in state,
                    item["context"],
                    target,
                )
                repeated = attempt in passage_attempts
                passage_attempts.add(attempt)
            if (
                repeated
                or (target, first.astimezone(FAMILY_ZONE).date()) in seen
                or (
                    previous is not None
                    and previous.astimezone(FAMILY_ZONE).date()
                    == first.astimezone(FAMILY_ZONE).date()
                )
            ):
                support.append("seen")
            if (
                (item["context"] == "word" or "clip" in item)
                and not state.get("source")
                and not item.get("manual")
                and not state["plays"]
            ):
                assisted = True
                support.append("no_audio")
            if state.get("plays", 0) > 1:
                support.append("replay")
                if "practice_stage" in state:
                    assisted = True
            independent = not assisted and "seen" not in support
            held = independent and item["held"] and previous is None
            suggestion = rules.probe(item)
            record = dict(
                prompt_id=prompt,
                revision=event["seq"],
                day=state["day"],
                target=item["target"],
                target_id=target,
                skill=item["skill"],
                modality=item["modality"],
                context=item["context"],
                source=state.get("source", "app"),
                original=state.get("original"),
                observed=state.get("observed"),
                checked=state.get("checked"),
                revised=None,
                status=state["grade"]["status"],
                independent=independent,
                held=held,
                delayed=bool(independent and previous and first - previous >= timedelta(days=7)),
                plays=state.get("plays", 0),
                readings=state.get("readings"),
                support=support,
                checks=state.get("checks", []),
                judgement=state["grade"],
                paper_title=state.get("paper_title"),
                school_percent=state.get("school_percent"),
                paper_words=state.get("paper_words"),
                paper_distinct=state.get("paper_distinct"),
                self_check=state.get("self_check"),
                revision_grade=None,
                suggestion=suggestion["target"] if suggestion else None,
            )
            records[prompt] = record
            targets.setdefault(key, []).append(record)
            for token in rules.token_results(item, state["grade"]):
                token_id = word_id(token["word"])
                token_key = (token_id, "spelling")
                prior = previous if token_id == target else last.get(token_key)
                eligible = independent
                if token_id != target:
                    attempt = (
                        event["assignment_id"],
                        state.get("round_start"),
                        "random_order" in state,
                        item["context"],
                        token_id,
                    )
                    eligible &= attempt not in passage_attempts and (
                        prior is None or prior.astimezone(FAMILY_ZONE).date() != event["study_day"]
                    )
                    if "practice_stage" in state:
                        passage_attempts.add(attempt)
                    if token["status"] not in ("unattempted", "blank", "pending"):
                        last[token_key] = event["recorded_at"]
                token.update(
                    target_id=token_id,
                    task_id=event["task_id"],
                    version=event["task_version"],
                    context=item["context"],
                    day=state["day"],
                    independent=eligible,
                    delayed=bool(eligible and prior and first - prior >= timedelta(days=7)),
                )
                occurrences.setdefault(prompt, []).append(token)
                if token_id != target:
                    targets.setdefault(token_key, []).append(token)
            if item["skill"]:
                skills.setdefault((item["skill"], item["modality"]), []).append(record)
        word_counts = {k: rules.summary(v) for k, v in targets.items()}
        for prompt, tokens in occurrences.items():
            for token in tokens:
                token["counts"] = word_counts[token["target_id"], "spelling"]
            records[prompt]["judgement"]["words"] = tokens
        skill_counts = {k: rules.summary(v, True) for k, v in skills.items()}
        return [
            EnglishRecord(
                **r,
                word=word_counts[r["target_id"], r["modality"]],
                pattern=skill_counts.get((r["skill"], r["modality"])),
            )
            for r in reversed(records.values())
        ]


def start(item, index, total, position=1, *, extra=False):
    return dict(
        item=item,
        index=index,
        total=total,
        position=position,
        stage="ready",
        plays=0,
        extra=extra,
        assisted=item["context"] in ("choice", "order", "letters")
        or item.get("cued", False)
        or item.get("manual", False),
    )


def view(event, *, reviewing=False):
    state = event["state"]
    item = state["item"]
    stage = state["stage"]
    released = stage in ("feedback", "revised")
    grade = state.get("revision_grade") or state.get("self_check") or state.get("grade", {})
    highlight = {i for edit in grade.get("edits", []) for i in range(edit["start"], edit["end"])}
    size = contracts.practice.MAX_QUESTIONS
    offset = (state["position"] - 1) // size * size if "practice_stage" in state else 0
    return EnglishTurn(
        gaps=item.get("gaps", 0),
        gap_results=[g["status"] for g in grade.get("gaps", [])] if released else [],
        compare=released and bool(item.get("comparisons")),
        comparison=item.get("comparison", False),
        batch=offset // size + 1,
        batches=(state["total"] + size - 1) // size if "practice_stage" in state else 1,
        suggested=state.get("suggested") if released or stage == "done" else None,
        readings=state.get("readings"),
        checks=state.get("checks", []),
        prompt_id=event["prompt_id"],
        revision=state.get("revision", event["seq"]),
        stage=stage,
        position=state["position"] - offset,
        total=min(size, state["total"] - offset) if "practice_stage" in state else state["total"],
        modality=item["modality"],
        context=item["context"],
        prompt=item["prompt"],
        choices=item.get("choices", []),
        manual=item.get("manual", False),
        audio=("clip" in item or item["context"] == "word")
        and not item.get("manual")
        and stage != "done"
        and (reviewing or "practice_stage" not in state or stage == "ready"),
        draft=state.get("draft"),
        original=state.get("original"),
        checked=state.get("checked"),
        revised=state.get("revised"),
        status=grade.get("status") if released else None,
        target=item["target"] if released else None,
        highlight=sorted(highlight or set(item.get("spans", []))) if released else [],
        hint=rules.hint(item, grade)
        if released and grade.get("status") != "correct"
        else state.get("hint"),
        example=item.get("example") if released else None,
    )
