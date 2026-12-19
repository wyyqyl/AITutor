"""English rounds use published assignments. Each event holds the state after one transition."""

import json
from datetime import datetime, timedelta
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
    action: Literal["open", "submit", "unknown", "check", "hint", "revise", "next", "skip", "pause"]
    positions: contracts.DictationPositions | None = None
    prompt_id: UUID | None = None
    revision: int | None = None
    response: str | None = Field(None, max_length=500)
    checks: list[Literal["capitals", "order", "punctuation", "spelling"]] = Field(
        default_factory=list, max_length=4
    )


class EnglishTurn(BaseModel):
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
    checks: list[str]
    judgement: dict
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
        state.update(grader_version=2, locale="en-GB")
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

    async def current(self, assignment, *, selection=None):
        return await row(
            self.db,
            """SELECT * FROM english_events WHERE household_id=:household AND child_id=:child
            AND assignment_id=:assignment AND action NOT IN ('correct','exposure')
            AND (:latest OR COALESCE(state->'positions','[]'::jsonb) = CAST(:selection AS jsonb))
            ORDER BY seq DESC LIMIT 1""",
            **self.scope,
            assignment=assignment,
            latest=selection is None,
            selection=json.dumps(selection or []),
        )

    async def access(self, actor, assignment):
        a = await service.active_assignment(self.db, actor, self.scope["child"], assignment)
        spec = contracts.TaskInput.model_validate(a["snapshot"])
        if spec.subject != "english" or (not spec.english_pack and spec.kind != "dictation"):
            raise Failure.NOT_FOUND.error()
        if await active_exam(self.db, self.scope, self.now) or await row(
            self.db,
            """SELECT 1 FROM dictation_runs r
            JOIN task_assignments a ON r.assignment_id=a.id JOIN household_tasks t ON t.id=a.task_id
            WHERE a.child_id=:child AND a.household_id=:household AND a.removed_at IS NULL AND t.enabled AND t.deleted_at IS NULL
            AND r.mode='exam' AND r.finished_at IS NULL""",
            **self.scope,
        ):
            raise Failure.EXAM_IN_PROGRESS.error()
        return a, spec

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

    async def transition(self, actor, assignment, body, key):
        assigned, spec = await self.access(actor, assignment)
        request = dict(assignment=str(assignment), **body.model_dump(mode="json"))
        if body.positions is None:
            request.pop("positions")
        if prior := await self.prior(key, request):
            return view(prior)
        action = body.action
        selection = None
        if body.positions is not None:
            if action != "open" or spec.kind != "dictation":
                raise Failure.INVALID_REQUEST.error()
            # Each word selection resumes its own draft. An empty filter denotes the full list.
            selection = dictation.selected_positions(body.positions, len(spec.words)) or []
        current = await self.current(assignment, selection=selection)
        if action == "open":
            if current and current["state"]["stage"] != "done":
                state = current["state"]
                state["revision"] = view(current).revision
                return view(
                    await self.append(
                        "resume", current["prompt_id"], state, key, request, assignment
                    )
                )
            plan = rules.plan(spec)
            if selection:
                state = start(plan[selection[0]], 0, len(selection))
                state["positions"] = selection
            else:
                state = start(plan[0], 0, len(plan))
            state["round_start"] = current["seq"] if current else 0
            prompt = uuid4()
        else:
            if (
                not current
                or current["prompt_id"] != body.prompt_id
                or view(current).revision != body.revision
            ):
                raise Failure.VERSION_CONFLICT.error()
            state = current["state"]
            prompt = current["prompt_id"]
            state.pop("revision", None)
            stage = state["stage"]
            item = state["item"]
            value = body.response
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
            elif (action == "next" and stage in ("feedback", "revised")) or (
                action == "skip" and stage == "ready"
            ):
                positions = state.get("positions")
                plan = rules.plan(spec)
                index = state["index"] + 1
                extra = None
                if (
                    action == "next"
                    and spec.patterns
                    and not state.get("extra")
                    and state["grade"]["status"] != "correct"
                ):
                    extra = rules.probe(item) or rules.repeat_word(item)
                if extra:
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
                        not positions
                        and action != "skip"
                        and not await row(
                            self.db,
                            "SELECT 1 FROM english_events WHERE assignment_id=:a AND action='skip' AND NOT (state ? 'positions') AND seq>:start",
                            a=assignment,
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
            if current["state"].get("positions"):
                state["positions"] = current["state"]["positions"]
            state["round_start"] = current["state"]["round_start"]
        return view(await self.append(action, prompt, state, key, request, assignment))

    async def play(self, actor, assignment, prompt, key, voice=None):
        assigned, spec = await self.access(actor, assignment)
        current = await self.current(assignment)
        if not current or current["prompt_id"] != prompt or not view(current).audio:
            raise Failure.VERSION_CONFLICT.error()
        state = current["state"]
        index = state["index"]
        if positions := state.get("positions"):
            index = positions[index]
        data = await dictation.clip(self.db, assigned, index, voice or spec.voice)
        request = {"play": str(prompt)}
        if voice:
            request["voice"] = voice
        if not await self.prior(key, request):
            state["revision"] = view(current).revision
            state["plays"] += 1
            await self.append("play", prompt, state, key, request, assignment)
        return data["wav"]

    async def paper(self, body, key):
        request = body.model_dump(mode="json")
        if await self.prior(key, request):
            return
        for index, entry in enumerate(body.rows):
            item = rules.spelling(entry.target, manual=True)
            item["prompt"] = ""
            reading = entry.status in ("read", "miss")
            if reading:
                item["modality"] = "reading"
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
            await self.append(
                "paper",
                uuid4(),
                state,
                key if index == 0 else uuid4(),
                request if index == 0 else {"batch": str(key)},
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
                words=[item["target"]] if spelling else [],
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

    async def exposed(self, assigned):
        # A list request counts as one exposure per local day.
        words = assigned["snapshot"]["words"]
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
            """SELECT seq,prompt_id,target_id,action,state,study_day,recorded_at,
                   CASE WHEN action='correct' THEN request ELSE '{}'::jsonb END AS request FROM english_events
            WHERE household_id=:household AND child_id=:child ORDER BY seq""",
            **self.scope,
        )
        records = {}
        last = {}
        seen = set()
        targets = {}
        skills = {}
        for event in events.mappings():
            state = event["state"]
            item = state["item"]
            target = event["target_id"]
            prompt = event["prompt_id"]
            key = (target, item["modality"])
            action = event["action"]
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
            if (target, first.astimezone(FAMILY_ZONE).date()) in seen or (
                previous is not None
                and previous.astimezone(FAMILY_ZONE).date() == first.astimezone(FAMILY_ZONE).date()
            ):
                support.append("seen")
            if (
                item["context"] == "word"
                and not state.get("source")
                and not item.get("manual")
                and not state["plays"]
            ):
                assisted = True
                support.append("no_audio")
            if state.get("plays", 0) > 1:
                support.append("replay")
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
                support=support,
                checks=state.get("checks", []),
                judgement=state["grade"],
                self_check=state.get("self_check"),
                revision_grade=None,
                suggestion=suggestion["target"] if suggestion else None,
            )
            records[prompt] = record
            targets.setdefault(key, []).append(record)
            if item["skill"]:
                skills.setdefault((item["skill"], item["modality"]), []).append(record)
        word_counts = {k: rules.summary(v) for k, v in targets.items()}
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
        assisted=item["context"] in ("choice", "order") or item.get("manual", False),
    )


def view(event):
    state = event["state"]
    item = state["item"]
    stage = state["stage"]
    released = stage in ("feedback", "revised")
    grade = state.get("revision_grade") or state.get("self_check") or state.get("grade", {})
    highlight = {i for edit in grade.get("edits", []) for i in range(edit["start"], edit["end"])}
    return EnglishTurn(
        checks=state.get("checks", []),
        prompt_id=event["prompt_id"],
        revision=state.get("revision", event["seq"]),
        stage=stage,
        position=state["position"],
        total=state["total"],
        modality=item["modality"],
        context=item["context"],
        prompt=item["prompt"],
        choices=item.get("choices", []),
        manual=item.get("manual", False),
        audio=item["context"] == "word" and not item.get("manual") and stage != "done",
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
