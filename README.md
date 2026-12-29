# Mole GUI

A native macOS app for the [Mole CLI](https://github.com/tw93/mole) (`mo`). Everything `mo` does in the terminal, in a window.

It is an independent front end. It contains no Mole code and is not affiliated with the Mole project. Mole does all the work: the app runs the installed `mo`, shows its output and passes on your choices.

- macOS Tahoe 26, Intel (x86_64)
- Mole CLI 1.78 or newer is what it was tested with. The app can install and update it.

## What is where

| Page | Command |
| --- | --- |
| Overview | `mo status --json`, `mo analyze --json`, `mo history --json`, scan with `mo clean --dry-run` and `mo purge --dry-run` |
| Clean | `mo clean`, `--dry-run`, `--external`, `--whitelist` |
| Uninstall | `mo uninstall`, `--dry-run`, `--permanent`, `--keep-data`, `--with-data` |
| Disk Analyzer | `mo analyze --json`, and Mole's interactive explorer |
| Optimize | `mo optimize`, `--dry-run`, `--whitelist` |
| System Status | `mo status --watch` |
| Project Purge | `mo purge`, `--dry-run`, `--include-empty`, `--paths` |
| Installers | `mo installer`, `--dry-run` |
| Slim | `mo slim`. Mole supports it on Apple Silicon only, so it is disabled on Intel |
| History | `mo history --json` |
| Terminal | Mole's own menu in your shell |
| Settings | `mo --version`, `mo update`, `--force`, `--nightly`, `mo touchid`, `mo completion`, `mo remove`, `--debug` |

## Install

Unzip `Mole-GUI-<version>-intel.zip` and move the app to Applications. It is not notarized, so macOS blocks the first launch. Allow it under System Settings, Privacy & Security, "Open Anyway".

Give the app Full Disk Access in System Settings for complete results. Mole inherits it from the app.

## Build and test

Needs Xcode 26 on macOS 26.

```sh
swift test
scripts/build-app.sh      # build/Mole GUI.app and a zip
```

`scripts/ui-test.sh` clicks through every feature against the real CLI. It deletes files for real and refuses to run outside CI. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
