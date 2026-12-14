import AppKit
import MopsyCore

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    Snapshot.run(to: URL(fileURLWithPath: args[i + 1]), dark: args.dropFirst(i + 2).contains("dark"),
                 demo: args.contains("--demo"))
    app.run()
} else {
    // Before anything reads settings: bring over what the app saved under its old name.
    Paths.migrateFromProcSweep()
    LoginItem.migrateFromProcSweep()
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
