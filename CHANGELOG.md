# Changelog

Every release is listed here, newest first. A new build always installs the latest Home Assistant (`stable`) and Bluetti BT (`main`) on the day you bake it, so **updating means baking a new Pi from the latest release and restoring your backup**. See [Versions](docs/versions.md#updates). Release notes will say when something in the stack itself has changed.

## 1.0.0 - first release (planned 1 January 2027)

First public release of bluetti-pie.

### What it does
* Builds a Raspberry Pi running Home Assistant in Docker with the Bluetti Bluetooth and Bluetti Modbus integrations already installed.
* Two routes that build the same Pi: a Windows route (three double-click tools, password login) and a Python route (terminal, SSH key login).
* A generated Bluetti dashboard, plus tools to check the build, back up, restore, restart and create a support bundle.
* Version overrides without a rebuild: edit `repos.conf` and run `deploy.sh`.

### Defaults in this release
* Home Assistant: image tag `stable`
* `hassio-bluetti-bt`: `main`
* `hassio-bluetti-modbus`: `3.8.2` (to move to `main` once the repo works for all devices)

### Tested
* Bluetooth: EP760, AC300, EP500, AC2A, Apex 300, AC200L
* Modbus: Apex 300, AC200L
* Both routes build the same Pi (Raspberry Pi OS Lite, 64-bit & Raspberry Pi OS Full, 64-bit). See [Tested platforms](docs/versions.md#tested-platforms) and [Supported models](docs/supported-models.md).

### Known limitations
* EP760 owners need two upstream changes that are not yet released: [bluetti-bt-lib #120](https://github.com/Patrick762/bluetti-bt-lib/pull/120) and [hassio-bluetti-bt #253](https://github.com/Patrick762/hassio-bluetti-bt/pull/253). Until then see the [EP760 workaround](docs/troubleshooting.md#ep760-workaround-until-the-upstream-fixes-are-released).
* Only Raspberry Pi OS (64-bit) has been tested.

## Ideas for later

Not promised, kept here so they aren't lost:
* Test Raspberry Pi bootstrap for other OS's, and record the result under tested platforms in [Versions](docs/versions.md).
* Move `hassio-bluetti-modbus` from `3.8.2` to `main`.
* Record the exact versions of each bake in a software bill of materials (SBOM) file, for example CycloneDX, and add it to the support bundle.
* Test the tools on macOS.
