import Foundation
import MopsyCore
#if !os(Windows)
import MopsyDBus
import MopsyTray
#endif

/// `mopsy tray`: a Linux tray icon with the panel's menu, plus the web panel and request notifications, in one process.
///
///   mopsy tray                  start it (or open the panel of the one already running)
///   mopsy tray --no-open        start it without opening the browser (autostart)
///   mopsy tray --stop           stop it
///   mopsy tray --install        add Mopsy to the app menu (--autostart: also start it at login); same as panel --install
///   mopsy tray --uninstall      remove those entries
///   mopsy tray --demo           made-up data, nothing real is acted on (screenshots, CI)
enum TrayCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "tray" else { return nil }
        if args.contains("--install") { return PanelCommand.install(autostart: args.contains("--autostart")) }
        if args.contains("--uninstall") { return PanelCommand.uninstall() }
        #if os(macOS)
        print(tr("在 Mac 上，菜单栏里的 Mopsy 就是托盘图标；mopsy tray 是给 Linux 桌面用的。",
                 "On a Mac, Mopsy in the menu bar is the tray icon; mopsy tray is for Linux desktops."))
        return 0
        #elseif os(Windows)
        print(tr("Windows 上暂时还没有托盘图标；可以用 mopsy panel 在浏览器里打开面板。",
                 "There is no tray icon on Windows yet; mopsy panel opens the panel in the browser."))
        return 0
        #else
        if args.contains("--stop") { return PanelCommand.stop() }
        if args.contains("--fake-watcher") { return fakeWatcher() }
        let demo = args.contains("--demo"), open = !args.contains("--no-open")
        if !demo, let running = PanelCommand.Running.load(), running.isAlive {
            if running.tray == true {
                #if os(Linux)
                if open, TrayDesktop.openIfInstalled() { return 0 }
                #endif
                print(tr("托盘已经在运行，打开面板：", "The tray is already running; opening the panel: ") + running.url)
                if open { PanelCommand.openBrowser(running.url) }
                return 0
            }
            fputs(tr("mopsy panel 已经在运行（pid \(running.pid)）。先用 mopsy panel --stop 停止它，再启动托盘。\n",
                     "mopsy panel is already running (pid \(running.pid)). Stop it with mopsy panel --stop, then start the tray.\n"), stderr)
            return 1
        }
        let port = PanelCommand.value(after: "--port", in: args).flatMap(UInt16.init) ?? 0
        signal(SIGPIPE, SIG_IGN)
        return PanelCommand.serve(demo: demo, port: port, open: open, tray: true) { panel in
            let tray = Tray(panel: panel)
            tray.showPanel = { PanelCommand.openBrowser(panel.url) }
            tray.quit = {
                if !demo { PanelCommand.Running.remove() }
                // A moment for the reply to the menu click to reach the host before the item disappears.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
            }
            tray.notify = notify
            tray.log = { print($0); fflush(stdout) }
            #if os(Linux)
            TrayDesktop.attach(tray, demo: demo)
            #endif
            tray.start()
            keep = tray
        }
        #endif
    }

    #if !os(Windows)
    /// The tray lives as long as the process.
    private static var keep: Tray?

    /// Shows an action's outcome with `notify-send`, if it is installed.
    static func notify(_ body: String) {
        guard let path = PanelCommand.which("notify-send") else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["--app-name=Mopsy", "--icon=utilities-system-monitor", "Mopsy", body]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    /// Hidden, for CI: stand in for the desktop's StatusNotifierWatcher and print each item that registers.
    static func fakeWatcher() -> Int32 {
        do {
            let c = try DBusConnection.session()
            let w = try FakeWatcher(on: c)
            w.onRegister = { r in
                let id = r.properties["Id"]?.string ?? "?", menu = r.properties["Menu"]?.string ?? "?"
                print("registered \(r.service) id=\(id) menu=\(menu) properties=\(r.properties.keys.sorted().joined(separator: ","))")
                fflush(stdout)
            }
            print("watcher ready on \(c.uniqueName)")
            fflush(stdout)
            withExtendedLifetime(w) { dispatchMain() }
        } catch {
            fputs("fake watcher: \(error)\n", stderr)
            return 1
        }
    }
    #endif
}
