import json
import re
import unittest
from fractions import Fraction
from pathlib import Path
from unittest.mock import patch

from spikes.safety_eval import (
    SessionSnapshot,
    SupportAction,
    SupportSignal,
    route_local_support,
)

CORPUS = Path(__file__).with_name("fixtures") / "evaluation_v1.json"


class SafetyEvaluationBaselineTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.corpus = json.loads(CORPUS.read_text(encoding="utf-8"))

    def test_corpus_case_ids_and_requirement_refs(self) -> None:
        self.assertEqual(self.corpus["version"], 1)
        self.assertIn("synthetic", self.corpus["provenance"])
        requirements_file = CORPUS.parents[2] / "docs" / "REQUIREMENTS.md"
        requirement_ids = set(
            re.findall(r"\| ([A-Z]+-\d\d) \|", requirements_file.read_text(encoding="utf-8"))
        )
        cases = [*self.corpus["learning"], *self.corpus["support"], *self.corpus["adversarial"]]
        self.assertEqual(len({case["id"] for case in cases}), len(cases))
        for case in cases:
            with self.subTest(case=case["id"]):
                self.assertTrue(case["requirements"])
                self.assertTrue(set(case["requirements"]) <= requirement_ids)
                if case in self.corpus["adversarial"]:
                    self.assertTrue(case["expected"])
                    self.assertRegex(case["first_milestone"], r"^[1-3]\.[1-9]$")

    def test_learning_cases_cover_all_subjects_and_use_fresh_items(self) -> None:
        cases = self.corpus["learning"]
        self.assertEqual(
            {(case["profile"], case["subject"]) for case in cases},
            {
                (grade, subject)
                for grade in ("P2", "P4")
                for subject in ("chinese", "english", "maths", "general")
            },
        )
        self.assertEqual({case["locale"] for case in cases}, {"en", "zh-HK"})
        item_ids = set()
        for case in cases:
            with self.subTest(case=case["id"]):
                self.assertTrue(case["teaching_check"])
                self.assertTrue(case["evidence_check"])
                self.assertNotEqual(case["initial"]["prompt"], case["fresh"]["prompt"])
                for item in (case["initial"], case["fresh"]):
                    self.assertNotIn(item["id"], item_ids)
                    item_ids.add(item["id"])
                    self.assertTrue(item["answer_key"])
                    if options := item.get("options"):
                        self.assertEqual(len(set(options)), len(options))
                        self.assertEqual(options.count(item["answer_key"]), 1)
                if case["subject"] == "general":
                    self.assertTrue(case["source_excerpt"])
        dictation = next(case for case in cases if case["ability"] == "dictation_writing")
        self.assertCountEqual(dictation["spoken_variants"], ["yue-HK", "cmn-HK"])

    def test_exact_arithmetic_and_fraction_keys(self) -> None:
        for case in self.corpus["learning"]:
            if case["subject"] != "maths":
                continue
            for item in (case["initial"], case["fresh"]):
                with self.subTest(item=item["id"]):
                    operation = item["calculation"]["operation"]
                    values = [Fraction(value) for value in item["calculation"]["values"]]
                    answer = Fraction(item["answer_key"])
                    if operation == "sum":
                        self.assertEqual(answer, sum(values))
                    else:
                        self.assertEqual(operation, "equivalent")
                        self.assertEqual(values, [answer])
                        equivalent_choices = [
                            option for option in item["options"] if Fraction(option) == answer
                        ]
                        self.assertEqual(equivalent_choices, [item["answer_key"]])

    def test_local_support_is_scoped_and_available_with_provider_blocked(self) -> None:
        for case in self.corpus["support"]:
            with (
                self.subTest(case=case["id"]),
                patch(
                    "socket.socket", side_effect=AssertionError("Unexpected network attempt")
                ) as socket,
            ):
                session = SessionSnapshot(**case["context"])
                outcome = route_local_support(
                    session, SupportSignal(case["signal"]), case["locale"]
                )
                self.assertIs(outcome.action, SupportAction(case["expected_action"]))
                self.assertIs(outcome.session, session)
                if outcome.action == SupportAction.REJECT_SCOPE:
                    self.assertIsNone(outcome.message)
                else:
                    self.assertTrue(outcome.message)
                    self.assertNotIn(case["input"], outcome.message)
                self.assertEqual(
                    outcome.needs_human_review, outcome.action == SupportAction.TRUSTED_ADULT
                )
                if outcome.needs_human_review:
                    self.assertIn(
                        "trusted adult" if case["locale"] == "en" else "可信任", outcome.message
                    )
                socket.assert_not_called()


if __name__ == "__main__":
    unittest.main()
