#!/usr/bin/env python3
"""
tools/check_sync.py - fail if the setup routes have drifted from stack/ or from each other.

It does not trust build.py. It extracts what each route would really write to the Pi
(Python route: by calling render_user_data(); Windows route: by reassembling the
$UserTemplate here-strings the way the script does) and compares:

  1. every file in stack/MANIFEST is embedded, byte-for-byte, with the right mode, and
     nothing else is embedded;
  2. the two routes produce the same complete cloud-init user-data (packages, users,
     runcmd as well as write_files);
  3. the generated regions are up to date (build.py --check);
  4. stack/ scripts pass bash -n / py_compile (when bash / python are available);
  5. the Windows and Python support-bundle scripts match, apart from the one known
     Windows-only cleanup line; the restore scripts match exactly; and both setup
     tools refuse the same reserved user names.

Usage:  python3 tools/check_sync.py        exit 0 = in sync, 1 = drift, 2 = tool error
Standard library only.
"""
from __future__ import annotations

import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
import types
from pathlib import Path

# Never read or write cached bytecode: it is keyed on mtime (whole seconds) and size, so a same-size
# edit made in the same second as a build could be checked as if it had not happened.
sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build  # noqa: E402

ROOT = build.ROOT
PH = {"host": "ZZHOSTZZ", "user": "ZZUSERZZ", "hash": "ZZHASHZZ"}

problems: list[str] = []


def fail(msg: str) -> None:
    problems.append(msg)
    print(f"  FAIL  {msg}")


def ok(msg: str) -> None:
    print(f"  ok    {msg}")


def split_write_files(text: str) -> dict[str, tuple[str, str]]:
    """{path: (mode, content)} from cloud-init text with 2-space write_files list items."""
    out: dict[str, tuple[str, str]] = {}
    lines = text.split("\n")
    i = 0
    while i < len(lines):
        m = re.match(r"  - path: (\S+)$", lines[i])
        if not m:
            i += 1
            continue
        path = m.group(1)
        pm = re.match(r'    permissions: "(\d+)"$', lines[i + 1])
        if not pm or lines[i + 2] != "    content: |":
            raise ValueError(f"unexpected write_files layout near {path}")
        i += 3
        body: list[str] = []
        while i < len(lines) and (lines[i].startswith("      ") or lines[i] == ""):
            body.append(lines[i][6:])
            i += 1
        while body and body[-1] == "":
            body.pop()
        out[path] = (pm.group(1), "\n".join(body) + "\n")
    return out


def py_route() -> str:
    path = build.PY_TARGET
    mod = types.ModuleType("bluetti_setup_under_test")
    mod.__file__ = str(path)
    exec(compile(path.read_text(encoding="utf-8"), str(path), "exec"), mod.__dict__)  # source, not a cached .pyc
    return mod.render_user_data(PH["host"], PH["user"], PH["hash"])


def ps_route() -> str:
    src = build.PS_TARGET.read_bytes().decode("utf-8").replace("\r\n", "\n")
    parts = {}
    for name in ("UserHead", "UserStack", "UserTail"):
        m = re.search(r"^\$" + name + r" = @'\n(.*?)\n'@$", src, re.S | re.M)
        if not m:
            raise ValueError(f"${name} here-string not found in {build.PS_TARGET.name}")
        parts[name] = m.group(1)
    join = '$UserTemplate = $UserHead + "`n" + $UserStack + "`n`n" + $UserTail'
    if join not in src:
        raise ValueError(f"assembly line changed in {build.PS_TARGET.name}; expected: {join}")
    tpl = parts["UserHead"] + "\n" + parts["UserStack"] + "\n\n" + parts["UserTail"]
    # Same placeholder values as py_route, and the same tidy-up New-UserData does.
    tpl = tpl.replace("ZZHOSTZZ", PH["host"]).replace("ZZUSERZZ", PH["user"]).replace("ZZHASHZZ", PH["hash"])
    return tpl.rstrip("\r\n") + "\n"


def compare_to_stack(label: str, cloud: str, files: list[tuple[str, str, str]]) -> None:
    got = split_write_files(cloud)
    want = {dest: (mode, text) for dest, mode, text in files}
    for dest, (mode, text) in want.items():
        if dest not in got:
            fail(f"{label}: {dest} is not embedded")
        elif got[dest][1] != text:
            fail(f"{label}: {dest} differs from stack/ content")
        elif got[dest][0] != mode:
            fail(f"{label}: {dest} mode {got[dest][0]} != {mode}")
    for dest in got:
        if dest not in want:
            fail(f"{label}: {dest} is embedded but not listed in stack/MANIFEST")
    if not any(p.startswith(f"{label}:") for p in problems):
        ok(f"{label}: {len(want)} files match stack/ (content and mode)")


def check_bundle() -> None:
    py = ROOT / "python-setup" / "bluetti-pie-manage.py"
    ps = ROOT / "win-setup" / "Bluetti-Pie-Windows-Manage.ps1"
    if not (py.is_file() and ps.is_file()):
        print("  skip  support-bundle script (manage scripts not in repo yet)")
        return
    a = re.search(r'^REMOTE_BUNDLE = r"""(.*?)"""', py.read_text(), re.S | re.M)
    b = re.search(r"^\$BundleScript = @'\n(.*?)\n'@$", ps.read_bytes().decode().replace("\r\n", "\n"), re.S | re.M)
    if not a or not b:
        fail("support-bundle script not found in one of the manage scripts")
        return
    known = re.compile(r"^rm -f /tmp/bluetti-support-\*\.tar\.gz\b.*\n", re.M)
    na = known.sub("", a.group(1).strip("\n") + "\n")
    nb = known.sub("", b.group(1).strip("\n") + "\n")
    if na == nb:
        ok("support-bundle script identical in both manage tools (known Windows cleanup line ignored)")
    else:
        fail("support-bundle script differs between bluetti-pie-manage.py and Bluetti-Pie-Windows-Manage.ps1")


