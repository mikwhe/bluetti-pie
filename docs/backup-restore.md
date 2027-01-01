# Backup and restore

There are two ways to save your settings (your **leftovers**, see the [kitchen glossary](kitchen-glossary.md)) and put them back. Use whichever suits you.

| | Home Assistant backup | bluetti-pie manage tool |
| --- | --- | --- |
| Used from | Web browser | `Manage-Bluetti-Pie.bat` or `bluetti-pie-manage.py` |
| Scheduled backups | Yes | No |
| Needs the web page to be working | Yes | No, it works over SSH |

A backup made one way is restored the same way. The two files are not interchangeable, and a **support bundle** is not a backup.

---

## Option 1: Home Assistant backup (web browser)

**Back up**

1. In Home Assistant, go to **Settings → System → Backups** and create a manual backup.
2. Open the backup and choose **Download**. You get a `.tar` file.
3. Save the **emergency kit** (it holds the encryption key) from the same Backups page.
4. Check the file is on your computer before you wipe the Pi.

**Restore onto a new Pi**

1. Bake the new Pi as usual.
2. On the Home Assistant welcome screen, choose **Upload backup** and select your `.tar` file.
3. Enter the encryption key if you are asked for it.
4. When it finishes, log in with your **old** username and password.

A file downloaded from the Backups page may not ask for the key, because Home Assistant can decrypt it as it downloads. Keep the key anyway: a copy taken straight from the Pi stays encrypted. Keep the downloaded file private, as it holds your settings and logins.

## Option 2: the manage tool

* **Windows:** `Manage-Bluetti-Pie.bat` → **3** to back up, **4** to restore.
* **Python:** `python3 bluetti-pie-manage.py backup` and `python3 bluetti-pie-manage.py restore <file.tar.gz>`.

A restore does not delete anything straight away: the settings it replaces are kept on the Pi as a safety copy, `/opt/bluetti-stack/ha-config.pre-restore-<time>`. The tool keeps the two newest safety copies and removes older ones, so they cannot fill the card.

<details>
<summary>Going back to a safety copy, or deleting one</summary>

Log in to the Pi (`ssh blue@bluetti-pie.local`) and list the copies:

```bash
ls -d /opt/bluetti-stack/ha-config.pre-restore-*
```

To go back to one, stop Home Assistant, swap the folders and start it again. Use the name from the list in place of `<time>`:

```bash
cd /opt/bluetti-stack
sudo docker compose stop homeassistant
sudo mv ha-config ha-config.unwanted
sudo mv ha-config.pre-restore-<time> ha-config
sudo docker compose start homeassistant
```

To delete a copy you no longer need (this cannot be undone):

```bash
sudo rm -rf /opt/bluetti-stack/ha-config.pre-restore-<time>
```

</details>

**Space on the Pi.** While a backup is made or restored, the file is held in your home folder on the Pi, not in memory. A backup with the history database needs that much free space on the card. The Python tool removes the file when it has downloaded it; the Windows tool removes it at the next backup.

**Keep backups private.** A backup holds your Home Assistant logins and access tokens and your `secrets.yaml`, and it is not encrypted. On Windows it is saved to the Desktop, which may be synced to OneDrive; move it if you do not want it there.

**Only restore backups you made yourself.** The tool refuses a backup that contains links to files outside the settings folder.

**History.** The history database (your energy and long-term statistics) is left out unless you ask for it, because it makes the backup much bigger. To include it, answer **y** when the tool asks, or add `--include-db` to the Python command. If you restore a backup made without it, Home Assistant keeps your settings but starts with an empty history. The tool tells you when that happens, and the history from before the restore stays on the Pi in the `ha-config.pre-restore-<time>` folder.

**Home Assistant's own backups.** If you also use Home Assistant backups (Option 1), the copies it stores on the Pi are left out of the manage tool's backup, because they are large and are already copies of the same settings. A restore keeps the ones that are on the Pi.
