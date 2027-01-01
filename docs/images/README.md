# Screenshots

Guides use screenshots in three ways, depending on the page:

1. **A link with a description**, for one screenshot that is nice to have:
   `[what the recovery screen looks like](images/troubleshooting/ssh-key-recovery.png)`
2. **A picture shown in the page**, where the reader needs it to follow the step:
   `![The setup form](../docs/images/win-setup/02-setup-form.png)`
3. **A collapsible block**, for several screenshots that go with a series of steps:
   ```
   <details>
   <summary>Screenshots: what the status tool shows</summary>

   The Pi is downloading the Home Assistant images:

   ![Status: downloading](../docs/images/win-setup/06-status-downloading.png)

   Extracting the images:

   ![Status: extracting](../docs/images/win-setup/08-status-extracting.png)

   </details>
   ```

## Which one to use

| Use | When | Examples |
| --- | --- | --- |
| **Shown in the page** | The reader has to recognise the screen to do the step, or it is the result they are waiting for. Keep it to one or two per section | The setup form; each Pi Imager step; "Home Assistant is UP"; the dashboard overview |
| **Collapsible block** | Two or more shots of the same sequence that are reassuring but not needed to carry on | Status tool progress; the manage tool; Home Assistant's welcome screens; the per-device tabs |
| **Link** | A single optional shot, usually in troubleshooting or reference text. A link opens GitHub's file viewer and the reader has to come back, so don't use links inside a numbered walkthrough | The recovery screen; the `--list` output |

## Rules

