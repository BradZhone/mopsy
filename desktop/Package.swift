// swift-tools-version:5.10
import PackageDescription

// mopsy-desktop: Mopsy's panel as a native window on Linux (SwiftCrossUI with its GTK 4 backend). A package of its own
// so the main package and the static `mopsy` binary never depend on GTK. It uses the main package's panel (the same
// state, actions and confirmations as the menu bar app and the web panel) through the MopsyPanelKit product.
//
// Linux is the target. On macOS it builds with SwiftCrossUI's AppKit backend, for working on the views locally.
let package = Package(
    name: "mopsy-desktop",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "mopsy-desktop", targets: ["mopsy-desktop"])],
    dependencies: [
        // A path dependency is otherwise known by its directory name, which differs between checkouts.
        .package(name: "Mopsy", path: ".."),
        .package(url: "https://github.com/moreSwift/swift-cross-ui", exact: "0.11.0"),
    ],
    targets: [
        // What the window shows and the questions it asks, from Panel.Snapshot and RemoteHub; no UI, so it is tested.
        .target(name: "PanelSections", dependencies: [.product(name: "MopsyPanelKit", package: "Mopsy")]),
        // GTK 4 and X11 for DesktopShim's C only (see shim.h).
        .systemLibrary(name: "CGtk4X11", pkgConfig: "gtk4-x11", providers: [.apt(["libgtk-4-dev"])]),
        // The GTK and X11 calls SwiftCrossUI doesn't make: popup window hints, moving it on X11, signals, first paint.
        .target(name: "DesktopShim", dependencies: [.target(name: "CGtk4X11", condition: .when(platforms: [.linux]))]),
        .executableTarget(
            name: "mopsy-desktop",
            dependencies: [
                "PanelSections",
                .product(name: "MopsyPanelKit", package: "Mopsy"),
                .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
                .product(name: "GtkBackend", package: "swift-cross-ui", condition: .when(platforms: [.linux])),
                .product(name: "Gtk", package: "swift-cross-ui", condition: .when(platforms: [.linux])),
                .target(name: "DesktopShim", condition: .when(platforms: [.linux])),
                .product(name: "AppKitBackend", package: "swift-cross-ui", condition: .when(platforms: [.macOS])),
            ],
            linkerSettings: [
                // swift-cross-ui 0.11.0's CGtk/header.h defines three globals (DBUS_*_FLAGS_NONE) in a header, so a
                // release build defines them once per object file that uses them. They are identical constants.
                .unsafeFlags(["-Xlinker", "--allow-multiple-definition"], .when(platforms: [.linux])),
            ]
        ),
        .testTarget(name: "PanelSectionsTests", dependencies: ["PanelSections", .product(name: "MopsyPanelKit", package: "Mopsy")]),
    ]
)
