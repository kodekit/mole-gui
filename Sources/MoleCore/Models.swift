import Foundation

/// Shapes of Mole's machine-readable output. Fields are optional wherever the CLI can omit
/// them or print `null`, so a newer or older `mo` degrades to a missing value, not an error.
public enum MoleJSON {
    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

// MARK: - mo status --json / --watch   (cmd/status/metrics.go, MetricsSnapshot)

public struct StatusSnapshot: Decodable, Sendable {
    public let host: String?
    public let uptime: String?
    public let procs: Int?
    public let hardware: Hardware?
    public let healthScore: Int?
    public let healthScoreMsg: String?
    public let cpu: CPU?
    public let gpu: [GPU]?
    public let memory: Memory?
    public let disks: [Disk]?
    public let trashSize: Int64?
    public let diskIo: DiskIO?
    public let network: [Network]?
    public let networkHistory: NetworkHistory?
    public let proxy: Proxy?
    public let batteries: [Battery]?
    public let thermal: Thermal?
    public let bluetooth: [Bluetooth]?
    public let topProcesses: [ProcessUsage]?
    public let zombieCount: Int?
    public let processAlerts: [ProcessAlert]?

    public struct Hardware: Decodable, Sendable {
        public let model, cpuModel, totalRam, diskSize, osVersion: String?
    }
    public struct CPU: Decodable, Sendable {
        public let usage: Double?
        public let perCore: [Double]?
        public let load1, load5, load15: Double?
        public let coreCount, logicalCpu: Int?
    }
    public struct GPU: Decodable, Sendable {
        public let name: String?
        public let usage: Double?
    }
    public struct Memory: Decodable, Sendable {
        public let used, total, available, swapUsed, swapTotal, cached: Int64?
        public let usedPercent: Double?
        public let pressure: String?
    }
    public struct Disk: Decodable, Sendable, Identifiable {
        public let mount: String
        public let used, total, purgeable: Int64?
        public let usedPercent: Double?
        public let fstype: String?
        public let external: Bool?
        public let smartStatus: String?
        public var id: String { mount }
    }
    public struct DiskIO: Decodable, Sendable {
        public let readRate, writeRate: Double?
    }
    public struct Network: Decodable, Sendable, Identifiable {
        public let name: String
        public let rxRateMbs, txRateMbs: Double?
        public let ip: String?
        public var id: String { name }
    }
    public struct NetworkHistory: Decodable, Sendable {
        public let rxHistory, txHistory: [Double]?
    }
    public struct Proxy: Decodable, Sendable {
        public let enabled: Bool?
        public let type, host: String?
    }
    public struct Battery: Decodable, Sendable {
        public let percent: Double?
        public let status, timeLeft, health: String?
        public let cycleCount, capacity: Int?
    }
    public struct Thermal: Decodable, Sendable {
        public let cpuTemp, gpuTemp, systemPower, adapterPower: Double?
        public let fanSpeed, fanCount: Int?
    }
    public struct Bluetooth: Decodable, Sendable {
        public let name: String?
        public let connected: Bool?
        public let battery: String?
    }
    public struct ProcessUsage: Decodable, Sendable, Identifiable {
        public let pid: Int
        public let name: String?
        public let cpu, memory: Double?
        public let memoryBytes: Int64?
        public var id: Int { pid }
    }
    public struct ProcessAlert: Decodable, Sendable {
        public let pid: Int?
        public let name: String?
        public let cpu: Double?
        public let status: String?
    }
}

// MARK: - mo analyze --json   (cmd/analyze/json.go)

public struct DiskReport: Decodable, Sendable {
    public let path: String
    public let overview: Bool
    public let scanStatus: String?
    public let entries: [Entry]
    public let largeFiles: [LargeFile]?
    public let totalSize: Int64
    public let totalFiles: Int64?

    public struct Entry: Decodable, Sendable, Identifiable, Hashable {
        public let name: String
        public let path: String
        public let size: Int64
        public let isDir: Bool
        public let insight: Bool?
        public let cleanable: Bool?
        public let scanStatus: String?
        public var id: String { path }

        /// Mole's own convention: "+" for a partial measurement, "unknown" for none.
        public var sizeLabel: String {
            switch scanStatus {
            case "unavailable": "unknown"
            case "partial": ByteFormat.string(size) + "+"
            default: ByteFormat.string(size)
            }
        }
    }
    public struct LargeFile: Decodable, Sendable, Identifiable, Hashable {
        public let name: String
        public let path: String
        public let size: Int64
        public var id: String { path }
    }
}

// MARK: - mo uninstall --list   (bin/uninstall.sh, uninstall_list_apps)

public struct InstalledApp: Decodable, Sendable, Identifiable, Hashable {
    public let name: String
    public let bundleId: String?
    public let source: String?
    public let uninstallName: String?
    public let path: String
    public let size: String?
    public var id: String { path }

    public var sizeBytes: Int64 { size.flatMap(ByteFormat.bytes) ?? 0 }
}

// MARK: - mo history --json   (lib/core/history.sh)

public struct HistoryReport: Decodable, Sendable {
    public let logs: Logs?
    public let sessions: [Session]
    public let deletions: [Deletion]

    public struct Logs: Decodable, Sendable {
        public let operations, deletions: String?
    }
    public struct Actions: Decodable, Sendable, Hashable {
        public let removed, trashed, skipped, failed, rebuilt, other: Int?
    }
    public struct Session: Decodable, Sendable, Hashable {
        public let command: String
        public let startedAt: String
        public let endedAt: String?
        public let items: Int?
        public let size: String?
        public let failedTasks: Int?
        public let actions: Actions?

        public var isPreview: Bool { command.hasSuffix("-dry-run") }
        public var baseCommand: String { isPreview ? String(command.dropLast("-dry-run".count)) : command }
        public var ended: Bool { !(endedAt ?? "").isEmpty }
        /// Mole marks the end of these commands. Others, such as `installer`, only log what they removed.
        private static let commandsLoggingTheirEnd: Set = ["clean", "purge", "optimize", "uninstall", "slim"]
        public var wasInterrupted: Bool { !ended && Self.commandsLoggingTheirEnd.contains(baseCommand) }
        public var failures: Int { (actions?.failed ?? 0) + (failedTasks ?? 0) }

        /// "4.50GB (97 items)", the counts Mole logged for the run.
        public var resultLabel: String {
            guard !wasInterrupted else { return "Did not finish" }
            let count = items ?? 0
            let size = size ?? ""
            let hasSize = !size.isEmpty && ByteFormat.bytes(size) != 0
            if count == 0 {
                if hasSize { return size }
                let changes = (actions?.removed ?? 0) + (actions?.trashed ?? 0) + (actions?.rebuilt ?? 0)
                return changes == 0 ? "Completed" : "\(changes) change\(changes == 1 ? "" : "s")"
            }
            let itemLabel = "\(count) item\(count == 1 ? "" : "s")"
            return hasSize ? "\(size) (\(itemLabel))" : itemLabel
        }
    }
    public struct Deletion: Decodable, Sendable, Hashable {
        public let timestamp, mode, status, path: String
        public let sizeKb: Int64?
    }
}
