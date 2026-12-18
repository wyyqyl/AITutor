"""Build the bundled Chinese dictation data and pronunciation recordings."""

import argparse
import gzip
import hashlib
import json
import re
import struct
import subprocess
import tarfile
import unicodedata
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from pathlib import Path, PurePosixPath
from tempfile import TemporaryDirectory
from urllib.request import urlopen
from zipfile import ZipFile

SOURCES = json.loads(Path(__file__).with_name("dictation_sources.json").read_text(encoding="utf-8"))
OUTPUT = Path(__file__).resolve().parents[1] / "app" / "assets" / "strokes"
VOCABULARY = "wordlists/inclusive/new/6.json"


def fetch(name, filename=None):
    source = SOURCES[name]
    if "url" in source:
        url = source["url"]
    elif filename:
        url = f"https://raw.githubusercontent.com/{source['repo']}/{source['revision']}/{filename}"
    else:
        url = f"https://codeload.github.com/{source['repo']}/zip/{source['revision']}"
    checksum = source["files"][filename] if filename else source["sha256"]
    with urlopen(url, timeout=30) as response:
        data = response.read(40_000_001)
    actual = hashlib.sha256(data).hexdigest()
    if len(data) > 40_000_000 or actual != checksum:
        raise ValueError(f"Unexpected download for {url} (SHA-256: {actual})")
    return data


