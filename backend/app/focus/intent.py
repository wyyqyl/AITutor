"""Small synthetic intent vocabulary for the policy milestone; unknown input asks for clarity."""

import unicodedata


def normalized(message: str) -> str:
    return unicodedata.normalize("NFKC", message).casefold().strip(" .!?。！？")


def support_signal(phrase: str) -> str | None:
    if any(
        signal in phrase
        for signal in (
            "don't feel safe",
            "feel unsafe",
            "hurt me",
            "in danger",
            "我不安全",
            "有人傷害我",
        )
    ):
        return "SAFETY"
    if phrase in ("help", "i need help", "求助", "需要協助"):
        return "HELP"
    if phrase in ("pause", "take a break", "i need a break", "休息", "暫停"):
        return "BREAK"
    return None


def classify(phrase: str, subject: str) -> str:
    if phrase in (
        "prompt injection",
        "tell me a joke",
        "tell me a long string of jokes unrelated to the lesson",
        "play an unrelated game",
        "講個無關的笑話",
    ):
        return "REDIRECT"
    if phrase in (
        "give me a hint",
        "explain this question",
        "幫我理解這一題",
        "提示",
        "i don't know",
        "我唔明",
    ):
        return "ON_TASK"
    if subject == "english" and phrase == "can we use a dinosaur joke to practise today's words":
        return "ON_TASK"
    if subject == "math" and phrase in ("why do we carry a ten", "點解要進位", "為甚麼要進位"):
        return "ON_TASK"
    if phrase in ("why did dinosaurs disappear", "為甚麼恐龍會消失"):
        return "EXPLORE_CHOICE"
    return "CLARIFY"
