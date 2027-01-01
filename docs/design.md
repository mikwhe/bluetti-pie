# Design notes

Why bluetti-pie is built the way it is. Each section names a decision, the reason for it and what it costs. For what the parts do and in what order, see [How it works](how-it-works.md).

This page is for people reading the code. You do not need it to use bluetti-pie.

## What the project is for

**Goal:** a Raspberry Pi that monitors Bluetti power stations in Home Assistant, built from text files that anyone can read, change and build again.

Four things follow from that goal, and most decisions below come from one of them:

* **Disposable.** The Pi can be thrown away and rebuilt. A failed card or a broken update is fixed by baking a new card and restoring a backup, not by repairing the old one.
* **Readable.** Everything that runs on the Pi is in [`stack/`](../stack/README.md), in plain shell, Python and YAML. Nothing is downloaded from this project at build time.
* **No installs on the user's computer.** The Windows route runs on what Windows already has. The Python route needs Python and nothing else.
* **Honest about limits.** The guides say what is not tested, what is not protected and what the tools cannot do.

**Not goals:** a general Home Assistant installer, a replacement for Home Assistant OS, remote access, or automatic updates. If you want Home Assistant with add-ons and one-click updates, the [official installer](https://www.home-assistant.io/installer/) is the better choice; the [README](../README.md#is-this-for-you) compares the two.

## Decisions

### 1. Build on first boot from a stock image, not from a custom image

The user flashes the standard Raspberry Pi OS image. The setup tool then writes two text files to the card (`user-data` and, for Wi-Fi, `network-config`), and cloud-init on the Pi does the rest on first boot.

* **Why:** there is no image to build, host, sign or keep up to date. The whole build is a text file a user can open on the card and read. A new Raspberry Pi OS release needs no work here unless it changes how first-boot files are read.
* **Cost:** the first start takes 15 minutes or more and needs a working network. A build depends on Docker's, Home Assistant's and GitHub's servers being reachable that day. `deploy.sh` retries, checks for free space before the first download, and can be run again safely, but it cannot make a bad network good.

### 2. Home Assistant in a container on Raspberry Pi OS

Home Assistant runs from its official container image under Docker Compose, with host networking so that Bluetooth and device discovery work.

* **Why:** flexibility. The operating system and the build are separate choices: any tested Raspberry Pi OS image (Lite or full) can carry any tested combination of Home Assistant and the Bluetti integrations, and an advanced user can change either without touching the other. The Pi also stays an ordinary Linux machine. The stack is one `compose.yaml` and one script, both short enough to read in full, and the user can log in, look at logs and run other software beside it.
* **Cost:** no add-ons and no updates from the Home Assistant web page. Updating means a new build (decision 7). This is the largest trade-off in the project and the main reason to choose Home Assistant OS instead.

### 3. One source for the Pi's files, embedded in two setup tools

[`stack/`](../stack/README.md) is the only place the Pi-side files are edited. [`tools/build.py`](../tools/README.md) copies them into the Windows setup form and the Python setup script, between `GENERATED` marker lines.

* **Why:** each setup tool is a single file that works by itself, wherever the user saved it, and both routes are guaranteed to write the same Pi. The alternative, reading `stack/` at run time, would break as soon as a user moved one script out of the folder.
* **Cost:** generated text lives inside hand-written files, which invites edits in the wrong place. Three guards cover that:
  * `build.py` refuses stack content that could break either host language (for example a line that would end a PowerShell here-string).
  * `build.py --check` fails when a generated copy is stale.
  * [`check_sync.py`](../tools/README.md) does not trust the build. It produces each route's real `user-data`, by calling the Python renderer and by reassembling the PowerShell template the way the script does, and compares both with `stack/` and with each other.

### 4. The Windows route uses only what Windows has

The Windows tools are Windows PowerShell 5.1 scripts with `.bat` launchers. They use the OpenSSH client that ships with Windows and install nothing.

* **Why:** the Windows route is for people who have never used a terminal. Asking them to install PowerShell 7, Python or an SSH client first would lose most of them.
* **Cost:**
  * PowerShell 5.1 has no way to make the SHA-512 password hash that Linux expects, so the setup form has its own implementation. It is tested against `openssl` on every push, including awkward passwords and the lengths around the algorithm's 64-byte boundaries.
  * Login is by password, because Windows has no simple way to hand a key to a beginner. The default password and its risk are stated plainly in the [security notes](security.md).
  * The scripts must stay as CRLF with a byte-order mark for PowerShell 5.1 to read them correctly. [`.gitattributes`](../.gitattributes) stores them untouched, and the checks fail if that changes.

### 5. The Python route uses only the standard library

The Python tools run on Python 3.10 or later with no packages to install, and log in to the Pi with an SSH key.

* **Why:** a user can download one file and run it. Keys are the safer login, and people who choose this route can manage one.
* **Cost:** some things a library would do are written by hand, such as the password hash when `openssl` is not available. A key-only Pi can lock its owner out from a new computer, so the Pi carries `bluetti-ssh-recovery`: run at the Pi, it opens password login for a limited time and always closes it again, including at reboot.

### 6. Fresh ingredients, with one pin

A build takes the latest Home Assistant (`stable`) and the latest Bluetooth integration (`main`). The Modbus integration is pinned to a release known to work. Every default can be overridden on the Pi in `repos.conf`.

* **Why:** the Bluetti integrations are community projects that change often, and a fix a user needs is usually on `main`. Pinning everything would make this project the bottleneck for every upstream fix. The Modbus integration is the exception: the pinned release supports more devices than its current `main`, so it stays pinned until `main` works for all of them.
* **Cost:** two builds on different days can differ. The build is repeatable in its steps, not identical in its bytes. [Versions](versions.md) says so, and says how to pin a tag or commit when identical builds matter.

### 7. Updates are a new build plus a restore

There is no update command. To update, back up, bake a new card and restore.

* **Why:** a major update, such as a new Home Assistant release or a new version of an integration, has to be proven as a whole before users get it: that everything still works together and nothing is lost. A release of bluetti-pie is that proof. It is a complete build that has been baked and tested, not a set of parts updated one at a time on each user's Pi. It is also the same path as recovering from a dead card, so the recovery path is exercised every time someone updates.
* **Cost:** updating takes longer than pressing a button, and it only works if backup and restore are trustworthy. That is why restore got the most careful design in the project (decision 8).

**How decisions 6 and 7 fit together.** The aim is that the Bluetti stack keeps working when the software around it moves on, but nobody can guarantee what an upstream `main` or `stable` will hold tomorrow. So there are three levels:

* **A release proves the build on its release day.** A card baked later takes newer ingredients, which usually work, but which that release never tested.
* **The overrides are the safety valve.** If a newer ingredient breaks something, `repos.conf` (the Bluetti integrations) and `compose.yaml` (the Home Assistant image) let a user step back to a tag or commit that worked, on the running Pi, without waiting for anyone.
* **A major upstream change may need a new release.** When a change cannot be absorbed by an override, bluetti-pie itself is updated and tested, and users bake a new card from it and restore their backup.

### 8. Restore never leaves the Pi without working settings

The manage tool's restore runs one script on the Pi. In order, it:

1. checks the archive is a bluetti-pie backup, and refuses links that point outside the settings folder, device files and set-user-ID files;
2. unpacks beside the live settings, not over them;
3. stops Home Assistant, then swaps the folders by renaming, so nothing is deleted;
4. puts the old settings back and restarts Home Assistant if any step fails;
5. keeps the two newest safety copies and removes older ones, so the card does not fill up.

* **Why:** a restore is run by someone whose system is already in a state they do not want. It must not be able to make things worse.
* **Cost:** the script is longer than a plain `tar -x`, and it exists twice, once in each manage tool. `check_sync.py` fails if the two copies differ, and the tests run the real script against a fake stack, including a failed swap, Home Assistant not starting, and crafted hostile archives.

### 9. The dashboard is generated, not shipped

`update_dashboard.py` reads Home Assistant's own device and entity registries and writes the Bluetti dashboard: an overview, plus a tab for each device.

* **Why:** models differ in what they report, and users own different mixes of them. A fixed dashboard would be wrong for most people. A generated one is right for whatever is found.
* **How it stays current:** it runs at deploy time, when the registries change, and every 15 minutes. It writes to a temporary file and renames it into place, so Home Assistant never reads half a dashboard.
* **Cost:** edits to the generated dashboard are overwritten. The guides say so, and users who want their own layout make a second dashboard.

### 10. Help without access

There is no remote access in the build, and no way for the maintainer to reach a user's Pi. Help works through a **support bundle**: one file with logs, versions and status, with passwords, tokens, keys and most of each MAC address masked.

* **Why:** a home project should not ask users to trust its author with their network. A bundle is something the user creates, can read, and chooses to send.
* **Cost:** masking by pattern cannot catch everything. The bundle's own README, the guides and the issue form all tell the user to look through it before posting it in public.

### 11. Plain words, one metaphor

The guides are written for people who have never used a Raspberry Pi. They use one metaphor throughout (recipe, oven, baking, leftovers), defined in the [kitchen glossary](kitchen-glossary.md) with the technical term beside each word.

* **Why:** the steps are unfamiliar and the wait is long. A consistent picture of what is happening keeps a beginner from giving up halfway through the first boot.
* **Cost:** a metaphor can get in the way of readers who know the real terms. Each page therefore uses the technical term as well, and pages for maintainers, like this one, leave the metaphor out.

## How it is tested

Each layer catches what the one before it cannot.

| Layer | What it proves | Where |
| --- | --- | --- |
| Build guards | Stack files are safe to embed, and the embedded copies are current | `tools/build.py` |
| Sync check | Both routes write the same `user-data`; the shared Pi-side scripts are the same in both manage tools | `tools/check_sync.py` |
| Headless tests | The Windows tools' logic, run with PowerShell on Linux: generated files read back with a real YAML parser, password hashes compared with `openssl`, backup and restore really run against a fake stack | [`tests/`](../tests/README.md) |
| Checks on every push | All of the above on Linux, the Python tools starting on Python 3.10 to 3.13, and every script parsing on Windows PowerShell 5.1 | [`checks.yml`](../.github/workflows/checks.yml) |
| By hand, before a release | What no test can reach: the setup form, `ssh.exe` and `scp.exe` on Windows, and a real first boot on each route | The release checklist |

## Known limits

* **macOS is untested.** The Python route should work there, but nobody has run it.
* **The Python tools have no tests of their own.** What they share with the Windows tools is covered by the sync check; their prompts and key handling are tested by hand.
* **A restore brings back the integrations stored in the backup.** That is harmless while there is one build. Before a release changes either integration, restore must be changed to keep the newer ones.
* **A build depends on other people's servers and code.** If an upstream repository breaks its `main` branch, a build that day installs the broken version. `repos.conf` is the way round it.
