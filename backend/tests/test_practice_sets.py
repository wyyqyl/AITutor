import pytest
from pydantic import ValidationError

from app.practice_sets import contracts as dto
from app.practice_sets.rules import reveals_answer


@pytest.mark.parametrize(
    "question",
    [
        {"prompt": "Where does the bird rest?", "choices": ["Nest", "Pond"], "correct_choice": 0},
        {"calculation": {"operation": "add", "operands": [4, 6]}},
    ],
)
def test_question_requires_explicit_format(question):
    with pytest.raises(ValidationError, match="format"):
        dto.QuestionDraft.model_validate(question)


@pytest.mark.parametrize(
    "prompt, answer, revealed",
    [
        ("哪個字是「山」？", "山", True),
        ("Which action is ‘run’?", "run", True),
        ("A runner is on the track. What will that person do?", "run", False),
        ("A pond froze overnight.\n\nWhat state was the water in?", "solid", False),
        ("Water changes to ice. Answer: solid.\n\nWhat state was the water in?", "solid", True),
        ("The ice is solid.\n\nHow is the water described?", "solid", False),
    ],
)
def test_question_echo_checks_the_stem(prompt, answer, revealed):
    item = dto.QuestionDraft(
        format="single_choice", prompt=prompt, choices=["something else", answer], correct_choice=1
    )
    assert reveals_answer(item) is revealed
