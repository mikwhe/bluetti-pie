# Troubleshooting

## Getting help: the support bundle

If something isn't working, create a **support bundle** and send that one file with a description of the problem.

* **Windows route:** `Manage-Bluetti-Pie.bat` → option 1. The file is saved to your Desktop.
* **Python route:** `python3 bluetti-pie-manage.py support-bundle`

**Included:** system and Docker status, with `compose.yaml`; Home Assistant, Bluetti integration and library versions; recent Home Assistant and deployment logs (plus the last 500 warnings and errors); the end of the first-boot (cloud-init) log; service status; the dashboard entity list; `configuration.yaml`.
**Masked:** passwords, tokens and keys; logins inside web addresses; SSH keys, their fingerprints and, in the first-boot log, their comments (usually `you@your-computer`); IPv6 addresses; Bluetooth MAC addresses (partly). Masking is automatic and cannot catch everything, so look through the files before you post them in public.
**Still visible:** your device names and serial numbers, and the Pi's local IP address and hostname.
**Never collected:** Home Assistant login data (`.storage`), `secrets.yaml`, the history database, Wi-Fi settings, SSH keys.

To see exactly what is inside before you send it, list it: `tar -tzf bluetti-support-<timestamp>.tar.gz`.

### Detailed Bluetti logging

The Bluetti integrations log at `info` level. Detailed (`debug`) logging writes about 300 MB a day with three devices, so turn it on only while you are chasing a problem:

1. On the Pi, edit `/opt/bluetti-stack/ha-config/configuration.yaml` and change `info` to `debug` on the two `custom_components.bluetti_…` lines under `logger:`.
2. Restart Home Assistant (manage tool).
3. Reproduce the problem, create a support bundle, then change the lines back and restart again.

---

## The status tool

**Nothing answers (the Pi never appears).** Check the cable and power, and give a new card several minutes for its first start. Try the Pi's address from your router instead of the name: `-HostName 192.168.x.x` (Windows) or `--host 192.168.x.x` (Python).

**Port 22 or 8123 refused right after the Pi answers a ping.** The network comes up before the setup has finished creating the user and starting SSH and Docker. Wait a minute and run the status tool again.

**See the full build log on the Pi:**

```bash
cloud-init status
tail -n 50 /var/log/bluetti-deploy.log
```

## SSH

### "Remote host identification has changed"

Re-flashing the card gives the Pi a new SSH identity. Remove the old entry on your computer and try again:

```bash
ssh-keygen -R bluetti-pie.local
```

(use your hostname if you changed it).

### `ssh.exe` not found (Windows)

The status and manage tools use Windows' OpenSSH Client. Turn it on under **Settings → Apps → Optional features → Add a feature → OpenSSH Client**.

### Asked for the password again and again (Windows)

Expected. Windows can't reuse an SSH connection, so every step asks again. The manage tool tells you how many times to expect.

### "Only accepts SSH keys"

The Pi was set up with the Python route in key-only mode, so a password can't work. Use the Python tools from the computer you set it up on, or see below.

### Locked out of SSH from a new computer

If the Pi is key-only, a new computer has no key on it. At the Pi's own keyboard and screen, log in and run:

```bash
sudo bluetti-ssh-recovery
```

This opens password login for 15 minutes (`sudo bluetti-ssh-recovery on 30` for 30; `off` to close it sooner). It closes by itself, and always at the next reboot. It then prints the command to run on the new computer, including the Pi's address: [what the recovery screen looks like](images/troubleshooting/ssh-key-recovery.png).

While it's open, on the new computer run `python3 bluetti-pie-manage.py --host <ip-shown-on-the-Pi> install-key` and enter the Pi password once. If the Pi still uses the default password, the command warns you first. Change it with `passwd` and run it again.

## Other messages

### "setlocale: LC_ALL: cannot change locale (en_US.UTF-8)" when logging in

Harmless. Your computer forwards its language settings over SSH and the Pi only has `en_GB.UTF-8` generated. Nothing in bluetti-pie depends on it. To silence it on a Pi you can run `sudo dpkg-reconfigure locales` and add the locale it names. 

### Home Assistant looks empty or the dashboard is out of date

Wait a moment after adding a device, then use **⋮ menu → Refresh** on the Bluetti dashboard ([where to find Refresh](images/dashboard/08-refresh-dashboard.png)).

To see what the generator found, run this on the Pi ([example output](images/python-setup/dashboard-list.png)):

```bash
sudo python3 /opt/bluetti-stack/update_dashboard.py --list
```

### A Bluetti is not found over Bluetooth, or was found before and is not now

A Bluetti accepts one Bluetooth connection at a time, and it can stop answering for a while after a lot of Bluetooth requests, for example when you have built the Pi more than once in a day. Home Assistant then does not offer the unit, or shows it without readings.

1. Close the Bluetti app on any phone nearby, and switch off any other Pi or Home Assistant that talks to the same unit.
2. Restart the Bluetti itself (switch it off and on again).
3. Wait a minute or two. The unit should appear under **Settings → Devices & services**, or its readings should return.

`Timeout` warnings from `bluetti_bt_lib` in the Home Assistant log are normal in small numbers, even when everything works.

## Custom branches and overrides

To test a PR, fork, or temporary branch on a running Pi, edit `/opt/bluetti-stack/repos.conf` (`name|url|ref`, leaving URL or ref blank to keep defaults) and redeploy:

```bash
sudo nano /opt/bluetti-stack/repos.conf
sudo /opt/bluetti-stack/deploy.sh
```

### EP760 workaround until the upstream fixes are released

EP760 owners need two upstream changes that are not yet released: one in the integration and one in its library (see [Supported models](supported-models.md#ep760-and-the-pending-upstream-fixes)). Pointing the Pi at the integration's pull request alone (`pr/253`) is not enough, because the library change is a separate pull request.

Until both are released, you can use the branch the author used for EP760 testing. It carries the library change inside the integration. Add this line to `/opt/bluetti-stack/repos.conf` and run `sudo /opt/bluetti-stack/deploy.sh`:

```
hassio-bluetti-bt|https://github.com/mikwhe/hassio-bluetti-bt.git|vendored-lib-2026-12
```

This is a temporary, unofficial branch. Once the upstream releases include the fix, remove the line and run `deploy.sh` again. Screenshot: [the EP760 line in `repos.conf`](images/troubleshooting/ep760-custom-branch.png).