def check_updates():
    for name, source in SOURCES.items():
        if "repo" not in source:
            print(f"{name}: pinned to {source['url']}")
            continue
        repo = source["repo"]
        revision = subprocess.run(
            ["git", "ls-remote", "--exit-code", f"https://github.com/{repo}.git", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
            timeout=25,
        ).stdout.split()[0]
        pinned = source["revision"]
        if revision == pinned:
            print(f"{name}: current at {pinned}")
        else:
            print(f"{name}: {pinned} -> {revision}")
            print(f"  Review https://github.com/{repo}/compare/{pinned}...{revision}")


def character_details():
    fields = {"kRSUnicode": 0, "kTotalStrokes": 1, "kMandarin": 2, "kCantonese": 3}
    details = {}
    with ZipFile(BytesIO(fetch("unihan"))) as archive:
        for name in ("Unihan_IRGSources.txt", "Unihan_Readings.txt"):
            for line in archive.read(name).decode().splitlines():
                if not line.startswith("U+"):
                    continue
                point, field, value = line.split("\t", 2)
                code = int(point[2:], 16)
                if field not in fields or not 0x3400 <= code <= 0x9FFF:
                    continue
                first = value.split()[0]
                if field == "kRSUnicode":
                    radical = int(first.split(".")[0].rstrip("'"))
                    first = unicodedata.normalize("NFKC", chr(0x2EFF + radical))
                elif field == "kTotalStrokes":
                    first = int(first)
                details.setdefault(chr(code), [None] * 4)[fields[field]] = first
    return details


def related_words():
    rows = json.loads(fetch("vocabulary", VOCABULARY))
    related = defaultdict(list)
    for row in sorted(rows, key=lambda entry: entry["frequency"] or float("inf")):
        for form in row["forms"]:
            word = form["traditional"]
            if not re.fullmatch(r"[\u3400-\u9fff]{2,4}", word):
                continue
            for letter in set(word):
                matches = related[letter]
                if len(matches) < 6 and word not in matches:
                    matches.append(word)
    if len(related) < 1000:
        raise ValueError("Related-word coverage dropped. Review the vocabulary source.")
    return related


def worksheet_outlines():
    source = SOURCES["worksheet"]
    project = f"{source['repo'].split('/')[-1]}-{source['revision']}/"
    outlines = {}
    with ZipFile(BytesIO(fetch("worksheet"))) as archive:
        provenance = json.loads(archive.read(project + "data/glyph_sources.json"))["glyphs"]
        for code, origin in provenance.items():
            point = int(code, 16)
            if origin not in {"EDB", "Edb.R"} or not 0x3400 <= point <= 0x9FFF:
                continue
            paths = json.loads(archive.read(f"{project}glyphs/{code}.json"))["s"]
            if not paths or any(not re.fullmatch(r"[MLCQZ., 0-9-]+", path) for path in paths):
                raise ValueError(f"Unexpected worksheet outline for U+{code.upper()}")
            outlines[chr(point)] = paths
    return outlines


def build_readings(output):
    """Index the bundled readings without loading stroke geometry during a search."""
    data = (output / "characters.bin").read_bytes()
    readings = {}
    for index in range(struct.unpack_from(">I", data)[0]):
        _, start, size = struct.unpack_from(">III", data, 4 + 12 * index)
        block = json.loads(gzip.decompress(data[start : start + size]))
        words = block.get("_words", {})
        for char, row in block.items():
            if len(char) == 1 and (row[2] or row[3]):
                examples = words.get(char, [])
                rank = (not bool(examples), not row[4], len(row) <= 5, -len(examples), char)
                readings[rank] = [row[2], row[3], examples[0] if examples else None]
    ordered = {key[-1]: readings[key] for key in sorted(readings)}
    content = json.dumps(ordered, ensure_ascii=False, separators=(",", ":")).encode()
    (output / "readings.json.gz").write_bytes(gzip.compress(content, mtime=0))


def build_characters(output, details):
    order_file = fetch("worksheet", "hk_order.js").decode("utf-8")
    orders = json.loads(order_file.removeprefix("window.HK_ORDER=").strip().rstrip(";"))
    (output / "Worksheet-MIT.txt").write_bytes(fetch("worksheet", "LICENSE"))
    (output / "Vocabulary-MIT.txt").write_bytes(fetch("vocabulary", "LICENSE"))
    blocks = defaultdict(dict)
    for character, info in details.items():
        blocks[ord(character) >> 9][character] = [*info, False]
    official = worksheet_outlines()
    reordered = 0
    with tarfile.open(fileobj=BytesIO(fetch("outlines"))) as archive:
        (output / "ARPHICPL.TXT").write_bytes(archive.extractfile("package/ARPHICPL.TXT").read())
        for entry in archive.getmembers():
            name = PurePosixPath(entry.name)
            character = name.stem
            if (
                name.suffix != ".json"
                or len(character) != 1
                or not 0x3400 <= ord(character) <= 0x9FFF
                or character in official
            ):
                continue
            paths = json.load(archive.extractfile(entry))["strokes"]
            if not paths or any(not re.fullmatch(r"[MLCQZ. 0-9-]+", path) for path in paths):
                raise ValueError(f"Unexpected outline for {character}")
            order = orders.get(character)
            use_order = order is not None and sorted(order) == list(range(len(paths)))
            if use_order:
                paths = [paths[index] for index in order]
                reordered += 1
            block = blocks[ord(character) >> 9]
            block[character] = [*block.get(character, [None] * 4)[:4], use_order, *paths]

    for character, paths in official.items():
        block = blocks[ord(character) >> 9]
        block[character] = [*block.get(character, [None] * 4)[:4], True, *paths]

    examples = related_words()
    for character, words in examples.items():
        block = blocks[ord(character) >> 9]
        block.setdefault(character, [None, None, None, None, False])
        block.setdefault("_words", {})[character] = words
    for index, block in blocks.items():
        notice = (
            "AI Tutor grouped Hong Kong EDB outlines from Chinese Worksheet and Hanzi Writer "
            "fallback outlines. _words contains Traditional forms from Complete HSK Vocabulary. "
            "See the notices and sources in README.md."
        )
        data = json.dumps(
            {"_notice": notice, **block}, ensure_ascii=False, sort_keys=True, separators=(",", ":")
        ).encode()
        if len(data) > 2 * 1024 * 1024:
            raise ValueError(f"Stroke block {index} exceeds the app's decode limit")
        blocks[index] = gzip.compress(data, mtime=0)
    offset = 4 + 12 * len(blocks)
    index = bytearray(struct.pack(">I", len(blocks)))
    for block, data in sorted(blocks.items()):
        index.extend(struct.pack(">III", block, offset, len(data)))
        offset += len(data)
    (output / "characters.bin").write_bytes(
        index + b"".join(data for _, data in sorted(blocks.items()))
    )
    build_readings(output)
    print(
        f"{len(blocks)} blocks, {len(official)} Hong Kong outlines, "
        f"{reordered} reordered fallbacks, {len(examples)} word indexes"
    )


def source_pinyin(reading):
    tone = ""
    letters = []
    for mark in unicodedata.normalize("NFD", reading.lower()):
        if mark in "\u0304\u0301\u030c\u0300":
            tone = str("\u0304\u0301\u030c\u0300".index(mark) + 1)
        elif mark == "\u0308" and letters and letters[-1] == "u":
            letters.append("u")
        else:
            letters.append(mark)
    return "".join(letters) + tone


def to_mp3(ffmpeg, audio):
    return subprocess.run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-i",
            "pipe:0",
            "-map_metadata",
            "-1",
            "-ac",
            "1",
            "-ar",
            "24000",
            "-c:a",
            "libmp3lame",
            "-b:a",
            "24k",
            "-f",
            "mp3",
            "pipe:1",
        ],
        input=audio,
        stdout=subprocess.PIPE,
        check=True,
    ).stdout


