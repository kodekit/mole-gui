import AppKit
import MoleCore
import SwiftUI

/// Managing Mole itself: version, updates, Touch ID, completion, access and removal.
struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsNightly = false
    @State private var hasFullDiskAccess: Bool?

    var body: some View {
        @Bindable var model = model
        PageLayout(page: .settings) {
            BusyNotice(page: .settings)
            if let installation = model.installation { version(installation) }
            if model.installation != nil {
                setup
            }
            access
            Panel("Command line") {
                HStack {
                    Text(model.installation?.executable.path ?? "Mole CLI not found").font(.body.monospaced()).textSelection(.enabled)
                    Spacer()
                    if model.cliPathOverride != nil {
                        Button("Find Automatically") { model.cliPathOverride = nil; Task { await model.reloadCLI() } }
                    }
                    Button("Choose…", action: chooseCLI)
                }
                Toggle("Show detailed logs (--debug)", isOn: $model.debugOutput)
            }
            if model.installation != nil { removal }
            Text("Mole GUI \(Self.appVersion). An independent front end for the open-source Mole CLI by tw93, not affiliated with it.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .task(id: model.session.phase == .idle) { hasFullDiskAccess = Self.checkFullDiskAccess() }
        .confirmationDialog("Install the nightly build?", isPresented: $confirmsNightly) {
            Button("Install Nightly") { model.run(.update(nightly: true), on: .settings) }
        } message: {
            Text("This is unreleased code from Mole's main branch. A normal update brings you back to the stable release.")
        }
    }

    private static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    // MARK: Version

    private func version(_ installation: MoleInstallation) -> some View {
        Panel("Mole CLI") {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Version \(installation.version)").font(.title2.bold()).accessibilityIdentifier("settings.version")
                    updateStatus
                }
                Spacer()
                Button("Check Again", systemImage: "arrow.clockwise") { Task { await model.checkForUpdate() } }
                    .disabled(model.isCheckingForUpdate)
                Button("Update Mole", systemImage: "arrow.down.circle") { model.run(.update(), on: .settings) }
                    .buttonStyle(.borderedProminent).disabled(model.isBusy).accessibilityIdentifier("settings.update")
                Menu("More") {
                    Button("Reinstall Latest Version") { model.run(.update(force: true), on: .settings) }
                    // Mole refuses nightly builds for Homebrew installs.
                    Button("Install Nightly Build…") { confirmsNightly = true }.disabled(installation.isHomebrew)
                }
                .fixedSize().disabled(model.isBusy)
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 6) {
                ForEach(installation.details) { detail in
                    GridRow {
                        Text(detail.label).foregroundStyle(.secondary)
                        Text(detail.value).textSelection(.enabled)
                    }
                }
            }
        }
    }

    @ViewBuilder private var updateStatus: some View {
        if model.isCheckingForUpdate {
            Text("Checking for updates…").foregroundStyle(.secondary)
        } else if let update = model.updateAvailable {
            Label("Version \(update.description) is available", systemImage: "arrow.down.circle.fill").foregroundStyle(.tint)
                .accessibilityIdentifier("settings.updateStatus")
        } else if let latest = model.latestVersion {
            Label("Up to date. Latest release is \(latest.description).", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                .accessibilityIdentifier("settings.updateStatus")
        } else if model.updateCheckFailed {
            Text("Could not reach GitHub to check for updates.").foregroundStyle(.secondary)
        }
    }

    // MARK: Setup

    private var setup: some View {
        Panel("Setup") {
            setting("Touch ID for sudo", "Approve administrator requests with your fingerprint.") {
                Button("Status") { model.run(.touchID(.status), on: .settings) }.accessibilityIdentifier("touchid.status")
                Button("Enable") { model.run(.touchID(.enable), on: .settings) }
                Button("Disable") { model.run(.touchID(.disable), on: .settings) }
            }
            Divider()
            setting("Shell completion", "Complete mo commands with Tab in your shell.") {
                Button("Preview") { model.run(.completion(dryRun: true), on: .settings) }.accessibilityIdentifier("completion.preview")
                Button("Set Up") { model.run(.completion(dryRun: false), on: .settings) }.accessibilityIdentifier("completion.run")
            }
            Divider()
            setting("Protected items", "Caches and optimize tasks Mole always leaves alone.") {
                Button("Caches…") { model.run(.cleanWhitelist, on: .settings) }
                Button("Optimize Tasks…") { model.run(.optimizeWhitelist, on: .settings) }
            }
        }
        .disabled(model.isBusy)
    }

    private var access: some View {
        Panel {
            setting(
                "Full Disk Access",
                hasFullDiskAccess == true ? "Granted. Mole can measure and clean protected folders."
                    : "Not granted. macOS hides some folders from Mole, so results can be incomplete."
            ) {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
                }
            }
        }
    }

    private var removal: some View {
        Panel {
            setting("Remove Mole", "Uninstalls the CLI and its settings. This app stays.") {
                Button("Preview") { model.run(.remove(dryRun: true), on: .settings) }.accessibilityIdentifier("remove.preview")
                Button("Remove Mole…", role: .destructive) { model.run(.remove(dryRun: false), on: .settings) }.accessibilityIdentifier("remove.run")
            }
        }
        .disabled(model.isBusy)
    }

    private func setting(_ title: String, _ detail: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            buttons()
        }
    }

    // MARK: Actions

    /// The privacy database is readable only with Full Disk Access.
    private static func checkFullDiskAccess() -> Bool {
        let path = NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        try? handle.close()
        return true
    }

    private func chooseCLI() {
        let panel = NSOpenPanel()
        panel.message = "Choose the mo executable"
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/usr/local/bin")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.cliPathOverride = url.path
        Task { await model.reloadCLI() }
    }
}
