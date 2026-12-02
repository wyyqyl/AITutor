import json
from random import Random
from uuid import uuid5

from app.focus.ledger import execute
from app.identity.errors import Failure
from app.learning.grading import BLANK_CHECKER
from app.learning.service import LearningService
from app.practice_sets import contracts as dto
from app.practice_sets import player, rules
from app.practice_sets.skills import skill_id


class PracticeSets:
    def __init__(self, identity):
        self.identity = identity

    async def next(
        self, actor, child, practice, version, position=None, *, action=None, assessments
    ) -> dto.AssignedPractice:
        if actor.role != "child":
            raise Failure.CHILD_REQUIRED.error()
        scope = {"household": actor.household_id, "child": child}

        async def finalize(db, scope, practice, run, now):
            assessments.extend(
                await LearningService(self.identity).finalize_exam_answers(
                    db, scope, actor, practice, run, now
                )
            )

        async with self.identity.engine.begin() as db:
            await self.identity.scoped_child(db, actor, child, lock=True)
            return await player.next_question(
                db,
                scope,
                practice,
                version,
                self.identity.clock.now(),
                position,
                action=action,
                finalize=finalize,
            )


async def _publish_item(db, saved, question, position, passage=None, *, shuffle=False):
    practice = saved["id"]
    version = saved["version"]
    item = uuid5(practice, f"item:{position}")
    version_id = uuid5(item, f"version:{version}")
    source = f"practice-set:{practice}"
    if question.calculation:
        prompt, answer, answer_format = rules.calculation_result(question.calculation)
        kind, choices, checker = "number", [], f"math:{answer_format}:1"
    elif question.blank_answers:
        kind, choices, checker = "short_text", [], BLANK_CHECKER
        prompt, answer = question.prompt, json.dumps(question.blank_answers, ensure_ascii=False)
    elif question.format in dto.INDEXED_TYPES:
        prompt, answer = question.prompt, rules.index_key(question)
        kind, choices, checker = (
            "short_text",
            rules.question_options(question),
            f"exercise:{question.format}:1",
        )
    elif question.format == "graph_plotting":
        kind, prompt, choices, checker = (
            "short_text",
            question.prompt,
            [],
            "exercise:graph_plotting:1",
        )
        answer = ";".join(f"{x},{y}" for x, y in question.plot_points)
    elif question.format == "read_aloud":
        kind, prompt, choices, checker = "short_text", question.prompt, [], "exercise:read_aloud:1"
        answer = question.prompt
    elif question.answer is not None:
        kind, choices = "short_text", []
        if question.format == "dictation":
            prompt = {"zh-HK": "聆聽並默寫。", "zh-Hans": "听录音并默写。"}.get(
                saved["language"], "Listen and write."
            )
            checker = "chinese_exact:1" if saved["subject"] == "chinese" else "text_exact:1"
        elif question.format == "numeric_answer":
            kind, prompt, checker = "number", question.prompt, "math:number:1"
        elif question.format in dto.REVIEWED_TYPES:
            prompt, checker = question.prompt, f"exercise:{question.format}:1"
        else:
            prompt, checker = question.prompt, "text_exact:1"
        answer = question.answer
    else:
        prompt, answer = question.prompt, str(question.correct_choice)
        kind, checker = "choice", "exact:1"
        choices = rules.question_options(question)
    format = question.format
    if shuffle and question.targets:
        options = choices[: len(question.choices)]
        targets = choices[len(question.choices) :]
        Random(version_id.int).shuffle(targets)
        choices = options + targets
    elif format == "ordering" or (
        shuffle and choices and format not in {"image_choice", "select_text"}
    ):
        Random(version_id.int).shuffle(choices)
        if format == "ordering" and ",".join(option["id"] for option in choices) == answer:
            choices.append(choices.pop(0))
    if passage:
        prompt = f"{passage}\n\n{prompt}"
    await execute(db, "INSERT INTO content_items (id) VALUES (:id)", id=item)
    await execute(
        db,
        """
        INSERT INTO item_versions (id,item_id,version,kind,language,subject,prompt,choices,source_kind,source_reference)
        VALUES (:id,:item,:version,:kind,:language,:subject,:prompt,CAST(:choices AS jsonb),'authored',:source)
        """,
        id=version_id,
        item=item,
        version=version,
        kind=kind,
        language=saved["language"],
        subject=saved["subject"],
        prompt=prompt,
        choices=json.dumps(choices),
        source=source,
    )
    await execute(
        db,
        """
        INSERT INTO item_answer_keys (item_version_id,accepted_answer,hint,checker_version,details)
        VALUES (:id,:answer,:hint,:checker,CAST(:details AS jsonb))
        """,
        id=version_id,
        answer=answer,
        checker=checker,
        hint=question.hint or "",
        details=json.dumps(
            {
                name: value
                for name in (
                    "variants",
                    "explanation",
                    "rubric",
                    "rubric_marks",
                    "partial_credit",
                    "part_marks",
                    "more_hints",
                )
                if (value := getattr(question, name))
            }
            | (
                {"interaction": question.interaction.model_dump(exclude_defaults=True)}
                if question.interaction
                else {}
            )
            | {"question_type": format}
            | (
                {
                    "practice_format": {
                        "listening": "choice",
                        "select_text": "multiple_choice",
                        "label_diagram": "matching",
                    }[format]
                }
                if format in {"listening", "select_text", "label_diagram"}
                else {}
            )
        ),
    )
    await execute(
        db,
        """
        INSERT INTO practice_set_items (set_id,position,item_version_id,marks,primary_skill_id,secondary_skill_id)
        VALUES (:id,:position,:v,:marks,:primary_skill,:secondary_skill)
        """,
        id=practice,
        position=position,
        v=version_id,
        marks=question.marks,
        primary_skill=skill_id(saved["household_id"], saved["subject"], question.primary_skill),
        secondary_skill=skill_id(saved["household_id"], saved["subject"], question.secondary_skill),
    )
    if saved["exam_minutes"] is None and question.format not in dto.REVIEWED_TYPES:
        await execute(
            db,
            "INSERT INTO recall_items (item_version_id) VALUES (:id)",
            id=version_id,
        )
