"""Manually evaluate teaching quality with a fixed synthetic case and one billed request."""

import argparse
import asyncio

from app.tutor.external import EvaluationError, EvaluationRoute, evaluate_addition

CASES = {"addition": (26, 38), "carry": (47, 28)}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=CASES, default="addition")
    parser.add_argument(
        "--send-synthetic",
        action="store_true",
        help="Authorize one request to the configured eligible adult evaluation route.",
    )
    args = parser.parse_args()
    if not args.send_synthetic:
        parser.error("Select --send-synthetic to authorize the configured outbound request.")
    try:
        route = EvaluationRoute.from_environment()
        example = asyncio.run(evaluate_addition(route, CASES[args.case]))
    except (ValueError, EvaluationError) as error:
        raise SystemExit(str(error)) from None
    for index, step in enumerate(example.steps, start=1):
        print(f"{index}. {step}")
    a, b = example.addends
    print(f"Hint — {example.hint}")
    print(f"Independent check — {a} + {b} = ?")


if __name__ == "__main__":
    main()
