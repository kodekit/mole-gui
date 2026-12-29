import AppKit
import MoleCore
import SwiftUI

@main
struct MoleApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Mole GUI", id: "main") {
            RootView()
                .environment(model)
                .tint(.mole)
                .frame(minWidth: 1080, minHeight: 700)
                .task {
                    delegate.model = model
                    await model.bootstrap()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 840)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.page = .settings }.keyboardShortcut(",")
            }
            CommandMenu("Go") {
                ForEach(Array(Page.main.enumerated()), id: \.element) { index, page in
                    if index < 9 {
                        Button(page.title) { model.page = page }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    } else {
                        Button(page.title) { model.page = page }
                    }
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting ends the pseudo-terminal, so a cleanup in progress would be cut off.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let session = model?.session, session.isRunning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "\(session.command?.title ?? "Mole") is still running"
        alert.informativeText = "Quitting stops it before it finishes."
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.session.terminateForQuit()
        model?.shell.terminateForQuit()
        CLIRunner.terminateAll()
    }
}
