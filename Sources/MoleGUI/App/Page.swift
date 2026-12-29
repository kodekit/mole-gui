import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview, clean, uninstall, analyzer, optimize, status, purge, installers, slim, history, terminal, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .clean: "Clean"
        case .uninstall: "Uninstall"
        case .analyzer: "Disk Analyzer"
        case .optimize: "Optimize"
        case .status: "System Status"
        case .purge: "Project Purge"
        case .installers: "Installers"
        case .slim: "Slim"
        case .history: "History"
        case .terminal: "Terminal"
        case .settings: "Settings"
        }
    }

    /// SF Symbols only; the app ships no artwork of its own.
    var symbol: String {
        switch self {
        case .overview: "house"
        case .clean: "trash"
        case .uninstall: "square.3.layers.3d"
        case .analyzer: "chart.pie"
        case .optimize: "bolt"
        case .status: "waveform.path.ecg"
        case .purge: "folder"
        case .installers: "archivebox"
        case .slim: "arrow.down.right.and.arrow.up.left"
        case .history: "clock"
        case .terminal: "terminal"
        case .settings: "gearshape"
        }
    }

    static let main: [Page] = allCases.filter { $0 != .settings }
}
