# The kitchen glossary

Setting up `bluetti-pie` is like following a recipe. You gather ingredients, prepare them, put the dish in the oven and wait while it bakes. If any of the technical words in these guides are new to you, this page translates them. The same words are used in every guide, so you can come back here at any point.

| In the kitchen                      | What it means here                                                                                                                                                                             | The technical word you may see                          |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| **Ingredients**                     | A Raspberry Pi, a microSD card, a power supply, a network cable or your Wi-Fi details, and your Bluetti. See [What you need](../README.md#what-you-need)                                       | Hardware                                                |
| **The recipe**                      | The setup tool you run on your computer. It writes the instructions the Pi follows when it first starts                                                                                        | `user-data`, `network-config`, cloud-init               |
| **Prep**                            | Putting Raspberry Pi OS on the card with Raspberry Pi Imager, then running the setup tool on it                                                                                                | Flashing the card                                       |
| **The oven**                        | The Raspberry Pi                                                                                                                                                                               | Pi, host                                                |
| **Into the oven**                   | Putting the card in the Pi and switching it on. From here the Pi works on its own                                                                                                              | First boot                                              |
| **Baking**                          | The Pi builds itself: it installs Docker, Home Assistant and the Bluetti integrations. This takes **15 minutes or more**, depending on your internet speed. Don't switch it off while it bakes | First-boot build, deploy                                |
| **Looking through the oven window** | The status tool. It shows how the bake is going and tells you when it is ready                                                                                                                 | `Check-Bluetti-Pie-Status.bat`, `bluetti-pie-status.py` |
| **Ready to serve**                  | The Home Assistant page opens in your browser                                                                                                                                                  | Port 8123                                               |
| **Adding the final touch**          | Telling Home Assistant about your Bluetti, so it appears on the dashboard. See [Add your Bluetti](add-your-bluetti.md)                                                                         | Adding the integration                                  |
| **Standard recipe**                 | The same defaults on both routes, using the latest ingredients on the day you bake. See [versions](versions.md)                                                                                | Default versions                                        |
| **Leftovers**                       | A backup of your Home Assistant settings, saved on your computer                                                                                                                               | Backup                                                  |
| **Reheating**                       | Restoring a backup onto a Pi                                                                                                                                                                   | Restore                                                 |
| **Starting again**                  | Wiping the card and baking a fresh Pi. Restore your leftovers afterwards and you are back where you were                                                                                       | Re-imaging, rebuild                                     |
| **A sample for the helpline**       | A support bundle: a diagnostics file with passwords and tokens removed, which you can send when asking for help. Look through it first                                                         | Support bundle                                          |

## Two routes, one dish

The Windows route and the Python route bake the same Pi. The only difference is how you log in to it afterwards. The Windows route uses a username and password. The Python route uses an SSH key, which works like a key cut for your computer.

## When something goes wrong

The troubleshooting pages use the plain technical words, because that is what you will see in error messages and what others will search for. Use the table above to translate. If you are stuck, go to [Troubleshooting](troubleshooting.md).
