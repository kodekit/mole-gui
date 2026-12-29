import AppKit
import MoleCore
import Observation
import Synchronization
import SwiftTerm

/// Runs one interactive `mo` command at a time in a pseudo-terminal and mirrors what it asks.
///
/// Mole decides everything: this class only reads the screen and types the keys a person would
/// press. Every key is sent after checking that the screen still shows what the user clicked on.
@Observable
final class SessionController: LocalProcessTerminalViewDelegate {
    enum Phase: Equatable {
        case idle
        case running
        case finished(exitCode: Int32?)
    }

    private(set) var command: MoleCommand?
    private(set) var owner: Page?
    private(set) var phase = Phase.idle
    private(set) var interaction = ScreenInteraction.none
    private(set) var summary: RunSummary?
    private(set) var isTyping = false
    private(set) var problem: String?
    private(set) var terminal: LocalProcessTerminalView?
    private(set) var interruptRequested = false
    /// Shows the raw terminal instead of the native controls.
    var prefersTerminal = false

    @ObservationIgnored private var answeredFrame: ScreenFrame?
    @ObservationIgnored private var onFinish: ((Int32?) -> Void)?
    @ObservationIgnored private let gate = ScanGate()

    var isRunning: Bool { phase == .running }

    // MARK: Lifecycle

