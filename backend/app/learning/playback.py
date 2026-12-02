from app.identity.errors import Failure
from app.learning.contracts import ChoiceFeedback, PlaybackAnswer
from app.learning.grading import BLANK_CHECKER, GRAPH_CHECKER, INDEXED_CHECKERS, response_label


def question_at(items, position):
    if position is not None:
        if not 1 <= position <= len(items):
            raise Failure.INVALID_REQUEST.error()
        return position, items[position - 1]
    return next(
        ((number, item) for number, item in enumerate(items, 1) if not item["done"]), (None, None)
    )


def choice_feedback(item, outcome):
    if (
        outcome in {"correct", "incorrect", "partial"}
        and item["accepted_answer"]
        and (
            item["kind"] == "choice"
            or item["checker_version"] in INDEXED_CHECKERS
            or item["checker_version"] in {BLANK_CHECKER, GRAPH_CHECKER}
        )
    ):
        return ChoiceFeedback(
            correct_response=(
                response_label(BLANK_CHECKER, item["accepted_answer"], [])
                if item["checker_version"] == BLANK_CHECKER
                else item["accepted_answer"]
            ),
            explanation=item["explanation"],
        )
    return None


def saved_answer(record, *, reveal=True, include_feedback=False):
    if not record["submitted"]:
        return None
    return PlaybackAnswer(
        response=record["response"],
        response_mode=record["response_mode"],
        attempt_kind=record["attempt_kind"],
        outcome=record["outcome"] if reveal else "unassessed",
        recognition_text=record.get("recognition_text") if reveal else None,
        recognition_confidence=record.get("recognition_confidence") if reveal else None,
        earned_marks=record.get("earned_marks") if reveal else None,
        ai_criteria=record.get("ai_criteria") or [] if reveal else [],
        ai_suggestion=record.get("ai_suggestion") if reveal else None,
        feedback=choice_feedback(record, record["outcome"])
        if reveal and include_feedback
        else None,
    )
