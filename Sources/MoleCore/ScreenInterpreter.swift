import Foundation

/// The live rows of a terminal, top to bottom, with a zero-based cursor row.
public struct ScreenFrame: Equatable, Sendable {
    public let lines: [String]
    public let cursorRow: Int

    public init(lines: [String], cursorRow: Int) {
        self.lines = lines
        self.cursorRow = cursorRow
    }
}

/// A checkbox menu drawn by Mole.
public struct SelectionMenu: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: Int
        public let label: String
        public let isSelected: Bool

        /// Mole pads columns with spaces; the first column is the item, the rest describe it.
        public var columns: [String] {
            label.replacing(#/^[─├┌└]\s/#, with: "")
                .replacing(" | ", with: "  ")
                .split(separator: /\s{2,}/)
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }
    /// A key the menu's own footer offers, e.g. "A All".
    public struct Action: Equatable, Sendable, Identifiable {
        public let label: String
        public let key: String
        public var id: String { key }
    }

    public let title: String
    public let rows: [Row]
    public let cursor: Int
    public let selectedCount: Int
    /// Total items when the list spans several pages, otherwise nil.
    public let position: (current: Int, total: Int)?
    public let actions: [Action]
    public let supportsPageKeys: Bool
    public let isSearching: Bool

    /// Mole treats Enter on an empty selection as "take the highlighted row", which would
    /// surprise anyone clicking a button. Only the personal-data picker accepts an empty choice.
    public var canConfirm: Bool { selectedCount > 0 || title.hasPrefix("Personal data to remove") }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.rows == rhs.rows && lhs.cursor == rhs.cursor
            && lhs.selectedCount == rhs.selectedCount && lhs.position?.current == rhs.position?.current
            && lhs.position?.total == rhs.position?.total && lhs.actions == rhs.actions
            && lhs.supportsPageKeys == rhs.supportsPageKeys && lhs.isSearching == rhs.isSearching
    }
}

/// A single-key or password question Mole is waiting on.
public struct Prompt: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case password, choice }
    public enum Role: Equatable, Sendable { case confirm, cancel, other }
    public struct Choice: Equatable, Sendable, Identifiable {
        public let label: String
        public let input: String
        public let role: Role
        public var id: String { label }
    }
    public let kind: Kind
    public let message: String
    public let choices: [Choice]
}

public enum ScreenInteraction: Equatable, Sendable {
    case none
    case menu(SelectionMenu)
    case prompt(Prompt)
}

/// Keys as a terminal sends them.
public enum TerminalKey {
    public static let enter = "\r"
    public static let escape = "\u{1B}"
    public static let interrupt = "\u{03}"
    public static let space = " "
    public static let up = "\u{1B}[A"
    public static let down = "\u{1B}[B"
    public static let pageForward = "\u{1B}[C"
    public static let pageBack = "\u{1B}[D"
}

/// Recognises what Mole is asking from what it has drawn, so the app can show native controls.
/// Unknown screens yield `.none` and the user answers in the terminal view as usual.
///
/// References in tw93/mole:
/// - menus: `lib/ui/menu_paginated.sh`, `select_installers` (bin/installer.sh),
///   `select_purge_categories` (lib/clean/project.sh)
/// - prompts: `prompt_for_system_clean` (bin/clean.sh), `_batch_preview_and_confirm`
///   (lib/uninstall/batch.sh), `confirm_purge_cleanup`, `confirm_slim_selection`, bin/touchid.sh
public enum ScreenInterpreter {
    public static func interpret(_ frame: ScreenFrame) -> ScreenInteraction {
        if let prompt = prompt(in: frame) { return .prompt(prompt) }
        if let menu = menu(in: frame) { return .menu(menu) }
        return .none
    }

    // MARK: Prompts

    public static func prompt(in frame: ScreenFrame) -> Prompt? {
        guard let raw = frame.lines[safe: frame.cursorRow] else { return nil }
        let line = raw.trimmingCharacters(in: .whitespaces)

        if line.firstMatch(of: /(?i)\bpassword\b[^:]*:$/) != nil, !line.contains("Enter ") {
            return Prompt(kind: .password, message: context(above: frame.cursorRow, in: frame) ?? "Administrator password", choices: [])
        }
        if line.hasSuffix("[y/N]") || line.hasSuffix("[Y/n]") {
            return choice(String(line.dropLast(5)), [
                .init(label: "Yes", input: "y" + TerminalKey.enter, role: .confirm),
                .init(label: "No", input: "n" + TerminalKey.enter, role: .cancel),
            ])
        }
        guard line.hasSuffix(":") else { return nil }

        if line.contains("Enter continue"), line.contains("Space skip") {
            return choice(message(line, before: "Enter continue"), [
                .init(label: "Continue as Administrator", input: TerminalKey.enter, role: .confirm),
                .init(label: "Skip System Caches", input: TerminalKey.space, role: .other),
                .init(label: "Cancel", input: TerminalKey.escape, role: .cancel),
            ])
        }
        for action in ["enable", "disable"] where line.contains("Press Enter to \(action)") {
            return choice("Touch ID for sudo", [
                .init(label: action.capitalized, input: TerminalKey.enter, role: .confirm),
                .init(label: "Cancel", input: "q", role: .cancel),
            ])
        }
        for marker in ["Enter confirm", "Press Enter to confirm"] where line.contains(marker) {
            var choices = [Prompt.Choice(label: "Confirm", input: TerminalKey.enter, role: .confirm)]
            if frame.lines.contains(where: { $0.contains("press D to choose") }) {
                choices.append(.init(label: "Choose Personal Data…", input: "d", role: .other))
            }
            choices.append(.init(label: "Cancel", input: line.contains("ESC") ? TerminalKey.escape : "q", role: .cancel))
            let text = clean(message(line, before: marker))
            return choice(text.isEmpty ? "Confirm to continue" : text, choices)
        }
        return nil
    }