    func start(
        _ command: MoleCommand, on page: Page, executable: URL, arguments: [String]? = nil,
        environment: [String: String], prefersTerminal: Bool = false, onFinish: ((Int32?) -> Void)? = nil
    ) {
        guard !isRunning else { return }
        reset()
        self.command = command
        self.owner = page
        self.prefersTerminal = prefersTerminal
        self.onFinish = onFinish

        let view = TerminalFactory.make()
        view.processDelegate = self
        view.setProcessOutputHandler { [weak self, gate] in
            guard gate.arm() else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(40))
                gate.disarm()
                self?.scan()
            }
        }
        terminal = view
        phase = .running
        view.startProcess(
            executable: executable.path, args: arguments ?? command.arguments,
            environment: environment.map { "\($0.key)=\($0.value)" },
            currentDirectory: environment["HOME"]
        )
    }

    /// Ctrl-C first, so Mole can restore state and write its log. A second request ends the process.
    func stop() {
        guard isRunning else { return }
        if interruptRequested {
            terminal?.terminate()
        } else {
            interruptRequested = true
            terminal?.send(txt: TerminalKey.interrupt)
        }
    }

    func terminateForQuit() {
        terminal?.terminate()
    }

    func dismiss() {
        guard !isRunning else { return }
        reset()
    }

    private func reset() {
        terminal?.processDelegate = nil
        terminal?.setProcessOutputHandler(nil)
        terminal = nil
        command = nil
        owner = nil
        phase = .idle
        interaction = .none
        summary = nil
        problem = nil
        isTyping = false
        interruptRequested = false
        answeredFrame = nil
        onFinish = nil
    }

    // MARK: Reading the screen

    private func readFrame() -> ScreenFrame? {
        guard let snapshot = terminal?.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)) else { return nil }
        return ScreenFrame(lines: snapshot.rows.map(\.text), cursorRow: snapshot.cursorRow - snapshot.capturedRange.lowerBound)
    }

    private func scan() {
        guard isRunning, !isTyping, let frame = readFrame() else { return }
        // An answered question stays on screen until Mole reacts. Do not offer it twice.
        if let answeredFrame {
            if answeredFrame == frame { return }
            self.answeredFrame = nil
        }
        let next = ScreenInterpreter.interpret(frame)
        if next != interaction { interaction = next }
    }

    private func currentMenu() -> SelectionMenu? {
        readFrame().flatMap(ScreenInterpreter.menu)
    }

    /// Polls the screen until `condition` accepts it. Mole redraws within milliseconds.
    private func waitForMenu(_ condition: (SelectionMenu) -> Bool) async -> SelectionMenu? {
        for _ in 0..<200 {
            if let menu = currentMenu(), condition(menu) { return menu }
            guard isRunning else { return nil }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return nil
    }

    // MARK: Answering

    func answer(_ choice: Prompt.Choice, to prompt: Prompt) {
        guard let frame = readFrame(), ScreenInterpreter.interpret(frame) == .prompt(prompt) else { return scan() }
        submit(choice.input, answering: frame)
    }

    /// The password goes straight to sudo's own prompt and is not kept anywhere.
    func submitPassword(_ password: String, to prompt: Prompt) {
        guard let frame = readFrame(), ScreenInterpreter.interpret(frame) == .prompt(prompt) else { return scan() }
        submit(password + TerminalKey.enter, answering: frame)
    }

    func toggle(_ row: SelectionMenu.Row, in menu: SelectionMenu) {
        type { [self] in
            guard var live = currentMenu(), live.rows == menu.rows else { return false }
            while live.cursor != row.id {
                let from = live.cursor
                terminal?.send(txt: row.id > from ? TerminalKey.down : TerminalKey.up)
                guard let moved = await waitForMenu({ $0.cursor != from }) else { return false }
                live = moved
            }
            guard live.rows.indices.contains(row.id), live.rows[row.id] == row else { return false }
            terminal?.send(txt: TerminalKey.space)
            return await waitForMenu {
                $0.rows.indices.contains(row.id) && $0.rows[row.id].label == row.label
                    && $0.rows[row.id].isSelected != row.isSelected && $0.selectedCount != live.selectedCount
            } != nil
        }
    }

    func perform(_ action: SelectionMenu.Action) {
        type { [self] in
            guard currentMenu() != nil else { return false }
            terminal?.send(txt: action.key)
            try? await Task.sleep(for: .milliseconds(250))
            return true
        }
    }

    func turnPage(forward: Bool, in menu: SelectionMenu) {
        type { [self] in
            if menu.supportsPageKeys {
                terminal?.send(txt: forward ? TerminalKey.pageForward : TerminalKey.pageBack)
                try? await Task.sleep(for: .milliseconds(250))
                return true
            }
            // The installer list scrolls one row at a time, past the edge of the visible rows.
            for _ in 0..<(menu.rows.count * 2 - 1) {
                guard let before = readFrame() else { return false }
                terminal?.send(txt: forward ? TerminalKey.down : TerminalKey.up)
                var changed = false
                for _ in 0..<20 where !changed {
                    try? await Task.sleep(for: .milliseconds(10))
                    changed = readFrame() != before
                }
                if !changed { break }
            }
            return true
        }
    }

    func confirm(_ menu: SelectionMenu) {
        guard let frame = readFrame(), let live = ScreenInterpreter.menu(in: frame), live == menu, live.canConfirm
        else { return scan() }
        submit(TerminalKey.enter, answering: frame)
    }

    func cancel(_ menu: SelectionMenu) {
        guard let frame = readFrame(), ScreenInterpreter.menu(in: frame) != nil else { return scan() }
        submit("q", answering: frame)
    }

    private func submit(_ input: String, answering frame: ScreenFrame) {
        answeredFrame = frame
        interaction = .none
        problem = nil
        terminal?.send(txt: input)
    }

    private func type(_ keys: @escaping () async -> Bool) {
        guard isRunning, !isTyping else { return }
        isTyping = true
        problem = nil
        Task {
            let succeeded = await keys()
            isTyping = false
            if !succeeded, isRunning {
                problem = "The list changed while selecting. Check the selection before you continue."
            }
            scan()
        }
    }

    // MARK: LocalProcessTerminalViewDelegate

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard source === terminal, isRunning else { return }
        let text = terminal?.terminalContentSnapshot(region: .all, buffer: .normal)?.rows.map(\.text) ?? []
        summary = RunSummary(lines: text)
        interaction = .none
        phase = .finished(exitCode: exitCode)
        onFinish?(exitCode)
        onFinish = nil
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        problem = "Could not start mo: \(error)"
        processTerminated(source: source, exitCode: nil)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

/// Coalesces output notifications from the parse thread into one screen scan per interval.
private final class ScanGate: Sendable {
    private let pending = Mutex(false)

    nonisolated init() {}

    nonisolated func arm() -> Bool {
        pending.withLock { value in
            if value { return false }
            value = true
            return true
        }
    }

    nonisolated func disarm() { pending.withLock { $0 = false } }
}
