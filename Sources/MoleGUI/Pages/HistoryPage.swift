import MoleCore
import SwiftUI

struct HistoryPage: View {
    private enum Tab: String, CaseIterable { case sessions = "Runs", deletions = "Removed items" }

    @Environment(AppModel.self) private var model
    @State private var tab = Tab.sessions
    @State private var limit = 50

    var body: some View {
        PageLayout(page: .history, subtitle: "What Mole did on this Mac, from the app and from the terminal.", scrolls: false) {
            Picker("Show", selection: $limit) { ForEach([20, 50, 100, 200], id: \.self) { Text("Last \($0)").tag($0) } }.fixedSize()
            Button("Open Logs", systemImage: "folder") {
                if let path = model.history?.logs?.operations { model.reveal(path) }
            }
            .disabled(model.history?.logs?.operations == nil)
        } content: {
            if let error = model.historyError { Notice(text: "Could not read the history", detail: error, style: .warning) }
            Picker("View", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            switch tab {
            case .sessions: sessions
            case .deletions: deletions
            }
        }
        .task(id: limit) { await model.loadHistory(limit: limit) }
    }

    private struct Row<Value>: Identifiable { let id: Int; let value: Value }
    private func rows<Value>(_ values: [Value]) -> [Row<Value>] { values.enumerated().map { Row(id: $0.offset, value: $0.element) } }

    private var sessions: some View {
        Table(rows(model.history?.sessions ?? [])) {
            TableColumn("Action") { Label($0.value.title, systemImage: $0.value.symbol) }
            TableColumn("Started") { Text($0.value.startedAt).monospacedDigit() }
            TableColumn("Ended") { Text($0.value.ended ? $0.value.endedAt ?? "" : "–").monospacedDigit() }
            TableColumn("Result") { SessionResult(session: $0.value) }
        }
        .clipShape(.rect(cornerRadius: 10))
        .accessibilityIdentifier("history.table")
    }

    private var deletions: some View {
        Table(rows(model.history?.deletions ?? [])) {
            TableColumn("Time") { Text($0.value.timestamp).monospacedDigit() }.width(170)
            TableColumn("Mode") { Text($0.value.mode.capitalized) }.width(90)
            TableColumn("Status") { Text($0.value.status) }.width(90)
            TableColumn("Size") { Text($0.value.sizeKb.map { ByteFormat.string($0 * 1024) } ?? "unknown").monospacedDigit() }.width(90)
            TableColumn("Path") { Text($0.value.path).lineLimit(1).truncationMode(.middle).help($0.value.path) }
        }
        .clipShape(.rect(cornerRadius: 10))
    }
}
