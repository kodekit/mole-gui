import AppKit
import MoleCore
import Observation

/// App-wide state: which CLI is in use, what it last reported, and the running session.
@Observable
final class AppModel {
    enum CLIState {
        case locating
        case missing
        case ready(MoleInstallation)
    }

    var page = Page.overview
    /// Kept between visits: listing apps and measuring folders takes Mole a few seconds.
    var installedApps: [InstalledApp] = []
    var diskReports: [String: DiskReport] = [:]
    var analyzerPath: String?
    private(set) var cli = CLIState.locating
    private(set) var environment = ProcessInfo.processInfo.environment

    private(set) var latestVersion: SemanticVersion?
    private(set) var isCheckingForUpdate = false
    private(set) var updateCheckFailed = false

    private(set) var status: StatusSnapshot?
    private(set) var diskOverview: DiskReport?
    private(set) var history: HistoryReport?
    private(set) var historyError: String?
    private(set) var cleanPreview: CleanPreview?
    private(set) var purgeEstimate: PurgeEstimate?
    private(set) var isScanning = false
    private(set) var scanError: String?

    /// Commands started from a page.
    let session = SessionController()
    /// The shell on the Terminal page.
    let shell = SessionController()

    private let runner = CLIRunner()
    private let defaults = UserDefaults.standard

    // MARK: Preferences

    var cliPathOverride: String? {
        didSet { defaults.set(cliPathOverride, forKey: "cliPath") }
    }
    var debugOutput: Bool {
        didSet { defaults.set(debugOutput, forKey: "debugOutput") }
    }

    init() {
        cliPathOverride = defaults.string(forKey: "cliPath")
        debugOutput = defaults.bool(forKey: "debugOutput")
    }

    // MARK: Derived

    var installation: MoleInstallation? {
        if case .ready(let installation) = cli { return installation }
        return nil
    }
    var home: String { environment["HOME"] ?? NSHomeDirectory() }
    var isBusy: Bool { session.isRunning || isScanning }
    var updateAvailable: SemanticVersion? {
        guard let latestVersion, let current = installation.flatMap({ SemanticVersion($0.version) }), current < latestVersion
        else { return nil }
        return latestVersion
    }

    // MARK: Loading

    func bootstrap() async {
        environment = await ShellEnvironment.resolve()
        await reloadCLI()
        async let release: Void = checkForUpdate()
        async let overview: Void = refreshOverview()
        _ = await (release, overview)
    }

    func reloadCLI() async {
        guard let executable = MoleLocator.find(override: cliPathOverride, environment: environment),
              let output = try? await runner.run(executable, MoleCommand.version.arguments, environment: environment, timeout: .seconds(20)),
              let installation = MoleInstallation(executable: executable, versionOutput: String(decoding: output.stdout, as: UTF8.self))
        else {
            cli = .missing
            return
        }
        cli = .ready(installation)
    }

    func checkForUpdate() async {
        guard !isCheckingForUpdate else { return }
        isCheckingForUpdate = true
        defer { isCheckingForUpdate = false }
        do {
            latestVersion = try await ReleaseChecker.latestVersion()
            updateCheckFailed = false
        } catch {
            updateCheckFailed = true
        }
    }

    func refreshOverview() async {
        guard installation != nil else { return }
        loadCleanPreview()
        async let history: Void = loadHistory(limit: 20)
        async let status = json(StatusSnapshot.self, .statusSnapshot)
        async let disk = json(DiskReport.self, .analyzeJSON(path: nil))
        self.status = (try? await status) ?? self.status
        diskOverview = (try? await disk) ?? diskOverview
        await history
    }

    func loadHistory(limit: Int) async {
        do {
            history = try await json(HistoryReport.self, .history(limit: limit))
            historyError = nil
        } catch is CancellationError {
        } catch {
            historyError = error.localizedDescription
        }
    }

    func loadCleanPreview() {
        let text = try? String(contentsOf: CleanPreview.fileURL(home: home), encoding: .utf8)
        cleanPreview = text.map(CleanPreview.init)
    }

    /// The Overview's "Run Scan": both previews, nothing is changed.
    func runScan() async {
        guard !isBusy, let executable = installation?.executable else { return }
        isScanning = true
        scanError = nil
        defer { isScanning = false }
        do {
            for command in [MoleCommand.clean(dryRun: true), .purge(dryRun: true)] {
                let output = try await runner.run(executable, command.arguments, environment: environment)
                if output.exitCode != 0 {
                    throw CLIError.failed(command: command.displayString, exitCode: output.exitCode, message: output.errorText)
                }
                if command.arguments.first == "purge" {
                    purgeEstimate = PurgeEstimate(output: String(decoding: output.stdout, as: UTF8.self))
                } else {
                    loadCleanPreview()
                }
            }
        } catch {
            scanError = error.localizedDescription
        }
        await loadHistory(limit: 20)
    }

    func json<Value: Decodable & Sendable>(_ type: Value.Type, _ command: MoleCommand) async throws -> Value {
        guard let executable = installation?.executable else { throw CancellationError() }
        return try await runner.json(type, command, executable: executable, environment: environment)
    }

    func statusStream() -> AsyncThrowingStream<Data, Error>? {
        installation.map { runner.lines($0.executable, MoleCommand.statusStream(seconds: 2).arguments, environment: environment) }
    }

    // MARK: Running

    func run(_ command: MoleCommand, on page: Page, extraEnvironment: [String: String] = [:], prefersTerminal: Bool = false) {
        guard !isBusy else { return }
        let command = command.debugging(debugOutput)
        let executable = command.shellScript == nil ? installation?.executable : URL(fileURLWithPath: "/bin/bash")
        guard let executable else { return }
        session.start(
            command, on: page, executable: executable,
            environment: environment.merging(extraEnvironment) { $1 }, prefersTerminal: prefersTerminal
        ) { [weak self] _ in
            Task { await self?.sessionEnded(command) }
        }
    }

    private func sessionEnded(_ command: MoleCommand) async {
        if command.shellScript != nil || ["update", "remove"].contains(command.arguments.first) {
            await reloadCLI()
            await checkForUpdate()
            await refreshOverview()
        } else {
            loadCleanPreview()
            await loadHistory(limit: 20)
        }
    }

    /// Mole's own menu in the user's shell, which stays open afterwards for any other command.
    func startShell() {
        guard let executable = installation?.executable, !shell.isRunning else { return }
        let login = environment["SHELL"] ?? "/bin/zsh"
        shell.start(
            MoleCommand(title: "Terminal", arguments: []), on: .terminal, executable: URL(fileURLWithPath: login),
            arguments: ["-l", "-c", "\"$MOLE_GUI_CLI\"; exec \"$SHELL\" -l"],
            environment: environment.merging(["MOLE_GUI_CLI": executable.path, "SHELL": login]) { $1 }, prefersTerminal: true
        )
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func reveal(_ path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: expanded)])
    }
}
