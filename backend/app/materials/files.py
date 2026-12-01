import hashlib
import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from uuid import UUID

MAX_BYTES = 25 * 1024 * 1024
TYPES = {
    ".pdf": "application/pdf",
    ".png": "image/png",
    ".jpeg": "image/jpeg",
    ".jpg": "image/jpeg",
}
SIGNATURES = {
    "application/pdf": b"%PDF-",
    "image/png": b"\x89PNG\r\n\x1a\n",
    "image/jpeg": b"\xff\xd8\xff",
}


def file_path(root: Path, household: UUID, child: UUID, digest: str) -> Path:
    return root / str(household) / str(child) / digest


def publish(path: Path, data: bytes | bytearray) -> None:
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == path.name:
        return
    staged = NamedTemporaryFile(dir=path.parent, delete=False)
    temp = Path(staged.name)
    try:
        with staged:
            staged.write(data)
            staged.flush()
            os.fsync(staged.fileno())
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)
