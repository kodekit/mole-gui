import MoleCore
import SwiftUI

struct OptimizePage: View {
    @Environment(AppModel.self) private var model

    /// What Mole's catalog covers (lib/optimize/catalog.sh), grouped for reading.
    private static let areas: [(symbol: String, title: String, detail: String)] = [
        ("eye", "Finder", "Quick Look thumbnails, icon cache, shared file lists, .DS_Store on network drives"),
        ("network", "Network", "DNS cache, routing table and ARP cache"),
        ("cylinder.split.1x2", "Databases", "Mail, Safari and Messages databases, notifications, usage data, quarantine history"),
        ("magnifyingglass", "Spotlight", "Index check and search rules of apps that are gone"),
        ("wrench.and.screwdriver", "Repairs", "Broken preference files, folder permissions, old overrides, saved app states"),
        ("checklist", "Checks", "Disk health, periodic maintenance, login items and launch agents"),
    ]

    var body: some View {
        PageLayout(page: .optimize, subtitle: "Refreshes caches and services and repairs safe maintenance issues.") {
            Button("Preview", systemImage: "eye") { model.run(.optimize(dryRun: true), on: .optimize) }
                .disabled(model.isBusy).accessibilityIdentifier("optimize.preview")
            Button("Optimize Now", systemImage: "bolt.fill") { model.run(.optimize(dryRun: false), on: .optimize) }
                .buttonStyle(.borderedProminent).disabled(model.isBusy).accessibilityIdentifier("optimize.run")
        } content: {
            BusyNotice(page: .optimize)
            Panel("What Mole looks at") {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], spacing: 16) {
                    ForEach(Self.areas, id: \.title) { area in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: area.symbol).font(.title3).foregroundStyle(.tint).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(area.title).fontWeight(.semibold)
                                Text(area.detail).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            Panel {
                HStack {
                    Text("Tasks you exclude are skipped on every run.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Excluded Tasks…", systemImage: "shield") { model.run(.optimizeWhitelist, on: .optimize) }
                        .disabled(model.isBusy).accessibilityIdentifier("optimize.whitelist")
                }
            }
            CommandBar(command: .optimize(dryRun: false), note: "Mole asks for administrator access once. Tasks that are not needed are skipped with a reason.")
        }
    }
}

struct PurgePage: View {
    @Environment(AppModel.self) private var model
    @State private var includeEmpty = false
    @State private var paths: [String] = []

    var body: some View {
        PageLayout(page: .purge, subtitle: "Finds build output in your projects, such as node_modules, target and DerivedData.") {
            Button("Preview", systemImage: "eye") { model.run(.purge(dryRun: true, includeEmpty: includeEmpty), on: .purge) }
                .disabled(model.isBusy).accessibilityIdentifier("purge.preview")
            Button("Scan & Choose…", systemImage: "folder.badge.minus") { model.run(.purge(dryRun: false, includeEmpty: includeEmpty), on: .purge) }
                .buttonStyle(.borderedProminent).disabled(model.isBusy).accessibilityIdentifier("purge.run")
        } content: {
            BusyNotice(page: .purge)
            Panel("Scan folders") {
                if paths.isEmpty {
                    Text("Using Mole's default project folders.").foregroundStyle(.secondary)
                } else {
                    ForEach(paths, id: \.self) { Label($0, systemImage: "folder") }
                }
                HStack {
                    Toggle("Include empty artifact folders", isOn: $includeEmpty)
                    Spacer()
                    // Mole opens $EDITOR on the list; TextEdit takes the place of vim here.
                    Button("Edit Scan Folders…", systemImage: "pencil") {
                        model.run(.purgePaths, on: .purge, extraEnvironment: ["EDITOR": "/usr/bin/open -t"])
                    }
                    .disabled(model.isBusy).accessibilityIdentifier("purge.paths")
                }
            }
            CommandBar(
                command: .purge(dryRun: false, includeEmpty: includeEmpty),
                note: "Recently used projects start unselected. Mole lists the chosen paths and asks again before deleting them permanently."
            )
        }
        .task(id: model.session.phase == .idle) { paths = PurgePaths.configured(home: model.home) }
    }
}

struct InstallersPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLayout(page: .installers, subtitle: "Finds installer files you no longer need: .dmg, .pkg, .iso, .xip and .zip.") {
            Button("Preview", systemImage: "eye") { model.run(.installer(dryRun: true), on: .installers) }
                .disabled(model.isBusy).accessibilityIdentifier("installers.preview")
            Button("Scan & Choose…", systemImage: "archivebox") { model.run(.installer(dryRun: false), on: .installers) }
                .buttonStyle(.borderedProminent).disabled(model.isBusy).accessibilityIdentifier("installers.run")
        } content: {
            BusyNotice(page: .installers)
            Panel("How it works") {
                Text("Mole looks in Downloads, Desktop, Documents, the Homebrew cache and other common places. Nothing is selected until you choose it, and Mole asks again before deleting files permanently.")
                    .foregroundStyle(.secondary)
            }
            CommandBar(command: .installer(dryRun: false))
        }
    }
}

struct SlimPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLayout(page: .slim, subtitle: "Removes Intel code from universal apps on Apple Silicon Macs.") {
            Button("Preview", systemImage: "eye") { model.run(.slim(dryRun: true), on: .slim) }
                .disabled(model.isBusy || !Hardware.isAppleSilicon).accessibilityIdentifier("slim.preview")
            Button("Scan & Choose…", systemImage: "arrow.down.right.and.arrow.up.left") { model.run(.slim(dryRun: false), on: .slim) }
                .buttonStyle(.borderedProminent).disabled(model.isBusy || !Hardware.isAppleSilicon)
                .accessibilityIdentifier("slim.run")
        } content: {
            BusyNotice(page: .slim)
            if !Hardware.isAppleSilicon {
                Notice(
                    text: "Not available on an Intel Mac",
                    detail: "Mole only offers this on Apple Silicon. On this Mac, the Intel code is the code that runs."
                )
                .accessibilityIdentifier("slim.unsupported")
            }
            CommandBar(command: .slim(dryRun: true))
        }
    }
}

enum Hardware {
    /// True on Apple Silicon even when this Intel app runs under Rosetta.
    static let isAppleSilicon: Bool = {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }()
}

struct TerminalPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLayout(page: .terminal, subtitle: "Mole's own menu. Quit it to type any other mo command.", scrolls: false) {
            if model.shell.isRunning {
                Button("Close Shell", systemImage: "xmark") { model.shell.terminateForQuit() }
            } else {
                Button("Restart", systemImage: "arrow.clockwise") { model.startShell() }.buttonStyle(.borderedProminent)
            }
        } content: {
            if let terminal = model.shell.terminal {
                TerminalHost(terminal: terminal)
                    .padding(10)
                    .background(Color.terminalBackground, in: .rect(cornerRadius: 12))
            }
        }
        .onAppear {
            if model.shell.phase == .idle { model.startShell() }
        }
    }
}
