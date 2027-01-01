# Security notes

`bluetti-pie` is designed for a Pi on your **home network**. Read this before you rely on it.

## Passwords

* **The default password is `etti`.** The Windows setup uses it if you leave the password empty (after a warning). The Python setup offers it as the default. Anyone on your network who knows it can log in to the Pi, so choose your own or change it straight away by logging in and running `passwd`.
* The Windows route logs in with a **password only**. It's simpler, but it makes your password the only protection for SSH. Pick a good one.
* The Python route uses **SSH keys** by default. Your private key stays on your computer in `~/.ssh/`; only the public key (`.pub`) is copied to the Pi.

## Network exposure

* Home Assistant runs over plain HTTP on your local network (`http://bluetti-pie.local:8123`). **Do not port-forward** port 8123 (or 22) from your router to the internet.
* **Remote access** is not built in, on purpose: nobody else, including the author, can reach your Pi unless you set that up yourself. Two options that need no port-forwarding:
  * **Tailscale** (free for personal use) joins the Pi and your phone or laptop to a private network of your own. The author uses it this way. Log in to the Pi, then:

    ```bash
    curl -fsSL https://tailscale.com/install.sh | sh
    sudo tailscale up
    ```

    Open the link it prints and sign in. Install Tailscale on your phone or laptop with the same account, then open `http://<the Pi's Tailscale address>:8123` (`tailscale ip -4` on the Pi shows the address). It is installed on the Pi itself, beside Home Assistant, so a restore or a rebuild of the stack leaves it alone; a newly flashed card needs it installed again.
  * **Home Assistant Cloud** (Settings → Home Assistant Cloud, subscription required). This has not been tested with bluetti-pie.

## What gets installed

* The Pi downloads and runs code from third-party GitHub repositories (see [versions](versions.md)). Home Assistant runs with access to the Pi's Bluetooth.
* The Bluetooth integration follows its `main` branch, so a rebuild picks up whatever is there at the time.

## SSH recovery (Python route)

If you chose key-only SSH, `sudo bluetti-ssh-recovery` can temporarily re-open password login for a new computer. It can only be run by someone logged in at the Pi (or with a working key), it closes by itself, and it is always closed again at reboot.

## What is stored where

* **Wi-Fi password.** If you enter Wi-Fi details, the setup tool writes them, unencrypted, to `network-config` on the card's small boot partition. The file stays there after the first start, and running setup again keeps the earlier copy as `network-config.bak`. Anyone who can read the card can read your Wi-Fi password.
* **Pi password.** Only a hash of the password is stored, in `user-data` on the same partition (`/boot/firmware/user-data` on the Pi). A hash is not the password, but a short or common password can be worked out from it, so treat the card as private and choose a good password.
* **Backups.** A manage-tool backup contains your Home Assistant logins, tokens and `secrets.yaml`, and it is not encrypted. Keep it somewhere private. The Windows tool saves it to your Desktop, which OneDrive may copy to the cloud.

## Support bundles

A support bundle masks passwords, tokens and keys, and leaves out Home Assistant login data. Masking is automatic and cannot catch everything, so look through the files before you post them in public. It still shows your device names, serial numbers, the Pi's local IP address and hostname. See [Troubleshooting → support bundle](troubleshooting.md#getting-help-the-support-bundle).
