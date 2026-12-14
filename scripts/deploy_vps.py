"""Build the committed AI Tutor release and deploy it to the existing VPS."""

import argparse
import hashlib
import re
import shutil
import subprocess
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = "ubuntu@v1.stephen.bid"
SITE = "https://tutor.stephen.bid"
SSH_OPTIONS = ("-o", "BatchMode=yes", "-o", "ConnectTimeout=12")


def run(program, *args, cwd=ROOT, capture=False):
    # Resolve Flutter and Dart's .bat launchers on Windows without a shell.
    executable = shutil.which(program)
    if not executable:
        raise SystemExit(f"Missing {program}. Install it and add it to PATH.")
    result = subprocess.run(
        [executable, *args], cwd=cwd, check=True, stdout=subprocess.PIPE if capture else None
    )
    if capture:
        return result.stdout.strip()


def clean_commit():
    if run(
        "git",
        "status",
        "--porcelain",
        "--untracked-files=normal",
        "--",
        "app",
        "backend",
        capture=True,
    ):
        raise SystemExit("Commit your app and backend changes before deploying.")
    return run("git", "rev-parse", "--short=12", "HEAD", capture=True).decode("ascii")


def web_file(entry):
    name = Path(entry.name).name
    if name == ".DS_Store" or name.startswith("._"):
        return None
    return entry


def deploy(prepare_only):
    commit = clean_commit()
    if run(
        "git",
        "ls-tree",
        "--name-only",
        "-r",
        commit,
        "--",
        "backend/.env",
        "backend/secrets",
        capture=True,
    ):
        raise SystemExit("The selected commit contains private backend configuration.")
    app = ROOT / "app"
    if not (app / "assets/firebase.json").is_file():
        raise SystemExit("Set up the public app/assets/firebase.json before deploying.")
    if not prepare_only and not shutil.which("curl"):
        raise SystemExit("Install curl for the post-deployment checks.")

    run("flutter", "pub", "get", "--enforce-lockfile", cwd=app)
    run("dart", "run", "build_runner", "build", cwd=app)
    run("flutter", "build", "web", "--no-pub", cwd=app)
    if clean_commit() != commit:
        raise SystemExit("HEAD changed during the web build. Run the deployment again.")

    web = app / "build/web"
    digest = hashlib.sha256((web / "main.dart.js").read_bytes()).hexdigest()
    with tempfile.TemporaryDirectory(prefix="aitutor-deploy-") as directory:
        scratch = Path(directory)
        run(
            "git",
            "-c",
            "core.autocrlf=false",
            "archive",
            "--format=tar.gz",
            "--output",
            scratch / "backend.tar.gz",
            commit,
            "backend",
        )
        with tarfile.open(scratch / "web.tar.gz", "w:gz") as archive:
            archive.add(web, arcname="web", filter=web_file)
        # Normalize CRLF from Windows checkouts before Bash reads the script.
        remote = Path(__file__).with_name("deploy_vps_remote.sh").read_text(encoding="utf-8")
        (scratch / "deploy.sh").write_bytes(remote.encode("utf-8"))

        stage = run(
            "ssh",
            *SSH_OPTIONS,
            TARGET,
            "umask 077; mktemp -d /home/ubuntu/.aitutor-deploy.XXXXXX",
            capture=True,
        ).decode("ascii")
        if not re.fullmatch(r"/home/ubuntu/\.aitutor-deploy\.[A-Za-z0-9]{6}", stage):
            raise SystemExit("The server did not return the expected staging directory.")
        print(f"Staging {commit} on the VPS at {stage}", flush=True)
        # Relative upload names avoid Windows drive letters in SCP's host:path syntax.
        run(
            "scp",
            *SSH_OPTIONS,
            "backend.tar.gz",
            "web.tar.gz",
            "deploy.sh",
            f"{TARGET}:{stage}/",
            cwd=scratch,
        )
        run(
            "ssh",
            *SSH_OPTIONS,
            TARGET,
            f"bash {stage}/deploy.sh {stage} {commit} {digest} {int(prepare_only)}",
        )
        if prepare_only:
            return

        run("curl", "-fsS", "--retry", "3", "--max-time", "20", f"{SITE}/api/v1/health/ready")
        served = scratch / "served.js"
        run(
            "curl",
            "-fsS",
            "--retry",
            "3",
            "--max-time",
            "30",
            "--output",
            served,
            f"{SITE}/main.dart.js",
        )
        if hashlib.sha256(served.read_bytes()).hexdigest() != digest:
            raise SystemExit(
                f"The VPS is updated, but {SITE} serves a different web bundle. Check the proxy cache."
            )
        print(f"\nVerified {commit} at {SITE}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--prepare-only",
        action="store_true",
        help="Stage and test the build on the VPS without switching live services.",
    )
    try:
        deploy(parser.parse_args().prepare_only)
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error)) from None