* **Paths are relative to the Markdown file that uses them, and include the folder** (`images/dashboard/…`, not just the file name). The link path for each folder is below. Don't use full `https://github.com/…` or `raw.githubusercontent.com` addresses: they break in forks, on other branches, in the downloaded zip, and if the repository is renamed. If you use Obsidian, set **Files & Links → New link format** to *Relative path to file* and keep wikilinks off, or links work in Obsidian and break on GitHub.
* **Names are lowercase with hyphens, no spaces.** Steps that happen in order start with a number (`01-`, `02-`) so they sort in order.
* **Inside a numbered list, indent the picture or `<details>` block by three spaces** and leave a blank line before and after, or the numbering restarts.
* **Leave a blank line after `<summary>…</summary>` and before `</details>`**, or GitHub shows the Markdown inside as plain text.
* **One set of Pi Imager screenshots** serves both routes. It lives in `pi-imager/` and is used only by `docs/flash-sd-card.md`.
* **Captions say what a picture shows.** The EP760 overview shows PV3, which needs the experimental branch, so its caption links to [EP760 and the pending upstream fixes](../supported-models.md#ep760-and-the-pending-upstream-fixes).
* **`python3 tools/check_images.py --strict`** checks both embedded `![]()` images and plain links to image files, and lists any image no page uses. Run it before each commit that touches a guide.

## Before you commit any image

Look for personal details and blur or re-capture:

* device serial numbers and Bluetooth MAC addresses, including in graph legends and page titles
* your Pi's public address  (a private `192.168.x.x` address is fine)
* your Wi-Fi network name, and any password field showing text instead of dots
* browser tabs, bookmarks, and email addresses
* the Home Assistant home-location screen (it shows your location)
* never put a real support bundle in this repository (`*.tar.gz` is in `.gitignore`)

## `pi-imager/`

Used by: docs/flash-sd-card.md. Link path: `images/pi-imager/`

| File | Shows |
| --- | --- |
| `01-download.png` | Downloading or opening Raspberry Pi Imager |
| `02-select-device.png` | Choosing the Raspberry Pi device |
| `03-select-os.png` | Choosing Raspberry Pi OS Lite (64-bit) |
| `04-select-storage.png` | Choosing the SD card |
| `05-skip-customisation.png` | Skipping OS customisation |
| `06-write-image.png` | Writing the image |
| `07-accept-warning.png` | Accepting the warning before the write |

## `win-setup/`

Used by: win-setup/README.md. Link path: `../docs/images/win-setup/`

| File | Shows |
| --- | --- |
| `01-scripts-folder.png` | The Windows scripts folder |
| `02-setup-form.png` | The setup form |
| `03-setup-saved.png` | Setup saved confirmation |
| `04-sd-card-new-files.png` | Windows Explorer showing the SD card with the new files |
| `05-status-ssh-up.png` | Status tool: Pi answering, SSH up |
| `06-status-downloading.png` | Status tool: build running, images downloading |
| `07-status-still-downloading.png` | Status tool: images still downloading |
| `08-status-extracting.png` | Status tool: images extracting |
| `09-status-ready.png` | Status tool: Home Assistant is up |
| `manage-menu.png` | The manage tool menu |
| `manage-support-bundle.png` | Creating a support bundle |
| `manage-backup.png` | Backing up |
| `manage-restore.png` | Restoring |

## `python-setup/`

Used by: python-setup/README.md (dashboard-list is also linked from docs/troubleshooting.md). Link path: `../docs/images/python-setup/` (from docs/: `images/python-setup/`)

| File | Shows |
| --- | --- |
| `01-confirm-mount.png` | Setup: confirming the mounted `bootfs` partition |
| `02-user-access.png` | Setup: hostname, username, password and SSH key |
| `03-wifi-access.png` | Setup: optional Wi-Fi settings |
| `04-setup-complete.png` | Setup complete |
| `05-status-wifiup-nossh.png` | Status tool: Pi answering, SSH not ready yet |
| `06-status-ssh-up.png` | Status tool: SSH up, build started |
| `07-status-downloading.png` | Status tool: images downloading |
| `08-status-building.png` | Status tool: images extracted, deployment finished, Home Assistant starting |
| `09-status-ready.png` | Status tool: Home Assistant is up |
| `manage-menu.png` | The manage tool menu |
| `manage-install-key.png` | Installing a new SSH key from another computer |
| `dashboard-list.png` | Dashboard generator listing the entities it found |

## `dashboard/`

Used by: docs/add-your-bluetti.md, docs/supported-models.md and the root README.md (overview shots); 08-refresh-dashboard is also linked from docs/troubleshooting.md. Link path: `images/dashboard/` (from the root README: `docs/images/dashboard/`)

| File | Shows |
| --- | --- |
| `01-onboarding.png` | Home Assistant welcome / onboarding screen |
| `02-create-account.png` | Creating the Home Assistant user account |
| `03-discovered-devices.png` | Bluetooth devices discovered automatically |
| `04-add-bluetooth-device.png` | Starting to add a discovered Bluetooth device |
| `05-confirm-device.png` | Confirming the device and its address |
| `06-add-device.png` | Adding the device (area and finish) |
| `07-bluetti-in-sidebar.png` | Bluetti selected in the sidebar, with the generated dashboard |
| `08-refresh-dashboard.png` | Refreshing the Bluetti dashboard |
| `09-modbus-enable-on-device.png` | Enabling Modbus on the power station |
| `10-modbus-add-integration.png` | Adding the Bluetti Modbus integration |
| `11-modbus-add-apex-300.png` | Adding an Apex 300 over Modbus |
| `12-overview-general.png` | The dashboard's Overview tab |
| `overview-ep760.png` | EP760 sensors found (experimental branch, includes PV3) |
| `overview-ac2a.png` | AC2A sensors found |
| `overview-apex-300.png` | Apex 300 sensors found |
| `overview-ac200l.png` | AC200L sensors found |

## `troubleshooting/`

Used by: docs/troubleshooting.md. Link path: `images/troubleshooting/`

| File | Shows |
| --- | --- |
| `ssh-key-recovery.png` | Running sudo bluetti-ssh-recovery at the Pi |
| `ep760-custom-branch.png` | The EP760 custom branch line in repos.conf |
