import Foundation

/// Where the CLI lives and what `mo --version` says about it.
public struct MoleInstallation: Equatable, Sendable {
    public let executable: URL
    public let version: String
    public let channel: String?
    public let installMethod: String?
    public let details: [Detail]

    public struct Detail: Equatable, Sendable, Identifiable {
        public let label: String
        public let value: String
        public var id: String { label }
    }

    public var isNightly: Bool { channel?.lowercased().hasPrefix("nightly") ?? false }
    public var isHomebrew: Bool { installMethod?.hasPrefix("Homebrew") ?? false }

    /// Parses `mo --version`: a "Mole version X" line followed by "Label: value" lines.
    public init?(executable: URL, versionOutput: String) {
        let prefix = "Mole version "
        var version: String?
        var details: [Detail] = []
        for line in versionOutput.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix(prefix) {
                version = String(line.dropFirst(prefix.count))
            } else if let colon = line.range(of: ": ") {
                details.append(Detail(label: String(line[..<colon.lowerBound]), value: String(line[colon.upperBound...])))
            }
        }
        guard let version, !version.isEmpty else { return nil }
        self.executable = executable
        self.version = version
        self.details = details
        channel = details.first { $0.label == "Channel" }?.value
        installMethod = details.first { $0.label == "Install" }?.value
    }
}

public enum MoleLocator {
    /// Install locations of the official script and Homebrew, in the order a login shell finds them.
    static func standardDirectories(home: String) -> [String] {
        ["\(home)/.local/bin", "/usr/local/bin", "/opt/homebrew/bin"]
    }

    /// A path chosen in Settings wins, then PATH, then the standard locations.
    public static func find(override: String?, environment: [String: String]) -> URL? {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var candidates = override.map { [$0] } ?? []
        candidates += (path + standardDirectories(home: home)).map { "\($0)/mo" }
        return candidates
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }
}

public enum ShellEnvironment {
    /// Environment for `mo`, matching what it would see in the user's own terminal.
    ///
    /// An app started from Finder gets a minimal PATH, and Mole decides which developer
    /// caches to look at by the tools it can find there, so the login shell is asked once.
    public static func resolve(base: [String: String] = ProcessInfo.processInfo.environment, runner: CLIRunner = CLIRunner()) async -> [String: String] {
        let shell = base["SHELL"] ?? "/bin/zsh"
        let marker = "__MOLE_GUI_PATH__"
        let script = "printf '%s' \(marker); /usr/bin/printenv PATH; printf '%s' \(marker)"
        // A shell profile can start background programs that keep the output open, so the wait
        // for the answer is limited separately from the shell itself.
        let (answers, answer) = AsyncStream.makeStream(of: String?.self)
        Task {
            let output = try? await runner.run(
                URL(fileURLWithPath: shell), ["-ilc", script], environment: base, timeout: .seconds(5)
            )
            let parts = output.map { String(decoding: $0.stdout, as: UTF8.self).components(separatedBy: marker) } ?? []
            answer.yield(parts.count >= 3 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : nil)
        }
        Task {
            try? await Task.sleep(for: .seconds(6))
            answer.yield(nil)
        }
        let shellPath = await answers.first { _ in true } ?? nil
        return compose(base: base, shellPath: shellPath)
    }

    static func compose(base: [String: String], shellPath: String?) -> [String: String] {
        var environment = base
        let home = base["HOME"] ?? NSHomeDirectory()
        let system = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let sources = (shellPath ?? "").split(separator: ":").map(String.init)
            + (base["PATH"] ?? "").split(separator: ":").map(String.init)
            + MoleLocator.standardDirectories(home: home) + system
        var seen = Set<String>()
        environment["PATH"] = sources.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ":")
        environment["TERM"] = "xterm-256color"
        environment["LANG"] = base["LANG"] ?? "en_US.UTF-8"
        return environment
    }
}
