import AppKit
import ImageIO
import SwiftUI

/// The icon of an installed app, loaded off the main thread.
struct AppIcon: View {
    let path: String
    @State private var icon: IconLoader.Icon?

    var body: some View {
        Group {
            if let icon {
                Image(decorative: icon.image, scale: 2).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary).padding(2)
            }
        }
        .task(id: path) { icon = await IconLoader.shared.icon(for: path) }
    }
}

/// Reads the icon file inside the app. Only apps without one go through the system's icon
/// service, on a queue of their own, because it can block for a long time.
actor IconLoader {
    /// Immutable after creation, so it can cross threads.
    struct Icon: @unchecked Sendable { let image: CGImage }

    static let shared = IconLoader()
    private nonisolated static let pixels = 56
    private let systemQueue = DispatchQueue(label: "app-icons", qos: .utility)
    private var icons: [String: Icon] = [:]

    func icon(for path: String) async -> Icon? {
        if let icon = icons[path] { return icon }
        var icon = Self.bundledIcon(path)
        if icon == nil {
            icon = await withCheckedContinuation { continuation in
                systemQueue.async { continuation.resume(returning: Self.systemIcon(path)) }
            }
        }
        icons[path] = icon
        return icon
    }

    private nonisolated static func bundledIcon(_ path: String) -> Icon? {
        let contents = URL(fileURLWithPath: path).appending(path: "Contents")
        guard let data = try? Data(contentsOf: contents.appending(path: "Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let name = info["CFBundleIconFile"] as? String, !name.isEmpty
        else { return nil }
        let file = contents.appending(path: "Resources").appending(path: name.hasSuffix(".icns") ? name : name + ".icns")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        // An .icns holds several sizes in no fixed order. Scale down from the largest.
        let largest = (0..<CGImageSourceGetCount(source)).max { width(source, $0) < width(source, $1) }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as [CFString: Any]
        return largest.flatMap { CGImageSourceCreateThumbnailAtIndex(source, $0, options as CFDictionary) }.map { Icon(image: $0) }
    }

    private nonisolated static func width(_ source: CGImageSource, _ index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }

    private nonisolated static func systemIcon(_ path: String) -> Icon? {
        var size = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        return NSWorkspace.shared.icon(forFile: path)
            .cgImage(forProposedRect: &size, context: nil, hints: nil).map { Icon(image: $0) }
    }
}
