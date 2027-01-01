# Flash the SD card

Shared by the [Windows](../win-setup/README.md) and [Python](../python-setup/README.md) routes.

You flash **Raspberry Pi OS Lite (64-bit)** with [Raspberry Pi Imager](https://www.raspberrypi.com/software/) ([screenshot of the download page](images/pi-imager/01-download.png)). The bluetti-pie setup tool then adds the first-boot files, so skip Imager's own OS customisation.

1. **Open Raspberry Pi Imager and choose your device.**

   ![Raspberry Pi Imager: choosing the device](images/pi-imager/02-select-device.png)

2. **Choose the operating system:** Raspberry Pi OS (other) → **Raspberry Pi OS Lite (64-bit)**.

   Lite has no desktop, which is all bluetti-pie needs. The full **Raspberry Pi OS (64-bit)** also works, but it takes longer to download and install.

   Do not pick an entry marked **Legacy**. Those older images do not read the first-boot files, so the Pi would start but nothing would be installed.

   ![Raspberry Pi Imager: the operating system list, with Raspberry Pi OS (other)](images/pi-imager/03-select-os.png)

3. **Choose the storage:** your microSD card. Check carefully that it is the right drive; everything on it is erased.

   ![Raspberry Pi Imager: choosing the SD card](images/pi-imager/04-select-storage.png)

4. **Skip OS customisation.**

   ![Raspberry Pi Imager: skipping OS customisation](images/pi-imager/05-skip-customisation.png)

5. **Write the card.**

   ![Raspberry Pi Imager: writing the image](images/pi-imager/06-write-image.png)

6. **Confirm when asked.**

   ![Raspberry Pi Imager: the warning that the card will be erased](images/pi-imager/07-accept-warning.png)

When Imager says it has finished, **leave the card in the reader** so the small boot partition stays available, and carry on with your route's setup step.
