# Architecture

```
Sources/MoleCore   No UI. Commands, JSON models, text parsers, process runner. Unit tested.
Sources/MoleGUI    SwiftUI app.
  App/             AppModel (state), RootView (sidebar), Page (list of pages)
  Session/         Runs one interactive command in a pseudo-terminal
  Pages/           One view per page
  Components/      Page layout, cards, notices
Tools/UIDriver     Test helper that presses buttons through Accessibility. Not shipped.
scripts/           Build and UI test
```

## Two ways of running `mo`

1. **JSON** (`CLIRunner`): status, analyze, history and the app list. Models are lenient, so a field that a newer `mo` drops becomes a missing value.
2. **Pseudo-terminal** (`SessionController`, [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)): everything that asks questions or changes files. `ScreenInterpreter` recognises Mole's prompts and checkbox menus on the terminal screen and the app shows native controls for them. A click types the key a person would press, after checking that the screen still shows what was clicked.

If Mole changes a screen and it is not recognised, the terminal stays visible and usable. Nothing is answered automatically.

Safety rules stay in Mole. The app never deletes files itself. Passwords go straight to sudo's prompt and are not stored.

## Adding things

- **New `mo` option**: add it to `MoleCommand`, then use it on a page. Arguments are spelled out nowhere else.
- **New page**: add a case to `Page`, a view in `Pages/`, and one line in `RootView`.
- **New prompt or menu**: add a screen from the real CLI to `ScreenInterpreterTests`, then teach `ScreenInterpreter`.
- **New version**: change `VERSION`, add to `CHANGELOG.md`, push to a branch named after the version.

## References

- Mole: https://github.com/tw93/mole (GPL-3.0, not bundled). Name policy: `TRADEMARK.md` in that repository.
- SwiftTerm: https://github.com/migueldeicaza/SwiftTerm (MIT, see `THIRD_PARTY_NOTICES.md`)
- Runner image: https://github.com/actions/runner-images (`macos-26-intel`)
