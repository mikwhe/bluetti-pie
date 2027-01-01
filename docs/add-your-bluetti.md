# Add your Bluetti

Shared by the [Windows](../win-setup/README.md) and [Python](../python-setup/README.md) routes. Do this once Home Assistant is up.

1. Open `http://bluetti-pie.local:8123` (or `http://<your-hostname>.local:8123`). The first time, Home Assistant walks you through its welcome screens and asks you to create a user account.

   <details>
   <summary>Screenshots: Home Assistant's welcome screens</summary>

   The welcome screen:

   ![Home Assistant welcome screen](images/dashboard/01-onboarding.png)

   Creating your Home Assistant user account:

   ![Creating the Home Assistant user account](images/dashboard/02-create-account.png)

   </details>

2. **Bluetooth units appear on their own.** The Bluetti Bluetooth integration (`bluetti_bt`) is already installed, so Home Assistant starts listing every Bluetti it can see within range of the Pi's Bluetooth as soon as it starts, including during the welcome screens.

   ![Home Assistant listing the Bluetti devices it has discovered](images/dashboard/03-discovered-devices.png)

   If your unit doesn't show up, check that it is switched on and within Bluetooth range of the Pi. Bluetooth range is short, so the Pi needs to be near the unit.

3. Click **Add** on your unit, then confirm its **MAC address** and the **area** it belongs in.

   <details>
   <summary>Screenshots: adding a discovered device</summary>

   Click **Add** on the discovered device:

   ![Adding a discovered Bluetooth device](images/dashboard/04-add-bluetooth-device.png)

   Confirm the device and its MAC address:

   ![Confirming the device and its MAC address](images/dashboard/05-confirm-device.png)

   Choose an area and finish:

   ![Choosing an area and finishing](images/dashboard/06-add-device.png)

   </details>

4. Open **Bluetti** in the sidebar. The dashboard generator notices new devices on its own, and adds a tab for each one.

   ![The Bluetti dashboard, opened from the sidebar](images/dashboard/07-bluetti-in-sidebar.png)

   If the page looks empty or out of date, wait a moment, then use the dashboard's **⋮ menu → Refresh**. Home Assistant does not need a restart.

   ![The Refresh option in the dashboard's menu](images/dashboard/08-refresh-dashboard.png)

## Units out of Bluetooth range: Modbus over your network

If your Bluetti is too far from the Pi for Bluetooth, but both are on the same network, you can connect over **TCP Modbus** instead. This is the one integration you add by hand. Modbus has been tested with the Apex 300 and the AC200L only.

1. **Enable Modbus on the Bluetti.** Find the unit's IP address, open it in a web browser and switch Modbus on. Note the model, the IP address and the port (default `502`); you need them in the next step.
2. In Home Assistant go to **Settings → Devices & services → Add integration** and choose **Bluetti Modbus** (`bluetti_modbus`).
3. Enter the model, IP address and port.

<details>
<summary>Screenshots: connecting an Apex 300 over Modbus</summary>

Enabling Modbus on the power station:

![Enabling Modbus on the power station](images/dashboard/09-modbus-enable-on-device.png)

Adding the Bluetti Modbus integration in Home Assistant:

![Adding the Bluetti Modbus integration](images/dashboard/10-modbus-add-integration.png)

Entering the model, IP address and port:

![Adding an Apex 300 over Modbus](images/dashboard/11-modbus-add-apex-300.png)

</details>

## What you get

An **Overview** tab (state-of-charge gauges, 24-hour history, one headline power graph per device) and **one tab per device** with its controls, grouped readings (totals, AC output, grid, inverter, PV strings), energy totals and diagnostics.

![The Bluetti dashboard: Overview tab](images/dashboard/12-overview-general.png)

The dashboard file is **generated**: edits to it are overwritten the next time it regenerates. To see what it found on the Pi: `sudo python3 /opt/bluetti-stack/update_dashboard.py --list`.

See [Supported models](supported-models.md) for what has been tested, with a screenshot of each device tab.
