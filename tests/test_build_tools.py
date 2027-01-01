#!/usr/bin/env python3
"""
Tests for tools/build.py and tools/check_sync.py. Standard library only; needs bash.
Each test works on a throwaway copy of the repo, so nothing in your checkout changes.

    python3 tests/test_build_tools.py
"""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
COPY = ("tools", "stack", "python-setup", "win-setup")


def sh(root, script, *args):
    r = subprocess.run([sys.executable, str(root / "tools" / script), *args], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


class Tools(unittest.TestCase):
    def setUp(self):
        self.td = tempfile.TemporaryDirectory()
        self.root = Path(self.td.name)
        for d in COPY:
            shutil.copytree(REPO / d, self.root / d, ignore=shutil.ignore_patterns("__pycache__"))
        # copytree keeps the source permissions; a read-only file in your checkout must not stop the tests editing their copy
        for f in self.root.rglob("*"):
            f.chmod(f.stat().st_mode | 0o200)

    def tearDown(self):
        self.td.cleanup()

    def edit(self, rel, fn):
        p = self.root / rel
        p.write_bytes(fn(p.read_bytes().decode()).encode())

    def test_in_sync_and_build_is_idempotent(self):
        self.assertEqual(sh(self.root, "check_sync.py")[0], 0)
        before = {p: p.read_bytes() for p in self.root.rglob("*") if p.is_file() and "__pycache__" not in p.parts}
        self.assertEqual(sh(self.root, "build.py")[0], 0)
        after = {p: p.read_bytes() for p in before}
        self.assertEqual(before, after)

    def test_stack_edit_is_drift_until_built(self):
        self.edit("stack/deploy.sh", lambda t: t + "# new line\n")
        self.assertEqual(sh(self.root, "check_sync.py")[0], 1)
        self.assertEqual(sh(self.root, "build.py", "--check")[0], 1)
        self.assertEqual(sh(self.root, "build.py")[0], 0)
        code, out = sh(self.root, "check_sync.py")
        self.assertEqual(code, 0, out)
        self.assertIn("# new line", (self.root / "python-setup/bluetti-pie-setup.py").read_text())
        self.assertIn("# new line", (self.root / "win-setup/Bluetti-Pie-Windows-GUI.ps1").read_bytes().decode())

    def test_hand_edit_of_generated_region_is_caught_and_repaired(self):
        self.edit("python-setup/bluetti-pie-setup.py", lambda t: t.replace("restart: unless-stopped", "restart: always"))
        self.assertEqual(sh(self.root, "check_sync.py")[0], 1)
        sh(self.root, "build.py")
        self.assertEqual(sh(self.root, "check_sync.py")[0], 0)

    def test_route_specific_edit_outside_region_is_caught(self):
        self.edit("win-setup/Bluetti-Pie-Windows-GUI.ps1", lambda t: t.replace("rfkill unblock bluetooth", "rfkill unblock all"))
        code, out = sh(self.root, "check_sync.py")
        self.assertEqual(code, 1)
        self.assertIn("routes differ", out)

    def test_mode_change_in_manifest(self):
        self.edit("stack/MANIFEST", lambda t: t.replace("deploy.sh                                  /opt/bluetti-stack/deploy.sh                                  0755",
                                                        "deploy.sh /opt/bluetti-stack/deploy.sh 0700"))
        self.assertEqual(sh(self.root, "check_sync.py")[0], 1)
        sh(self.root, "build.py")
        self.assertEqual(sh(self.root, "check_sync.py")[0], 0)

    def test_new_file_must_be_in_both_routes(self):
        # newline="\n": on Windows the default would write CRLF, which the build refuses for another reason
        (self.root / "stack/extra.conf").write_text("hello\n", newline="\n")
        self.edit("stack/MANIFEST", lambda t: t + "extra.conf /opt/bluetti-stack/extra.conf 0644\n")
        self.assertEqual(sh(self.root, "check_sync.py")[0], 1)
        sh(self.root, "build.py")
        code, out = sh(self.root, "check_sync.py")
        self.assertEqual(code, 0, out)
        self.assertIn("10 files", out)

    def test_cr_line_endings_preserved_in_ps1(self):
        self.edit("stack/compose.yaml", lambda t: t + "# c\n")
        sh(self.root, "build.py")
        raw = (self.root / "win-setup/Bluetti-Pie-Windows-GUI.ps1").read_bytes()
        self.assertEqual(raw.count(b"\n"), raw.count(b"\r\n"), "every LF must be CRLF")

    def test_rejects_unembeddable_content(self):
        for bad, why in ((b"caf\xc3\xa9\n", "non-ASCII"), (b"a\r\nb\n", "CR"), (b"a\n\n", "blank line at end"),
                         (b"a\n   \nb\n", "whitespace-only"), (b"a\n'@\nb\n", "here-string end"), (b"a", "no newline"),
                         (b"a\n# <<< GENERATED <<<\nb\n", "marker line")):
            (self.root / "stack/repos.conf").write_bytes(bad)
            code, out = sh(self.root, "build.py")
            self.assertEqual(code, 2, f"{why}: {out}")
            self.assertNotIn("rebuilt", out, why)

    def test_missing_markers(self):
        self.edit("python-setup/bluetti-pie-setup.py", lambda t: t.replace("# <<< GENERATED <<<", "#"))
        self.assertEqual(sh(self.root, "build.py")[0], 2)

    def test_support_bundle_drift(self):
        for rel in ("python-setup/bluetti-pie-manage.py", "win-setup/Bluetti-Pie-Windows-Manage.ps1"):
            dst = self.root / rel
            dst.unlink(missing_ok=True)
            shutil.copyfile(REPO / rel, dst)
        self.assertEqual(sh(self.root, "check_sync.py")[0], 0)
        self.edit("python-setup/bluetti-pie-manage.py", lambda t: t.replace('mkdir -p "$B"', 'mkdir -p "$B" "$B/x"', 1))
        self.assertEqual(sh(self.root, "check_sync.py")[0], 1)

    def test_restore_script_drift(self):
        for rel in ("python-setup/bluetti-pie-manage.py", "win-setup/Bluetti-Pie-Windows-Manage.ps1"):
            dst = self.root / rel
            dst.unlink(missing_ok=True)
            shutil.copyfile(REPO / rel, dst)
        self.assertEqual(sh(self.root, "check_sync.py")[0], 0)
        self.edit("win-setup/Bluetti-Pie-Windows-Manage.ps1", lambda t: t.replace("    exit 9", "    exit 8", 1))
        code, out = sh(self.root, "check_sync.py")
        self.assertEqual(code, 1, out)
        self.assertIn("restore script differs", out)

    def test_reserved_user_names_drift(self):
        self.assertEqual(sh(self.root, "check_sync.py")[0], 0)
        self.edit("python-setup/bluetti-pie-setup.py", lambda t: t.replace('frozenset(("root", ', 'frozenset((', 1))
        code, out = sh(self.root, "check_sync.py")
        self.assertEqual(code, 1, out)
        self.assertIn("reserved user names differ", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
