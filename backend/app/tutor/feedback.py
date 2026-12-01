"""Reviewed language for each teaching decision. The app renders text and typed questions."""

from fractions import Fraction
from math import lcm

from app.focus.support import feedback as focus_feedback
from app.tutor.contracts import Action, Topic


def addition_guidance(numbers: tuple[int, int], locale: str, action: Action) -> str:
    zh = locale == "zh-HK"
    a, b = numbers
    if action == "worked_example":
        return (
            f"例如 {a + 1} + {b}：把十位及個位分開相加，得到 {a + b + 1}。"
            if zh
            else f"For example, {a + 1} + {b}: add the tens and ones separately to get {a + b + 1}."
        )
    tens_a, ones_a = a // 10 * 10, a % 10
    tens_b, ones_b = b // 10 * 10, b % 10
    step = (
        f"先把 {a} 拆成 {tens_a} 和 {ones_a}，把 {b} 拆成 {tens_b} 和 {ones_b}。先加十位，再加個位。"
        if zh
        else f"Split {a} into {tens_a} and {ones_a}, and {b} into {tens_b} and {ones_b}. Add the tens first, then the ones."
    )
    return step


def fraction_guidance(numbers: tuple[int, int, int, int], locale: str, action: Action) -> str:
    a, b, c, d = numbers
    if action == "worked_example":
        x, y = (3, 4) if Fraction(a, b) + Fraction(c, d) == Fraction(5, 6) else (2, 3)
        common = lcm(x, y)
        result = Fraction(1, x) + Fraction(1, y)
        return (
            f"例如 1/{x} + 1/{y}：先把分母化為 {common}，再把分子相加，得到 {result}。"
            if locale == "zh-HK"
            else f"For example, 1/{x} + 1/{y}: use {common} as the common denominator, then add the numerators to get {result}."
        )
    denominator = lcm(b, d)
    if locale == "zh-HK":
        return (
            f"找出 {b} 和 {d} 的公倍數。這題可以用 {denominator} 作為共同分母。\n\n"
            f"把 {a}/{b} 和 {c}/{d} 改寫成同分母的分數，再把分子相加。試試看能否約簡答案。"
        )
    return (
        f"Find a common multiple of {b} and {d}. You can use {denominator} as the common denominator.\n\n"
        f"Rewrite {a}/{b} and {c}/{d} with that denominator, then add the numerators. "
        "See if you can simplify your result."
    )


def established_solution(topic: Topic, prompt: str, locale: str, answer: str) -> str:
    from app.tutor.content import addends, fraction_parts

    solution = (
        addition_guidance(addends(prompt), locale, "explain")
        if topic == "addition"
        else fraction_guidance(fraction_parts(prompt), locale, "explain")
    )
    result = f"答案是 {answer}。" if locale == "zh-HK" else f"The answer is {answer}."
    return f"{solution}\n\n{result}"


COPY = {
    "start": ("Try the question first, or ask for an explanation.", "先試答題目，或請導師解釋。"),
    "correct": (
        "Correct. You can move on to an independent check.",
        "答對了。你可以做一道新題，看看自己能否獨立完成。",
    ),
    "incorrect": (
        "Check your method and try again, or ask for a hint.",
        "檢查做法，再試一次，或選擇提示。",
    ),
    "unassessed": ("This answer needs a parent review.", "這個答案需要家長審閱。"),
    "unsupported": (
        "I don’t have a verified method for this question. You can review it with a parent.",
        "這道題目暫時沒有已驗證的解法。你可以和家長一起審閱。",
    ),
    "transfer": ("Try this new question on your own.", "請獨立完成這道新題。"),
    "correct_final": (
        "Correct. Your independent answer is saved.",
        "答對了。已儲存你的獨立作答紀錄。",
    ),
    "incorrect_final": (
        "Your answer is saved for review. You can finish for now.",
        "已儲存你的答案供溫習。你可以在這裏結束。",
    ),
    "bank_empty": (
        "I couldn’t prepare a similar question. You can try again or keep asking about this one.",
        "暫時未能準備類似的題目。你可以再試一次，或繼續討論這一題。",
    ),
    "learning_curiosity": (
        "We can use that idea to think about this skill. Which part of the question would you try first?",
        "我們可以用這個想法練習。你會先試做題目的哪一部分？",
    ),
    "exam_receipt": ("Your answer is saved.", "已儲存你的答案。"),
}


def message(code: str, locale: str) -> str:
    return (
        COPY[code][locale == "zh-HK"]
        if code in COPY
        else focus_feedback(code, locale) or COPY["start"][locale == "zh-HK"]
    )
