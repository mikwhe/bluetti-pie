#!/usr/bin/env python3
"""
bluetti-pie install & startup status checker.
Uses Python standard library only (optional `sshpass` for password fallback).

SSH is key-first. If key login fails the tool works out why (changed host key, Pi accepts keys
only, unreachable, or passwords allowed) and says so, instead of asking for a password that
cannot work. Without `sshpass`, ssh asks for the password itself.
"""

from __future__ import annotations

import argparse
import getpass
import os
import platform
import re
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request

if sys.version_info < (3, 10):
    sys.exit("This tool needs Python 3.10 or later. You are running Python " + sys.version.split()[0] + ".")

DEFAULT_HOST = "bluetti-pie.local"
DEFAULT_USER = "blue"
DEFAULT_PASS = "etti"
DEFAULT_HA_PORT = 8123
DEFAULT_SSH_PORT = 22
PING_INTERVAL_SEC = 10
PING_TIMEOUT_SEC = 120
SSH_WAIT_TIMEOUT_SEC = 60
SSH_RETRY_INTERVAL_SEC = 5
INTERACTIVE = ""  # "password" meaning: let ssh prompt on the terminal itself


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


def ping_once(host: str) -> bool:
    system = platform.system()
    if system == "Windows":
        cmd = ["ping", "-n", "1", "-w", "2000", host]
    elif system == "Darwin":
        cmd = ["ping", "-c", "1", "-W", "2000", host]
    else:
        cmd = ["ping", "-c", "1", "-W", "2", host]

    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
            check=False,
        )
        return proc.returncode == 0
    except Exception:
        return False


def wait_for_server(host: str, interval: int = PING_INTERVAL_SEC, timeout: int = PING_TIMEOUT_SEC) -> bool:
    print(f"\n[1/2] Checking server reachability for {host} (every {interval}s, timeout {timeout}s; Ctrl+C to cancel)...")
    deadline = time.monotonic() + timeout
    attempt = 0

    while True:
        attempt += 1
        if ping_once(host):
            print(f"Server up: {host} responded to ping (attempt {attempt}).")
            return True

        remaining = deadline - time.monotonic()
        if remaining <= 0:
            print(f"Timed out after {timeout}s waiting for {host} to respond to ping.")
            return False

        sleep_for = min(interval, remaining)
        print(f"  No response yet (attempt {attempt}); retrying in {int(round(sleep_for))}s...")
        time.sleep(sleep_for)


def check_ha_http(host: str, port: int = DEFAULT_HA_PORT) -> tuple[str, str]:
    """Returns ("up" | "error" | "down", message). "error" = a server error (HTTP 500 and above):
    something answers, but Home Assistant is not up, so the build is then looked at."""
    url = f"http://{host}:{port}/"
    try:
        req = urllib.request.Request(url, method="GET")
        with urllib.request.urlopen(req, timeout=4) as resp:
            return "up", f"Home Assistant is UP at {url} (HTTP {resp.status})."
    except urllib.error.HTTPError as exc:
        if exc.code < 500:
            return "up", f"Home Assistant answers at {url} (HTTP {exc.code})."
        return "error", f"Something answers at {url}, but with an error (HTTP {exc.code}). Home Assistant may still be starting."
    except urllib.error.URLError as exc:
        return "down", f"Home Assistant not reachable on {url} ({exc.reason})."
    except Exception as exc:
        return "down", f"Home Assistant check failed on {url} ({exc})."


def check_tcp_port(host: str, port: int, timeout: float = 2.5) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except Exception:
        return False


def wait_for_ssh_port(
    host: str,
    port: int = DEFAULT_SSH_PORT,
    interval: int = SSH_RETRY_INTERVAL_SEC,
    timeout: int = SSH_WAIT_TIMEOUT_SEC,
) -> bool:
    print(f"Waiting for SSH (port {port}) on {host} (up to {timeout}s; Ctrl+C to cancel)...")
    deadline = time.monotonic() + timeout
    attempt = 0

    while True:
        attempt += 1
        if check_tcp_port(host, port, timeout=2.5):
            print(f"SSH port {port} is open on {host} (attempt {attempt}).")
            return True

        remaining = deadline - time.monotonic()
        if remaining <= 0:
            print(f"SSH port {port} still refused/unreachable on {host} after {timeout}s.")
            return False

        sleep_for = min(interval, remaining)
        print(f"  SSH not ready yet (attempt {attempt}); retrying in {int(round(sleep_for))}s...")
        time.sleep(sleep_for)


_IDENTITY: str | None = None  # optional private key path from --identity


def _setup_key() -> str | None:
    """The key the setup tool generates. ssh does not try it by itself, because of its name."""
    key = os.path.join(os.path.expanduser("~"), ".ssh", "id_ed25519_bluetti_pie")
    return key if os.path.isfile(key) else None


