#!/usr/bin/env python3
"""
bluetti-pie day-2 management utility.
Supports clean shutdown, Home Assistant/host restart, ha-config backup/restore and a
redacted support bundle (for sending to whoever is helping you) over SSH.

Authentication is SSH-key first. If key login is not set up on the Pi, the tool checks which
login methods the Pi offers, then offers to install your public key (you type the Pi password
once, interactively, straight into ssh). If the Pi only accepts keys, it says so and points to
`sudo bluetti-ssh-recovery` instead of asking for a password that cannot work.
Password login is only a fallback. If `sshpass` is installed the password is passed via the
SSHPASS environment variable (never on the command line); otherwise ssh asks for it itself
(one prompt per run on Linux/macOS, because the connection is reused; one per connection on
Windows, which cannot reuse connections - install a key to avoid this).
Uses Python standard library only.
"""

from __future__ import annotations

import argparse
import atexit
import getpass
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

if sys.version_info < (3, 10):
    sys.exit("This tool needs Python 3.10 or later. You are running Python " + sys.version.split()[0] + ".")

DEFAULT_HOST = "bluetti-pie.local"
DEFAULT_USER = "blue"
DEFAULT_PASS = "etti"
DEFAULT_HA_CONFIG = "/opt/bluetti-stack/ha-config"
DEFAULT_COMPOSE_FILE = "/opt/bluetti-stack/compose.yaml"
SSH_PUB_CANDIDATES = ("id_ed25519.pub", "id_ecdsa.pub", "id_rsa.pub", "id_ed25519_bluetti_pie.pub")

# Remote snippet: read one public key line from stdin, append to authorized_keys if absent.
REMOTE_INSTALL_KEY = (
    "read -r k; umask 077; mkdir -p ~/.ssh; touch ~/.ssh/authorized_keys; "
    'grep -qxF -- "$k" ~/.ssh/authorized_keys || printf "%s\\n" "$k" >> ~/.ssh/authorized_keys'
)

_IDENTITY: str | None = None  # optional private key path from --identity
_CONTROL_DIR: str | None = None  # ssh connection-sharing socket dir (interactive password mode only)

PASSWORD_METHODS = {"password", "keyboard-interactive"}
INTERACTIVE = ""  # "password" meaning: let ssh prompt on the terminal itself

RECOVERY_HINT = (
    "\nTo add your key, log in at the Pi's own keyboard and screen and run:\n"
    "    sudo bluetti-ssh-recovery\n"
    "That opens password login for 15 minutes. Then run this command again "
    "(or: python3 bluetti-pie-manage.py install-key)."
)

