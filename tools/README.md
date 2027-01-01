# tools/

Maintainer tools. Users don't need anything in this folder.

| File | Status | Purpose |
| --- | --- | --- |
| `check_images.py` | ready | Lists every image the Markdown files expect, which are still missing, and which are unused. `python3 tools/check_images.py` (add `--strict` to fail when any are missing) |
| `build.py` | ready | Embeds the files in [`stack/`](../stack/README.md) into the Windows setup form and the Python setup script, so both routes are built from one source. `python3 tools/build.py` (add `--check` to change nothing and exit 1 if a copy is stale) |
| `check_sync.py` | ready | Fails if either route would write something different from `stack/`, or if the two routes' complete `user-data` differ. Run before each commit and release. Exit 0 = `IN SYNC` |

`check_sync.py` does not just re-run the build. It gets each route's real output by calling the Python renderer and by reassembling the PowerShell template the way the script does, then compares that with `stack/`. It also runs `bash -n` on the shell scripts, compiles the Python, and compares the two manage tools: the support-bundle script (one Windows-only cleanup line is allowed to differ) and the restore script (must be identical). It also checks that both setup tools refuse the same reserved user names.

All three tools use only the Python standard library. The tests for `build.py` and `check_sync.py` are in [`tests/test_build_tools.py`](../tests/README.md).

Only the Pi-side files are generated. The route-specific parts stay hand-written in each setup tool: the SSH key option and prompts in Python, the password-only form in PowerShell.
