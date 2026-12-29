import AppKit
import SwiftUI

/// The icon of an installed app. Decoding one can take long, so it happens off the main thread.
struct AppIcon: View {
    let path: String
    @State private var icon: IconLoader.Icon?

    var body: some View {
        Group {
            if let icon {
                Image(decorative: icon.image, scale: 2).resizable()
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary).padding(2)
            }
        }
        .task(id: path) { icon = await IconLoader.shared.icon(for: path) }
    }
}

actor IconLoader {
    /// Immutable after creation, so it can cross threads.
    struct Icon: @unchecked Sendable { let image: CGImage }

    static let shared = IconLoader()
    private var icons: [String: Icon] = [:]

    func icon(for path: String) -> Icon? {
        if let icon = icons[path] { return icon }
        // Scrolled out of view while waiting for its turn.
        if Task.isCancelled { return nil }
        var size = CGRect(x: 0, y: 0, width: 56, height: 56)
        let image = NSWorkspace.shared.icon(forFile: path)
        let icon = image.cgImage(forProposedRect: &size, context: nil, hints: nil).map(Icon.init)
        icons[path] = icon
        return icon
    }
}
