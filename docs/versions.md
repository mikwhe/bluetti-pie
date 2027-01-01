# Versions

Both routes build the **same** Pi from the same defaults. Nothing is chosen in the setup forms. Each bake uses the latest ingredients available that day, so a Pi baked next year may run newer software than one baked today.

*In the [kitchen glossary](kitchen-glossary.md), this is **standard recipe**: the defaults both routes use, with fresh ingredients each bake.*

| Component | Version | Where it is set |
| --- | --- | --- |
| Raspberry Pi OS | Lite (64-bit), the image you flash | [Flash the SD card](flash-sd-card.md) |
| Home Assistant | Docker image tag `stable` (latest release) | `compose.yaml` on the Pi |
| `hassio-bluetti-modbus` | `3.8.2` (pinned for now; will move to `main` once the repo works for all devices) | Default in `deploy.sh`; override it in `repos.conf` on the Pi |
| `hassio-bluetti-bt` | `main` (latest) | Default in `deploy.sh`; override it in `repos.conf` on the Pi |
| `bluetti-bt-lib` | Whatever `hassio-bluetti-bt` asks for in its `manifest.json` | Installed by Home Assistant itself inside its container |

## Nothing is set in stone

These are only the defaults. Advanced users can point the Pi at any branch, tag, commit, pull request or fork of the Bluetti repositories, or use a different Home Assistant image tag:

- **Bluetti repositories:** edit `/opt/bluetti-stack/repos.conf` (one line per repo, `name|url|ref`), then run `sudo /opt/bluetti-stack/deploy.sh`.
- **Home Assistant:** change the image tag in `/opt/bluetti-stack/compose.yaml`, then run `sudo docker compose -f /opt/bluetti-stack/compose.yaml up -d`.

Both changes are made on the running Pi; you don't need to bake a new card. They are meant for testing and for advanced users.

Step-by-step instructions and examples are in [Custom branches and overrides](troubleshooting.md#custom-branches-and-overrides). If you want exactly the same software tomorrow, use a tag or commit instead of `stable` or `main`.

## Updates

`bluetti-pie` doesn't update itself. Home Assistant runs as a container on this build, so its web page can't install updates.

**The supported way to update is a new build.** A change to any part of the stack, such as a new Home Assistant image or a new version of a linked Bluetti repository, is delivered as an updated `bluetti-pie`. To update:

1. Make a [backup](backup-restore.md) (the *leftovers*, see the [kitchen glossary](kitchen-glossary.md)).
2. Bake a new Pi from the latest release.
3. [Restore your backup](backup-restore.md).

Keep the old SD card until the new Pi is working. If anything goes wrong, you can put it back. A new build always uses the latest Home Assistant (`stable`) and Bluetti BT (`main`) available on the day it is baked.

**Raspberry Pi OS** can be updated whenever you like, separately from the stack. It doesn't change Home Assistant or the Bluetti integrations. Log in to the Pi and run:

```bash
sudo apt update && sudo apt full-upgrade
sudo reboot
```

If an update ever breaks your Pi, start again: bake a new Pi and restore your backup.

## Tested Platforms

* Raspberry Pi OS Lite (64-bit, Debian 13 "trixie", no desktop)
* Raspberry Pi OS Full (64-bit, Debian 13 "trixie", with desktop)
