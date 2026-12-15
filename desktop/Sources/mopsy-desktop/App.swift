import Foundation
import MopsyCore
import MopsyPanel
import SwiftCrossUI
#if os(Linux)
import Glibc
import GtkBackend
#elseif os(macOS)
import AppKitBackend
#endif

/// `mopsy-desktop`: the panel window. `mopsy tray` starts it with `--popup` on a left click; see `DesktopPanel`.
@main
struct DesktopApp: App {
    static let options = Startup.options()

    #if os(Linux)
    // A popup gets an application id of its own: GTK makes one instance per id, and a popup opened while the last
    // one is still closing must not hand itself to that one and exit.
    var backend = GtkBackend(appIdentifier: DesktopApp.options.popup ? "io.github.bradzhone.mopsy.Popup\(getpid())" : "io.github.bradzhone.mopsy.Panel")
    #endif

    @State var model = PanelModel(demo: DesktopApp.options.demo)

    init() {
        Startup.claim()
    }

    var body: some Scene {
        WindowGroup("Mopsy") {
            PanelRoot(model: model)
                .inspectWindow { window in Popup.attach(window, DesktopApp.options, model: model) }
                .onAppear { model.start() }
        }
        .defaultSize(width: PanelSize.width, height: PanelSize.height)
        .windowResizability(.contentSize)
    }
}

enum Startup {
    /// The command line; `--version`, `--help` and mistakes end the process here, before any window.
    static func options(_ args: [String] = Array(CommandLine.arguments.dropFirst())) -> DesktopPanel.Options {
        #if os(Linux)
        // The tray closes the window with SIGTERM. A process started with those signals blocked (Foundation's Process
        // passes its parent's mask on) would never see it; unblock them before GTK starts any thread.
        var set = sigset_t()
        sigemptyset(&set)
        sigaddset(&set, SIGTERM)
        sigaddset(&set, SIGINT)
        pthread_sigmask(SIG_UNBLOCK, &set, nil)
        // GTK's GL renderer costs about twice the memory of the Cairo one (280 vs 140 MB in CI) for a small window
        // of text, bars and buttons, which Cairo draws just as well. People can still pick another with GSK_RENDERER.
        if getenv("GSK_RENDERER") == nil { setenv("GSK_RENDERER", "cairo", 0) }
        #endif
        do {
            let o = try DesktopPanel.Options.parse(args)
            if o.help { print(DesktopPanel.Options.usage); exit(0) }
            if o.version { print("mopsy-desktop \(desktopVersion)"); exit(0) }
            return o
        } catch {
            fputs("mopsy-desktop: \(error)\n\n\(DesktopPanel.Options.usage)\n", stderr)
            exit(2)
        }
    }

    /// One panel window at a time: if one is already open, it is closed instead (as the next tray click would) and
    /// this process leaves.
    static func claim() {
        guard DesktopPanel.claim() else {
            Log.line("another panel window was open; closed it")
            exit(0)
        }
        Log.line("MAIN since_process_start_ms=\(sinceProcessStartMs())")
    }

    /// Milliseconds since the OS created this process, so startup numbers include loading the binary and GTK.
    static func sinceProcessStartMs() -> Int {
        guard let start = startTime(of: getpid()) else { return -1 }
        return Int(Date().timeIntervalSince(start) * 1000)
    }
}
