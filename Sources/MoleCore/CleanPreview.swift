import Foundation

/// The file list `mo clean --dry-run` publishes at ~/.config/mole/clean-list.txt
/// (`render_clean_preview_from_ledger` in bin/clean.sh).
public struct CleanPreview: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public let path: String
        public let size: String
        public let note: String?
        public var id: String { path }
    }
    public struct Section: Equatable, Sendable, Identifiable {
        public let name: String
        public var items: [Item]
        public var id: String { name }

        /// Rows counted under a parent row would be added twice.
        public var totalBytes: Int64 {
            items.filter { !($0.note?.contains("counted under") ?? false) }
                .reduce(0) { $0 + (ByteFormat.bytes($1.size) ?? 0) }
        }
    }

    public let createdAt: String?
    public let sections: [Section]
    public let potentialSpace: String?
    public let itemCount: Int?

    public static func fileURL(home: String) -> URL {
        URL(fileURLWithPath: home).appending(path: ".config/mole/clean-list.txt")
    }

    public init(text: String) {
        var createdAt: String?
        var potential: String?
        var count: Int?
        var currentSection: String?
        var order: [String] = []
        var items: [String: [Item]] = [:]

        func value(of label: String, in line: String) -> String? {
            line.hasPrefix(label) ? String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespaces) : nil
        }

        for raw in text.split(separator: "\n") {
            let line = String(raw)
            if line.hasPrefix("#") {
                createdAt = createdAt ?? value(of: "# Mole Cleanup Preview - ", in: line)
                potential = value(of: "# Potential cleanup:", in: line) ?? potential
                count = value(of: "# Items:", in: line).flatMap(Int.init) ?? count
            } else if line.hasPrefix("=== "), line.hasSuffix(" ===") {
                let name = String(line.dropFirst(4).dropLast(4))
                if !order.contains(name) { order.append(name) }
                items[name, default: []] += []
                currentSection = name
            } else if let section = currentSection, let separator = line.range(of: "  # ", options: .backwards) {
                let detail = line[separator.upperBound...]
                let comma = detail.range(of: ", ")
                items[section, default: []].append(Item(
                    path: String(line[..<separator.lowerBound]),
                    size: String(detail[..<(comma?.lowerBound ?? detail.endIndex)]),
                    note: comma.map { String(detail[$0.upperBound...]) }
                ))
            }
        }
        self.createdAt = createdAt
        potentialSpace = potential
        itemCount = count
        sections = order.compactMap { name in
            items[name].flatMap { $0.isEmpty ? nil : Section(name: name, items: $0) }
        }
    }
}
