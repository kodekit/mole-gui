import MoleCore
import SwiftUI

/// Shows the running command of a page: native controls when Mole asks something,
/// its terminal output otherwise.
struct SessionPanel: View {
    @Environment(AppModel.self) private var model
    private var session: SessionController { model.session }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let problem = session.problem {
                Notice(text: problem, style: .warning)
            }
            if case .finished = session.phase { result }
            content
        }
        .panel()
    }

    private var header: some View {
        HStack(spacing: 10) {
            StatusSymbol(phase: session.phase)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.command?.title ?? "").font(.headline)
                Text(session.command?.displayString ?? "")
                    .font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if session.isRunning, session.interaction != .none {
                Toggle("Terminal", isOn: Bindable(session).prefersTerminal)
                    .toggleStyle(.button).controlSize(.small)
                    .help("Answer in Mole's own terminal screen instead")
            }
            if session.isRunning {
                Button(session.interruptRequested ? "Force Stop" : "Stop", systemImage: "stop.fill") { session.stop() }
                    .accessibilityIdentifier("session.stop")
            } else {
                Button("Done") { session.dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("session.done")
            }
        }
    }

    @ViewBuilder private var result: some View {
        if case .finished(let code) = session.phase {
            let failed = code != 0
            Notice(
                text: session.summary?.heading ?? (failed ? "Mole stopped\(code.map { " with status \($0)" } ?? "")" : "Finished"),
                detail: session.summary?.details.joined(separator: "\n"),
                style: failed ? .warning : .success
            )
            .accessibilityIdentifier("session.result")
        }
    }

    private var content: some View {
        ZStack {
            // Kept in the hierarchy so the pseudo-terminal keeps its size behind a native menu.
            if let terminal = session.terminal {
                TerminalHost(terminal: terminal)
                    .padding(8)
                    .background(Color.terminalBackground, in: .rect(cornerRadius: 8))
                    // Mole caps its menus at 50 rows; a taller terminal would only add blank space.
                    .frame(maxHeight: 760)
                    .opacity(showsMenu ? 0 : 1)
                    .accessibilityHidden(showsMenu)
            }
            if showsMenu, case .menu(let menu) = session.interaction {
                SelectionMenuView(menu: menu)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            if !session.prefersTerminal, case .prompt(let prompt) = session.interaction {
                PromptBar(prompt: prompt).padding(14)
            }
        }
    }

    private var showsMenu: Bool {
        if case .menu(let menu) = session.interaction { return !session.prefersTerminal && !menu.isSearching }
        return false
    }
}

private struct StatusSymbol: View {
    let phase: SessionController.Phase

    var body: some View {
        Group {
            switch phase {
            case .running: ProgressView().controlSize(.small)
            case .finished(exitCode: 0): Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
            case .finished: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .idle: EmptyView()
            }
        }
        .frame(width: 20)
    }
}

/// Native buttons for a question Mole is waiting on.
struct PromptBar: View {
    @Environment(AppModel.self) private var model
    let prompt: Prompt
    @State private var password = ""
    @FocusState private var passwordFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: prompt.kind == .password ? "lock.fill" : "questionmark.circle.fill").foregroundStyle(.tint)
            Text(prompt.message).fontWeight(.medium).lineLimit(2)
            Spacer(minLength: 12)
            if prompt.kind == .password {
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder).frame(width: 200)
                    .focused($passwordFocused)
                    .accessibilityIdentifier("prompt.password")
                    .onSubmit(sendPassword)
                    .onAppear { passwordFocused = true }
                Button("Cancel") { model.session.stop() }
                Button("Authenticate", action: sendPassword).buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("prompt.authenticate")
            } else {
                ForEach(prompt.choices.reversed()) { choice in
                    PromptButton(choice: choice) { model.session.answer(choice, to: prompt) }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }

    private func sendPassword() {
        let value = password
        password = ""
        model.session.submitPassword(value, to: prompt)
    }
}

private struct PromptButton: View {
    let choice: Prompt.Choice
    let action: () -> Void

    var body: some View {
        // Confirming stays a deliberate click: no Return shortcut on something that can delete files.
        switch choice.role {
        case .confirm:
            Button(choice.label, action: action).buttonStyle(.borderedProminent)
                .accessibilityIdentifier("prompt.confirm")
        case .cancel:
            Button(choice.label, role: .cancel, action: action).keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("prompt.cancel")
        case .other:
            Button(choice.label, action: action).accessibilityIdentifier("prompt.other")
        }
    }
}

/// A native list over one of Mole's checkbox menus.
struct SelectionMenuView: View {
    @Environment(AppModel.self) private var model
    let menu: SelectionMenu
    private var session: SessionController { model.session }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(menu.title).font(.headline)
                Text("\(menu.selectedCount) selected").foregroundStyle(.secondary)
                    .accessibilityIdentifier("menu.count")
                if session.isTyping { ProgressView().controlSize(.mini) }
                Spacer()
                ForEach(menu.actions) { action in
                    Button(action.label) { session.perform(action) }.controlSize(.small)
                        .accessibilityIdentifier("menu.action.\(action.key)")
                }
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(menu.rows) { row in
                        MenuRow(row: row) { session.toggle(row, in: menu) }
                        Divider()
                    }
                }
            }
            .background(.background, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            HStack {
                if let position = menu.position {
                    Button("Previous", systemImage: "chevron.left") { session.turnPage(forward: false, in: menu) }
                    Button("Next", systemImage: "chevron.right") { session.turnPage(forward: true, in: menu) }
                    Text("\(menu.rows.count) of \(position.total) shown").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { session.cancel(menu) }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("menu.cancel")
                Button("Continue") { session.confirm(menu) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!menu.canConfirm)
                    .accessibilityIdentifier("menu.confirm")
            }
        }
        .disabled(session.isTyping)
        .background(Color.panel)
    }
}

private struct MenuRow: View {
    let row: SelectionMenu.Row
    let action: () -> Void

    var body: some View {
        let columns = row.columns
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: row.isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(row.isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                Text(columns.first ?? row.label).lineLimit(1).truncationMode(.middle)
                Spacer()
                ForEach(Array(columns.dropFirst().enumerated()), id: \.offset) { _, column in
                    Text(column).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.label)
        .accessibilityValue(row.isSelected ? "selected" : "not selected")
        .accessibilityIdentifier("menu.row.\(row.id)")
    }
}
