import MoleCore
import SwiftUI

struct UninstallPage: View {
    private enum SortOrder: String, CaseIterable { case name = "Name", size = "Size" }

    @Environment(AppModel.self) private var model
    @State private var selection = Set<InstalledApp.ID>()
    @State private var search = ""
    @State private var sortOrder = SortOrder.name
    @State private var data = MoleCommand.PersonalData.standard
    @State private var permanent = false
    @State private var isLoading = false
    @State private var error: String?

    private var apps: [InstalledApp] { model.installedApps }
    private var visible: [InstalledApp] {
        let matches = search.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(search) || ($0.bundleId ?? "").localizedCaseInsensitiveContains(search)
        }
        return matches.sorted {
            if sortOrder == .size, $0.sizeBytes != $1.sizeBytes { return $0.sizeBytes > $1.sizeBytes }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func command(dryRun: Bool) -> MoleCommand {
        let paths = apps.map(\.path).filter(selection.contains)
        return .uninstall(paths: paths, dryRun: dryRun, permanent: permanent, data: data)
    }

    var body: some View {
        PageLayout(page: .uninstall, subtitle: "Removes apps together with their support files. You review every path first.", scrolls: false) {
            Button("Preview", systemImage: "eye") { model.run(command(dryRun: true), on: .uninstall) }
                .disabled(selection.isEmpty || model.isBusy)
                .accessibilityIdentifier("uninstall.preview")
            Button("Review & Uninstall…", systemImage: "trash") { model.run(command(dryRun: false), on: .uninstall) }
                .buttonStyle(.borderedProminent).disabled(selection.isEmpty || model.isBusy)
                .accessibilityIdentifier("uninstall.run")
        } content: {
            BusyNotice(page: .uninstall)
            controls
            if let error { Notice(text: "Could not list apps", detail: error, style: .warning) }
            list
            if !selection.isEmpty {
                CommandBar(command: command(dryRun: false), note: permanent ? "Files are deleted immediately." : "Files go to the Trash.")
            }
        }
        // Reloads when an uninstall has finished as well as on first display.
        .task(id: model.session.phase == .idle) {
            if model.session.phase == .idle || model.session.owner != .uninstall { await load() }
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            TextField("Search apps", text: $search).textFieldStyle(.roundedBorder).frame(width: 220)
                .accessibilityIdentifier("uninstall.search")
            Picker("Sort", selection: $sortOrder) { ForEach(SortOrder.allCases, id: \.self) { Text($0.rawValue) } }.fixedSize()
            Picker("Personal data", selection: $data) {
                Text("Mole's default").tag(MoleCommand.PersonalData.standard)
                Text("Keep all").tag(MoleCommand.PersonalData.keep)
                Text("Include all").tag(MoleCommand.PersonalData.include)
            }
            .fixedSize()
            Toggle("Skip Trash", isOn: $permanent).help("Deletes files immediately instead of moving them to the Trash")
            Spacer()
            if isLoading { ProgressView().controlSize(.small) }
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await load() } }.labelStyle(.iconOnly).disabled(isLoading)
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(visible) { app in
                    AppRow(app: app, isSelected: selection.contains(app.id)) {
                        if selection.remove(app.id) == nil { selection.insert(app.id) }
                    }
                    Divider()
                }
            }
            if apps.isEmpty {
                Text(isLoading ? "Reading installed apps…" : "No apps found").foregroundStyle(.secondary).padding(30)
            }
        }
        .background(Color.panel, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        // Listing takes Mole a while; apps that were just removed disappear right away.
        model.installedApps.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        selection.formIntersection(apps.map(\.id))
        do {
            model.installedApps = try await model.json([InstalledApp].self, .listApps)
            selection.formIntersection(apps.map(\.id))
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct AppRow: View {
    let app: InstalledApp
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                AppIcon(path: app.path).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                    Text(app.bundleId ?? app.path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if app.source == "Homebrew" {
                    Text("Homebrew").font(.caption).padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: .capsule)
                }
                Text(app.size ?? "").monospacedDigit().foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 6).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.name)
        .accessibilityValue(isSelected ? "selected" : "not selected")
        .accessibilityIdentifier("app.\(app.name)")
    }
}
