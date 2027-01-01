# How it works: from recipe to pie

A picture of the whole journey: how the recipe is written and tested, how it reaches you, and what the Pi does with it. The kitchen words are explained in the [kitchen glossary](kitchen-glossary.md).

The diagrams show on GitHub without any extra software.

## The whole journey

Three kitchens are involved. The **maintainer** writes and tests the recipe. **You** download it and prepare the card. The **Pi** bakes itself.

```mermaid
flowchart TD
    subgraph M["1. The maintainer writes and tests the recipe"]
        direction TB
        M1["Change the recipe<br>(the files in stack/)"]
        M2["Build: copy the recipe into<br>both setup tools<br>(tools/build.py)"]
        M3["Check both routes write<br>exactly the same files<br>(tools/check_sync.py, tests/)"]
        M4["Test bake: a real card and a real Pi,<br>once on each route"]
        M5["Publish a release on GitHub"]
        M1 --> M2 --> M3 --> M4 --> M5
        M3 -. "a check fails" .-> M1
        M4 -. "the bake fails" .-> M1
    end

    subgraph U["2. You prepare the card on your computer"]
        direction TB
        U1["Download bluetti-pie<br>from GitHub"]
        U2["Prep: put Raspberry Pi OS Lite<br>on the microSD card<br>(Raspberry Pi Imager)"]
        U3{"Choose your route"}
        U4["Windows route:<br>the setup form"]
        U5["Python route:<br>the setup script"]
        U6["The recipe is now on the card<br>(user-data, and network-config<br>if you use Wi-Fi)"]
        U1 --> U2 --> U3
        U3 --> U4 --> U6
        U3 --> U5 --> U6
    end

    subgraph P["3. The Pi bakes itself"]
        direction TB
        P1["Into the oven: card in the Pi,<br>power on"]
        P2["First start: the Pi reads the recipe,<br>creates your login and installs Docker"]
        P3["deploy.sh fetches the Bluetti<br>integrations and starts<br>Home Assistant"]
        P4["Ready to serve:<br>http://bluetti-pie.local:8123"]
        P1 --> P2 --> P3 --> P4
    end

    subgraph D["4. Day to day"]
        direction TB
        D1["Add your Bluetti in<br>Home Assistant"]
        D2["The Bluetti dashboard<br>builds itself"]
        D3["Manage tool: backup, restore,<br>restart, support bundle"]
        D1 --> D2
    end

    M5 --> U1
    U6 --> P1
    P4 --> D1
    P4 --> D3
```

| Stage | Who | Guide |
| --- | --- | --- |
| 1. Write and test the recipe | Maintainer | [stack/](../stack/README.md), [tools/](../tools/README.md), [tests/](../tests/README.md) |
| 2. Prepare the card | You | [Flash the SD card](flash-sd-card.md), then the [Windows](../win-setup/README.md) or [Python](../python-setup/README.md) guide |
| 3. The Pi bakes itself | The Pi | Watch it with the status tool. If it does not finish, see [Troubleshooting](troubleshooting.md) |
| 4. Day to day | You | [Add your Bluetti](add-your-bluetti.md), [Backup and restore](backup-restore.md) |

## One recipe, two routes

The files that end up on the Pi are kept in one place, the [`stack/`](../stack/README.md) folder. The build copies them into both setup tools, so the Windows route and the Python route bake the same Pi. The only difference is how you log in afterwards: a password on the Windows route, an SSH key on the Python route.

```mermaid
flowchart LR
    S["stack/<br>the one copy of the recipe"]
    B["tools/build.py"]
    W["Windows setup form<br>(win-setup/)"]
    Y["Python setup script<br>(python-setup/)"]
    C["user-data on the card:<br>the same Pi-side files<br>on both routes"]
    S --> B
    B --> W --> C
    B --> Y --> C
```

`tools/check_sync.py` proves this each time: it takes what each route would really write and compares it with `stack/`, file by file.

## What the Pi does while it bakes

You switch the Pi on once. Everything below happens without you, and takes **15 minutes or more**, depending on your internet speed.

```mermaid
flowchart TD
    A["Power on with the prepared card"]
    B["Raspberry Pi OS starts for the first time<br>and finds user-data on the card"]
    C["Sets the hostname and creates your login"]
    D["Installs Docker and git"]
    E["Writes the recipe files to /opt/bluetti-stack"]
    F["Runs deploy.sh"]
    G["Fetches the two Bluetti integrations<br>(versions listed in repos.conf)"]
    H["Starts Home Assistant in a Docker container<br>(compose.yaml)"]
    I["DEPLOY OK: Home Assistant answers on port 8123"]
    J["You add your Bluetti in Home Assistant"]
    K["update_dashboard.py sees the new device<br>and writes the Bluetti dashboard"]
    A --> B --> C --> D --> E --> F --> G --> H --> I --> J --> K
    F -. "fails, for example no internet yet:<br>tried again after a minute,<br>three attempts in all" .-> F
    K -. "runs again whenever<br>a device is added" .-> J
```

| File on the Pi | What it does |
| --- | --- |
| `/opt/bluetti-stack/deploy.sh` | Fetches the Bluetti integrations, installs them into Home Assistant's settings folder and starts Home Assistant. Safe to run again |
| `/opt/bluetti-stack/repos.conf` | Which version of each integration to fetch. See [Versions](versions.md) |
| `/opt/bluetti-stack/compose.yaml` | How the Home Assistant container is started |
| `/opt/bluetti-stack/update_dashboard.py` | Builds the Bluetti dashboard from the devices Home Assistant knows about |
| `/opt/bluetti-stack/ha-config/` | Your Home Assistant settings. This is what a backup saves |
| `/var/log/bluetti-deploy.log` | The record of the bake. The status tool reads it for you |
| `/usr/local/sbin/bluetti-ssh-recovery` | Opens password login for a short time if you are locked out. See [Troubleshooting](troubleshooting.md) |

## When a new recipe is published

Nothing on your Pi changes by itself: it keeps the Home Assistant and Bluetti versions it was baked with. To move to a new recipe, save your leftovers (a [backup](backup-restore.md)), bake a fresh card from the new download, and reheat the leftovers on it (a restore). Keep the old card until the new Pi works. The details are in [Versions](versions.md#updates).

```mermaid
flowchart LR
    N1["Back up the<br>running Pi"] --> N2["Download the<br>new release"] --> N3["Bake a<br>fresh card"] --> N4["Restore your<br>backup"]
```