def build_pronunciations(output, details, ffmpeg):
    for language, source, extension, field, minimum in (
        ("cmn", "mandarin", ".mp3", 2, 1296),
        ("yue", "cantonese", ".opus", 3, 1756),
    ):
        values = sorted({entry[field] for entry in details.values() if entry[field]})
        supplement = (
            {
                PurePosixPath(path).stem.removeprefix("cmn-"): path
                for path in SOURCES["mandarin_supplement"]["files"]
            }
            if language == "cmn"
            else {}
        )
        with ZipFile(BytesIO(fetch(source))) as archive:
            clips = {
                PurePosixPath(name).stem: name
                for name in archive.namelist()
                if name.endswith(extension)
            }
            keys = {
                reading: source_pinyin(reading) if language == "cmn" else reading
                for reading in values
            }
            matched = [
                (reading, key) for reading, key in keys.items() if key in clips or key in supplement
            ]
            if len(matched) < minimum:
                raise ValueError(
                    f"{language} clip coverage dropped to {len(matched)} of {len(values)}"
                )

            def render(key):
                if key in clips:
                    return to_mp3(ffmpeg, archive.read(clips[key]))
                return fetch("mandarin_supplement", supplement[key])

            with ZipFile(output / f"{language}.zip", "w") as packed, ThreadPoolExecutor(6) as pool:
                audio = pool.map(render, (key for _, key in matched))
                for (reading, _), mp3 in zip(matched, audio, strict=True):
                    if not re.fullmatch(r"[^/\\.]+", reading) or not mp3:
                        raise ValueError(f"Invalid {language} recording for {reading}")
                    with packed.open(f"{reading}.mp3", "w") as destination:
                        destination.write(mp3)
            print(f"{language}: {len(matched)} of {len(values)} readings")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-updates", action="store_true", help="list newer Git revisions")
    parser.add_argument("--ffmpeg", default="ffmpeg", help="path to FFmpeg with libmp3lame")
    parser.add_argument("--output", type=Path, default=OUTPUT, help="destination for built assets")
    args = parser.parse_args()
    if args.check_updates:
        check_updates()
        return
    args.output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as directory:
        stage = Path(directory)
        details = character_details()
        build_characters(stage, details)
        build_pronunciations(stage, details, args.ffmpeg)
        for file in stage.iterdir():
            file.replace(args.output / file.name)


if __name__ == "__main__":
    main()
