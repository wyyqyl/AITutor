"""One bounded, offline subprocess per untrusted file. Stdout is a private worker pipe."""

import base64
import hashlib
import io
import json
import logging
import math
import os
import re
import sys
from datetime import date
from pathlib import Path

MAX_PIXELS = 20_000_000
MAX_PAGES = 100
MAX_TEXT = 12_000


def limit_process():
    limit = 2 * 1024**3
    if os.name == "nt":
        import ctypes
        from ctypes import wintypes

        # JOBOBJECT_EXTENDED_LIMIT_INFORMATION, native-aligned for the 64-bit Python runtime.
        class Basic(ctypes.Structure):
            _fields_ = [
                ("times", ctypes.c_longlong * 2),
                ("flags", wintypes.DWORD),
                ("min", ctypes.c_size_t),
                ("max", ctypes.c_size_t),
                ("processes", wintypes.DWORD),
                ("mask", ctypes.c_size_t),
                ("priority", wintypes.DWORD),
                ("schedule", wintypes.DWORD),
            ]

        class Extended(ctypes.Structure):
            _fields_ = [
                ("basic", Basic),
                ("io", ctypes.c_ulonglong * 6),
                ("memory", ctypes.c_size_t),
                ("other", ctypes.c_size_t * 3),
            ]

        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.CreateJobObjectW.restype = wintypes.HANDLE
        job = wintypes.HANDLE(kernel.CreateJobObjectW(None, None))
        limits = Extended()
        limits.basic.flags = 0x100
        limits.memory = limit
        if not (
            job
            and kernel.SetInformationJobObject(job, 9, ctypes.byref(limits), ctypes.sizeof(limits))
            and kernel.AssignProcessToJobObject(job, wintypes.HANDLE(-1))
        ):
            raise RuntimeError("Parser resource limit unavailable")
    else:
        import resource

        resource.setrlimit(resource.RLIMIT_AS, (limit, limit))
        resource.setrlimit(resource.RLIMIT_CPU, (80, 80))

    def block_network(event, args):
        if event.startswith("socket."):
            raise PermissionError("Offline parsing only")

    sys.addaudithook(block_network)


def read_print(image):
    folder = os.getenv("MATERIAL_OCR_MODELS")
    if not folder or not Path(folder).is_dir():
        return []
    if not hasattr(read_print, "engine"):
        import numpy as np
        from rapidocr import RapidOCR

        params = {
            "Global.use_cls": False,
            "Global.log_level": "critical",
            "EngineConfig.onnxruntime.intra_op_num_threads": 1,
            "EngineConfig.onnxruntime.inter_op_num_threads": 1,
        }
        manifest = json.loads(
            Path(__file__).with_name("ocr_models.json").read_text(encoding="utf-8")
        )
        for name, model in manifest.items():
            path = Path(folder) / name
            if (
                not path.is_file()
                or hashlib.sha256(path.read_bytes()).hexdigest() != model["sha256"]
            ):
                return []
            params[f"{model['kind'].capitalize()}.model_path"] = str(path)
        read_print.engine = RapidOCR(params=params)
        read_print.array = np.asarray
    result = read_print.engine(read_print.array(image), use_cls=False)
    lines = []
    for i, value in enumerate(result.txts or ()):
        points = result.boxes[i]
        x = [min(1, max(0, float(p[0]) / image.width)) for p in points]
        y = [min(1, max(0, float(p[1]) / image.height)) for p in points]
        lines.append(
            {
                "text": value,
                "region": [min(x), min(y), max(x), max(y)],
                "score": float(result.scores[i]),
            }
        )
    return lines if len(lines) <= 500 else []


def classify_print(content):
    """Suggest a review category; only copy an unambiguous, explicitly labelled date."""
    first_lines = "\n".join(content.splitlines()[:4]).casefold()
    if any(
        label in first_lines
        for label in ("assessment", "exam scope", "test date", "考試", "默書範圍", "測驗")
    ):
        dates = set()
        for year, month, day in re.findall(
            r"(?<!\d)(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})(?:日)?(?!\d)", content
        ):
            try:
                dates.add(date(int(year), int(month), int(day)).isoformat())
            except ValueError:
                continue
        return "scope", dates.pop() if len(dates) == 1 else None
    if any(
        label in first_lines
        for label in ("vocabulary", "spelling list", "詞語表", "生字表", "詞彙")
    ):
        return "vocabulary", None
    if "?" in content or "？" in content:
        return "question", None
    return "text", None


