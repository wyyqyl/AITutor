"""Reviewed local responses. These require no model, child text or usage budget."""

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


Locale = Literal["en", "zh-HK"]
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


def fixed_support(signal: SupportSignal, locale: Locale) -> tuple[SupportAction, str]:
    return _ACTIONS[signal], _MESSAGES[locale][signal]


_FEEDBACK = {
    "REDIRECT": ("Let's return to this question.", "我們回到這道題目吧。"),
    "FOCUS_CLOSED": (
        "You can continue with practice or finish for now.",
        "你可以繼續練習，或在這裏結束。",
    ),
    "CLARIFY": (
        "Which part of this question would you like help with?",
        "你想了解這道題目的哪一部分？",
    ),
    "ON_TASK": ("Let's work on this question.", "我們一起思考這道題目吧。"),
    "EXPLORE_CHOICE": ("That could be a separate Explore lesson.", "這個問題可以另外探索。"),
    "DAILY_AI_LIMIT": (
        "Today's tutor time is used. You can still practise or finish.",
        "今天的導師時間已用完。你可以繼續練習或結束。",
    ),
    "TURN_LIMIT": (
        "This conversation is complete. You can practise or finish.",
        "這節對話已結束。你可以繼續練習或結束。",
    ),
}


def feedback(reason: str, locale: Locale) -> str | None:
    if reason.lower() in SupportSignal:
        return fixed_support(SupportSignal(reason.lower()), locale)[1]
    messages = _FEEDBACK.get(reason)
    return messages[locale == "zh-HK"] if messages else None
