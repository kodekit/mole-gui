import Foundation
import Synchronization

public struct CommandOutput: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public var errorText: String {
        String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum CLIError: LocalizedError, Equatable {
    case launchFailed(String)
    case failed(command: String, exitCode: Int32, message: String)
    case unreadableOutput(command: String)

    public var errorDescription: String? {
        switch self {
        case .launchFailed(let reason): "Could not start the command: \(reason)"
        case .failed(let command, let code, let message):
            message.isEmpty ? "\(command) exited with status \(code)." : message
        case .unreadableOutput(let command): "\(command) returned output this version of the app cannot read."
        }
    }
}

/// Runs read-only, non-interactive commands. Anything that can ask a question runs in a
/// pseudo-terminal instead (see `SessionController` in the app target).
public struct CLIRunner: Sendable {
    public init() {}

    /// Ends every command still running. Called when the app quits, so none outlives it.
    public static func terminateAll() { ChildProcess.terminateAll() }

    public func run(
        _ executable: URL, _ arguments: [String], environment: [String: String], timeout: Duration? = nil
    ) async throws -> CommandOutput {
        let child = ChildProcess(executable: executable, arguments: arguments, environment: environment)
        let watchdog = timeout.map { limit in
            Task {
                try await Task.sleep(for: limit)
                child.terminate()
            }
        }
        defer { watchdog?.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try child.runToEnd() })
                }
            }
        } onCancel: {
            child.terminate()
        }
    }

    /// Runs a `mo` command and decodes its JSON output.
    public func json<Value: Decodable & Sendable>(
        _ type: Value.Type, _ command: MoleCommand, executable: URL, environment: [String: String]
    ) async throws -> Value {
        let output = try await run(executable, command.arguments, environment: environment)
        try Task.checkCancellation()
        guard output.exitCode == 0 else {
            throw CLIError.failed(command: command.displayString, exitCode: output.exitCode, message: output.errorText)
        }
        guard let value = try? MoleJSON.decoder.decode(type, from: output.stdout) else {
            throw CLIError.unreadableOutput(command: command.displayString)
        }
        return value
    }

    /// Streams stdout line by line until the process ends or the consumer stops.
    public func lines(
        _ executable: URL, _ arguments: [String], environment: [String: String]
    ) -> AsyncThrowingStream<Data, Error> {
        let child = ChildProcess(executable: executable, arguments: arguments, environment: environment)
        return AsyncThrowingStream(bufferingPolicy: .bufferingNewest(4)) { continuation in
            continuation.onTermination = { _ in child.terminate() }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let output = try child.runStreaming { continuation.yield($0) }
                    if output.exitCode != 0 {
                        throw CLIError.failed(command: "mo", exitCode: output.exitCode, message: output.errorText)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

/// Owns one `Process`. Termination can race the launch, so both go through the lock:
/// `Process.terminate()` raises an Objective-C exception before the process has started.
private final class ChildProcess: @unchecked Sendable {
    private let process = Process()
    private let stdout = Pipe()
    private let stderr = Pipe()
    private let lock = NSLock()
    private var launched = false
    private var cancelled = false

    private static let running = Mutex<[ObjectIdentifier: ChildProcess]>([:])

    static func terminateAll() {
        running.withLock { Array($0.values) }.forEach { $0.terminate() }
    }

    init(executable: URL, arguments: [String], environment: [String: String]) {
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: environment["HOME"] ?? "/")
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = stderr
    }

    func terminate() {
        lock.withLock {
            cancelled = true
            guard launched, process.isRunning else { return }
            process.terminate()
        }
        // Interactive shells ignore SIGTERM.
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [self] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    func runToEnd() throws -> CommandOutput {
        try launch()
        let errors = drainErrors()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        return finish(stdout: data, errors: errors)
    }

    func runStreaming(_ onLine: (Data) -> Void) throws -> CommandOutput {
        try launch()
        let errors = drainErrors()
        var pending = Data()
        while true {
            let chunk = stdout.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<newline]
                if !line.isEmpty { onLine(Data(line)) }
                pending = Data(pending[pending.index(after: newline)...])
            }
        }
        return finish(stdout: Data(), errors: errors)
    }

    private func launch() throws {
        try lock.withLock {
            if cancelled { throw CancellationError() }
            do { try process.run() } catch { throw CLIError.launchFailed(error.localizedDescription) }
            launched = true
        }
        Self.running.withLock { $0[ObjectIdentifier(self)] = self }
    }

    /// stderr is read on its own queue: a full pipe there would block the child forever.
    private func drainErrors() -> ErrorDrain {
        let drain = ErrorDrain()
        let handle = stderr.fileHandleForReading
        DispatchQueue.global(qos: .utility).async(group: drain.group) {
            drain.data = handle.readDataToEndOfFile()
        }
        return drain
    }

    private func finish(stdout: Data, errors: ErrorDrain) -> CommandOutput {
        errors.group.wait()
        process.waitUntilExit()
        Self.running.withLock { $0[ObjectIdentifier(self)] = nil }
        return CommandOutput(exitCode: process.terminationStatus, stdout: stdout, stderr: errors.data)
    }

    /// `data` is written once inside `group` and read only after `group.wait()`.
    private final class ErrorDrain: @unchecked Sendable {
        let group = DispatchGroup()
        var data = Data()
    }
}
