"""Exercise the deployment client against a temporary Git repository, entirely offline."""

import hashlib
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import deploy_vps


class DeploymentTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="AI Tutor ")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.web = self.root / "app/build/web"
        self.web.mkdir(parents=True)
        (self.root / "backend").mkdir()
        (self.root / "backend/api.py").write_text("# test")
        (self.root / "app/assets").mkdir()
        (self.root / "app/assets/firebase.json").write_text("{}")
        (self.root / ".gitignore").write_text("app/build/\napp/assets/firebase.json\n")
        self.git("init", "-q")
        self.git("add", ".")
        self.git(
            "-c",
            "user.name=Test",
            "-c",
            "user.email=test@example.org",
            "commit",
            "-qm",
            "fixture",
            "--no-gpg-sign",
        )
        self.stage = b"/home/ubuntu/.aitutor-deploy.A1b2C3"
        self.served = b"bundle"
        self.checks = []
        for name, value in (("ROOT", self.root), ("run", self.command)):
            override = patch.object(deploy_vps, name, value)
            override.start()
            self.addCleanup(override.stop)

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root).strip()

    def command(self, program, *args, cwd=None, capture=False):
        if program == "git":
            return self.git(*args)
        if program == "flutter" and args[0] == "build":
            (self.web / "main.dart.js").write_bytes(b"bundle")
            (self.web / ".DS_Store").touch()
            (self.web / "._main.dart.js").touch()
        elif program == "scp":
            self.scratch = cwd
            with tarfile.open(cwd / "backend.tar.gz") as archive:
                self.assertIn("backend/api.py", archive.getnames())
            with tarfile.open(cwd / "web.tar.gz") as archive:
                self.assertEqual(archive.getnames(), ["web", "web/main.dart.js"])
            self.assertNotIn(b"\r", (cwd / "deploy.sh").read_bytes())
        elif program == "ssh":
            if capture:
                return self.stage
            self.remote = args[-1]
        elif program == "curl":
            self.checks.append(args[-1])
            if "--output" in args:
                args[args.index("--output") + 1].write_bytes(self.served)

    def test_prepare_and_deploy(self):
        for prepare in (True, False):
            deploy_vps.deploy(prepare)
            self.assertTrue(
                self.remote.endswith(f" {hashlib.sha256(b'bundle').hexdigest()} {int(prepare)}")
            )
            self.assertEqual(len(self.checks), 0 if prepare else 2)
            self.assertFalse(self.scratch.exists())

    def test_rejects_untrusted_stage_and_wrong_public_bundle(self):
        self.served = b"stale"
        with self.assertRaisesRegex(SystemExit, "different web bundle"):
            deploy_vps.deploy(False)
        self.stage = b"/unexpected/path"
        with self.assertRaisesRegex(SystemExit, "staging directory"):
            deploy_vps.deploy(True)

    def test_dirty_sources_block_the_build(self):
        (self.root / "backend/uncommitted.py").touch()
        with self.assertRaisesRegex(SystemExit, "Commit"):
            deploy_vps.deploy(True)
        self.assertFalse((self.web / "main.dart.js").exists())
