// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "MoleGUI",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Terminal emulator and PTY host. Pinned: the session layer reads its screen buffer.
        // https://github.com/migueldeicaza/SwiftTerm (MIT)
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6", traits: []),
    ],
    targets: [
        // Everything that can be tested without a window: commands, models, parsers, processes.
        .target(name: "MoleCore"),
        .executableTarget(
            name: "MoleGUI",
            dependencies: ["MoleCore", .product(name: "SwiftTerm", package: "SwiftTerm")],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        // Drives the built app through Accessibility on CI. Never shipped in the bundle.
        .executableTarget(name: "UIDriver", path: "Tools/UIDriver", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "MoleCoreTests", dependencies: ["MoleCore"]),
    ],
    swiftLanguageModes: [.v6]
)
