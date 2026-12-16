// swift-tools-version:5.9
import PackageDescription

// The app target is named MopsyApp and the CLI mopsy: on a case-insensitive disk
// "Mopsy" and "mopsy" would be the same build product.
// On Linux and Windows the CLI builds (with the MCP server, assistant, web panel and tray); the menu bar app is macOS-only.

// Windows only: Direct2D and DirectWrite (C++ only: DirectWrite has no C interface), DWM and per-monitor DPI, and CNG
// (bcrypt) for the assistant's key, behind a C header. Only Windows builds it, so the Mac binaries link no C++. (On Linux
// swift-crypto's BoringSSL is C++; the Swift runtime already links libstdc++ there, so the binary needs no new library.)
#if os(Windows)
let windowsShim: [Target.Dependency] = ["CMopsyWin"]
#else
let windowsShim: [Target.Dependency] = []
#endif

var products: [Product] = [
    .executable(name: "mopsy", targets: ["mopsy"]),
    // For desktop/ (mopsy-desktop, the native panel window), a package of its own because it links GTK 4.
    .library(name: "MopsyPanelKit", targets: ["MopsyCore", "MopsyKit", "MopsyPlugins", "MopsyPanel"]),
]
var targets: [Target] = [
    // Kernel: process table, system stats, signalling, journal, settings.
    .target(name: "MopsyCore", linkerSettings: ["iphlpapi", "ntdll", "advapi32", "user32", "shell32"].map {
        .linkedLibrary($0, .when(platforms: [.windows]))
    }),
    // Plugin API: resources, actions, the registry and the action broker.
    .target(name: "MopsyKit", dependencies: ["MopsyCore"]),
    // Plugins that ship with Mopsy.
    .target(name: "MopsyPlugins", dependencies: ["MopsyKit", "MopsyCore"]),
    // The MCP server agents talk to (`mopsy mcp`).
    .target(name: "MopsyMCP", dependencies: ["MopsyCore", "MopsyKit", "MopsyPlugins"]),
    // The optional built-in assistant: the user's own OpenAI- or Anthropic-format model, using the MCP tools.
    // Its API key is sealed with AES-GCM: CryptoKit on Apple platforms, swift-crypto (the same API) on Linux, CNG through
    // CMopsyWin on Windows.
    .target(name: "MopsySteward", dependencies: ["MopsyCore", "MopsyKit", "MopsyMCP", "MopsyPlugins",
                                                 .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))]
                                                 + windowsShim),
    // `mopsy panel`: the panel as a local web page (Linux, remote machines).
    .target(name: "MopsyPanel", dependencies: ["MopsyCore", "MopsyKit"]),
    // A small D-Bus client in Swift, so the Linux binary stays static (no libdbus).
    .target(name: "MopsyDBus"),
    // `mopsy tray`: the panel as a Linux tray icon (StatusNotifierItem and com.canonical.dbusmenu over MopsyDBus).
    .target(name: "MopsyTray", dependencies: ["MopsyCore", "MopsyKit", "MopsyPanel", "MopsyDBus"]),
    // `mopsy tray` on Windows: a notification-area icon and a Direct2D flyout. Its layout, placement, icon and menu
    // code is platform-neutral and tested everywhere; the Win32 parts build on Windows only.
    .target(name: "MopsyWin", dependencies: ["MopsyCore", "MopsyKit", "MopsyPanel", "MopsyTray"] + windowsShim),
    .executableTarget(name: "mopsy", dependencies: ["MopsyCore", "MopsyKit", "MopsyPlugins", "MopsyMCP", "MopsySteward", "MopsyPanel", "MopsyTray",
                                                    .target(name: "MopsyWin", condition: .when(platforms: [.windows]))]),
    .testTarget(name: "MopsyTests", dependencies: ["MopsyCore", "MopsyKit", "MopsyPlugins", "MopsyMCP", "MopsySteward", "MopsyPanel", "MopsyDBus", "MopsyTray", "MopsyWin"]),
]
#if os(Windows)
targets.append(.target(name: "CMopsyWin", linkerSettings: ["d2d1", "dwrite", "dwmapi", "shcore", "user32", "gdi32", "advapi32", "ole32", "shell32", "uuid", "bcrypt"].map { .linkedLibrary($0) }))
#endif
#if os(macOS)
products.append(.executable(name: "MopsyApp", targets: ["MopsyApp"]))
targets.append(.executableTarget(name: "MopsyApp", dependencies: ["MopsyCore", "MopsyKit", "MopsyPlugins", "MopsyMCP", "MopsySteward", "MopsyPanel"]))
#endif

// The only package dependency, built on Linux only: the Mac app and CLI use CryptoKit, and on Windows its C++ BoringSSL
// doesn't build with the runner's MSVC STL (it wants a newer clang than Swift 6.1's), so Windows uses CNG. 4.5.2 is
// the latest release whose manifest Swift 6.1 can read: 5.x needs tools 6.2. It links statically.
let dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-crypto", exact: "4.5.2"),
]

let package = Package(name: "Mopsy", platforms: [.macOS(.v13)], products: products, dependencies: dependencies, targets: targets)