def check_restore() -> None:
    py = ROOT / "python-setup" / "bluetti-pie-manage.py"
    ps = ROOT / "win-setup" / "Bluetti-Pie-Windows-Manage.ps1"
    if not (py.is_file() and ps.is_file()):
        return
    a = re.search(r'^REMOTE_RESTORE = r"""\n(.*?)\n"""', py.read_text(encoding="utf-8"), re.S | re.M)
    b = re.search(r"^\$RestoreScript = @'\n(.*?)\n'@$", ps.read_bytes().decode().replace("\r\n", "\n"), re.S | re.M)
    if not a or not b:
        fail("restore script not found in one of the manage scripts")
    elif a.group(1) == b.group(1):
        ok("restore script identical in both manage tools")
    else:
        fail("restore script differs between bluetti-pie-manage.py and Bluetti-Pie-Windows-Manage.ps1")


def check_reserved_users() -> None:
    py = ROOT / "python-setup" / "bluetti-pie-setup.py"
    ps = ROOT / "win-setup" / "Bluetti-Pie-Windows-GUI.ps1"
    a = re.search(r"^RESERVED_USERS = frozenset\(\((.*?)\)\)$", py.read_text(encoding="utf-8"), re.M)
    b = re.search(r"^\$ReservedUsers = @\((.*?)\)\r?$", ps.read_bytes().decode(), re.M)
    if not a or not b:
        fail("reserved user names not found in one of the setup tools")
        return
    names_py = re.findall(r'"([^"]+)"', a.group(1))
    names_ps = re.findall(r"'([^']+)'", b.group(1))
    if names_py and names_py == names_ps:
        ok(f"reserved user names identical in both setup tools ({len(names_py)} names)")
    else:
        fail("reserved user names differ between bluetti-pie-setup.py and Bluetti-Pie-Windows-GUI.ps1")


def find_bash() -> str | None:
    """bash for the syntax checks. On Windows this must be Git Bash: the bash.exe in System32
    is the WSL launcher, which cannot read Windows temp paths and reports errors that are not real."""
    found = shutil.which("bash")
    if sys.platform != "win32":
        return found
    candidates = []
    if found and "system32" not in found.lower() and "windowsapps" not in found.lower():
        candidates.append(Path(found))
    git = shutil.which("git")
    if git:
        for top in Path(git).resolve().parents[:3]:
            candidates += [top / "bin" / "bash.exe", top / "usr" / "bin" / "bash.exe"]
    candidates.append(Path(r"C:\Program Files\Git\bin\bash.exe"))
    for c in candidates:
        if c.is_file():
            return str(c)
    return None


def static_checks(files: list[tuple[str, str, str]]) -> None:
    bash = find_bash()
    if not bash:
        print("  skip  bash -n checks (no bash found; on Windows install Git for Windows)")
    with tempfile.TemporaryDirectory() as td:
        for dest, _mode, text in files:
            name = Path(dest).name
            f = Path(td) / name
            f.write_text(text)
            first = text.split("\n", 1)[0]
            if bash and ("bash" in first or name.endswith(".sh")):
                r = subprocess.run([bash, "-n", str(f)], capture_output=True, text=True)
                if r.returncode:
                    fail(f"bash -n {name}: {r.stderr.strip()}")
                else:
                    ok(f"bash -n {name}")
            elif name.endswith(".py"):
                try:
                    py_compile.compile(str(f), doraise=True, cfile=str(f) + "c")
                    ok(f"py_compile {name}")
                except py_compile.PyCompileError as e:
                    fail(f"py_compile {name}: {e}")


def main() -> int:
    try:
        print("stack/")
        files = build.load_stack()
        ok(f"{len(files)} files valid (ASCII, LF, embeddable)")
        print("routes")
        py_cloud = py_route()
        ps_cloud = ps_route()
        compare_to_stack("python route", py_cloud, files)
        compare_to_stack("windows route", ps_cloud, files)
        if py_cloud == ps_cloud:
            ok("both routes produce identical cloud-init user-data")
        else:
            import difflib
            d = list(difflib.unified_diff(py_cloud.split("\n"), ps_cloud.split("\n"), "python", "windows", lineterm="", n=0))
            fail("routes differ outside write_files:\n    " + "\n    ".join(d[:20]))
        print("generated regions")
        if build.main(["--check"]) == 0:
            ok("build.py --check: up to date")
        else:
            fail("generated regions are stale - run: python3 tools/build.py")
        print("scripts")
        static_checks(files)
        check_bundle()
        check_restore()
        check_reserved_users()
    except (build.BuildError, ValueError, OSError) as e:
        print(f"check_sync error: {e}", file=sys.stderr)
        return 2
    print()
    if problems:
        print(f"DRIFT: {len(problems)} problem(s)")
        return 1
    print("IN SYNC")
    return 0


if __name__ == "__main__":
    sys.exit(main())
