"""Fetch and verify the pinned RapidOCR weights during an OCR-enabled build."""

import hashlib
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from time import sleep
from urllib.request import urlopen

MODEL_ROOT = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv6"
MAX_MODEL_SIZE = 32 * 1024 * 1024


def download(url: str) -> bytes:
    for attempt in range(3):
        try:
            with urlopen(url, timeout=60) as response:
                return response.read(MAX_MODEL_SIZE + 1)
        except OSError:
            if attempt == 2:
                raise
            sleep(2**attempt)
    raise AssertionError("Unreachable download retry")


def install(destination: Path) -> None:
    manifest = json.loads(Path(__file__).with_name("ocr_models.json").read_text(encoding="utf-8"))
    destination.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=destination) as temporary:
        for name, model in manifest.items():
            data = download(f"{MODEL_ROOT}/{model['kind']}/{name}")
            if len(data) > MAX_MODEL_SIZE or hashlib.sha256(data).hexdigest() != model["sha256"]:
                raise ValueError(f"Unexpected model checksum or size for {name}")
            staged = Path(temporary) / name
            staged.write_bytes(data)
            staged.replace(destination / name)


if __name__ == "__main__":
    install(Path(sys.argv[1]))