def _ssh_base_opts(port: int = DEFAULT_SSH_PORT) -> list[str]:
    opts = [
        "-p",
        str(port),
        "-o",
        "StrictHostKeyChecking=accept-new",
        "-o",
        "ConnectTimeout=8",
        "-o",
        "LogLevel=ERROR",
    ]
    identity = _IDENTITY or _setup_key()
    if identity:
        opts += ["-i", identity]
    return opts


def key_auth_works(host: str, username: str, port: int = DEFAULT_SSH_PORT) -> bool:
    opts = [*_ssh_base_opts(port), "-o", "BatchMode=yes"]
    proc = subprocess.run(
        ["ssh", *opts, f"{username}@{host}", "true"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    return proc.returncode == 0


def diagnose_login(host: str, username: str, port: int = DEFAULT_SSH_PORT) -> str:
    """Why key login failed: 'hostkey', 'keyonly', 'password' or 'unreachable'."""
    opts = [*_ssh_base_opts(port), "-o", "BatchMode=yes", "-o", "PreferredAuthentications=none"]
    try:
        proc = subprocess.run(["ssh", *opts, f"{username}@{host}", "true"],
                              capture_output=True, text=True, timeout=30, check=False)
    except (subprocess.TimeoutExpired, OSError):
        return "unreachable"
    err = proc.stderr or ""
    if "HOST IDENTIFICATION HAS CHANGED" in err or "Host key verification failed" in err:
        return "hostkey"
    m = re.search(r"Permission denied \(([^)]*)\)", err)
    if m:
        methods = {x.strip() for x in m.group(1).split(",")}
        return "password" if methods & {"password", "keyboard-interactive"} else "keyonly"
    return "unreachable"


def run_remote_ssh(
    host: str,
    username: str,
    password: str | None,
    remote_cmd: str,
    port: int = DEFAULT_SSH_PORT,
) -> tuple[int, str, str]:
    opts = _ssh_base_opts(port)
    if password is None:
        cmd = ["ssh", *opts, f"{username}@{host}", remote_cmd]
        proc = subprocess.run(cmd, text=True, capture_output=True, check=False)
        return proc.returncode, proc.stdout, proc.stderr

    if password and shutil.which("sshpass"):
        # Only the password is tried: ssh must not stop to ask for the passphrase of a key, which sshpass cannot answer.
        opts += ["-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive"]
        cmd = ["sshpass", "-e", "ssh", *opts, f"{username}@{host}", remote_cmd]
        proc = subprocess.run(cmd, text=True, capture_output=True, check=False,
                              env={**os.environ, "SSHPASS": password})  # never on the command line
        return proc.returncode, proc.stdout, proc.stderr

    cmd = ["ssh", *opts, f"{username}@{host}", remote_cmd]
    proc = subprocess.run(cmd, text=True, check=False)
    return proc.returncode, "", ""


def inspect_remote_build(
    host: str,
    username: str,
    password: str | None,
    port: int = DEFAULT_SSH_PORT,
) -> int:
    print(f"\nConnecting via SSH as '{username}' to {host} to inspect deploy & container logs...")
    remote_script = r"""
echo "=== cloud-init status ==="
cloud-init status 2>/dev/null || true

echo ""
echo "=== /var/log/bluetti-deploy.log ==="
if [ -f /var/log/bluetti-deploy.log ]; then
  if grep -qE '^DEPLOY OK$' /var/log/bluetti-deploy.log; then
    echo "STATUS: DEPLOY OK found in /var/log/bluetti-deploy.log"
    echo "--- Versions installed ---"
    grep -E '^using ' /var/log/bluetti-deploy.log || true
    tail -n 25 /var/log/bluetti-deploy.log
    echo ""
    echo "=== docker ps ==="
    docker ps -a 2>&1 || true
    echo ""
    echo "=== homeassistant docker logs (last 40 lines) ==="
    docker logs --tail=40 homeassistant 2>&1 || true
  else
    echo "STATUS: DEPLOY OK not yet reached (build in progress or failed)"
    echo "--- Versions installed so far ---"
    grep -E '^using ' /var/log/bluetti-deploy.log || echo "(none yet)"
    echo "--- Last 35 lines of /var/log/bluetti-deploy.log ---"
    tail -n 35 /var/log/bluetti-deploy.log
    echo ""
    echo "--- Matching error/fail lines ---"
    m=$(grep -iE 'fail|error|fatal|err:|permission denied|could not resolve|unable to locate' /var/log/bluetti-deploy.log | tail -n 25)
    if [ -n "$m" ]; then printf '%s\n' "$m"; else echo "No obvious error lines matched."; fi
  fi
else
  echo "STATUS: /var/log/bluetti-deploy.log does not exist yet."
  if [ -f /var/log/cloud-init-output.log ]; then
    echo "--- Last 30 lines of /var/log/cloud-init-output.log ---"
    # The log is not readable by every account; sudo -n never stops to ask for a password.
    sudo -n tail -n 30 /var/log/cloud-init-output.log 2>/dev/null || tail -n 30 /var/log/cloud-init-output.log
  fi
fi
"""
    rc, out, err = run_remote_ssh(host, username, password, remote_script, port=port)
    if out:
        print(out)
    if err:
        print(err, file=sys.stderr)
    if rc != 0 and not out:
        print(f"SSH command exited with code {rc}. Check username, password/key, or SSH service on {host}.", file=sys.stderr)
    return rc


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Check bluetti-pie server, Home Assistant, and build logs.")
    parser.add_argument("--host", default=DEFAULT_HOST, help=f"Device hostname or .local address (default: {DEFAULT_HOST})")
    parser.add_argument("--port", type=int, default=DEFAULT_HA_PORT, help=f"Home Assistant port (default: {DEFAULT_HA_PORT})")
    parser.add_argument("--ssh-port", type=int, default=DEFAULT_SSH_PORT, help=f"SSH port (default: {DEFAULT_SSH_PORT})")
    parser.add_argument("--user", help=f"SSH username (default: {DEFAULT_USER})")
    parser.add_argument("-i", "--identity", help="Path to the SSH private key to use")
    parser.add_argument("--interval", type=int, default=PING_INTERVAL_SEC, help=f"Ping retry seconds (default: {PING_INTERVAL_SEC})")
    parser.add_argument("--timeout", type=int, default=PING_TIMEOUT_SEC, help=f"Max wait seconds for ping (default: {PING_TIMEOUT_SEC})")
    parser.add_argument("--ssh-timeout", type=int, default=SSH_WAIT_TIMEOUT_SEC, help=f"Max wait seconds for SSH port (default: {SSH_WAIT_TIMEOUT_SEC})")
    return parser.parse_args()


def main() -> None:
    global _IDENTITY
    args = parse_args()
    _IDENTITY = os.path.expanduser(args.identity) if args.identity else None
    if _IDENTITY and not os.path.isfile(_IDENTITY):
        sys.exit(f"SSH key file not found: {_IDENTITY}")
    host = normalize_mdns_host(args.host)
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", host):
        sys.exit(f"'{args.host}' is not a usable host name or address.")

    try:
        server_up = wait_for_server(host, interval=args.interval, timeout=args.timeout)
        if not server_up:
            sys.exit(1)

        print(f"\n[2/2] Checking Home Assistant on {host}:{args.port}...")
        ha_state, ha_msg = check_ha_http(host, args.port)
        ha_up = ha_state == "up"
        if ha_state == "down" and check_tcp_port(host, args.port, timeout=2.5):
            ha_up = True
            ha_msg = f"Home Assistant TCP port {args.port} is open on {host} (still initializing HTTP)."

        print(ha_msg)
        if ha_up:
            sys.exit(0)

        print("\nHome Assistant is not up yet. Checking SSH access to inspect build/container status...")
        if not shutil.which("ssh"):
            print("This computer has no ssh command. Install the OpenSSH client, then run this again.", file=sys.stderr)
            print("On Windows: Settings > Apps > Optional features > OpenSSH Client.", file=sys.stderr)
            sys.exit(1)
        if not wait_for_ssh_port(host, port=args.ssh_port, timeout=args.ssh_timeout):
            sys.exit(1)

        username = (args.user or input(f"SSH username [{DEFAULT_USER}]: ").strip() or DEFAULT_USER)
        # A name starting with "-" would be read by ssh as an option.
        if not re.fullmatch(r"[a-z_][a-z0-9_-]*", username):
            print(f"'{username}' is not a valid Linux username.", file=sys.stderr)
            sys.exit(1)
        password: str | None = None
        if key_auth_works(host, username, port=args.ssh_port):
            print(f"Authenticated via SSH key as '{username}@{host}'.")
        else:
            why = diagnose_login(host, username, port=args.ssh_port)
            if why == "hostkey":
                print(f"\nThe Pi's SSH host key has changed (normal after re-imaging the card).", file=sys.stderr)
                print(f"Remove the old entry and run this again:  ssh-keygen -R {host}", file=sys.stderr)
                sys.exit(1)
            if why == "keyonly":
                print(f"\n'{username}@{host}' only accepts SSH keys, and none of your keys is installed on it.", file=sys.stderr)
                print("Run this from the computer you ran setup on, or see 'Locked out of SSH' in docs/troubleshooting.md.", file=sys.stderr)
                sys.exit(1)
            if why == "unreachable":
                print(f"\nCould not open an SSH session to {username}@{host}. The Pi may still be starting; try again shortly.", file=sys.stderr)
                sys.exit(1)
            if shutil.which("sshpass"):
                print("SSH key login not available; enter password fallback:")
                pw_in = getpass.getpass(f"SSH password for '{username}' (Enter for '{DEFAULT_PASS}'): ")
                password = pw_in if pw_in else DEFAULT_PASS
            else:
                print("SSH key login not available; ssh will ask for the password itself.")
                password = INTERACTIVE

        inspect_remote_build(host, username, password, port=args.ssh_port)
        sys.exit(1)

    except KeyboardInterrupt:
        print("\nCancelled by user (Ctrl+C).")
        sys.exit(130)


if __name__ == "__main__":
    main()
