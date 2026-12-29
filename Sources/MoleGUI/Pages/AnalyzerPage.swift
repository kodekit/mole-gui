import AppKit
import MoleCore
import SwiftUI

/// Browses `mo analyze --json`. Moving items to the Trash is left to Mole's own explorer,
/// which applies its protection rules and logs the change.
struct AnalyzerPage: View {
    @Environment(AppModel.self) private var model
    @State private var error: String?
    @State private var isLoading = false
    @State private var refresh = 0

    private static let overviewKey = ""

    private struct Request: Equatable { let path: String?; let refresh: Int }

    private var report: DiskReport? { model.diskReports[model.analyzerPath ?? Self.overviewKey] }

    var body: some View {
        PageLayout(page: .analyzer, subtitle: model.analyzerPath ?? "Where the space on this Mac goes.", scrolls: false) {
            Button("Choose Folder…", systemImage: "folder.badge.plus", action: chooseFolder)
            Button("Open Explorer", systemImage: "terminal") {
                model.run(.analyzeInteractive(path: model.analyzerPath), on: .analyzer, prefersTerminal: true)
            }
            .buttonStyle(.borderedProminent).disabled(model.isBusy)
            .help("Mole's keyboard explorer: select with Space, move to Trash with Delete")
            .accessibilityIdentifier("analyzer.explorer")
        } content: {
            BusyNotice(page: .analyzer)
            navigation
            if let error { Notice(text: "Could not analyze this folder", detail: error, style: .warning) }
            if report?.scanStatus == "partial" {
                Notice(text: "Some folders could not be read. Sizes ending in + are minimums. Full Disk Access in Settings lets Mole read more.")
            }
            HStack(alignment: .top, spacing: 16) {
                entries
                if let files = report?.largeFiles, !files.isEmpty { largeFiles(files) }
            }
            .frame(maxHeight: .infinity)
        }
        .task(id: Request(path: model.analyzerPath, refresh: refresh)) { await load() }
    }

    private var navigation: some View {
        HStack(spacing: 10) {
            Button("Overview", systemImage: "house") { model.analyzerPath = nil }.disabled(model.analyzerPath == nil)
                .accessibilityIdentifier("analyzer.overview")
            Button("Up", systemImage: "chevron.up") {
                model.analyzerPath = model.analyzerPath.map { ($0 as NSString).deletingLastPathComponent }
            }
            .disabled(model.analyzerPath == nil || model.analyzerPath == "/")
            Button("Volumes", systemImage: "externaldrive") { model.analyzerPath = "/Volumes" }
            Spacer()
            if isLoading { ProgressView().controlSize(.small); Text("Measuring…").foregroundStyle(.secondary) }
            if let report { Text("Total \(ByteFormat.string(report.totalSize))").fontWeight(.semibold).accessibilityIdentifier("analyzer.total") }
            Button("Refresh", systemImage: "arrow.clockwise") {
                model.diskReports[model.analyzerPath ?? Self.overviewKey] = nil
                refresh += 1
            }
            .labelStyle(.iconOnly)
        }
    }

    private var entries: some View {
        let entries = (report?.entries ?? []).sorted { $0.size > $1.size }
        let largest = max(entries.first?.size ?? 1, 1)
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(entries) { entry in
                    EntryRow(entry: entry, fraction: Double(entry.size) / Double(largest)) { model.analyzerPath = entry.path }
                    Divider()
                }
            }
            if entries.isEmpty, !isLoading { Text("This folder is empty").foregroundStyle(.secondary).padding(30) }
        }
        .background(Color.panel, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }

    private func largeFiles(_ files: [DiskReport.LargeFile]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Largest files").font(.headline)
                ForEach(files) { file in
                    HStack {
                        Text(file.name).lineLimit(1).truncationMode(.middle).help(file.path)
                        Spacer()
                        Text(ByteFormat.string(file.size)).foregroundStyle(.secondary).monospacedDigit()
                        Button("Show in Finder", systemImage: "magnifyingglass") { model.reveal(file.path) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 320)
        .background(Color.panel, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }

    private func load() async {
        error = nil
        let path = model.analyzerPath
        guard model.diskReports[path ?? Self.overviewKey] == nil else { isLoading = false; return }
        isLoading = true
        do {
            model.diskReports[path ?? Self.overviewKey] = try await model.json(DiskReport.self, .analyzeJSON(path: path))
        } catch {
            // Moving to another folder cancels this scan; the next task owns the indicator.
            if Task.isCancelled { return }
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { model.analyzerPath = url.path }
    }
}

private struct EntryRow: View {
    @Environment(AppModel.self) private var model
    let entry: DiskReport.Entry
    let fraction: Double
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: entry.isDir ? "folder.fill" : "doc").foregroundStyle(entry.isDir ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 20)
                    Text(entry.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if entry.cleanable == true {
                        Text("Cleanable").font(.caption).padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: .capsule)
                    }
                    Meter(fraction: fraction * 0.89).frame(width: 140)
                    Text(entry.sizeLabel).monospacedDigit().frame(width: 90, alignment: .trailing)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).opacity(entry.isDir ? 1 : 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(!entry.isDir)
            .accessibilityLabel("\(entry.name), \(entry.sizeLabel)")
            .accessibilityIdentifier("entry.\(entry.name)")
            Button("Show in Finder", systemImage: "magnifyingglass") { model.reveal(entry.path) }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}
