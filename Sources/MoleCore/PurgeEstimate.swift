import Foundation

/// Totals from a non-interactive `mo purge --dry-run` (`perform_purge` in bin/purge.sh).
public struct PurgeEstimate: Equatable, Sendable {
    public let size: String
    public let items: Int

    public init(output: String) {
        let plain = output.replacing(/\u{1B}\[[0-9;]*[A-Za-z]/, with: "")
        if let match = plain.firstMatch(of: /Would free approximately: ([0-9.]+[KMGT]?B)[^|]*(?:\| Items: (\d+))?/) {
            size = String(match.1)
            items = match.2.flatMap { Int($0) } ?? 0
        } else {
            size = "0B"
            items = 0
        }
    }
}

/// Folders `mo purge` scans when the user configured their own (~/.config/mole/purge_paths).
public enum PurgePaths {
    public static func configured(home: String) -> [String] {
        let url = URL(fileURLWithPath: home).appending(path: ".config/mole/purge_paths")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }

    static func parse(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }
}