# Remote snippet: collect diagnostics into /tmp/bluetti-support-$STAMP.tar.gz.
# Reads: STAMP, BLUETTI_BASE (env). Everything is passed through redact() before it is written.
# Deliberately NOT collected: .storage/ (auth, tokens, config entries), secrets.yaml,
# the SQLite history database, cloud-init user-data (password hash), Wi-Fi settings.
REMOTE_BUNDLE = r"""
set -u
BASE="${BLUETTI_BASE:-/opt/bluetti-stack}"
B="/tmp/bluetti-support-$STAMP"
PATH="$PATH:/usr/sbin:/sbin"   # rfkill etc. live in /usr/sbin, not on the non-interactive ssh PATH
rm -rf "$B"; mkdir -p "$B"

redact() {
  sed -E \
    -e 's/\x1b\[[0-9;]*m//g' \
    -e 's/-----BEGIN [A-Z ]*PRIVATE KEY-----.*-----END [A-Z ]*PRIVATE KEY-----/***REDACTED PRIVATE KEY***/g' \
    -e '/-----BEGIN [A-Z ]*PRIVATE KEY-----/,/-----END [A-Z ]*PRIVATE KEY-----/c\***REDACTED PRIVATE KEY***' \
    -e 's#([A-Za-z][A-Za-z0-9+.-]*://)[^/@[:space:]"\x27]+@#\1***REDACTED***@#g' \
    -e 's/((authorization|cookie)\\?["\x27]?[[:space:]]*[:=][[:space:]]*).*/\1***REDACTED***/I' \
    -e 's/Bearer [A-Za-z0-9._~+\/=-]+/Bearer ***REDACTED***/g' \
    -e 's/((password|passwd|pwd|passphrase|psk|token|secret|credential|api[_-]?key|[_-]key|bindkey)[A-Za-z0-9_-]*\\?["\x27]?[[:space:]]*[:=][[:space:]]*)("([^"\\]|\\.)*"|\x27[^\x27]*\x27|\\"[^"]*"|[^][:space:],;&})"\x27][^],;&})"\x27]*)/\1***REDACTED***/Ig' \
    -e 's/(\bpin["\x27]?[[:space:]]*[:=][[:space:]]*)["\x27]?[^][:space:],;&})"\x27]+["\x27]?/\1***REDACTED***/Ig' \
    -e 's/\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,})/***REDACTED***/g' \
    -e 's/\b(ssh-(rsa|dss|ed25519)|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+) AAAA[A-Za-z0-9+\/=]+/\1 ***REDACTED***/g' \
    -e 's/\b(SHA256|MD5):[A-Za-z0-9+\/=:]{16,}/\1:***REDACTED***/g' \
    -e 's/(ci-info: \| *(ssh-|ecdsa-|sk-)[^|]*\|[^|]*\|[^|]*\|)[^|]*\|/\1 ***REDACTED*** |/' \
    -e 's/(([0-9A-Fa-f]{2}[:_-]){3})([0-9A-Fa-f]{2}[:_-]){2}[0-9A-Fa-f]{2}/\1xx:xx:xx/g' \
    -e 's/\b([0-9A-Fa-f]{1,4}:){4,7}[0-9A-Fa-f]{1,4}\b/***REDACTED-IPV6***/g' \
    -e 's/\b([0-9A-Fa-f]{1,4}:){1,6}:([0-9A-Fa-f]{1,4}(:[0-9A-Fa-f]{1,4})*)?/***REDACTED-IPV6***/g'
}
sec() { echo; echo "=== $*"; }

{
  sec date; date -u
  sec uname; uname -a
  sec os-release; cat /etc/os-release
  sec uptime; uptime
  sec disk; df -h /
  sec memory; free -m
  sec cpu-temp; vcgencmd measure_temp 2>&1 || true
} 2>&1 | redact > "$B/system.txt"

{
  sec docker-ps; sudo docker ps -a 2>&1
  sec docker-images; sudo docker images 2>&1 | head -20
  sec compose.yaml; cat "$BASE/compose.yaml" 2>&1
} 2>&1 | redact > "$B/docker.txt"

{
  sec home-assistant-version
  sudo docker exec homeassistant python3 -c "import homeassistant.const as c; print(c.__version__)" 2>&1
  sec python-packages-in-container
  sudo docker exec homeassistant pip list 2>/dev/null | grep -iE "bluetti|bleak|orjson" || echo "(none found)"
  sec custom-component-manifests
  for f in "$BASE"/ha-config/custom_components/*/manifest.json; do echo "--- $f"; cat "$f" 2>&1; done
  sec source-repos
  for d in "$BASE"/src/*/; do
    echo "$(basename "$d") $(sudo git -c safe.directory='*' -C "$d" rev-parse --short HEAD 2>&1) $(sudo git -c safe.directory='*' -C "$d" remote get-url origin 2>&1)"
  done
} 2>&1 | redact > "$B/versions.txt"

# With detailed logging switched on, the recent tail fills within minutes, so warnings and errors are also kept separately.
sudo docker logs --tail 1500 homeassistant 2>&1 | redact > "$B/ha-container-log.txt"
if [ -f "$BASE/ha-config/home-assistant.log" ]; then
  sudo tail -n 1500 "$BASE/ha-config/home-assistant.log" 2>&1 | redact > "$B/ha-log-file.txt"
  sudo grep -E " (WARNING|ERROR|CRITICAL) " "$BASE/ha-config/home-assistant.log" 2>&1 | tail -n 500 | redact > "$B/ha-warnings-errors.txt"
fi
sudo tail -n 1000 /var/log/bluetti-deploy.log 2>&1 | redact > "$B/deploy-log.txt"

{
  sec cloud-init-status; cloud-init status --long 2>&1
  sec cloud-init-output-last-300; sudo tail -n 300 /var/log/cloud-init-output.log 2>&1
} 2>&1 | redact > "$B/cloud-init.txt"

{
  for u in docker bluetooth ssh bluetti-dashboard.path bluetti-dashboard.timer bluetti-dashboard.service; do
    sec "$u"; systemctl status "$u" --no-pager -n 5 2>&1
  done
  sec bluetoothctl-show; bluetoothctl show 2>&1
  sec rfkill; rfkill list 2>&1
} 2>&1 | redact > "$B/services.txt"

sudo python3 "$BASE/update_dashboard.py" --list 2>&1 | redact > "$B/dashboard-entities.txt"
redact < "$BASE/ha-config/configuration.yaml" > "$B/configuration.yaml" 2>/dev/null

cat > "$B/README.txt" <<'EOF'
bluetti-pie support bundle
Collected: system info, docker status and compose.yaml, versions (Home Assistant, Bluetti integration/library),
recent Home Assistant and deploy logs (plus the last 500 warnings/errors), the end of the first-boot (cloud-init) log,
service status, the dashboard entity list, configuration.yaml.
Passwords, tokens and keys are masked, as are logins inside web addresses, SSH keys, their fingerprints and
(in the first-boot log) their comments, and IPv6 addresses. Bluetooth MAC addresses are partly masked.
Masking is automatic and cannot catch everything: look through the files before posting them in public.
Device names and serial numbers, and your Pi's local IP/hostname, are still visible.
NOT collected: Home Assistant login data and tokens (.storage), secrets.yaml, history database,
Wi-Fi settings, SSH keys, cloud-init user-data.
EOF

tar -czf "/tmp/bluetti-support-$STAMP.tar.gz" -C /tmp "bluetti-support-$STAMP" && rm -rf "$B"
echo "bundle: /tmp/bluetti-support-$STAMP.tar.gz"
"""

