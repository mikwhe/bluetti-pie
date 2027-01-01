# Windows quick start

The simplest route: **Raspberry Pi Imager plus three double-click tools**. No Python, no SSH keys.

> Part of [bluetti-pie](../README.md). Prefer a terminal and SSH keys? Use the [Python route](../python-setup/README.md) instead. Both build the same Pi.

Words like "bake" and "oven" are explained in the [kitchen glossary](../docs/kitchen-glossary.md).

## What's in this folder

| File | Double-click it to… |
| --- | --- |
| `Launch-Bluetti-Pie-GUI.bat` | Create the first-boot files for your SD card (runs `Bluetti-Pie-Windows-GUI.ps1`) |
| `Check-Bluetti-Pie-Status.bat` | Watch the Pi build itself and see when Home Assistant is up (runs `Bluetti-Pie-Windows-Status.ps1`) |
| `Manage-Bluetti-Pie.bat` | Back up, restore, restart, shut down, or create a support bundle (runs `Bluetti-Pie-Windows-Manage.ps1`) |

Keep all six files in the **same folder**. The `.bat` files start the PowerShell scripts next to them.

**Getting the files.** Download the whole repository as a zip (on GitHub: **Code → Download ZIP**), extract all of it, and open the `win-setup` folder. It is inside a folder named `bluetti-pie-main`, which Windows may put inside a second folder of the same name. Keep the folders together, because this guide links to pages and pictures in `docs/`.

**If Windows warns you.** Files from a downloaded zip are marked as coming from the internet, so Windows may show a blue **Windows protected your PC** box, or an **Open File - Security Warning**, when you start a `.bat` file. Choose **More info → Run anyway** (or **Run**). To avoid the warning, right-click the zip before you extract it, choose **Properties**, tick **Unblock** and click **OK**.

![The Windows scripts folder](../docs/images/win-setup/01-scripts-folder.png)

**You need:** Windows 10 or 11, a Raspberry Pi with a microSD card, and [Raspberry Pi Imager](https://www.raspberrypi.com/software/). The status and manage tools use the **OpenSSH Client** that comes with Windows (Settings → Apps → Optional features, if it is missing).

Tested on Windows 11 (version 26H2).

---

## Step 1: Prep - Flash the SD card

Flash **Raspberry Pi OS Lite (64-bit)** with Raspberry Pi Imager and skip the OS customisation. Follow the [Flash the SD card](../docs/flash-sd-card.md) guide, then come back here.

When Imager finishes, leave the card in the reader. Windows shows its small **bootfs** drive (it holds `config.txt` and `cmdline.txt`). If you don't see it, unplug and re-insert the card.

## Step 2: The Recipe - Create the first-boot files

1. Double-click **`Launch-Bluetti-Pie-GUI.bat`**.
2. Fill in the form:

   | Field | What to enter |
   | --- | --- |
   | SD card boot drive | Filled in for you when the card is found; otherwise use **Select folder** |
   | Hostname | Default `bluetti-pie`. This is the name you will use to reach the Pi |
   | Username | Default `blue` |
   | Password / Confirm password | Choose your own. **If you leave both empty, the default password `etti` is used** (you are warned first) |
   | Wi-Fi (optional) | Leave the name empty to use a network cable. Otherwise enter your country code (for example `GB`), the network name and the password (8–63 characters) |

3. Click **Generate files**.

![The setup form](../docs/images/win-setup/02-setup-form.png)

The tool writes `user-data` (and `network-config` if you entered Wi-Fi details) onto the card. It never flashes the card, and an earlier copy of a file is kept as `.bak`.

![Setup finished](../docs/images/win-setup/03-setup-saved.png)

Open the card in Windows Explorer and you will see the new files: [screenshot](../docs/images/win-setup/04-sd-card-new-files.png).

> **Default versions.** The tool sets up the latest Home Assistant (`stable`) and `hassio-bluetti-bt` (`main`), plus `hassio-bluetti-modbus` 3.8.2. See [versions](../docs/versions.md).

## Step 3: Into the oven - Boot the Pi

Eject the card safely from Windows, put it in the Pi, connect the network cable and power on. The first start installs everything and takes roughly 15 minutes.

## Step 4: Watch the bake - Watch the build

Double-click **`Check-Bluetti-Pie-Status.bat`**. It:

1. waits for the Pi to answer on the network. If it can't find `bluetti-pie.local`, it asks for the hostname you chose or the Pi's address from your router (the manage tool does the same);
2. checks whether Home Assistant is up on port 8123 and, if so, shows the address to open;
3. if not, asks for the username (default `blue`), then your Pi password, and shows how far the build has got. Run it again in a few minutes.

<details>
<summary>Screenshots: what the status tool shows while the Pi bakes</summary>

SSH is up and the build has started:

![Status: SSH is up](../docs/images/win-setup/05-status-ssh-up.png)

The Pi is downloading the Home Assistant images:

![Status: images downloading](../docs/images/win-setup/06-status-downloading.png)

Still downloading. This can take a while on a slow connection:

![Status: images still downloading](../docs/images/win-setup/07-status-still-downloading.png)

Extracting the images:

![Status: images extracting](../docs/images/win-setup/08-status-extracting.png)

</details>

When Home Assistant is up the tool prints the link and waits for a key press before closing.

![Home Assistant is up](../docs/images/win-setup/09-status-ready.png)

## Step 5: Ready to Serve - Add your Bluetti

Open `http://bluetti-pie.local:8123` (use your hostname if you changed it), finish Home Assistant's welcome screens, then follow [Add your Bluetti](../docs/add-your-bluetti.md).

---

## Day-to-day: leftovers, reheating, and helpline samples - the manage tool

Double-click **`Manage-Bluetti-Pie.bat`** and choose from the menu. Files it downloads are saved to your **Desktop**.

| Option | What it does | Password prompts |
| --- | --- | --- |
| 1. Support bundle | Collects a redacted diagnostics file to send to whoever is helping you | 2 |
| 2. Restart Home Assistant | Restarts the Home Assistant container | 1 |
| 3. Back up | Downloads your Home Assistant settings. You are asked whether to include the history database (energy and long-term statistics); log files are left out | 2 |
| 4. Restore | Uploads a backup and puts it back. Your current settings are kept next to it on the Pi as `ha-config.pre-restore-<time>` | 2 |
| 5. Reboot | Reboots the Pi | 1 |
| 6. Shut down | Shuts the Pi down cleanly. Wait 20–30 seconds before unplugging | 1 |

Windows can't reuse an SSH connection, so each step asks for the Pi password again. The tool tells you how many times before it starts.

<details>
<summary>Screenshots: the manage tool</summary>

The menu:

![The manage menu](../docs/images/win-setup/manage-menu.png)

Creating a support bundle:

![Creating a support bundle](../docs/images/win-setup/manage-support-bundle.png)

Backing up:

![Backing up](../docs/images/win-setup/manage-backup.png)

Restoring. Type or drag the backup file onto the window when asked:

![Restore](../docs/images/win-setup/manage-restore.png)

</details>

---

## Good to know

* **Password login only.** There are no SSH keys on this route, which keeps it simple. Read [Security](../docs/security.md) before leaving the default password in place.
* **Something went wrong?** See [Troubleshooting](../docs/troubleshooting.md), and send a support bundle if you ask for help.
* **Rebuilding.** Everything on the Pi can be rebuilt from a fresh card in minutes. Take a backup first (option 3) and restore it afterwards (option 4).
