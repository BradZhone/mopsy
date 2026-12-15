// swift-tools-version:5.10
import PackageDescription

// Spike: Mopsy's panel as a native window on Linux (SwiftCrossUI + GtkBackend) and Windows (SwiftCrossUI +
// WinUIBackend), on made-up data from PanelDemo. Throwaway code. The main package is used through a path
// dependency; all it gained is the MopsyPanelKit library product.
let package = Package(
    name: "native-panel-spike",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Named, because a path dependency is otherwise known by its directory name (the worktree or checkout).
        .package(name: "Mopsy", path: "../.."),
        .package(url: "https://github.com/moreSwift/swift-cross-ui", exact: "0.11.0"),
        // Named directly so the Windows glue can import WinUI and WinAppSDK types; the same version swift-cross-ui
        // resolves.
        .package(url: "https://github.com/moreSwift/swift-winui", .upToNextMinor(from: "0.2.2")),
    ],
    targets: [
        // UI-free: the panel's state and actions, read through Panel's own request handler.
        .target(name: "PanelState", dependencies: [.product(name: "MopsyPanelKit", package: "Mopsy")]),
        // Linux only: the GTK/X11 calls SwiftCrossUI doesn't make (undecorated, keep-above, move, an fd source).
        .systemLibrary(name: "CGtk4X11", pkgConfig: "gtk4-x11", providers: [.apt(["libgtk-4-dev"])]),
        .target(name: "LinuxShim", dependencies: [.target(name: "CGtk4X11", condition: .when(platforms: [.linux]))],
                linkerSettings: [.linkedLibrary("X11", .when(platforms: [.linux]))]),
        .executableTarget(
            name: "mopsy-panel-native",
            dependencies: [
                "PanelState",
                .product(name: "MopsyPanelKit", package: "Mopsy"),
                .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
                .product(name: "AppKitBackend", package: "swift-cross-ui", condition: .when(platforms: [.macOS])),
                .product(name: "GtkBackend", package: "swift-cross-ui", condition: .when(platforms: [.linux])),
                .product(name: "WinUIBackend", package: "swift-cross-ui", condition: .when(platforms: [.windows])),
                .product(name: "Gtk", package: "swift-cross-ui", condition: .when(platforms: [.linux])),
                .target(name: "LinuxShim", condition: .when(platforms: [.linux])),
                .product(name: "WinUI", package: "swift-winui", condition: .when(platforms: [.windows])),
                .product(name: "WinAppSDK", package: "swift-winui", condition: .when(platforms: [.windows])),
            ],
            linkerSettings: ["user32", "shell32", "gdi32"].map { .linkedLibrary($0, .when(platforms: [.windows])) } + [
                // swift-cross-ui 0.11.0's CGtk/header.h defines three globals (DBUS_*_FLAGS_NONE) in a header, so a
                // release build on Linux defines them once per object file that uses them. They are identical.
                .unsafeFlags(["-Xlinker", "--allow-multiple-definition"], .when(platforms: [.linux])),
            ]
        ),
    ]
)