# Remote script for restore. The same script is in Bluetti-Pie-Windows-Manage.ps1: change both together.
REMOTE_RESTORE = r"""
set -e
BASE=@@BASE@@
CFG=$BASE/ha-config
ARC=@@ARCHIVE@@
PRE=$CFG.pre-restore-@@STAMP@@
NEW=$BASE/.restore-@@STAMP@@
STOPPED=0

ha() { docker compose -f "$BASE/compose.yaml" "$1" homeassistant || docker "$1" homeassistant; }

# Runs on every exit: after a failure, put the old settings back and start Home Assistant again.
cleanup() {
  rc=$?
  trap - EXIT
  set +e
  if [ "$rc" -ne 0 ]; then
    if [ ! -e "$CFG" ] && [ -d "$PRE" ]; then ${SUDO-sudo} mv "$PRE" "$CFG"; fi
    if [ "$STOPPED" = 1 ]; then ha start; fi
  fi
  ${SUDO-sudo} rm -rf "$NEW"
  rm -f "$ARC"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
# The upload holds logins and tokens: other users on the Pi must not be able to read it.
chmod 600 "$ARC" 2>/dev/null || true
# An upload left behind by a run that was cut short is removed here; only the one being restored stays.
for old in "$HOME"/.bluetti-restore-*.tar.gz; do
  if [ -f "$old" ] && [ "$old" != "$ARC" ]; then rm -f -- "$old" || true; fi
done

# 1. Check the file before touching anything.
if ! LIST=$(tar -tzf "$ARC" 2>/dev/null) || ! printf '%s\n' "$LIST" | grep -x 'ha-config/configuration.yaml' >/dev/null; then
  echo "That file is not a Bluetti Pie backup (a support bundle cannot be restored). Nothing was changed." >&2
  exit 3
fi

# Links that point outside the settings folder are refused, and so are device files and set-user-ID
# files: a backup only ever holds its own ordinary files. LC_ALL=C keeps the listing in the form read here.
if LC_ALL=C tar -tvzf "$ARC" 2>/dev/null | awk '
    /^l/ { t = $0; sub(/^.* -> /, "", t); if (t ~ /^\// || t ~ /(^|\/)\.\.(\/|$)/) bad = 1 }
    /^h/ { t = $0; sub(/^.* link to /, "", t); if (t !~ /^ha-config\// || t ~ /(^|\/)\.\.(\/|$)/) bad = 1 }
    /^[cbp]/ { bad = 1 }
    /^[^d]/ { if (substr($0, 4, 1) ~ /[sS]/ || substr($0, 7, 1) ~ /[sS]/) bad = 1 }
    END { exit bad ? 0 : 1 }'; then
  echo "That backup contains links to files outside the settings folder, or device or set-user-ID files, so it was not restored. Nothing was changed." >&2
  exit 3
fi

# 2. Unpack only ha-config, beside the live settings.
${SUDO-sudo} mkdir -p "$NEW"
if ! ${SUDO-sudo} tar -xzf "$ARC" -C "$NEW" ha-config || [ ! -d "$NEW/ha-config" ] || [ -L "$NEW/ha-config" ]; then
  echo "Could not unpack the backup. Nothing was changed." >&2
  exit 3
fi

# 3. Stop Home Assistant, then swap the folders (renames only, nothing is deleted).
if ! docker info >/dev/null 2>&1; then
  echo "Docker is not answering on the Pi. Nothing was changed." >&2
  exit 4
fi
if docker container inspect homeassistant >/dev/null 2>&1; then
  STOPPED=1
  ha stop
fi
if [ -e "$CFG" ]; then ${SUDO-sudo} mv "$CFG" "$PRE"; fi
${SUDO-sudo} mv "$NEW/ha-config" "$CFG"
# Home Assistant's own backups are not in the archive: carry them over from the old settings.
if [ ! -e "$CFG/backups" ] && [ -d "$PRE/backups" ] && [ ! -L "$PRE/backups" ]; then
  ${SUDO-sudo} mv "$PRE/backups" "$CFG/backups" || true
fi

if [ "$STOPPED" = 1 ]; then
  if ! ha start; then
    STOPPED=0
    echo "Settings were restored, but Home Assistant did not start. Previous settings are in $PRE" >&2
    exit 9
  fi
  echo "Home Assistant is starting again. Give it a minute or two."
else
  echo "No Home Assistant container found, so none was started."
fi
# A backup made without the history database restores the settings only: say so, and where the old history is.
if ! printf '%s\n' "$LIST" | grep -x 'ha-config/home-assistant_v2.db' >/dev/null; then
  echo "NOTE: this backup has no history database, so Home Assistant starts with an empty history."
  if [ -f "$PRE/home-assistant_v2.db" ]; then echo "NOTE: the history from before the restore is still on the Pi in $PRE"; fi
fi
# Keep two safety copies: the one just made and the newest of the others. More would slowly fill the card.
# The copy just made is left out of the list, so it is never removed whatever the clocks of the PCs say.
ls -d "$CFG".pre-restore-* 2>/dev/null | grep -vxF -- "$PRE" | sort | head -n -1 | while IFS= read -r old; do
  case "$old" in
    "$CFG".pre-restore-*) if ${SUDO-sudo} rm -rf -- "$old"; then echo "Removed an older safety copy: $old"; fi ;;
  esac
done
if [ -d "$PRE" ]; then echo "RESTORE_OK previous settings kept in $PRE"; else echo "RESTORE_OK"; fi
"""

# Exit code of the restore script when the settings are back but Home Assistant did not start.
# Not 5: that is what sshpass returns for a wrong password.
RESTORE_NOT_STARTED = 9

# Shutdown and reboot are scheduled a few seconds ahead, so ssh can finish and report success.
# Any non-zero exit (255 = wrong password or dropped connection) then means "not confirmed".
# AccuracySec matters: a systemd timer may otherwise fire up to a minute late.
POWER_DELAY = "sudo systemd-run --quiet --on-active=3 --timer-property=AccuracySec=1s "


def normalize_mdns_host(raw_host: str) -> str:
    host = raw_host.strip()
    if host.startswith("http://"):
        host = host[len("http://") :]
    elif host.startswith("https://"):
        host = host[len("https://") :]
    host = host.split("/")[0].split(":")[0].strip()
    if "." not in host:
        host = f"{host}.local"
    return host


