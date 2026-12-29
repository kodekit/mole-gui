import Foundation

/// One invocation of the Mole CLI. The only place where `mo` arguments are spelled out.
///
/// Reference: https://github.com/tw93/mole (`mo --help`, `lib/core/help.sh`)
public struct MoleCommand: Equatable, Sendable {
    public let title: String
    public let arguments: [String]
    /// Set only for the one command that is not `mo` itself: installing it.
    public let shellScript: String?

    public init(title: String, arguments: [String]) {
        self.title = title
        self.arguments = arguments
        shellScript = nil
    }

    private init(title: String, shellScript: String) {
        self.title = title
        self.shellScript = shellScript
        arguments = ["-c", "set -o pipefail; " + shellScript]
    }

    /// The command as it would be typed in a terminal.
    public var displayString: String {
        if let shellScript { return shellScript }
        return (["mo"] + arguments.map(Self.shellQuoted)).joined(separator: " ")
    }

    public func debugging(_ enabled: Bool) -> MoleCommand {
        guard enabled, shellScript == nil, !arguments.contains("--debug") else { return self }
        // Before any positional argument: `--` ends Mole's options.
        var next = arguments
        next.insert("--debug", at: min(1, next.count))
        return MoleCommand(title: title, arguments: next)
    }

    static func shellQuoted(_ value: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./=:,+@%~")
        if !value.isEmpty, value.unicodeScalars.allSatisfy(safe.contains) { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Catalog

extension MoleCommand {
    public static let version = MoleCommand(title: "Version", arguments: ["--version"])

    // Clean
    public static func clean(dryRun: Bool, externalVolume: String? = nil) -> MoleCommand {
        var arguments = ["clean"]
        if dryRun { arguments.append("--dry-run") }
        if let externalVolume { arguments += ["--external", externalVolume] }
        return MoleCommand(title: dryRun ? "Cleanup preview" : "Clean", arguments: arguments)
    }
    public static let cleanWhitelist = MoleCommand(title: "Protected caches", arguments: ["clean", "--whitelist"])

    // Uninstall
    public enum PersonalData: String, CaseIterable, Sendable {
        case standard, keep, include
    }
    public static let listApps = MoleCommand(title: "Installed apps", arguments: ["uninstall", "--list"])
    /// Apps are passed by path: names can be shared by two installed copies.
    public static func uninstall(paths: [String], dryRun: Bool, permanent: Bool, data: PersonalData) -> MoleCommand {
        var arguments = ["uninstall"]
        if dryRun { arguments.append("--dry-run") }
        if permanent { arguments.append("--permanent") }
        switch data {
        case .standard: break
        case .keep: arguments.append("--keep-data")
        case .include: arguments.append("--with-data")
        }
        return MoleCommand(title: dryRun ? "Uninstall preview" : "Uninstall", arguments: arguments + ["--"] + paths)
    }

    // Optimize
    public static func optimize(dryRun: Bool) -> MoleCommand {
        MoleCommand(title: dryRun ? "Optimize preview" : "Optimize", arguments: ["optimize"] + (dryRun ? ["--dry-run"] : []))
    }
    public static let optimizeWhitelist = MoleCommand(title: "Optimize exclusions", arguments: ["optimize", "--whitelist"])

    // Analyze
    public static func analyzeJSON(path: String?) -> MoleCommand {
        MoleCommand(title: "Disk analysis", arguments: ["analyze", "--json"] + (path.map { ["--", $0] } ?? []))
    }
    public static func analyzeInteractive(path: String?) -> MoleCommand {
        MoleCommand(title: "Disk explorer", arguments: ["analyze"] + (path.map { ["--", $0] } ?? []))
    }

    // Status
    public static func statusStream(seconds: Int) -> MoleCommand {
        MoleCommand(title: "System status", arguments: ["status", "--watch", "--interval", "\(seconds)s"])
    }
    public static let statusSnapshot = MoleCommand(title: "System status", arguments: ["status", "--json"])

    // Purge
    public static func purge(dryRun: Bool, includeEmpty: Bool = false) -> MoleCommand {
        MoleCommand(
            title: dryRun ? "Purge preview" : "Project purge",
            arguments: ["purge"] + (dryRun ? ["--dry-run"] : []) + (includeEmpty ? ["--include-empty"] : [])
        )
    }
    public static let purgePaths = MoleCommand(title: "Purge scan folders", arguments: ["purge", "--paths"])

    // Installer, slim
    public static func installer(dryRun: Bool) -> MoleCommand {
        MoleCommand(title: dryRun ? "Installer preview" : "Installer cleanup", arguments: ["installer"] + (dryRun ? ["--dry-run"] : []))
    }
    public static func slim(dryRun: Bool) -> MoleCommand {
        MoleCommand(title: dryRun ? "Slim preview" : "Slim apps", arguments: ["slim"] + (dryRun ? ["--dry-run"] : []))
    }

    // History
    public static func history(limit: Int) -> MoleCommand {
        MoleCommand(title: "History", arguments: ["history", "--json", "--limit", "\(limit)"])
    }

    // Mole itself
    /// The official script install from Mole's README. It works on every macOS version Mole supports.
    public static let install = MoleCommand(
        title: "Install Mole",
        shellScript: "curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh | bash"
    )
    public enum TouchIDAction: String, Sendable { case status, enable, disable }
    public static func touchID(_ action: TouchIDAction, dryRun: Bool = false) -> MoleCommand {
        MoleCommand(title: "Touch ID for sudo", arguments: ["touchid", action.rawValue] + (dryRun ? ["--dry-run"] : []))
    }
    public static func completion(dryRun: Bool) -> MoleCommand {
        MoleCommand(title: "Shell completion", arguments: ["completion"] + (dryRun ? ["--dry-run"] : []))
    }
    public static func update(force: Bool = false, nightly: Bool = false) -> MoleCommand {
        MoleCommand(title: "Update Mole", arguments: ["update"] + (force ? ["--force"] : []) + (nightly ? ["--nightly"] : []))
    }
    public static func remove(dryRun: Bool) -> MoleCommand {
        MoleCommand(title: dryRun ? "Remove Mole preview" : "Remove Mole", arguments: ["remove"] + (dryRun ? ["--dry-run"] : []))
    }
}
