// swift-tools-version:5.9
import PackageDescription

// The app target is named MopsyApp and the CLI mopsy: on a case-insensitive disk
// "Mopsy" and "mopsy" would be the same build product.
let package = Package(
    name: "Mopsy",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "mopsy", targets: ["mopsy"]),
        .executable(name: "MopsyApp", targets: ["MopsyApp"]),
    ],
    targets: [
        // Kernel: process table, system stats, signalling, journal, settings.
        .target(name: "SweepCore"),
        // Plugin API: resources, actions, the registry and the action broker.
        .target(name: "MopsyKit", dependencies: ["SweepCore"]),
        // Plugins that ship with Mopsy.
        .target(name: "SweepPlugins", dependencies: ["MopsyKit", "SweepCore"]),
        // The MCP server agents talk to (`mopsy mcp`).
        .target(name: "MopsyMCP", dependencies: ["SweepCore", "MopsyKit", "SweepPlugins"]),
        // The optional built-in assistant: the user's own OpenAI- or Anthropic-format model, using the MCP tools.
        .target(name: "MopsySteward", dependencies: ["SweepCore", "MopsyKit", "MopsyMCP"]),
        .executableTarget(name: "mopsy", dependencies: ["SweepCore", "MopsyKit", "SweepPlugins", "MopsyMCP", "MopsySteward"]),
        .executableTarget(name: "MopsyApp", dependencies: ["SweepCore", "MopsyKit", "SweepPlugins", "MopsyMCP", "MopsySteward"]),
        .testTarget(name: "SweepCoreTests", dependencies: ["SweepCore", "MopsyKit", "SweepPlugins", "MopsyMCP", "MopsySteward"]),
    ]
)
