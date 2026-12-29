import MoleCore
import SwiftUI

struct CleanPage: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsClean = false
    @State private var externalVolume: String?
    @State private var volumes: [String] = []

    var body: some View {
        PageLayout(page: .clean, subtitle: "Caches, logs, temporary files and leftovers of apps that are already gone.") {
            Button("Preview", systemImage: "eye") { model.run(.clean(dryRun: true, externalVolume: externalVolume), on: .clean) }
                .accessibilityIdentifier("clean.preview")
            Button("Clean Now", systemImage: "trash") { confirmsClean = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("clean.run")
        } content: {
            BusyNotice(page: .clean)
            options
            preview
            CommandBar(
                command: .clean(dryRun: false, externalVolume: externalVolume),
                note: "Mole deletes caches permanently. Preview first to see every path."
            )
        }
        .disabled(model.isScanning)
        .onAppear {
            volumes = Self.externalVolumes()
            model.loadCleanPreview()
        }
        .confirmationDialog(externalVolume.map { "Clean \($0)?" } ?? "Clean this Mac?", isPresented: $confirmsClean) {
            Button("Clean Now", role: .destructive) {
                model.run(.clean(dryRun: false, externalVolume: externalVolume), on: .clean)
            }
        } message: {
            Text(externalVolume == nil
                ? "Mole removes caches, logs and leftovers permanently and empties the Trash. Protected items are kept."
                : "Mole removes macOS metadata files from this volume permanently.")
        }
    }

    private var options: some View {
        Panel {
            HStack {
                Picker("Target", selection: $externalVolume) {
                    Text("This Mac").tag(String?.none)
                    ForEach(volumes, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .fixedSize()
                Spacer()
                Button("Protected Caches…", systemImage: "shield") { model.run(.cleanWhitelist, on: .clean) }
                    .accessibilityIdentifier("clean.whitelist")
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let preview = model.cleanPreview, !preview.sections.isEmpty {
            Panel("Last preview\(preview.createdAt.map { " · \($0)" } ?? "")") {
                HStack {
                    Text(preview.potentialSpace ?? "0B").font(.title2.bold())
                    Text("in \(preview.itemCount ?? 0) items can be removed").foregroundStyle(.secondary)
                }
                ForEach(preview.sections) { section in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in PreviewRow(item: item) }
                        }
                        .padding(.leading, 8)
                    } label: {
                        HStack {
                            Text(section.name)
                            Spacer()
                            Text("\(section.items.count) path\(section.items.count == 1 ? "" : "s")").foregroundStyle(.secondary)
                            Text(ByteFormat.string(section.totalBytes)).monospacedDigit().frame(width: 90, alignment: .trailing)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        } else {
            Panel { Text("No preview yet. Press Preview to list what Mole would remove.").foregroundStyle(.secondary) }
        }
    }

    /// Volumes macOS lists as browsable, other than the startup disk.
    private static func externalVolumes() -> [String] {
        (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? [])
            .map(\.path).filter { $0.hasPrefix("/Volumes/") }
    }
}

private struct PreviewRow: View {
    @Environment(AppModel.self) private var model
    let item: CleanPreview.Item

    var body: some View {
        HStack {
            Text(item.path).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(item.path)
            Spacer()
            if let note = item.note { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Text(item.size).font(.callout).monospacedDigit().frame(width: 90, alignment: .trailing)
            Button("Show in Finder", systemImage: "magnifyingglass") { model.reveal(item.path) }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        .padding(.vertical, 3)
    }
}
