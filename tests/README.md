# tests/

Headless tests. The PowerShell ones run on Linux with PowerShell 7 (`pwsh`), normally in a throwaway container, so you don't need Windows or a Pi. `test_build_tools.py` needs only Python and bash.

| Test | Checks |
| --- | --- |
| `test_shacrypt.ps1` | The password hasher in the setup form against `openssl passwd -6`, including awkward passwords and lengths around the 64-byte boundaries |
| `test_generate.ps1` | `user-data` and `network-config` generation: placeholders, SSH settings, fixed versions, input validation, and the files really written to disk. The YAML is read back with a real parser and the values compared (hostname, user, password hash, Wi-Fi name and password) |
| `test_status.ps1` | The status tool's logic: host handling, why an SSH login failed, TCP/HTTP checks, the script sent to the Pi |
| `test_build_tools.py` | `tools/build.py` and `tools/check_sync.py` on a throwaway copy of the repo: in sync, drift in `stack/`, hand-edited generated regions, mode changes, new files, CRLF kept in the `.ps1`, content the build must refuse, support-bundle and restore-script drift, reserved user names that differ |
| `test_manage.ps1` | The manage tool's builders, and **really runs** the backup and restore scripts against a fake stack, including failed backups, refused archives, a failed swap and Home Assistant not starting afterwards. Also the support-bundle masking on sample lines, what the tool reports after a restore, a reboot and a shutdown (with ssh replaced by a stub), the question for the Pi's address, and the three `.bat` launchers |

The exact commands are under [Running the tests](#running-the-tests). The same tests run on GitHub for every push and pull request: see [checks.yml](../.github/workflows/checks.yml).

They do **not** cover the setup form itself or Windows' `ssh.exe` / `scp.exe`. Test those by hand on a real PC.

The Python tools in `python-setup/` have **no automated tests of their own**. What they share with the Windows tools is covered indirectly: `check_sync.py` proves both routes write the same `user-data`, and that the restore and support-bundle scripts are the same ones `test_manage.ps1` runs. Their prompts, SSH key handling and `scp` calls are tested by hand.

## Running the tests

Where the tests sit in the release process is shown in [How it works](../docs/how-it-works.md#the-whole-journey).

The Windows tools have headless tests that run on Linux in a throwaway container (no Pi and no Windows needed). From the repository root, with Podman or Docker:

```bash
IMG=mcr.microsoft.com/powershell
RUN="podman run --rm -v $PWD:/t:Z $IMG"     # use docker instead of podman if you prefer
APT="apt-get update -qq && apt-get install -y -qq"

# password hashing, checked against openssl
$RUN bash -c "$APT openssl && \
  pwsh /t/tests/test_shacrypt.ps1 /t/win-setup/Bluetti-Pie-Windows-GUI.ps1"

# user-data / network-config generation and file writing
$RUN bash -c "$APT openssl python3 python3-yaml && \
  pwsh /t/tests/test_generate.ps1 /t/win-setup/Bluetti-Pie-Windows-GUI.ps1"

# status tool logic
$RUN bash -c "$APT python3 && \
  pwsh /t/tests/test_status.ps1 /t/win-setup/Bluetti-Pie-Windows-Status.ps1"

# manage tool: really runs the backup/restore scripts against a fake stack
$RUN pwsh /t/tests/test_manage.ps1 /t/win-setup/Bluetti-Pie-Windows-Manage.ps1
```

```bash
# before every commit
python3 tools/check_sync.py
python3 tests/test_build_tools.py
```

The PowerShell tests each print `ALL PASSED`. A `SKIP` for ping is normal in a container.

GitHub runs the same commands for every push and pull request ([checks.yml](../.github/workflows/checks.yml)). It also starts the Python tools on Python 3.10 to 3.13, and parses every `.ps1` on Windows PowerShell 5.1.

**What the tests can't cover:** the GUI form itself, and `ssh.exe` / `scp.exe` on Windows. Check those by hand on a real PC.

## Rules learned the hard way

* In the PowerShell tools, **never capture the output of a function that runs `ssh` or `scp`** (`$x = ...`, `if (...)`, `@(...)`, pipes). It swallows what `ssh` prints and can stop its password prompt appearing.
* `@(@('a', $x))` in PowerShell is **not** a list of pairs: a single-item list flattens. Use a small function instead of arrays of arrays.
* PowerShell string comparison is case-insensitive by default; use `-ceq` / `-cne` / `-cmatch` when case matters (passwords, host names).
