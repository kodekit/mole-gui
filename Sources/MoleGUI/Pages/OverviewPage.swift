import MoleCore
import SwiftUI

struct OverviewPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLayout(page: .overview) {
            Button { Task { await model.runScan() } } label: {
                Label(model.isScanning ? "Scanning…" : "Run Scan", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent).disabled(model.isBusy)
            .help("Previews cleanup and project artifacts. Nothing is removed.")
            .accessibilityIdentifier("overview.scan")
        } content: {
            connection
            BusyNotice(page: .overview)
            if let error = model.scanError { Notice(text: "The scan did not finish", detail: error, style: .warning) }
            DiskCard(status: model.status, report: model.diskOverview)
            cards
            quickActions
            RecentActivity(sessions: Array((model.history?.sessions ?? []).prefix(5)))
            CommandBar(command: .clean(dryRun: true), note: "Preview only. Review the list before cleaning.")
        }
    }

    private var connection: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
            Text("Mole CLI connected · v\(model.installation?.version ?? "")").accessibilityIdentifier("cli.version")
            if let update = model.updateAvailable {
                Button("Update to \(update.description)") { model.page = .settings }.buttonStyle(.link)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.top, -14)
    }

    private var cards: some View {
        HStack(spacing: 16) {
            Card(title: "Health", symbol: "checkmark.circle", value: model.status?.healthScore.map { "\($0)" },
                 detail: model.status?.healthScoreMsg) { model.page = .status }
            Card(title: "Caches & logs", symbol: "square.3.layers.3d", value: model.cleanPreview.map { $0.potentialSpace ?? "0B" },
                 detail: model.cleanPreview?.createdAt.map { "Preview from \($0)" } ?? "Run a scan to measure") { model.page = .clean }
            Card(title: "Project artifacts", symbol: "folder", value: model.purgeEstimate?.size,
                 detail: model.purgeEstimate.map { "\($0.items) item\($0.items == 1 ? "" : "s")" } ?? "Run a scan to measure") { model.page = .purge }
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick actions").font(.title3.bold())
            HStack(spacing: 14) {
                quickAction("Clean Mac", .clean)
                quickAction("Uninstall Apps", .uninstall)
                quickAction("Analyze Disk", .analyzer)
                quickAction("Optimize", .optimize)
            }
        }
    }

    private func quickAction(_ title: String, _ page: Page) -> some View {
        Button { model.page = page } label: {
            Label(title, systemImage: page.symbol).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .controlSize(.large)
    }
}

private struct Card: View {
    let title: String
    let symbol: String
    let value: String?
    let detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title).foregroundStyle(.tint).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(value ?? "–").font(.title2.bold())
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .panel().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Capacity from `mo status`, breakdown from `mo analyze`.
private struct DiskCard: View {
    let status: StatusSnapshot?
    let report: DiskReport?

    private static let colors: [Color] = [.mole, .blue, .purple, .teal]

    var body: some View {
        let disk = status?.disks?.first { $0.external != true }
        Panel {
            if let disk, let used = disk.used, let total = disk.total, total > 0 {
                HStack(spacing: 16) {
                    Image(systemName: "internaldrive").font(.system(size: 36)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.volumeName).font(.title2.bold())
                        Text("\(ByteFormat.string(total)) capacity").foregroundStyle(.secondary)
                    }
                    Spacer()
                    figure(ByteFormat.string(used), "Used")
                    Divider().frame(height: 36)
                    figure(ByteFormat.string(total - used), "Available")
                }
                breakdown(used: used, total: total)
            } else {
                HStack { ProgressView().controlSize(.small); Text("Reading disk…").foregroundStyle(.secondary) }
            }
        }
    }

    private static let volumeName = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Startup Disk"

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.bold())
            Text(label).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
    }

    private struct Segment: Identifiable {
        let name: String
        let size: Int64
        let color: Color
        var id: String { name }
    }

    /// Mole's insights sit inside Home or Library, so only its top-level places are stacked.
    private func segments(used: Int64) -> [Segment] {
        let places = (report?.entries ?? []).filter { $0.insight != true && $0.size > 0 }.prefix(Self.colors.count)
        var result = zip(places, Self.colors).map { Segment(name: $0.name, size: $0.size, color: $1) }
        let rest = used - result.reduce(0) { $0 + $1.size }
        if rest > 0 { result.append(Segment(name: result.isEmpty ? "Used" : "System & other", size: rest, color: .gray)) }
        return result
    }

    @ViewBuilder private func breakdown(used: Int64, total: Int64) -> some View {
        let segments = segments(used: used)
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(segments) { segment in
                    segment.color.frame(width: geometry.size.width * Double(segment.size) / Double(max(total, segments.reduce(0) { $0 + $1.size })))
                }
                Color.gray.opacity(0.2)
            }
        }
        .frame(height: 18).clipShape(.capsule).accessibilityHidden(true)
        HStack(spacing: 18) {
            ForEach(segments) { segment in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(segment.color).frame(width: 12, height: 12)
                    Text(segment.name)
                    Text(ByteFormat.string(segment.size)).foregroundStyle(.secondary)
                }
                .font(.callout).lineLimit(1)
            }
            if report == nil {
                ProgressView().controlSize(.mini)
                Text("Measuring folders…").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecentActivity: View {
    let sessions: [HistoryReport.Session]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent activity").font(.title3.bold())
            Panel {
                if sessions.isEmpty {
                    Text("Nothing yet. Commands you run here or in a terminal appear in this list.").foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 9) {
                        GridRow { Text("Action"); Text("Date & time"); Text("Result") }
                            .font(.callout).foregroundStyle(.secondary)
                        ForEach(Array(sessions.enumerated()), id: \.offset) { _, session in
                            Divider()
                            GridRow {
                                Label(session.title, systemImage: session.symbol).frame(maxWidth: .infinity, alignment: .leading)
                                Text(session.startedAt).monospacedDigit()
                                SessionResult(session: session).frame(minWidth: 200, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct SessionResult: View {
    let session: HistoryReport.Session

    var body: some View {
        let healthy = session.ended && session.failures == 0
        HStack(spacing: 6) {
            Image(systemName: healthy ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(healthy ? Color.mole : .orange)
            Text(session.failures > 0 ? "\(session.resultLabel), \(session.failures) failed" : session.resultLabel)
        }
    }
}

extension HistoryReport.Session {
    var title: String {
        let name = switch baseCommand {
        case "clean": "Cache cleanup"
        case "purge": "Project purge"
        case "installer": "Installer cleanup"
        case "optimize": "Optimize"
        case "uninstall": "Uninstall"
        case "analyze": "Disk explorer"
        case "slim": "Slim apps"
        default: baseCommand.capitalized
        }
        return isPreview ? "\(name) preview" : name
    }

    var symbol: String {
        switch baseCommand {
        case "clean": Page.clean.symbol
        case "purge": Page.purge.symbol
        case "installer": Page.installers.symbol
        case "optimize": Page.optimize.symbol
        case "uninstall": Page.uninstall.symbol
        case "analyze": Page.analyzer.symbol
        case "slim": Page.slim.symbol
        default: Page.terminal.symbol
        }
    }
}