    private static func choice(_ message: String, _ choices: [Prompt.Choice]) -> Prompt {
        Prompt(kind: .choice, message: clean(message), choices: choices)
    }

    private static func message(_ line: String, before marker: String) -> String {
        line.range(of: marker).map { String(line[..<$0.lowerBound]) } ?? line
    }

    private static func context(above row: Int, in frame: ScreenFrame) -> String? {
        frame.lines[..<row].suffix(4).reversed().map(clean)
            .first { !$0.isEmpty && !$0.hasPrefix("Enter your credentials") }
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: "➤◎⊙ \t"))
    }

    // MARK: Menus

    private struct ParsedRow { let isCursor, isSelected: Bool; let label: String }

    private static func parseRow(_ line: String) -> ParsedRow? {
        guard let match = line.wholeMatch(of: /(➤| ) ([●○]) (.*)/) else { return nil }
        return ParsedRow(
            isCursor: match.1 == "➤", isSelected: match.2 == "●",
            label: match.3.trimmingCharacters(in: .whitespaces)
        )
    }

    public static func menu(in frame: ScreenFrame) -> SelectionMenu? {
        guard let cursorLine = frame.lines.lastIndex(where: { parseRow($0)?.isCursor == true }) else { return nil }
        var first = cursorLine
        while first > 0, parseRow(frame.lines[first - 1]) != nil { first -= 1 }
        var last = cursorLine
        while last + 1 < frame.lines.count, parseRow(frame.lines[last + 1]) != nil { last += 1 }
        let parsed = frame.lines[first...last].compactMap(parseRow)
        guard parsed.filter(\.isCursor).count == 1 else { return nil }

        // The key legend sits below the rows and nothing follows it while the menu is open.
        guard let footer = frame.lines[(last + 1)...].firstIndex(where: isFooter) else { return nil }
        let footerLines = frame.lines[footer...].prefix { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard footerLines.allSatisfy({ isFooter($0) || $0.contains("|") || footerLines.count == 1 }),
              frame.lines[footerLines.endIndex...].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }),
              frame.cursorRow > last
        else { return nil }

        let heading = frame.lines[..<first].map(clean).filter { !$0.isEmpty }.suffix(2)
        let headingText = heading.joined(separator: "\n")
        let position = headingText.firstMatch(of: /\[(\d+)\/(\d+)\]/).flatMap { match in
            Int(match.1).flatMap { current in Int(match.2).map { (current: current, total: $0) } }
        }
        let countMatch = headingText.firstMatch(of: /(\d+)(?:\/(\d+))? selected/)
        let selected = countMatch.flatMap { Int($0.1) } ?? parsed.filter(\.isSelected).count
        // Paginated menus print "3/57 selected" instead of a position.
        let total = countMatch?.2.flatMap { Int($0) }
        let legend = footerLines.joined(separator: " | ")

        return SelectionMenu(
            title: title(from: heading),
            rows: parsed.enumerated().map { .init(id: $0.offset, label: $0.element.label, isSelected: $0.element.isSelected) },
            cursor: parsed.firstIndex(where: \.isCursor) ?? 0,
            selectedCount: selected,
            position: position ?? total.flatMap { $0 > parsed.count ? (current: 0, total: $0) : nil },
            actions: actions(in: legend),
            // The installer list only understands arrows.
            supportsPageKeys: !headingText.contains("Select Installers"),
            isSearching: headingText.contains("/ Search:") || legend.contains("Enter Apply")
        )
    }

    private static func isFooter(_ line: String) -> Bool {
        line.contains("Enter Save") || line.contains("Enter Confirm") || line.contains("Enter Apply")
            || (line.contains("↑↓") && line.contains("Enter"))
    }

    private static func title(from heading: some Sequence<String>) -> String {
        let text = heading.first { !$0.hasPrefix("Edit:") } ?? heading.first { _ in true } ?? ""
        return text
            .replacing(/\s*\[\d+\/\d+\].*$/, with: "")
            .replacing(/\s+·.*$/, with: "")
            .replacing(/\s+\d+\/\d+ selected.*$/, with: "")
            .replacing("Whitelist Manager, ", with: "")
    }

    private static func actions(in legend: String) -> [SelectionMenu.Action] {
        let segments = legend.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        return segments.compactMap { segment -> SelectionMenu.Action? in
            switch segment {
            case "A All": .init(label: "Select All", key: "a")
            case "I Invert": .init(label: "Invert", key: "i")
            case "X Skip Project", "X Skip": .init(label: "Skip Project", key: "x")
            case let sort where sort.hasPrefix("S ") && sort != "S Select":
                .init(label: "Sort: \(sort.dropFirst(2))", key: "s")
            case let order where order.hasPrefix("O "):
                .init(label: "Order: \(order.dropFirst(2))", key: "o")
            default: nil
            }
        }
    }
}

/// The closing block every Mole command prints between two "====" rules
/// (`print_summary_block` in lib/core/log.sh).
public struct RunSummary: Equatable, Sendable {
    public let heading: String
    public let details: [String]

    public init?(lines: [String]) {
        let rules = lines.indices.filter { lines[$0].wholeMatch(of: /={20,}\s*/) != nil }
        guard rules.count >= 2 else { return nil }
        let body = lines[(rules[rules.count - 2] + 1)..<rules[rules.count - 1]]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let heading = body.first else { return nil }
        self.heading = heading
        details = Array(body.dropFirst())
    }
}
