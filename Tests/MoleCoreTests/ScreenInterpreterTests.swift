import Testing
@testable import MoleCore

private func frame(_ text: String, cursorRow: Int? = nil) -> ScreenFrame {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    return ScreenFrame(lines: lines, cursorRow: cursorRow ?? lines.count - 1)
}

@Suite struct MenuTests {
    /// Captured from `paginated_multi_select` in Mole 1.78.0 with a two-line whitelist title.
    static let whitelist = """
    Edit: ~/.config/mole/whitelist, any path added  2/5 selected

      ● Apple Mail cache
    ➤ ● Gradle cache
      ○ npm cache
      ○ pip cache
      ○ Trash


    ↑↓ | Space Select | Enter Save | Q Cancel | / Search | h/l Page
    """

    @Test func readsWhitelist() throws {
        let menu = try #require(ScreenInterpreter.menu(in: frame(Self.whitelist)))
        #expect(menu.rows.map(\.label) == ["Apple Mail cache", "Gradle cache", "npm cache", "pip cache", "Trash"])
        #expect(menu.rows.map(\.isSelected) == [true, true, false, false, false])
        #expect(menu.cursor == 1)
        #expect(menu.selectedCount == 2)
        #expect(menu.position == nil)
        #expect(menu.canConfirm)
        #expect(menu.supportsPageKeys)
    }

    @Test func readsInstallerListAcrossPages() throws {
        let menu = try #require(ScreenInterpreter.menu(in: frame("""
        Select Installers to Remove [1/61] · 0B, 0 selected

        ➤ ○ Xcode_26.xip                 3.20GB | Downloads
          ○ Firefox 140.dmg              132.4MB | Desktop

        ↑↓  |  Space Select  |  Enter Confirm  |  A All  |  I Invert  |  Q Quit

        """)))
        #expect(menu.title == "Select Installers to Remove")
        #expect(menu.position?.total == 61)
        #expect(menu.actions.map(\.key) == ["a", "i"])
        #expect(!menu.canConfirm, "Enter with nothing selected would take the highlighted row")
        #expect(!menu.supportsPageKeys)
        #expect(menu.rows[0].columns == ["Xcode_26.xip", "3.20GB", "Downloads"])
    }

    static let purge = """
    Select Artifacts to Purge
    1.20GB, 1 selected
    ➤ ● ┌ ~/Projects/site                       1.20GB | node_modules | 3mo
      ○ └ ~/Projects/site                      12.0MB | dist | Recent

    Project: ~/Projects/site · 1.21GB · 1/2 selected
    Path: ~/Projects/site/node_modules

    ↑↓ [] Projects / Find | Space Select | Enter Confirm | A All | I Invert | X Skip Project | Q Quit
    """

    @Test func readsPurgeGroups() throws {
        let menu = try #require(ScreenInterpreter.menu(in: frame(Self.purge + "\n")))
        #expect(menu.title == "Select Artifacts to Purge")
        #expect(menu.selectedCount == 1)
        #expect(menu.rows[0].columns == ["~/Projects/site", "1.20GB", "node_modules", "3mo"])
        #expect(menu.actions.map(\.label) == ["Select All", "Invert", "Skip Project"])
    }

    @Test func ignoresMenuLeftOnScreenAfterItClosed() {
        let answered = Self.purge + "\n\nSelected paths:\n  ~/Projects/site/node_modules\n"
        #expect(ScreenInterpreter.menu(in: frame(answered)) == nil)
    }

    @Test func ignoresOrdinaryBullets() {
        let output = "Current Scan Paths:\n  ✓ ~/Projects\n  ○ ~/www, not found\n"
        #expect(ScreenInterpreter.interpret(frame(output)) == .none)
        #expect(ScreenInterpreter.interpret(frame("○ DRY RUN MODE, No files will be modified\n")) == .none)
    }

    @Test func personalDataMayBeEmpty() throws {
        let menu = try #require(ScreenInterpreter.menu(in: frame("""
        Personal data to remove  0/1 selected

        ➤ ○ ~/Library/Application Support/Demo

        ↑↓ | Space Select | A All | Enter Save | Q Cancel | / Search
        """)))
        #expect(menu.canConfirm)
        #expect(menu.actions.map(\.key) == ["a"])
    }
}

@Suite struct PromptTests {
    private func prompt(_ text: String) -> Prompt? { ScreenInterpreter.prompt(in: frame(text)) }

    @Test func systemClean() throws {
        let prompt = try #require(prompt("➤ System caches need sudo. Enter continue, Space skip: "))
        #expect(prompt.message == "System caches need sudo.")
        #expect(prompt.choices.map(\.input) == ["\r", " ", "\u{1B}"])
    }

    @Test func uninstallOffersPersonalData() throws {
        let prompt = try #require(prompt("""
        Personal data to remove, press D to choose:
          ✓ ~/Library/Preferences/com.demo.plist

        ➤ Remove 1 app, 4.20GB, including personal data  Enter confirm, ESC cancel:
        """))
        #expect(prompt.message == "Remove 1 app, 4.20GB, including personal data")
        #expect(prompt.choices.map(\.role) == [.confirm, .other, .cancel])
        #expect(prompt.choices[1].input == "d")
    }

    @Test func removeMole() throws {
        let prompt = try #require(prompt("➤ Press Enter to confirm, ESC to cancel: "))
        #expect(prompt.message == "Confirm to continue")
        #expect(prompt.choices.last?.input == "\u{1B}")
    }

    @Test func completionUsesQToCancel() throws {
        let prompt = try #require(prompt("➤ Enable completion for zsh? Enter confirm / Q cancel: "))
        #expect(prompt.message == "Enable completion for zsh?")
        #expect(prompt.choices.last?.input == "q")
    }

    @Test func password() throws {
        let prompt = try #require(prompt("➤ System cleanup requires admin access\n➤ Enter your credentials:\nPassword:"))
        #expect(prompt.kind == .password)
        #expect(prompt.message == "System cleanup requires admin access")
    }

    @Test func onlyTheCursorLineCounts() {
        let text = "➤ Remove 1 app  Enter confirm, ESC cancel: \n\nRemoving…"
        #expect(ScreenInterpreter.prompt(in: frame(text)) == nil)
    }
}

@Suite struct SummaryTests {
    @Test func takesTheLastBlock() throws {
        let rule = String(repeating: "=", count: 70)
        let summary = try #require(RunSummary(lines: ["", rule, "Cleanup complete", "Removed: 4.5GB · 97 items", "Free space: 223.5GB (+4.5GB)", rule, ""]))
        #expect(summary.heading == "Cleanup complete")
        #expect(summary.details.count == 2)
        #expect(RunSummary(lines: ["no rules here"]) == nil)
    }
}