def prompt_yes_no(question: str, default: bool = False) -> bool:
    hint = "Y/n" if default else "y/N"
    ans = input(f"{question} [{hint}]: ").strip().lower()
    if not ans:
        return default
    return ans in ("y", "yes")


def check_login_name(username: str) -> str:
    """Stop on a name that is not a Linux login name. One starting with "-" would be read by ssh as an option."""
    if not re.fullmatch(r"[a-z_][a-z0-9_-]*", username):
        print(f"'{username}' is not a valid Linux username.", file=sys.stderr)
        sys.exit(1)
    return username


# --------------------------------------------------------------------------- ssh plumbing
def _setup_key() -> str | None:
    """The key the setup tool generates. ssh does not try it by itself, because of its name."""
    key = Path.home() / ".ssh" / "id_ed25519_bluetti_pie"
    return str(key) if key.is_file() else None


def _ssh_base_opts(batch: bool = False) -> list[str]:
    opts = [
        "-o",
        "StrictHostKeyChecking=accept-new",
        "-o",
        "ConnectTimeout=10",
        "-o",
        "LogLevel=ERROR",
    ]
    identity = _IDENTITY or _setup_key()
    if identity:
        opts += ["-i", identity]
    if batch:
        opts += ["-o", "BatchMode=yes"]
    if _CONTROL_DIR:
        opts += ["-o", "ControlMaster=auto", "-o", f"ControlPath={_CONTROL_DIR}/%C", "-o", "ControlPersist=120"]
    return opts


