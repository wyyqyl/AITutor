import argparse
import json
from pathlib import Path

from app.main import app

SNAPSHOT = Path(__file__).resolve().parents[2] / "contracts" / "openapi.json"


def snapshot() -> str:
    return json.dumps(app.openapi(), ensure_ascii=False, indent=2, sort_keys=True) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    arguments = parser.parse_args()
    expected = snapshot()
    if arguments.check:
        if not SNAPSHOT.is_file() or SNAPSHOT.read_text(encoding="utf-8") != expected:
            raise SystemExit("OpenAPI contract drift. Run python -m app.openapi_snapshot.")
    else:
        SNAPSHOT.parent.mkdir(exist_ok=True)
        SNAPSHOT.write_text(expected, encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