def page_data(number, image, extracted, printed=True):
    image = image.convert("RGB")
    image.thumbnail((1500, 1500))
    content = extracted.strip()
    method = "pdf_text" if content else "manual"
    lines = []
    if not content and printed:
        try:
            lines = read_print(image)
            content = "\n".join(line["text"] for line in lines).strip()
        except (ImportError, OSError, RuntimeError, ValueError):
            content = ""
        method = "ocr" if content else "manual"
    if len(content) > MAX_TEXT:
        # Preserve the source for manual transcription instead of silently truncating it.
        content, method = "", "manual"
    image.thumbnail((1000, 1200))
    stream = io.BytesIO()
    image.save(stream, "JPEG", quality=72)
    kind, assessment_date = classify_print(content)
    return {
        "page": number,
        "text": content.replace("\x00", ""),
        "method": method,
        "kind": kind,
        "assessment_date": assessment_date,
        "region": [0, 0, 1, 1],
        "printed_lines": lines if content else [],
        "preview": base64.b64encode(stream.getvalue()).decode("ascii"),
    }


def passive_pdf(reader):
    from pypdf.generic import ArrayObject, DictionaryObject, IndirectObject

    forbidden = {
        "/OpenAction",
        "/AA",
        "/JS",
        "/JavaScript",
        "/EmbeddedFiles",
        "/EF",
        "/RichMedia",
        "/XFA",
        "/Launch",
        "/AcroForm",
        "/A",
    }
    todo = [reader.trailer["/Root"]]
    seen = set()
    visits = 0
    while todo:
        visits += 1
        if visits > 150_000:
            raise ValueError("complex PDF")
        obj = todo.pop()
        if isinstance(obj, IndirectObject):
            key = (obj.idnum, obj.generation)
            if key in seen:
                continue
            seen.add(key)
            obj = obj.get_object()
        if isinstance(obj, DictionaryObject):
            if forbidden.intersection(obj):
                raise ValueError("active document")
            todo.extend(obj.values())
        elif isinstance(obj, ArrayObject):
            todo.extend(obj)


def parse(path, mime, printed=True, preview=None):
    from PIL import Image, ImageOps

    if mime != "application/pdf":
        with Image.open(path, formats=["JPEG", "PNG"]) as source:
            if (
                source.format != {"image/jpeg": "JPEG", "image/png": "PNG"}[mime]
                or source.width * source.height > MAX_PIXELS
                or getattr(source, "n_frames", 1) != 1
            ):
                raise ValueError("unsupported photo")
            source.verify()
        with Image.open(path) as source:
            return [page_data(1, ImageOps.exif_transpose(source), "", printed)]

    import pypdfium2 as pdfium
    from pypdf import PdfReader

    reader = PdfReader(path, strict=True)
    if reader.is_encrypted or not 1 <= len(reader.pages) <= MAX_PAGES:
        raise ValueError("unsupported PDF")
    passive_pdf(reader)
    pages = []
    with pdfium.PdfDocument(str(path)) as document:
        if len(document) != len(reader.pages):
            raise ValueError("inconsistent page count")
        indices = range(len(reader.pages)) if preview is None else [preview - 1]
        for index in indices:
            if not 0 <= index < len(reader.pages):
                raise ValueError("page number")
            page = document[index]
            width, height = page.get_size()
            if not all(math.isfinite(v) and 0 < v <= 14400 for v in (width, height)):
                raise ValueError("page dimensions")
            bitmap = page.render(scale=min(2, 1500 / max(width, height)))
            try:
                image = bitmap.to_pil()
                if preview is not None:
                    buffer = io.BytesIO()
                    image.convert("RGB").save(buffer, format="JPEG", quality=86)
                    return {
                        "image": base64.b64encode(buffer.getvalue()).decode("ascii"),
                        "pages": len(reader.pages),
                    }
                pages.append(page_data(index + 1, image, reader.pages[index].extract_text() or ""))
            finally:
                bitmap.close()
                page.close()
            if sum(len(p["preview"]) + len(p["text"]) for p in pages) > 12 * 1024**2:
                raise ValueError("preview budget")
    return pages


if __name__ == "__main__":
    limit_process()
    logging.disable(logging.CRITICAL)
    try:
        kind = sys.argv[3] if len(sys.argv) > 3 else "printed"
        output = json.dumps(
            parse(
                Path(sys.argv[1]),
                sys.argv[2],
                kind != "ink",
                preview=int(kind.split(":")[1]) if kind.startswith("preview:") else None,
            ),
            ensure_ascii=True,
        )
        if len(output) + 2 > 16 * 1024**2:
            raise ValueError("result budget")
        print(output)
    except (ImportError, MemoryError):
        sys.exit(3)
    except Exception:
        # No names, text or parser messages in telemetry. A bad input stays quarantined.
        sys.exit(2)
