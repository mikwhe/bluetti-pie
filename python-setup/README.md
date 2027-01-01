# Python route (advanced)

Cross-platform tools for people comfortable with a terminal. They use **SSH keys** by default and only the Python standard library plus the OpenSSH tools already on your computer.

> Part of [bluetti-pie](../README.md). Want the simplest route on Windows? Use the [Windows quick start](../win-setup/README.md). Both build the same Pi.

Words like "bake" and "oven" are explained in the [kitchen glossary](../docs/kitchen-glossary.md).

## What's in this folder

| File | Purpose |
| --- | --- |
| `bluetti-pie-setup.py` | Prepares the flashed SD card: `user-data`, optional Wi-Fi `network-config`, and your SSH public key |
| `bluetti-pie-status.py` | Waits for the Pi, checks Home Assistant on port 8123, and shows build logs over SSH if it isn't up yet |
| `bluetti-pie-manage.py` | Day-to-day tasks over SSH: backup, restore, restarts, shutdown, support bundle, key installation |

**You need:** Python 3.10 or later and an OpenSSH client (`ssh`, `scp`, `ssh-keygen`).

**Tested on Linux.** macOS has not been tested yet. On Windows the tools work, but the [Windows quick start](../win-setup/README.md) is simpler.

> **On Windows,** type `python` or `py` wherever this guide says `python3`. There, `python3` usually opens the Microsoft Store instead of running Python.

---

## Step 1: Prep - Flash the SD card

Follow [Flash the SD card](../docs/flash-sd-card.md) (Raspberry Pi OS Lite 64-bit, skip OS customisation), then come back here. Leave the card plugged in so its **bootfs** partition is mounted.

## Step 2: The Recipe - Configure the card

```bash
python3 bluetti-pie-setup.py
```

The script:

1. finds your mounted `bootfs` partition (or lets you enter the path);
2. asks for a **hostname** (default `bluetti-pie`), **username** (default `blue`) and **password** (default `etti`);
3. optionally finds an SSH public key in `~/.ssh`, or offers to create an `ed25519` key pair, and puts the public key in `user-data`;
4. optionally writes Wi-Fi settings to `network-config`.

<details>
<summary>Screenshots: what the setup script asks</summary>

Confirming the mounted `bootfs` partition:

![Setup: confirming the bootfs partition](../docs/images/python-setup/01-confirm-mount.png)

Hostname, username, password and SSH key:

![Setup: hostname, username, password and SSH key](../docs/images/python-setup/02-user-access.png)

Optional Wi-Fi settings:

![Setup: optional Wi-Fi settings](../docs/images/python-setup/03-wifi-access.png)

Setup complete:

![Setup complete](../docs/images/python-setup/04-setup-complete.png)

</details>

Eject the card, put it in the Pi and power it on.

## Step 3: Into the oven - Watch the build

```bash
python3 bluetti-pie-status.py
```

If you chose another hostname, add `--host <hostname>`. If Home Assistant isn't up yet, the tool waits for SSH, logs in with your key, and prints `cloud-init status` and the end of `/var/log/bluetti-deploy.log`. Run it again in a few minutes.

<details>
<summary>Screenshots: what the status tool shows while the Pi bakes</summary>

The Pi answers on the network, but SSH isn't ready yet:

![Status: Pi is up, SSH not ready yet](../docs/images/python-setup/05-status-wifiup-nossh.png)

SSH is up and the build has started:

![Status: SSH is up](../docs/images/python-setup/06-status-ssh-up.png)

The Pi is downloading the Home Assistant images:

![Status: images downloading](../docs/images/python-setup/07-status-downloading.png)

The images are extracted, the deployment finishes and Home Assistant starts:

![Status: deployment finished, Home Assistant starting](../docs/images/python-setup/08-status-building.png)

</details>

When it finishes you will see `Home Assistant is UP at http://bluetti-pie.local:8123/`:

![Status: Home Assistant is up](../docs/images/python-setup/09-status-ready.png)

## Step 4: Ready to Serve - Add your Bluetti

Follow [Add your Bluetti](../docs/add-your-bluetti.md).

---

## Day-to-day: leftovers, reheating, and helpline samples - `bluetti-pie-manage.py`

> **On Windows?** The [PowerShell manage tool](../win-setup/README.md#day-to-day-leftovers-reheating-and-helpline-samples---the-manage-tool) (`Manage-Bluetti-Pie.bat`) is the preferred way to manage the Pi. It logs in with your password, so if you plan to use it, choose your own password during setup and answer `n` to **Disable SSH password login**.

Run it with no arguments for a menu, or give a command:

| Command                                               | What it does                                                                                                                        |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `python3 bluetti-pie-manage.py backup`                | Downloads a timestamped `.tar.gz` of `/opt/bluetti-stack/ha-config`. The history database is left out unless you add `--include-db` |
| `python3 bluetti-pie-manage.py restore <file.tar.gz>` | Uploads a backup, keeps the current settings as `ha-config.pre-restore-<time>`, extracts the backup and restarts Home Assistant     |
| `python3 bluetti-pie-manage.py restart --target ha`   | Restarts the Home Assistant container                                                                                               |
| `python3 bluetti-pie-manage.py restart --target host` | Reboots the Pi                                                                                                                      |
| `python3 bluetti-pie-manage.py shutdown`              | Shuts the Pi down cleanly                                                                                                           |
| `python3 bluetti-pie-manage.py support-bundle`        | Creates a redacted diagnostics file to send when asking for help                                                                    |
| `python3 bluetti-pie-manage.py install-key`           | Installs your computer's SSH key on the Pi                                                                                          |

Options, given before or after the command:

| Option | What it does |
| --- | --- |
| `--host <name or address>` | The Pi to connect to (default `bluetti-pie.local`) |
| `--user <name>` | The login name on the Pi |
| `-i <key file>` | Use this SSH private key instead of the default ones. The status tool accepts `-i` too |
| `-y` | Do not ask "are you sure?" before a restore, a reboot (`restart --target host`) or a shutdown. Restarting only Home Assistant never asks |

### SSH keys

Login is key-first. Setup normally uses your existing key, or creates `~/.ssh/id_ed25519`. If it had to create a separate key (`~/.ssh/id_ed25519_bluetti_pie`), both tools find that one by themselves; for any other key, add `-i <key file>`. If key login isn't set up, the tool works out why (changed host key, Pi accepts keys only, unreachable, or passwords allowed) and tells you, then offers to install your key (`install-key`).

**Locked out from a new computer?** If the Pi was set up with key-only SSH, a new computer has no key on it. See [Troubleshooting → locked out of SSH](../docs/troubleshooting.md#locked-out-of-ssh-from-a-new-computer).

<details>
<summary>Screenshots: the manage tool</summary>

The menu:

![The manage menu](../docs/images/python-setup/manage-menu.png)

Installing your SSH key from a new computer:

![Installing an SSH key](../docs/images/python-setup/manage-install-key.png)

</details>

## Dashboards

The Bluetti dashboard is generated automatically. To see which devices and sensors the generator found, run this on the Pi ([example output](../docs/images/python-setup/dashboard-list.png)):

```bash
sudo python3 /opt/bluetti-stack/update_dashboard.py --list
```

## Custom builds

To run a pull request, fork or other branch of the Bluetti integrations, see [Custom branches and overrides](../docs/troubleshooting.md#custom-branches-and-overrides).
