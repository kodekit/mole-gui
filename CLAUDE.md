# Mole GUI: project handover

A native SwiftUI app for macOS 26 on Intel (x86_64) that puts the [Mole CLI](https://github.com/tw93/mole) (`mo`) in a window. All of Mole's functions, nothing more. The app contains no Mole code: it runs the installed `mo`, shows its version and can update it.

Read next: `README.md` (pages and commands), `docs/ARCHITECTURE.md` (design, how to add things).

## Working rules
- Every version goes on its own new branch, `vX.Y.Z`. No pull requests.
- Test every feature on the GitHub Intel Mac runner, look at the screenshots, then push the version.
- Write a handover for every version and keep this file current.
- Do not design an icon. Do not test older macOS or hardware unless asked. Avoid needless CI runs.
- Keep the layout. Show a different one before building it.
- Clean code, with references to the Mole source it depends on.

## State
- Latest: 1.0.0, branch `v1.0.0`. Development branch: `claude/project-thread-xw9z78`, currently GitHub's default. It also holds `ci-results/` (screenshots, app zip), written by its `results` CI job. Leave both out of version branches.
- Tested with Mole 1.78.0 on macOS 26.7.3: 29 unit tests and 25 UI checks pass (Actions run 52599514368).

## Build and test
```sh
swift test
scripts/build-app.sh    # build/Mole GUI.app and a zip; needs Xcode 26
```
`.github/workflows/macos.yml` runs on every push. **Never run `scripts/ui-test.sh` on a real Mac:** it deletes files and changes sudo settings.

## Code map
- `Sources/MoleCore`: `MoleCommand` (the only place with `mo` arguments), JSON models, `CLIRunner`, `ScreenInterpreter` (recognises Mole's prompts and menus).
- `Sources/MoleGUI`: `AppModel` (state), `SessionController` (runs `mo` in a pseudo-terminal through SwiftTerm, pinned), `Pages/`.
- `Tools/UIDriver`: clicks through the app in CI. Not shipped.

## Keep in mind
- Mole makes every safety decision. The app never deletes files itself, and passwords go straight to sudo's prompt.
- Do not load app icons on the main thread: it froze the window. The system icon service can hang.
- After a Mole update, check `ScreenInterpreter` first. A screen it does not know still works as a terminal.
- A list cannot be confirmed with nothing selected: Mole would take the highlighted row.
- Mole's `TRADEMARK.md` is why the app is called "Mole GUI" and says it is unofficial.

## Limits
- Not notarized: allow the first launch in System Settings > Privacy & Security > Open Anyway. `SIGN_IDENTITY` in `scripts/build-app.sh` takes a Developer ID.
- Needs Full Disk Access for complete results.
- Slim is disabled: Mole does not support it on Intel.
- Disk Analyzer deletes only in Mole's own explorer.
- Not tested for real: Touch ID on/off, completion setup, removing Mole, updating from an older or to a nightly version, external drives, Skip Trash, a Homebrew `mo`, battery and fan readings.
- No LICENSE file yet.

## Next version
1. Change the code on the development branch, plus `VERSION`, `CHANGELOG.md` and this file.
2. Push, wait for green checks, review `ci-results/`.
3. Push to a new `vX.Y.Z` branch without `ci-results/` and the `results` job.
