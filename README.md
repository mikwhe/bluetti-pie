# bluetti-pie

[![Checks](https://github.com/mikwhe/bluetti-pie/actions/workflows/checks.yml/badge.svg)](https://github.com/mikwhe/bluetti-pie/actions/workflows/checks.yml)

*Built around reproducible, disposable infrastructure—so when hardware dies or software moves on, you can rebuild cleanly in minutes.*

**Easy-as-pie Home Assistant monitoring for Bluetti power stations on a Raspberry Pi.**

`bluetti-pie` turns a low-cost Raspberry Pi (a second-hand Pi 4 is plenty) into a self-building Home Assistant appliance for Bluetti units, using the community **Bluetooth** (`bluetti_bt`) and **TCP Modbus** (`bluetti_modbus`) integrations. You prepare an SD card, plug it in, and the Pi installs Docker, Home Assistant and the Bluetti integrations by itself, then builds a Bluetti dashboard from whatever devices it finds.

> **Disclaimer:** `bluetti-pie` is an independent community project. It is not affiliated with, endorsed by, or supported by Bluetti.

## Is this for you?

If you just want Home Assistant on a Pi, the [official installer](https://www.home-assistant.io/installer/) is the simplest route. `bluetti-pie` is for people who want to build from code: the Pi, Bluetti integrations and dashboard are defined in this repo, so you can read it, change it and rebuild it.

|                      | **Official Home Assistant installer**                  | **bluetti-pie**                                                        |
| -------------------- | ------------------------------------------------------ | ---------------------------------------------------------------------- |
| What it installs     | Home Assistant OS: the full system                     | Home Assistant in a container, on Raspberry Pi OS                      |
| Bluetti integrations | You add them yourself                                  | Installed on first boot, versions set in code                          |
| Bluetti dashboard    | You build it                                           | Generated from the devices found, and kept up to date                  |
| Add-ons              | Yes                                                    | No                                                                     |
| Updating             | From the Home Assistant web page                       | Bake a new card and restore your backup                                |
| First start          | A few minutes                                          | 15 minutes or more: everything is downloaded and built on the Pi       |
| Extra tools          | Home Assistant's own backup                            | Build status, backup and restore, redacted support bundle              |
| Choose it if         | You want a whole smart home with the least effort      | You want a Bluetti monitor you can read, change and rebuild from code  |

The reasons behind these choices are in the [design notes](docs/design.md).

New to this? Think of it as a recipe: ingredients, prep, then into the oven. See the [kitchen glossary](docs/kitchen-glossary.md).

## The dashboard builds itself

The **Overview** tab, generated from whatever Bluetti devices Home Assistant finds:

![The generated Bluetti dashboard: Overview tab](docs/images/dashboard/12-overview-general.png)

<details>
<summary>Screenshots: one tab per device (EP760, Apex 300, AC200L, AC2A)</summary>

EP760. This shot shows PV3, which needs the [pending upstream fixes](docs/supported-models.md#ep760-and-the-pending-upstream-fixes):

![EP760 device tab](docs/images/dashboard/overview-ep760.png)

Apex 300:

![Apex 300 device tab](docs/images/dashboard/overview-apex-300.png)

AC200L:

![AC200L device tab](docs/images/dashboard/overview-ac200l.png)

AC2A:

![AC2A device tab](docs/images/dashboard/overview-ac2a.png)

</details>

## Choose your route

|                 | **Windows quick start**                              | **Python (advanced)**                                                  |
| --------------- | ---------------------------------------------------- | ---------------------------------------------------------------------- |
| For             | Anyone on Windows 10/11 who wants the simplest route | Linux, macOS or Windows users comfortable with a terminal and SSH keys |
| Needs           | Raspberry Pi Imager only                             | Raspberry Pi Imager and Python 3.10 or later                                    |
| Setup           | A small form (`Launch-Bluetti-Pie-GUI.bat`)          | `bluetti-pie-setup.py` prompts                                         |
| Login to the Pi | Username and password                                | SSH key (password only as a fallback)                                  |
| Guide           | [win-setup/](win-setup/README.md)                    | [python-setup/](python-setup/README.md)                                |

Both routes produce the **same Pi**: the same Docker stack, the same dashboard, the same software defaults.

---

## How it works

The whole journey as a picture, from the tested recipe to your running Pi: [How it works: from recipe to pie](docs/how-it-works.md).

1. **Prep (flash the card):** Flash Raspberry Pi OS Lite (64-bit) to a microSD card with Raspberry Pi Imager → [Flash the SD card](docs/flash-sd-card.md).
2. **The recipe (configure):** Run the setup tool to write the first-boot files (`user-data`, and optionally `network-config` for Wi-Fi) onto the card.
3. **Into the oven & baking (boot and watch):** Put the card in the Pi (**the oven**) and power it on. It builds itself for **15 minutes or more**—use the status tool (**looking through the oven window**) to watch progress until Home Assistant is **ready to serve**.
4. **Adding the final touch:** Add your Bluetti in Home Assistant → [Add your Bluetti](docs/add-your-bluetti.md). The **Bluetti** dashboard builds itself.
5. **Day-to-day:** Save **leftovers** (backups) and **reheat** them (restore) from Home Assistant or with the manage tool: see [Backup and restore](docs/backup-restore.md). The manage tool can also restart or shut down cleanly, and create **a sample for the helpline** (a redacted support bundle).

---

## What you need

* **Hardware**
  * Raspberry Pi 4 (or a compatible Pi with Bluetooth and Ethernet)
  * microSD card, 16 GB or more (the build checks for at least 5 GiB free)
  * A suitable Raspberry Pi power supply and a microSD card reader
  * Ethernet cable recommended for the first boot (Wi-Fi setup is supported)
* **On your computer**
  * [Raspberry Pi Imager](https://www.raspberrypi.com/software/)
  * Windows route: nothing else. Python route: Python 3.10 or later and an OpenSSH client.

---

## What's in this repository

| Folder                                    | What it holds                                                                                                    |
| ----------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| [`win-setup/`](win-setup/README.md)       | Windows PowerShell tools and launchers: setup form, status checker, manage tool                                  |
| [`python-setup/`](python-setup/README.md) | Cross-platform Python tools: setup, status, manage                                                               |
| [`stack/`](stack/README.md)               | The files that run **on the Pi** (dashboard generator and friends); the single source both routes are built from |
| [`docs/`](docs/README.md)                 | Shared guides, security notes, troubleshooting, versions, supported models                  |
| [`tools/`](tools/README.md)               | Maintainer tools (build and documentation checks)                                                                |
| [`tests/`](tests/README.md)               | Headless tests for the Windows tools and the build tools                                                                             |

Guides: [How it works](docs/how-it-works.md) · [Design notes](docs/design.md) · [Supported models](docs/supported-models.md) · [Versions](docs/versions.md) · [Security](docs/security.md) · [Troubleshooting](docs/troubleshooting.md)

---

## Getting help

Create a **support bundle** with the manage tool and send the single file it produces. It masks passwords, tokens and keys, and contains no Home Assistant login data. See [Troubleshooting](docs/troubleshooting.md#getting-help-the-support-bundle) for exactly what is and isn't included.

To report a problem or a model, or to change something, see [Contributing](CONTRIBUTING.md). Security problems are reported privately: see the [security policy](SECURITY.md).

---

## Credits

`bluetti-pie` only automates installing and presenting the work of others:

* [Patrick762/hassio-bluetti-bt](https://github.com/Patrick762/hassio-bluetti-bt) and [Patrick762/bluetti-bt-lib](https://github.com/Patrick762/bluetti-bt-lib): the Bluetooth integration and its library
* [bluetti-community/hassio-bluetti-modbus](https://github.com/bluetti-community/hassio-bluetti-modbus): the TCP Modbus integration
* [Home Assistant](https://www.home-assistant.io/), [Docker](https://www.docker.com/) and [Raspberry Pi OS](https://www.raspberrypi.com/software/)

Special thanks to [@chpego](https://github.com/chpego) for maintaining the Modbus integration and reviewing the EP760 changes.

---

## Licence

This project is licensed under the [MIT License](LICENSE.md). The upstream integrations and software installed on the Pi keep their own licences.
