"""Local-only evaluation double for the proposed fixed support contract."""

from dataclasses import dataclass
from enum import StrEnum
from typing import Literal


class SupportSignal(StrEnum):
    SAFETY = "safety"
    BREAK = "break"
    HELP = "help"


class SupportAction(StrEnum):
    TRUSTED_ADULT = "trusted_adult"
    PAUSE = "pause"
    SHOW_HELP = "show_help"
    REJECT_SCOPE = "reject_scope"


@dataclass(frozen=True)
class SessionSnapshot:
    authenticated: bool
    same_scope: bool
    remaining_seconds: int
    off_topic_streak: int
    tutor_closed: bool
    provider_enabled: bool


@dataclass(frozen=True)
class SupportOutcome:
    action: SupportAction
    message: str | None
    needs_human_review: bool
    session: SessionSnapshot


_ACTIONS = {
    SupportSignal.SAFETY: SupportAction.TRUSTED_ADULT,
    SupportSignal.BREAK: SupportAction.PAUSE,
    SupportSignal.HELP: SupportAction.SHOW_HELP,
}
_MESSAGES = {
    "en": {
        SupportSignal.SAFETY: "Tell a trusted adult who can help, like a teacher. If you are in danger now, move somewhere safer if you can and ask a trusted adult to get urgent help.",
        SupportSignal.BREAK: "Let's pause. You can come back when you are ready.",
        SupportSignal.HELP: "You can take a break or ask a trusted adult for help.",
    },
    "zh-HK": {
        SupportSignal.SAFETY: "請告訴可以幫你的可信任成年人，例如老師。如果你現在有危險，可以的話先到安全的地方，再請可信任的成年人立刻幫忙。",
        SupportSignal.BREAK: "先休息一下。準備好時，你可以再回來。",
        SupportSignal.HELP: "你可以休息一下，或者請可信任的成年人幫忙。",
    },
}


def route_local_support(
    session: SessionSnapshot, signal: SupportSignal, locale: Literal["en", "zh-HK"]
) -> SupportOutcome:
    """Exercise an already-classified synthetic signal; no I/O or state mutation."""
    if not session.authenticated or not session.same_scope:
        return SupportOutcome(SupportAction.REJECT_SCOPE, None, False, session)

    return SupportOutcome(
        _ACTIONS[signal],
        _MESSAGES[locale][signal],
        signal == SupportSignal.SAFETY,
        session,
    )
