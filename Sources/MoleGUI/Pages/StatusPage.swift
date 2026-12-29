import MoleCore
import SwiftUI

/// Live metrics from `mo status --watch`. The collector runs only while this page is visible.
struct StatusPage: View {
    @Environment(AppModel.self) private var model
    @State private var snapshot: StatusSnapshot?
    @State private var error: String?
    @State private var attempt = 0

    private let columns = [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)]

    var body: some View {
        PageLayout(page: .status, subtitle: subtitle) {
            if let snapshot { health(snapshot) }
        } content: {
            if let error {
                HStack {
                    Notice(text: "Live status stopped", detail: error, style: .warning)
                    Button("Retry") { attempt += 1 }
                }
            }
            if let snapshot {
                ForEach(Array((snapshot.processAlerts ?? []).filter { $0.status == "active" }.enumerated()), id: \.offset) { _, alert in
                    Notice(text: "\(alert.name ?? "A process") has used \(Self.percent(alert.cpu)) CPU for a while", style: .warning)
                }
                LazyVGrid(columns: columns, spacing: 16) {
                    cpu(snapshot)
                    memory(snapshot)
                    disk(snapshot)
                    power(snapshot)
                    network(snapshot)
                    processes(snapshot)
                }
            } else if error == nil {
                ProgressView("Collecting metrics…").frame(maxWidth: .infinity, minHeight: 300)
            }
            CommandBar(command: .statusStream(seconds: 2))
        }
        .task(id: attempt) { await watch() }
    }

    private var subtitle: String {
        guard let snapshot else { return "Live hardware and process metrics." }
        let hardware = snapshot.hardware
        return [hardware?.model, hardware?.cpuModel, hardware?.totalRam, hardware?.osVersion, snapshot.uptime.map { "up \($0)" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func watch() async {
        error = nil
        guard let stream = model.statusStream() else { return }
        do {
            for try await line in stream {
                if let next = try? MoleJSON.decoder.decode(StatusSnapshot.self, from: line) { snapshot = next }
            }
            if !Task.isCancelled { error = "mo status ended." }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    // MARK: Cards

    private func health(_ snapshot: StatusSnapshot) -> some View {
        HStack(spacing: 10) {
            Text("\(snapshot.healthScore ?? 0)").font(.title.bold()).foregroundStyle(.tint)
                .accessibilityIdentifier("status.health")
            VStack(alignment: .leading) {
                Text("Health").font(.caption).foregroundStyle(.secondary)
                Text(snapshot.healthScoreMsg ?? "").font(.callout).lineLimit(1)
            }
        }
    }

    private func cpu(_ snapshot: StatusSnapshot) -> some View {
        MetricCard("CPU", "cpu") {
            meter("Total", snapshot.cpu?.usage, Self.percent(snapshot.cpu?.usage))
            let cores = snapshot.cpu?.perCore ?? []
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(cores.enumerated()), id: \.offset) { _, usage in
                    GeometryReader { geometry in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2).fill(Color.mole.opacity(0.75))
                                .frame(height: max(2, geometry.size.height * min(max(usage, 0), 100) / 100))
                        }
                    }
                }
            }
            .frame(height: 40).accessibilityLabel("\(cores.count) cores")
            row("Load", [snapshot.cpu?.load1, snapshot.cpu?.load5, snapshot.cpu?.load15]
                .map { $0.map { String(format: "%.2f", $0) } ?? "–" }.joined(separator: " / "))
            if let temperature = snapshot.thermal?.cpuTemp, temperature > 0 { row("Temperature", String(format: "%.0f °C", temperature)) }
            ForEach(Array((snapshot.gpu ?? []).enumerated()), id: \.offset) { _, gpu in
                // Mole reports a negative value when macOS exposes no GPU counter.
                row(gpu.name ?? "GPU", (gpu.usage ?? -1) >= 0 ? Self.percent(gpu.usage) : "–")
            }
        }
    }

    private func memory(_ snapshot: StatusSnapshot) -> some View {
        let memory = snapshot.memory
        return MetricCard("Memory", "memorychip") {
            meter("Used", memory?.usedPercent, Self.percent(memory?.usedPercent))
            row("In use", "\(Self.binary(memory?.used)) of \(Self.binary(memory?.total))")
            row("Available", Self.binary(memory?.available))
            row("Cached", Self.binary(memory?.cached))
            row("Swap", "\(Self.binary(memory?.swapUsed)) of \(Self.binary(memory?.swapTotal))")
            if let pressure = memory?.pressure, !pressure.isEmpty { row("Pressure", pressure.capitalized) }
        }
    }

    private func disk(_ snapshot: StatusSnapshot) -> some View {
        MetricCard("Disk", "internaldrive") {
            ForEach(snapshot.disks ?? []) { disk in
                let free = (disk.total ?? 0) - (disk.used ?? 0)
                meter(disk.external == true ? disk.mount : "Internal", disk.usedPercent, "\(ByteFormat.string(free)) free")
            }
            row("Read / write", String(format: "%.1f / %.1f MB/s", snapshot.diskIo?.readRate ?? 0, snapshot.diskIo?.writeRate ?? 0))
            row("Trash", ByteFormat.string(snapshot.trashSize ?? 0))
            if let smart = snapshot.disks?.first?.smartStatus, !smart.isEmpty { row("SMART", smart.capitalized) }
        }
    }

    private func power(_ snapshot: StatusSnapshot) -> some View {
        MetricCard("Power", "bolt") {
            if let battery = snapshot.batteries?.first {
                meter("Battery", battery.percent, Self.percent(battery.percent), warnsWhenHigh: false)
                row("Status", [battery.status, battery.timeLeft].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ").capitalized)
                row("Health", [battery.health, battery.capacity.flatMap { $0 > 0 ? "\($0)%" : nil }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                row("Cycles", "\(battery.cycleCount ?? 0)")
            } else {
                Text("No battery").foregroundStyle(.secondary)
            }
            if let watts = snapshot.thermal?.systemPower, watts > 0 { row("System power", String(format: "%.0f W", watts)) }
            if let fans = snapshot.thermal?.fanCount, fans > 0 { row("Fans", "\(snapshot.thermal?.fanSpeed ?? 0) rpm") }
            ForEach(Array((snapshot.bluetooth ?? []).filter { $0.connected == true }.enumerated()), id: \.offset) { _, device in
                row(device.name ?? "Bluetooth device", device.battery ?? "Connected")
            }
        }
    }

    private func network(_ snapshot: StatusSnapshot) -> some View {
        MetricCard("Network", "network") {
            Sparkline(values: snapshot.networkHistory?.rxHistory ?? [], color: .mole)
            Sparkline(values: snapshot.networkHistory?.txHistory ?? [], color: .blue)
            ForEach((snapshot.network ?? []).prefix(3)) { interface in
                row("\(interface.name) \(interface.ip ?? "")", String(format: "↓ %.2f  ↑ %.2f MB/s", interface.rxRateMbs ?? 0, interface.txRateMbs ?? 0))
            }
            if snapshot.proxy?.enabled == true { row("Proxy", "\(snapshot.proxy?.type ?? "") \(snapshot.proxy?.host ?? "")") }
        }
    }

    private func processes(_ snapshot: StatusSnapshot) -> some View {
        MetricCard("Processes", "list.bullet.rectangle") {
            ForEach((snapshot.topProcesses ?? []).prefix(6)) { process in
                HStack {
                    Text(process.name ?? "\(process.pid)").lineLimit(1)
                    Spacer()
                    Text(Self.percent(process.cpu)).monospacedDigit().frame(width: 70, alignment: .trailing)
                    Text(process.memoryBytes.map { Self.binary($0) } ?? Self.percent(process.memory))
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
                }
            }
            if let zombies = snapshot.zombieCount, zombies > 0 { row("Zombies", "\(zombies)") }
        }
    }

    // MARK: Pieces

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text(value).monospacedDigit().lineLimit(1)
        }
    }

    private func meter(_ label: String, _ percent: Double?, _ value: String, warnsWhenHigh: Bool = true) -> some View {
        VStack(spacing: 5) {
            row(label, value)
            Meter(fraction: min((percent ?? 0) / 100, warnsWhenHigh ? 1 : 0.9))
        }
    }

    static func percent(_ value: Double?) -> String { value.map { String(format: "%.1f%%", $0) } ?? "–" }

    /// Memory is counted in powers of two, as Mole and Activity Monitor do.
    static func binary(_ bytes: Int64?) -> String {
        bytes.map { Int64($0).formatted(.byteCount(style: .memory)) } ?? "–"
    }
}

private struct MetricCard<Content: View>: View {
    let title: String
    let symbol: String
    let content: Content

    init(_ title: String, _ symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.headline)
            content
        }
        .panel()
    }
}

private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let peak = max(values.max() ?? 0, 0.01)
            var path = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(
                    x: size.width * Double(index) / Double(values.count - 1),
                    y: (size.height - 1) * (1 - value / peak) + 0.5
                )
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(color), lineWidth: 1.5)
        }
        .frame(height: 26).accessibilityHidden(true)
    }
}
