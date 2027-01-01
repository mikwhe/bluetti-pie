# Security policy

This page is about **reporting a security problem** in bluetti-pie. For how to run your Pi safely (passwords, network exposure, what is stored where), see the [security notes](docs/security.md).

## Supported versions

Only the latest release is supported. Fixes are made there and published as a new release.

## Reporting a problem

Please **do not open a public issue** for a security problem.

Report it privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**. Only the maintainer can read the report.

Please include:

* what the problem is and what someone could do with it
* which route (Windows or Python) and which file or step is involved
* the steps to reproduce it

This is a spare-time project with one maintainer. You should get a first answer within a week. If the report is confirmed, a fix is released first and the problem is described in the [changelog](CHANGELOG.md) afterwards, with credit to you if you would like it.

## What belongs here

* The setup, status and manage tools in `win-setup/` and `python-setup/`
* The files in `stack/` that run on the Pi
* Anything a support bundle or a backup reveals that the guides say it does not

## What belongs elsewhere

bluetti-pie installs other people's software without changing it. Report problems in these to their own projects:

* The Bluetti integrations: [hassio-bluetti-bt](https://github.com/Patrick762/hassio-bluetti-bt), [bluetti-bt-lib](https://github.com/Patrick762/bluetti-bt-lib) and [hassio-bluetti-modbus](https://github.com/bluetti-community/hassio-bluetti-modbus)
* [Home Assistant](https://www.home-assistant.io/security/), Docker and Raspberry Pi OS

## Known and accepted

These are choices, described in the [security notes](docs/security.md), not faults to report:

* The default password `etti`, used only when you leave the password empty, after a warning
* Password-only SSH login on the Windows route
* Home Assistant served over plain HTTP on the home network
* The Bluetooth integration following its `main` branch
