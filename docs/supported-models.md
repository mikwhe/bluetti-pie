# Supported models

`bluetti-pie` doesn't talk to your power station itself. It installs two community Home Assistant integrations, and **what works depends on them**:

* **Bluetti BT** (`bluetti_bt`), over Bluetooth: [Patrick762/hassio-bluetti-bt](https://github.com/Patrick762/hassio-bluetti-bt), using [Patrick762/bluetti-bt-lib](https://github.com/Patrick762/bluetti-bt-lib)
* **Bluetti Modbus** (`bluetti_modbus`), over TCP: [bluetti-community/hassio-bluetti-modbus](https://github.com/bluetti-community/hassio-bluetti-modbus), a community fork of Patrick762's original

For the full, current list of models each integration supports, check their repositories.

## Verified with bluetti-pie

Only models the author has run through a full bluetti-pie build are listed as verified.

| Model        | Bluetooth | Modbus (TCP) | Notes                                                             |
| ------------ | --------- | ------------ | ----------------------------------------------------------------- |
| EP760        | Tested    | Not tested   | Needs upstream fixes that are still open pull requests, see below |
| AC300        | Tested    | Not tested   |                                                                   |
| EP500        | Tested    | Not tested   |                                                                   |
| AC2A         | Tested    | NA           | Bluetooth only device                                             |
| Apex 300     | Tested    | Tested       |                                                                   |
| AC200L       | Tested    | Tested       |                                                                   |

All of the above were tested by the author, December 2026. "Not tested" means it hasn't been tried, not that it doesn't work.

<details>
<summary>Screenshots: the dashboard tab for each device</summary>

EP760. This shot shows PV3, which needs the [pending upstream fixes](#ep760-and-the-pending-upstream-fixes):

![EP760 device tab](images/dashboard/overview-ep760.png)

Apex 300:

![Apex 300 device tab](images/dashboard/overview-apex-300.png)

AC2A:

![AC2A device tab](images/dashboard/overview-ac2a.png)

AC200L:

![AC200L device tab](images/dashboard/overview-ac200l.png)

</details>

## EP760 and the pending upstream fixes

*Status as of 2026-12-30:* EP760 support needs two changes that are submitted but not yet released upstream:

* [bluetti-bt-lib pull request #120](https://github.com/Patrick762/bluetti-bt-lib/pull/120)
* [hassio-bluetti-bt pull request #253](https://github.com/Patrick762/hassio-bluetti-bt/pull/253)

Until they are merged and released, a bluetti-pie build that follows the upstream `main` branches won't give EP760 owners all their readings. In the meantime, use the [EP760 workaround](troubleshooting.md#ep760-workaround-until-the-upstream-fixes-are-released).


