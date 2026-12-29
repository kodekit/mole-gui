import MoleCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 236)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.canvas)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    @ViewBuilder private var detail: some View {
        switch model.cli {
        case .locating:
            ProgressView("Looking for the Mole CLI…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .missing:
            if model.page == .settings { SettingsPage() } else { MissingCLIView() }
        case .ready:
            switch model.page {
            case .overview: OverviewPage()
            case .clean: CleanPage()
            case .uninstall: UninstallPage()
            case .analyzer: AnalyzerPage()
            case .optimize: OptimizePage()
            case .status: StatusPage()
            case .purge: PurgePage()
            case .installers: InstallersPage()
            case .slim: SlimPage()
            case .history: HistoryPage()
            case .terminal: TerminalPage()
            case .settings: SettingsPage()
            }
        }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Mole").font(.title2.bold())
                Text("A GUI for the Mole CLI (mo)").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.top, 52).padding(.bottom, 18)

            ForEach(Page.main) { SidebarRow(page: $0) }
            Spacer()
            Divider().padding(.horizontal, 12).padding(.bottom, 6)
            SidebarRow(page: .settings)
        }
        .padding(.horizontal, 10).padding(.bottom, 14)
        .frame(maxHeight: .infinity)
        .background(.regularMaterial)
    }
}

private struct SidebarRow: View {
    @Environment(AppModel.self) private var model
    let page: Page

    var body: some View {
        let isSelected = model.page == page
        Button { model.page = page } label: {
            HStack(spacing: 12) {
                Image(systemName: page.symbol).font(.system(size: 15)).frame(width: 22)
                Text(page.title)
                Spacer()
                if model.session.isRunning, model.session.owner == page {
                    ProgressView().controlSize(.mini)
                } else if page == .settings, model.updateAvailable != nil {
                    Circle().fill(.tint).frame(width: 8, height: 8).accessibilityLabel("Update available")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(isSelected ? Color.mole.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("sidebar.\(page.rawValue)")
    }
}

private struct MissingCLIView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLayout(page: .overview, title: "Mole CLI not found", subtitle: "This app runs the Mole command-line tool and needs it installed.") {
            Panel("Install Mole") {
                Text("Runs the official installer from the Mole project. It may ask for your administrator password, because it installs to /usr/local/bin.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Install Mole") { model.run(.install, on: .overview) }
                        .buttonStyle(.borderedProminent).disabled(model.isBusy)
                        .accessibilityIdentifier("install.run")
                    Button("Look Again") { Task { await model.reloadCLI() } }
                    Button("Choose Location…") { model.page = .settings }
                }
            }
            CommandBar(command: .install)
        }
    }
}
