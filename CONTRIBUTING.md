# Contributing

Thanks for wanting to help. bluetti-pie is a small project with one maintainer, so the most useful contributions are small and focused.

## Ways to help

* **Report a problem** with the "Something is not working" issue form. A [support bundle](docs/troubleshooting.md#getting-help-the-support-bundle) saves a lot of questions.
* **Report a model** that works, partly works or does not work, with the "Report a Bluetti model" form.
* **Improve a guide.** Fixes to wording, steps and screenshots are welcome.
* **Change the code.** For anything larger than a small fix, open an issue first so we can agree on the approach before you spend time on it.

Security problems are reported privately: see the [security policy](SECURITY.md).

Problems with the Bluetti readings themselves usually belong to the integrations bluetti-pie installs, not to this project. Their repositories are listed in the [README](README.md#credits).

## How the project is put together

[How it works](docs/how-it-works.md) shows the whole journey in pictures, and the [design notes](docs/design.md) give the reason behind each decision. The short version:

* [`stack/`](stack/README.md) holds everything that runs on the Pi. It is the single source.
* [`tools/build.py`](tools/README.md) copies `stack/` into both setup tools, between `GENERATED` marker lines.
* [`win-setup/`](win-setup/README.md) and [`python-setup/`](python-setup/README.md) are the two routes. They must produce the same Pi.

## Making a change

1. **Pi-side files:** edit them in `stack/`, never inside the setup tools. Then run:

   ```bash
   python3 tools/build.py
   python3 tools/check_sync.py      # must end with IN SYNC
   ```

2. **Scripts sent to the Pi by the manage and status tools** (backup, restore, support bundle) exist in both the PowerShell and the Python tool. Change both together; `check_sync.py` compares them.
3. **Run the tests.** The commands are in the [tests guide](tests/README.md#running-the-tests). They run on Linux and need no Pi and no Windows PC.
4. **Images:** follow [docs/images/README.md](docs/images/README.md), check screenshots for personal details, and run `python3 tools/check_images.py --strict`.

The same checks run on GitHub for every push and pull request ([checks.yml](.github/workflows/checks.yml)). A pull request needs them to pass.

## Rules for the code

* **Both routes together.** A change to what the Pi does, or to a message both tools show, goes into both routes in the same pull request.
* **Windows tools:** Windows PowerShell 5.1 only, with no extra modules. Keep the files as they are stored: CRLF line endings and UTF-8 with a BOM. [`.gitattributes`](.gitattributes) keeps Git from changing them; check your editor does not either.
* **Python tools:** Python 3.10 or later, standard library only.
* **Everything else** (`stack/`, `.py`, `.md`): LF line endings. `stack/` has stricter rules, listed in its [README](stack/README.md#changing-something).
* **PowerShell pitfalls** that have already caused faults are listed under [Rules learned the hard way](tests/README.md#rules-learned-the-hard-way). Read them before changing the Windows tools.
* **No secrets.** Never commit a real backup, support bundle, `user-data`, `network-config` or SSH key. [`.gitignore`](.gitignore) leaves the usual names out, but check `git status` before you commit.

## What the tests cannot check

The setup form itself, `ssh.exe` and `scp.exe` on Windows, and a real first start of a Pi are tested by hand. If your change touches any of these, say in the pull request what you ran and on what: for example "baked one card on the Windows route, Pi 4, Ethernet".

## Guides and wording

The guides are written for people who have never used a Raspberry Pi. Use short sentences and plain words, and explain a term the first time it appears. The cooking terms are in the [kitchen glossary](docs/kitchen-glossary.md); use them the same way.

## Licence

By contributing you agree that your contribution is released under the project's [MIT License](LICENSE.md).
