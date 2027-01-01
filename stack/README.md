# stack/

Everything that runs **on the Pi**. This folder is meant to be the single source of truth: both the [Windows](../win-setup/README.md) and [Python](../python-setup/README.md) setup tools embed these files into the `user-data` they write to the SD card, so a change here reaches both routes.

_"These are the instructions the_ **_recipe_** _(the setup tool) writes onto the card: the files that run on_ **_the oven_** _(the Pi) while it bakes."_

| File | What it is |
| --- | --- |
| `MANIFEST` | The list of files below: where each goes on the Pi, and its permissions. Order here is the order in `user-data` |
| `compose.yaml` | Starts the Home Assistant container (image tag `stable`, host networking) |
| `deploy.sh` | Fetches the Bluetti integrations (pinned refs, overridable in `repos.conf`), installs them, generates the dashboard and starts Home Assistant. Safe to re-run |
| `repos.conf` | Per-Pi version overrides: `name|url|ref` |
| `update_dashboard.py` | Builds the **Bluetti** Home Assistant dashboard from Home Assistant's own device and entity registries. Standard library only. Runs at deploy time, on new devices, and every 15 minutes |
| `bluetti-ssh-recovery` | Console helper that reopens SSH password login for a limited time |
| `systemd/` | Units that regenerate the dashboard and close the recovery window at boot |

## Changing something

1. Edit the file here. Never edit the copies inside the setup scripts: they sit between `GENERATED` marker lines and are overwritten.
2. `python3 tools/build.py` copies `stack/` into [`python-setup/bluetti-pie-setup.py`](../python-setup/README.md) and [`win-setup/Bluetti-Pie-Windows-GUI.ps1`](../win-setup/README.md).
3. `python3 tools/check_sync.py` must say `IN SYNC` before you commit.

Rules for files in `stack/` (the build refuses anything else, with a message): plain ASCII, LF line endings, one newline at the end and no blank line after it, no whitespace-only lines, no line starting `'@`, no `'''`, no whitespace at the start of the first line, no backslash at the very end, and no `GENERATED` marker line. To add a file, put it here and add a line to `MANIFEST`.

Both setup tools therefore write exactly the same files, with the same permissions, to the Pi.

## Using the dashboard generator by hand

```bash
sudo python3 /opt/bluetti-stack/update_dashboard.py --list       # what was found
sudo python3 /opt/bluetti-stack/update_dashboard.py --dry-run    # print the YAML
sudo python3 /opt/bluetti-stack/update_dashboard.py              # write the dashboard
```

The generated `dashboards/bluetti.yaml` is overwritten each run. Don't edit it by hand.
