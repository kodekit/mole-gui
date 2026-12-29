import SwiftUI

extension Color {
    static let mole = Color(red: 0.16, green: 0.56, blue: 0.20)
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let panel = Color(nsColor: .controlBackgroundColor)
    static let terminalBackground = Color(red: 0.16, green: 0.165, blue: 0.18)
}

extension View {
    /// The bordered card used for every block of content.
    func panel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.panel, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.7)))
    }
}

struct Panel<Content: View>: View {
    let title: String?
    let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline) }
            content
        }
        .panel()
    }
}

struct Notice: View {
    enum Style { case info, success, warning }
    let text: String
    var detail: String?
    var style = Style.info

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).fontWeight(detail == nil ? .regular : .semibold)
                if let detail, !detail.isEmpty { Text(detail).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch style {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }
    private var color: Color {
        switch style {
        case .info: .secondary
        case .success: .mole
        case .warning: .orange
        }
    }
}

/// Used-space bar.
struct Meter: View {
    let fraction: Double
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(fraction > 0.9 ? Color.orange : .mole)
                    .frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}
