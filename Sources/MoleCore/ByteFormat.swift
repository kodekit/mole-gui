import Foundation

/// Sizes written the way Mole writes them: decimal units, "4.50GB" (`bytes_to_human` in lib/core/base.sh).
public enum ByteFormat {
    public static func string(_ bytes: Int64) -> String {
        let value = Double(max(bytes, 0))
        switch value {
        case 999_500_000_000...: return String(format: "%.2f TB", value / 1e12)
        case 999_950_000...: return String(format: "%.1f GB", value / 1e9)
        case 999_500...: return String(format: "%.1f MB", value / 1e6)
        case 1_000...: return String(format: "%.0f KB", value / 1e3)
        default: return "\(Int64(value)) B"
        }
    }

    /// Reads "4.50GB", "12.8 MB", "18KB" or "512B". Returns nil for anything else.
    public static func bytes(_ text: String) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).uppercased()
        let digits = trimmed.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else { return nil }
        let factors: [String: Double] = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        let unit = trimmed.dropFirst(digits.count).trimmingCharacters(in: CharacterSet(charactersIn: " +"))
        return factors[unit].map { Int64(value * $0) }
    }
}

/// Dotted version numbers: "1.78.0", with or without a leading "V".
public struct SemanticVersion: Comparable, Sendable, CustomStringConvertible {
    let parts: [Int]

    public init?(_ text: String) {
        let body = text.first == "V" || text.first == "v" ? text.dropFirst() : text[...]
        let parts = body.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        self.parts = parts.compactMap { $0 }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        for index in 0..<max(lhs.parts.count, rhs.parts.count) {
            let (left, right) = (lhs.parts[safe: index] ?? 0, rhs.parts[safe: index] ?? 0)
            if left != right { return left < right }
        }
        return false
    }
    public static func == (lhs: Self, rhs: Self) -> Bool { !(lhs < rhs) && !(rhs < lhs) }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
