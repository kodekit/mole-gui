import MoleCore
import SwiftUI

/// Title, primary actions and content of a page. While a command started from the page runs,
/// or its result has not been dismissed, the session takes the place of the content.
struct PageLayout<Actions: View, Content: View>: View {
    @Environment(AppModel.self) private var model
    let page: Page
    let title: String
    let subtitle: String?
    let scrolls: Bool
    let actions: Actions
    let content: Content

    init(
        page: Page, title: String? = nil, subtitle: String? = nil, scrolls: Bool = true,
        @ViewBuilder actions: () -> Actions, @ViewBuilder content: () -> Content
    ) {
        self.page = page
        self.title = title ?? page.title
        self.subtitle = subtitle
        self.scrolls = scrolls
        self.actions = actions()
        self.content = content()
    }

    private var showsSession: Bool { model.session.owner == page && model.session.phase != .idle }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.bold()).accessibilityIdentifier("page.title")
                    if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
                }
                Spacer()
                if !showsSession { HStack(spacing: 10) { actions }.controlSize(.large) }
            }
            if showsSession {
                SessionPanel()
            } else if scrolls {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content }.padding(.bottom, 24)
                }
                .scrollIndicators(.automatic)
            } else {
                VStack(alignment: .leading, spacing: 16) { content }
            }
        }
        .padding(.horizontal, 28).padding(.top, 34)
        .padding(.bottom, showsSession || !scrolls ? 24 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension PageLayout where Actions == EmptyView {
    init(page: Page, title: String? = nil, subtitle: String? = nil, scrolls: Bool = true, @ViewBuilder content: () -> Content) {
        self.init(page: page, title: title, subtitle: subtitle, scrolls: scrolls, actions: { EmptyView() }, content: content)
    }
}

/// The exact command behind a page's button.
struct CommandBar: View {
    @Environment(AppModel.self) private var model
    let command: MoleCommand
    var note: String?

    var body: some View {
        let text = command.debugging(model.debugOutput).displayString
        Panel {
            HStack {
                Image(systemName: "terminal").foregroundStyle(.secondary)
                Text("Command preview").font(.headline)
                Spacer()
                Button("Copy Command", systemImage: "doc.on.doc") { model.copy(text) }
                Button("Open Terminal", systemImage: "terminal") { model.page = .terminal }
                    .disabled(model.installation == nil)
            }
            Text(text)
                .font(.body.monospaced()).foregroundStyle(.white).textSelection(.enabled)
                .lineLimit(2).truncationMode(.middle)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.terminalBackground, in: .rect(cornerRadius: 8))
                .accessibilityIdentifier("command.text")
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

/// Says why buttons are disabled while another page's command runs.
struct BusyNotice: View {
    @Environment(AppModel.self) private var model
    let page: Page

    var body: some View {
        if model.isScanning {
            Notice(text: "Scanning. Other commands are available when the scan ends.")
        } else if model.session.isRunning, let owner = model.session.owner, owner != page {
            HStack {
                Notice(text: "\(model.session.command?.title ?? "A command") is running on \(owner.title).")
                Button("Show") { model.page = owner }
            }
        }
    }
}
