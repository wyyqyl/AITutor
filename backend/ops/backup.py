"""Capture an encrypted, consistent Compose backup or a current deletion journal."""

import argparse
import hashlib
import json
import re
import subprocess
from datetime import UTC, datetime
from pathlib import Path

MATERIAL_ROOT = "/var/lib/aitutor/materials"


def encrypt_from(command: list[str], recipient: str, target: Path) -> None:
    pending = target.with_suffix(".partial")
    try:
        with subprocess.Popen(command, stdout=subprocess.PIPE) as source:
            assert source.stdout is not None
            encrypted = subprocess.run(
                ["gpg", "--batch", "--encrypt", "--recipient", recipient, "--output", str(pending)],
                stdin=source.stdout,
                check=False,
            )
            source.stdout.close()
            if encrypted.returncode or source.wait():
                raise RuntimeError("The source or encryption command failed")
        pending.replace(target)
    finally:
        pending.unlink(missing_ok=True)


def backup(options: argparse.Namespace) -> Path:
    base = ["docker", "compose", "--project-name", options.project]
    for file in options.compose_file:
        base.extend(["--file", str(file.resolve())])
    if options.env_file:
        base.extend(["--env-file", str(options.env_file.resolve())])
    timestamp = datetime.now(UTC)
    prefix = "journal" if options.journal_only else "aitutor"
    destination = options.destination.resolve() / f"{prefix}-{timestamp:%Y%m%dT%H%M%SZ}"
    destination.mkdir(mode=0o700, parents=True, exist_ok=False)
    postgres = [*base, "exec", "-T", "postgres"]
    worker = [*base, "run", "--rm", "--no-deps", "-T", "worker"]
    running = []
    if not options.journal_only:
        running = subprocess.check_output(
            [*base, "ps", "--status", "running", "--services", "api", "worker"], text=True
        ).split()
    try:
        if running:
            subprocess.run([*base, "stop", *running], check=True)
        unfinished = subprocess.check_output(
            [
                *postgres,
                "psql",
                "-X",
                "-Atq",
                "-v",
                "ON_ERROR_STOP=1",
                "-U",
                options.db_user,
                "-d",
                options.db_name,
                "-c",
                "SELECT count(*) FROM child_deletions WHERE files_removed_at IS NULL",
            ],
            text=True,
        ).strip()
        if unfinished != "0":
            raise RuntimeError("Deletion cleanup is pending. Retry after the worker has caught up")
        if options.journal_only:
            stream = [
                *worker,
                "sh",
                "-ec",
                'mkdir -p "$MATERIAL_ROOT/.child-deletions"; '
                'exec tar -C "$MATERIAL_ROOT" -cf - .child-deletions',
            ]
            encrypt_from(stream, options.recipient, destination / "deletions.tar.gpg")
        else:
            encrypt_from(
                [
                    *postgres,
                    "pg_dump",
                    "-Fc",
                    "--no-owner",
                    "--no-privileges",
                    "-U",
                    options.db_user,
                    "-d",
                    options.db_name,
                ],
                options.recipient,
                destination / "database.dump.gpg",
            )
            encrypt_from(
                [*worker, "tar", "-C", MATERIAL_ROOT, "-cf", "-", "."],
                options.recipient,
                destination / "materials.tar.gpg",
            )
        manifest = {
            "created_at": timestamp.isoformat(),
            "files": {},
        }
        for file in sorted(destination.glob("*.gpg")):
            with file.open("rb") as stream:
                manifest["files"][file.name] = hashlib.file_digest(stream, "sha256").hexdigest()
        (destination / "manifest.json").write_text(
            json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
        )
    finally:
        if running:
            subprocess.run([*base, "start", *running], check=True)
    return destination


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument(
        "--recipient", required=True, help="Verified OpenPGP public-key fingerprint"
    )
    parser.add_argument("--project", required=True, help="Explicit Docker Compose project name")
    parser.add_argument("--compose-file", type=Path, action="append", default=[])
    parser.add_argument("--env-file", type=Path)
    parser.add_argument("--db-user", default="learning_companion")
    parser.add_argument("--db-name", default="learning_companion")
    parser.add_argument("--journal-only", action="store_true")
    options = parser.parse_args()
    if not re.fullmatch(r"[0-9A-Fa-f]{40}|[0-9A-Fa-f]{64}", options.recipient):
        parser.error("Provide the full verified recipient fingerprint")
    try:
        result = backup(options)
    except (OSError, subprocess.CalledProcessError, RuntimeError) as error:
        raise SystemExit(
            f"Backup incomplete. Use only a directory with a finished manifest. {error}"
        ) from None
    print(result)


if __name__ == "__main__":
    main()
