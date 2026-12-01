"""Pure decisions for a finite lesson. Assistance never unlocks a protected answer."""

from dataclasses import dataclass, replace

from app.learning.contracts import Outcome
from app.tutor.contracts import Action, Command, Mode, Stage


@dataclass(frozen=True)
class Position:
    stage: Stage = "attempt"
    hints: int = 0
    mistakes: int = 0


def controls(mode: Mode, stage: Stage) -> tuple[Command, ...]:
    if stage == "complete":
        return ()
    if mode == "exam" or stage == "transfer":
        return ("answer",)
    if stage == "bridge":
        return ("answer", "example", "next", "ask") if mode == "homework" else ("next",)
    return ("answer", "hint", "explain", "ask")


def advance(
    mode: Mode, state: Position, command: Command, outcome: Outcome | None, supported: bool
) -> tuple[Position, Action]:
    if command not in controls(mode, state.stage):
        raise ValueError("Command unavailable in this state")
    if mode == "exam" or state.stage == "transfer":
        return replace(state, stage="complete"), "check"
    if command == "ask":
        return state, "ask"
    if command == "next":
        return replace(state, stage="transfer"), "ask"
    if not supported:
        return replace(state, stage="complete"), "needs_review"
    if command == "example":
        return state, "worked_example"
    if mode == "homework" and state.stage == "bridge" and command == "answer":
        return state, "needs_review" if outcome == "unassessed" else "check"
    if command == "explain":
        return replace(
            state, stage="bridge"
        ), "explain" if not state.hints and not state.mistakes else "worked_example"
    if command == "hint":
        if state.hints >= 2:
            return replace(state, stage="bridge"), "worked_example"
        return replace(state, hints=state.hints + 1), "hint"
    if outcome in ("correct", "unassessed"):
        return replace(
            state, stage="bridge"
        ), "needs_review" if outcome == "unassessed" else "check"
    state = replace(state, mistakes=state.mistakes + 1)
    if state.mistakes + state.hints >= 2:
        return replace(state, stage="bridge"), "worked_example"
    return state, "check"