def _enable_connection_sharing(host: str, username: str) -> None:
    """Linux/macOS only: reuse one ssh connection so a password is typed once per run."""
    global _CONTROL_DIR
    if os.name == "nt" or _CONTROL_DIR:
        return
    try:
        _CONTROL_DIR = tempfile.mkdtemp(prefix="bp-", dir="/tmp")  # short path: unix socket limit
    except OSError:
        return

    def _cleanup(ctl: str = _CONTROL_DIR, target: str = f"{username}@{host}") -> None:
        subprocess.run(
            ["ssh", "-o", f"ControlPath={ctl}/%C", "-O", "exit", target],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        shutil.rmtree(ctl, ignore_errors=True)

    atexit.register(_cleanup)


# With sshpass only the password is tried. Otherwise ssh could stop to ask for the passphrase of a key,
# which sshpass cannot answer, and the command would hang.
SSHPASS_OPTS = ["-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive"]


def _exec(argv: list[str], password: str | None, cwd: str | None = None) -> subprocess.CompletedProcess:
    """Run ssh/scp. password=None means key auth (non-interactive, output captured)."""
    env = None
    capture = True
    if password is not None:
        if password and shutil.which("sshpass"):
            argv = ["sshpass", "-e", argv[0], *SSHPASS_OPTS, *argv[1:]]
            env = {**os.environ, "SSHPASS": password}
        else:
            capture = False  # interactive: let ssh prompt on the terminal
    return subprocess.run(argv, text=True, capture_output=capture, env=env, cwd=cwd, check=False)


def run_ssh(host: str, username: str, password: str | None, remote_cmd: str) -> tuple[int, str, str]:
    argv = ["ssh", *_ssh_base_opts(batch=password is None), f"{username}@{host}", remote_cmd]
    proc = _exec(argv, password)
    return proc.returncode, proc.stdout or "", proc.stderr or ""


def _run_scp(password: str | None, src: str, dst: str, local_dir: Path) -> int:
    argv = ["scp", *_ssh_base_opts(batch=password is None), "--", src, dst]
    proc = _exec(argv, password, cwd=str(local_dir))
    if proc.returncode != 0 and proc.stderr:
        print(proc.stderr, file=sys.stderr)
    return proc.returncode


# scp is run from the local folder with a plain file name, as in the Windows manage tool. scp reads a
# local path such as "my:dir/file" or "C:\..." as a remote host name; a bare name cannot be misread.
def _scp_local_name(name: str) -> str:
    return f"./{name}" if ":" in name else name


def run_scp_download(host: str, username: str, password: str | None, remote_path: str, local_path: Path) -> int:
    return _run_scp(password, f"{username}@{host}:{remote_path}", _scp_local_name(local_path.name), local_path.parent)


def run_scp_upload(host: str, username: str, password: str | None, local_path: Path, remote_path: str) -> int:
    source = local_path
    temp_copy = None
    # scp.exe on Windows reads [ ] in a local file name as a pattern and could send another file
    # from the same folder, so such a file is uploaded from a copy with a plain name.
    if os.name == "nt" and re.search(r"[\[\]]", local_path.name):
        temp_copy = Path(tempfile.gettempdir()) / f"bluetti-restore-{os.getpid()}.tar.gz"
        try:
            shutil.copyfile(local_path, temp_copy)
        except OSError as exc:
            print(f"Could not make a temporary copy of {local_path.name}: {exc}", file=sys.stderr)
            return 1
        source = temp_copy
    try:
        return _run_scp(password, _scp_local_name(source.name), f"{username}@{host}:{remote_path}", source.parent)
    finally:
        if temp_copy is not None:
            temp_copy.unlink(missing_ok=True)


# --------------------------------------------------------------------------- key handling
def key_auth_works(host: str, username: str) -> bool:
    try:
        proc = subprocess.run(
            ["ssh", *_ssh_base_opts(batch=True), f"{username}@{host}", "true"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=30,
            check=False,
        )
    except (subprocess.TimeoutExpired, OSError):
        return False
    return proc.returncode == 0


def server_auth_methods(host: str, username: str) -> tuple[set[str] | None, str]:
    """Ask sshd which login methods it offers, without trying any. (methods or None, error text)."""
    try:
        proc = subprocess.run(
            ["ssh", *_ssh_base_opts(), "-o", "BatchMode=yes", "-o", "PreferredAuthentications=none",
             f"{username}@{host}", "true"],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return None, "timed out"
    except OSError as exc:
        return None, str(exc)
    err = (proc.stderr or "").strip()
    m = re.search(r"Permission denied \(([^)]*)\)", err)
    if m:
        return {x.strip() for x in m.group(1).split(",")}, err
    if proc.returncode == 0:
        return {"none"}, err
    return None, err


def password_login_available(host: str, username: str) -> bool:
    """True if the Pi will accept a password. Otherwise explain why and return False."""
    methods, err = server_auth_methods(host, username)
    if methods is None and ("HOST IDENTIFICATION HAS CHANGED" in err or "Host key verification failed" in err):
        print("The Pi's SSH host key has changed (normal after setting up the SD card again).", file=sys.stderr)
        print(f"Remove the old entry and run this again:  ssh-keygen -R {host}", file=sys.stderr)
        return False
    if methods is None:
        print(f"Could not reach {username}@{host} over SSH.", file=sys.stderr)
        if err:
            print(f"  {err.splitlines()[-1]}", file=sys.stderr)
        print("Is the Pi on and finished booting? You can also try --host <ip-address>.", file=sys.stderr)
        return False
    if not methods & PASSWORD_METHODS:
        print(f"'{username}@{host}' only accepts SSH keys, and none of your keys is installed on it.", file=sys.stderr)
        print(RECOVERY_HINT, file=sys.stderr)
        return False
    return True


def find_public_key() -> Path | None:
    if _IDENTITY:
        p = Path(f"{_IDENTITY}.pub")
        return p if p.is_file() else None
    ssh_dir = Path.home() / ".ssh"
    for name in SSH_PUB_CANDIDATES:
        p = ssh_dir / name
        if p.is_file():
            return p
    return None


def generate_keypair() -> Path | None:
    if not shutil.which("ssh-keygen"):
        print("ssh-keygen not found on this machine; cannot generate a key.", file=sys.stderr)
        return None
    key = Path(_IDENTITY) if _IDENTITY else Path.home() / ".ssh" / "id_ed25519"
    if key.exists():
        print(f"{key} already exists but {key}.pub does not; not overwriting it.", file=sys.stderr)
        return None
    key.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    rc = subprocess.run(["ssh-keygen", "-t", "ed25519", "-N", "", "-f", str(key)], check=False).returncode
    pub = Path(f"{key}.pub")
    return pub if rc == 0 and pub.is_file() else None


def install_key(host: str, username: str) -> bool:
    pub = find_public_key()
    if pub is None:
        if not prompt_yes_no("No SSH public key found. Generate an ed25519 keypair now?", default=True):
            return False
        pub = generate_keypair()
        if pub is None:
            return False

    try:
        key_line = pub.read_text(encoding="utf-8").strip()
    except OSError as exc:
        print(f"Could not read {pub}: {exc}", file=sys.stderr)
        return False
    if not key_line:
        print(f"{pub} is empty.", file=sys.stderr)
        return False

    print(f"Installing {pub} on {username}@{host} - enter the Pi password when prompted.")
    proc = subprocess.run(
        ["ssh", *_ssh_base_opts(), f"{username}@{host}", REMOTE_INSTALL_KEY],
        input=key_line + "\n",
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        print(f"Key install failed (exit code {proc.returncode}). Check the password and try again.", file=sys.stderr)
        return False
    return True


def authenticate(host: str, cli_user: str | None) -> tuple[str, str | None]:
    """Return (username, password). password is None when SSH key login works,
    INTERACTIVE ("") when ssh itself should prompt for the password."""
    username = check_login_name(cli_user or input(f"SSH username [{DEFAULT_USER}]: ").strip() or DEFAULT_USER)

    if key_auth_works(host, username):
        print(f"Authenticated via SSH key as '{username}@{host}'.")
        return username, None

    print(f"SSH key login is not set up for '{username}@{host}'.")
    if not password_login_available(host, username):
        sys.exit(1)  # unreachable, or key-only: a password prompt could not succeed

    if prompt_yes_no("Install your SSH public key on the Pi now (recommended)?", default=True):
        if install_key(host, username):
            if key_auth_works(host, username):
                print("SSH key login confirmed.")
                return username, None
            print("Key installed but key login still fails; falling back to password.", file=sys.stderr)

    if shutil.which("sshpass"):
        password = getpass.getpass(f"SSH password for '{username}' (Enter for '{DEFAULT_PASS}'): ")
        return username, password or DEFAULT_PASS
    print("Using password login: ssh will ask for the password itself.")
    if os.name == "nt":
        print("On Windows it asks once per connection (a command may prompt several times); a key avoids this.")
    else:
        _enable_connection_sharing(host, username)
    return username, INTERACTIVE


# --------------------------------------------------------------------------- actions
def do_shutdown(host: str, username: str, password: str | None, assume_yes: bool = False) -> int:
    if not assume_yes:
        if not prompt_yes_no(f"Cleanly shut down '{host}'? You will need to power-cycle it to turn it back on.", default=False):
            print("Shutdown cancelled.")
            return 0

    print(f"Sending clean shutdown command to {host}...")
    rc, out, err = run_ssh(host, username, password, POWER_DELAY + "/sbin/shutdown -h now")
    if out:
        print(out.strip())
    if err:
        print(err.strip(), file=sys.stderr)
    if rc == 0:
        print(f"Shutdown initiated on {host}. Wait ~20-30 seconds for disk/LED activity to settle before cutting power.")
        return 0
    print(f"Shutdown NOT confirmed (exit code {rc}). Check the password and connection, and do not unplug the Pi.", file=sys.stderr)
    return rc


def do_restart(host: str, username: str, password: str | None, target: str, assume_yes: bool = False) -> int:
    if target == "host":
        if not assume_yes:
            if not prompt_yes_no(f"Reboot the entire Raspberry Pi host '{host}'?", default=False):
                print("Host reboot cancelled.")
                return 0
        print(f"Rebooting host {host}...")
        rc, out, err = run_ssh(host, username, password, POWER_DELAY + "/sbin/reboot")
        if out:
            print(out.strip())
        if err:
            print(err.strip(), file=sys.stderr)
        if rc == 0:
            print(f"Reboot initiated on {host}. It will take a minute or two to come back online.")
            return 0
        print(f"Reboot NOT confirmed (exit code {rc}). Check the password and connection.", file=sys.stderr)
        return rc

    print(f"Restarting Home Assistant container on {host}...")
    cmd = (
        f"docker compose -f {shlex.quote(DEFAULT_COMPOSE_FILE)} restart homeassistant "
        f"|| docker restart homeassistant"
    )
    rc, out, err = run_ssh(host, username, password, cmd)
    if out:
        print(out.strip())
    if err:
        print(err.strip(), file=sys.stderr)
    if rc == 0:
        print("Home Assistant container restarted. It may take 30-90 seconds for the web UI to respond.")
    return rc


def do_backup(
    host: str,
    username: str,
    password: str | None,
    out_dir: Path,
    include_db: bool = False,
) -> int:
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    archive_name = f"bluetti-ha-config-{stamp}.tar.gz"
    # Staged in the home folder on the Pi, not in /tmp: there /tmp is held in memory and is small.
    remote_name = f".{archive_name}"
    local_file = out_dir / archive_name

    # Left out: log files, and Home Assistant's own backups (large, and already copies of these settings).
    excludes = ["--exclude=home-assistant.log*", "--exclude=ha-config/backups"]
    if not include_db:
        # The wildcard also covers -wal, -shm and the ".corrupt" copies Home Assistant can leave behind.
        excludes.append("--exclude=home-assistant_v2.db*")
    exclude_str = " ".join(shlex.quote(x) for x in excludes)
    # Remote (Pi) paths are POSIX: never build them with pathlib, which uses "\" on Windows.
    parent_dir, target_dir = DEFAULT_HA_CONFIG.rsplit("/", 1)

    print(f"Creating archive of {DEFAULT_HA_CONFIG} on {host}...")
    # Same steps as $BackupScript in the Windows manage tool.
    create_script = f"""set -e
CFG={shlex.quote(DEFAULT_HA_CONFIG)}
OUT="$HOME"/{shlex.quote(remote_name)}
test -d "$CFG" || {{ echo "No Home Assistant config found at $CFG" >&2; exit 2; }}
# An archive left by a failed run can belong to root, so sudo is needed to remove it.
# An upload left by a restore that was cut short is cleared at the same time.
sudo rm -f "$HOME"/.bluetti-ha-config-*.tar.gz "$HOME"/.bluetti-restore-*.tar.gz /tmp/bluetti-ha-config-*.tar.gz
ME="$(id -un):$(id -gn)"
rc=0
# umask 077: the archive holds logins and tokens, so other users on the Pi must not be able to read it.
sudo sh -c 'umask 077; exec tar "$@"' sh -czf "$OUT" {exclude_str} -C {shlex.quote(parent_dir)} {shlex.quote(target_dir)} || rc=$?
# tar exit 1 only means "a file changed while it was read" (Home Assistant is running): fine
[ "$rc" -le 1 ] || {{ sudo rm -f "$OUT"; echo "tar failed (exit $rc)" >&2; exit "$rc"; }}
sudo chown "$ME" "$OUT"
"""
    rc, out, err = run_ssh(host, username, password, f"bash -c {shlex.quote(create_script)}")
    if out:
        print(out.strip())
    if err:
        print(err.strip(), file=sys.stderr)
    if rc != 0:
        print("Failed to create remote backup archive.", file=sys.stderr)
        return rc

    print(f"Downloading backup to {local_file}...")
    rc = run_scp_download(host, username, password, remote_name, local_file)  # no folder: relative to home
    # Clean up remote temp archive regardless of download outcome
    run_ssh(host, username, password, f'rm -f "$HOME"/{shlex.quote(remote_name)}')

    if rc != 0 or not local_file.exists():
        print("Failed to download backup archive.", file=sys.stderr)
        return rc or 1

    size_kb = local_file.stat().st_size / 1024
    print(f"Backup saved: {local_file} ({size_kb:.1f} KiB)")
    return 0


def do_restore(
    host: str,
    username: str,
    password: str | None,
    archive_path: Path,
    assume_yes: bool = False,
) -> int:
    if not archive_path.is_file():
        print(f"ERROR: Backup file not found: {archive_path}", file=sys.stderr)
        return 1

    if not assume_yes:
        if not prompt_yes_no(
            f"Restore '{archive_path.name}' into {DEFAULT_HA_CONFIG} on '{host}' and restart Home Assistant?",
            default=False,
        ):
            print("Restore cancelled.")
            return 0

    stamp = time.strftime("%Y%m%d-%H%M%S")
    # Uploaded to the home folder on the Pi (a path with no folder is relative to it), not to /tmp.
    remote_name = f".bluetti-restore-{stamp}.tar.gz"
    remote_tmp = f"$HOME/{remote_name}"
    base_dir = DEFAULT_HA_CONFIG.rsplit("/", 1)[0]  # a path on the Pi: pathlib would use "\\" on Windows

    print(f"Uploading {archive_path.name} to {host}...")
    rc = run_scp_upload(host, username, password, archive_path, remote_name)
    if rc != 0:
        print("Failed to upload backup archive.", file=sys.stderr)
        return rc

    print("Restoring...")
    script = (
        REMOTE_RESTORE.replace("@@BASE@@", shlex.quote(base_dir))
        .replace("@@ARCHIVE@@", remote_tmp)
        .replace("@@STAMP@@", stamp)
    )
    rc, out, err = run_ssh(host, username, password, f"bash -c {shlex.quote(script)}")
    if out:
        print(out.strip())
    if err:
        print(err.strip(), file=sys.stderr)
    if rc == RESTORE_NOT_STARTED:
        print("Your settings were restored, but Home Assistant did not start.", file=sys.stderr)
        print("Try:  bluetti-pie-manage.py restart --target ha   (or --target host to reboot the Pi)", file=sys.stderr)
        return rc
    if rc != 0:
        print(f"Restore did not complete (exit code {rc}). See the message above.", file=sys.stderr)
        if rc == 255:
            # ssh itself failed, so the script on the Pi never ran and the uploaded file is still there.
            if password is None:
                run_ssh(host, username, password, f'rm -f "$HOME"/{shlex.quote(remote_name)}')
            print(f"The uploaded file may still be in your home folder on the Pi as {remote_name}; it is safe to delete.", file=sys.stderr)
        return rc

    print("Restore complete.")
    return 0


def do_support_bundle(host: str, username: str, password: str | None, out_dir: Path) -> int:
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    remote_file = f"/tmp/bluetti-support-{stamp}.tar.gz"
    local_file = out_dir / f"bluetti-support-{stamp}.tar.gz"

    base_dir = DEFAULT_HA_CONFIG.rsplit("/", 1)[0]  # a path on the Pi: pathlib would use "\\" on Windows

    print(f"Collecting diagnostics on {host} (this takes a few seconds)...")
    cmd = (
        f"STAMP={shlex.quote(stamp)} BLUETTI_BASE={shlex.quote(base_dir)} "
        f"bash -c {shlex.quote(REMOTE_BUNDLE)}"
    )
    rc, out, err = run_ssh(host, username, password, cmd)
    if err.strip():
        print(err.strip(), file=sys.stderr)
    if rc != 0:
        print(f"Collecting the bundle failed (exit code {rc}).", file=sys.stderr)
        return rc

    print(f"Downloading bundle to {local_file}...")
    rc = run_scp_download(host, username, password, remote_file, local_file)
    run_ssh(host, username, password, f"rm -f {shlex.quote(remote_file)}")
    if rc != 0 or not local_file.exists():
        print("Failed to download the support bundle.", file=sys.stderr)
        return rc or 1

    size_kb = local_file.stat().st_size / 1024
    print(f"\nSupport bundle saved: {local_file} ({size_kb:.1f} KiB)")
    print("Passwords/tokens/keys are masked and Home Assistant login data is not included.")
    print("It does include device names/serial numbers and the Pi's local IP and hostname.")
    print(f"To see exactly what is inside before sending:  tar -tzf {local_file.name}")
    return 0


def do_install_key(host: str, cli_user: str | None) -> int:
    username = check_login_name(cli_user or input(f"SSH username [{DEFAULT_USER}]: ").strip() or DEFAULT_USER)
    if key_auth_works(host, username):
        print(f"SSH key login already works for '{username}@{host}'. Nothing to do.")
        return 0
    if not password_login_available(host, username):
        return 1
    if not install_key(host, username):
        return 1
    if key_auth_works(host, username):
        print("SSH key login confirmed.")
        return 0
    print("Key installed but key login still fails (check the Pi's sshd config and key permissions).", file=sys.stderr)
    return 1


def interactive_menu(host: str, cli_user: str | None) -> int:
    print(f"\n=== bluetti-pie Manage ({host}) ===")
    print("  [1] Backup Home Assistant config (ha-config)")
    print("  [2] Restore Home Assistant config from .tar.gz")
    print("  [3] Restart Home Assistant container")
    print("  [4] Reboot Raspberry Pi host")
    print("  [5] Shut down Raspberry Pi cleanly")
    print("  [6] Set up SSH key login")
    print("  [7] Create support bundle (to send to whoever is helping you)")
    print("  [q] Quit")

    choice = input("Select an option: ").strip().lower()
    if choice in ("q", "quit", "exit", ""):
        return 0

    if choice == "6":
        return do_install_key(host, cli_user)

    if choice not in ("1", "2", "3", "4", "5", "7"):
        print(f"Unknown option: {choice}", file=sys.stderr)
        return 1

    username, password = authenticate(host, cli_user)

    if choice == "1":
        out_raw = input("Local folder to save backup [.]: ").strip() or "."
        include_db = prompt_yes_no("Include SQLite history database (home-assistant_v2.db)?", default=False)
        return do_backup(host, username, password, Path(out_raw).expanduser(), include_db=include_db)
    if choice == "2":
        # A file dragged onto the terminal often arrives in quotes.
        raw_path = input("Path to local backup .tar.gz file: ").strip().strip("\"'").strip()
        if not raw_path:
            print("No backup file specified.")
            return 1
        return do_restore(host, username, password, Path(raw_path).expanduser())
    if choice == "7":
        out_raw = input("Local folder to save the bundle [.]: ").strip() or "."
        return do_support_bundle(host, username, password, Path(out_raw).expanduser())
    if choice == "3":
        return do_restart(host, username, password, target="ha")
    if choice == "4":
        return do_restart(host, username, password, target="host")
    return do_shutdown(host, username, password)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Manage a bluetti-pie Raspberry Pi over SSH (key auth preferred).")
    parser.add_argument("--host", default=DEFAULT_HOST, help=f"Device hostname or .local address (default: {DEFAULT_HOST})")
    parser.add_argument("--user", help=f"SSH username (default: {DEFAULT_USER})")
    parser.add_argument("-i", "--identity", help="Path to SSH private key to use (its .pub is installed by install-key)")
    parser.add_argument("-y", "--yes", action="store_true", help="Skip the 'are you sure?' question (restore, reboot, shutdown)")

    # The same options are accepted after the command name. SUPPRESS keeps a value given before it.
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--host", default=argparse.SUPPRESS, help=f"Device hostname or .local address (default: {DEFAULT_HOST})")
    common.add_argument("--user", default=argparse.SUPPRESS, help=f"SSH username (default: {DEFAULT_USER})")
    common.add_argument("-i", "--identity", default=argparse.SUPPRESS, help="Path to SSH private key to use")
    common.add_argument("-y", "--yes", action="store_true", default=argparse.SUPPRESS, help="Skip the 'are you sure?' question (restore, reboot, shutdown)")

    sub = parser.add_subparsers(dest="command")

    sub.add_parser("install-key", parents=[common], help="Install your SSH public key on the Pi so no password is needed")

    sub.add_parser("shutdown", parents=[common], help="Cleanly shut down the Raspberry Pi")

    p_restart = sub.add_parser("restart", parents=[common], help="Restart Home Assistant container or Raspberry Pi host")
    p_restart.add_argument(
        "--target",
        choices=("ha", "host"),
        default="ha",
        help="Restart 'ha' container (default) or 'host' OS",
    )

    p_backup = sub.add_parser("backup", parents=[common], help="Download a .tar.gz backup of /opt/bluetti-stack/ha-config")
    p_backup.add_argument("--out-dir", default=".", help="Local directory to save backup archive (default: current directory)")
    p_backup.add_argument("--include-db", action="store_true", help="Include home-assistant_v2.db history files")

    p_bundle = sub.add_parser("support-bundle", parents=[common], help="Collect a redacted diagnostics bundle to send for troubleshooting")
    p_bundle.add_argument("--out-dir", default=".", help="Local directory to save the bundle (default: current directory)")

    p_restore = sub.add_parser("restore", parents=[common], help="Upload and restore a .tar.gz backup into /opt/bluetti-stack/ha-config")
    p_restore.add_argument("archive", help="Path to local .tar.gz backup file")

    return parser


def main() -> None:
    global _IDENTITY
    parser = build_parser()
    args = parser.parse_args()
    host = normalize_mdns_host(args.host)
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", host):
        sys.exit(f"'{args.host}' is not a usable host name or address.")
    if args.user:
        check_login_name(args.user)
    missing = [tool for tool in ("ssh", "scp") if not shutil.which(tool)]
    if missing:
        sys.exit(
            f"This computer has no {' / '.join(missing)} command. Install the OpenSSH client, then run this again.\n"
            "On Windows: Settings > Apps > Optional features > OpenSSH Client."
        )
    # An absolute path: scp is run from another folder.
    _IDENTITY = os.path.abspath(str(Path(args.identity).expanduser())) if args.identity else None
    if _IDENTITY and not os.path.isfile(_IDENTITY):
        if args.command and args.command != "install-key":
            sys.exit(f"SSH key file not found: {_IDENTITY}")
        print(f"Note: the key file {_IDENTITY} does not exist yet. 'Set up SSH key login' can create it.")

    try:
        if not args.command:
            sys.exit(interactive_menu(host, args.user))

        if args.command == "install-key":
            sys.exit(do_install_key(host, args.user))

        username, password = authenticate(host, args.user)

        if args.command == "shutdown":
            sys.exit(do_shutdown(host, username, password, assume_yes=args.yes))
        if args.command == "restart":
            sys.exit(do_restart(host, username, password, target=args.target, assume_yes=args.yes))
        if args.command == "backup":
            sys.exit(
                do_backup(
                    host,
                    username,
                    password,
                    out_dir=Path(args.out_dir).expanduser(),
                    include_db=args.include_db,
                )
            )
        if args.command == "support-bundle":
            sys.exit(do_support_bundle(host, username, password, out_dir=Path(args.out_dir).expanduser()))
        if args.command == "restore":
            sys.exit(
                do_restore(
                    host,
                    username,
                    password,
                    archive_path=Path(args.archive).expanduser(),
                    assume_yes=args.yes,
                )
            )
    except KeyboardInterrupt:
        print("\nCancelled by user (Ctrl+C).")
        sys.exit(130)


if __name__ == "__main__":
    main()
