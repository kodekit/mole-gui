import AppKit
import SwiftTerm
import SwiftUI

enum TerminalFactory {
    static func make() -> LocalProcessTerminalView {
        var options = TerminalOptions.default
        options.scrollback = 10_000
        let view = LocalProcessTerminalView(
            frame: CGRect(x: 0, y: 0, width: 860, height: 520),
            font: .monospacedSystemFont(ofSize: 12, weight: .regular), options: options
        )
        view.nativeBackgroundColor = NSColor(srgbRed: 0.16, green: 0.165, blue: 0.18, alpha: 1)
        view.nativeForegroundColor = NSColor(srgbRed: 0.93, green: 0.94, blue: 0.95, alpha: 1)
        view.setAccessibilityIdentifier("terminal")
        return view
    }
}

/// Hosts a terminal view that outlives the SwiftUI view showing it.
struct TerminalHost: NSViewRepresentable {
    let terminal: LocalProcessTerminalView

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        guard terminal.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        terminal.frame = container.bounds
        terminal.autoresizingMask = [.width, .height]
        container.addSubview(terminal)
    }
}
