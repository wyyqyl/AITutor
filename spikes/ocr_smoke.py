"""Run a printed synthetic worksheet through RapidOCR using local model files."""

import json
import resource
import sys
from pathlib import Path
from time import perf_counter

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from rapidocr import RapidOCR


EXPECTED = ("晴天和眼睛", "繁體中文練習", "English spelling", "16 + 18 = 34")


def main(asset_dir: Path) -> None:
    font = ImageFont.truetype(asset_dir / "font.ttc", 48)
    worksheet = Image.new("RGB", (750, 360), "white")
    draw = ImageDraw.Draw(worksheet)
    for index, line in enumerate(EXPECTED):
        draw.text((40, 24 + index * 76), line, font=font, fill="black")

    started = perf_counter()
    engine = RapidOCR(params={
        "Det.model_path": str(asset_dir / "PP-OCRv6_det_small.onnx"),
        "Rec.model_path": str(asset_dir / "PP-OCRv6_rec_small.onnx"),
        "EngineConfig.onnxruntime.intra_op_num_threads": 1,
        "EngineConfig.onnxruntime.inter_op_num_threads": 1,
    })
    result = engine(np.asarray(worksheet), use_cls=False)
    wall_seconds = perf_counter() - started
    detected = tuple(result.txts or ())
    print(json.dumps({
        "expected": EXPECTED,
        "actual": detected,
        "scores": result.scores,
        "matches_ignoring_whitespace": [
            "".join(expected.split()) == "".join(actual.split())
            for expected, actual in zip(EXPECTED, detected)
        ],
        "wall_seconds_including_model_load": round(wall_seconds, 3),
        "peak_rss_mib": round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024, 1),
    }, ensure_ascii=True))
    if not detected:
        raise SystemExit("OCR returned no text")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
