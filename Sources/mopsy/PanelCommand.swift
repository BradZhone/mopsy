import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyPlugins

/// `mopsy panel`: the menu bar panel as a local web page, for Linux desktops and remote machines.
///
///   mopsy panel                 start it (or reopen the one already running) and open the browser
///   mopsy panel --no-open       start it without opening a browser (autostart; reach it over `ssh -L`)
///   mopsy panel --port N        listen on a fixed port instead of a free one
///   mopsy panel --stop          stop the running panel
///   mopsy panel --install       add Mopsy to the Linux app menu (--autostart: also at login); both start `mopsy tray`
///   mopsy panel --uninstall     remove those entries
///   mopsy panel --demo          made-up data for screenshots
enum PanelCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "panel" else { return nil }
        if args.contains("--stop") { return stop() }
        if args.contains("--install") { return install(autostart: args.contains("--autostart")) }
        if args.contains("--uninstall") { return uninstall() }
        let demo = args.contains("--demo"), open = !args.contains("--no-open")
        if !demo, let running = Running.load(), running.isAlive {
            print(tr("面板已经在运行：", "The panel is already running: ") + running.url)
            if open { openBrowser(running.url) }
            return 0
        }
        let port = value(after: "--port", in: args).flatMap(UInt16.init) ?? 0
        return serve(demo: demo, port: port, open: open, tray: false) { _ in }
    }

    /// Starts the panel's server, records it in panel.json (unless a demo), opens the browser if asked, runs the
    /// request notifier on Linux, hands the panel to `extra` (the tray) and then serves until stopped.
    static func serve(demo: Bool, port: UInt16, open: Bool, tray: Bool, extra: (Panel) -> Void) -> Int32 {
        let server: HTTPServer
        do { server = try HTTPServer(port: port) } catch {
            fputs(tr("无法监听：\(error)\n", "Can't listen: \(error)\n"), stderr); return 1
        }
        let panel = demo
            ? Panel(registry: PanelDemo.registry(), settings: { var s = Settings.load(); s.disabledPlugins = []; return s }, journal: nil,
                    pending: PanelDemo.pending(), tasks: PanelDemo.tasks(), machine: PanelDemo.machine(), version: SweepCommands.version)
            : Panel(registry: PluginRegistry(Builtins.plugins()), version: SweepCommands.version)
        panel.port = server.port
        panel.hub = demo ? PanelDemo.hub() : RemoteHub()
        #if os(Linux)
        // The tray's collections, for the desktop panel window to show the moment it opens.
        if tray && !demo { panel.sharedCollection = Panel.sharedCollectionFile }
        #endif
        if !demo { Running(pid: getpid(), start: startTime(of: getpid()) ?? Date(), port: server.port, token: panel.token, tray: tray ? true : nil).save() }

        print(tr("Mopsy 面板：", "Mopsy panel: ") + panel.url)
        print(tr("只在本机 127.0.0.1 上监听。要同时管理其他服务器，在面板里点「添加服务器」，或运行 mopsy remote add 名字 [ssh 地址]。按 Ctrl-C 停止。",
                 "Listening on 127.0.0.1 only. To manage other servers too, click “Add server” in the panel or run mopsy remote add NAME [SSH-TARGET]. Ctrl-C stops it."))
        fflush(stdout)
        if open { openBrowser(panel.url) }

        #if os(Windows)
        // No signal sources on Windows: Ctrl-C and `--stop` end the process, and a stale panel.json is ignored
        // because its pid and start time no longer match.
        let stopSources: [Any] = []
        #else
        let stopSources = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
            signal(sig, SIG_IGN)
            let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            s.setEventHandler { if !demo { Running.remove() }; exit(0) }
            s.resume()
            return s
        }
        #endif
        #if os(Linux)
        let notifier = demo ? nil : RequestNotifier()
        notifier?.start()
        #endif
        Thread.detachNewThread { server.serve(panel.handle) }
        extra(panel)
        withExtendedLifetime(stopSources) { dispatchMain() }
    }

    // MARK: The running panel

    /// Where a running panel can be found again: its identity, port and token. Owner-only, like the token itself.
    struct Running: Codable {
        let pid: pid_t
        let start: Date
        let port: UInt16
        let token: String
        /// Set when the running one is `mopsy tray`.
        var tray: Bool? = nil
        static var file: URL { Paths.supportDir.appendingPathComponent("panel.json") }

        var url: String { "http://127.0.0.1:\(port)/#token=\(token)" }
        var isAlive: Bool { MopsyCore.isAlive(ProcIdentity(pid: pid, startTime: start)) }

        static func load() -> Running? {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .secondsSince1970
            return (try? Data(contentsOf: file)).flatMap { try? dec.decode(Running.self, from: $0) }
        }

        func save() {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .secondsSince1970
            guard let data = try? enc.encode(self) else { return }
            try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: Self.file.path, contents: data, attributes: [.posixPermissions: 0o600])
        }

        static func remove() { try? FileManager.default.removeItem(at: file) }
    }

    static func stop() -> Int32 {
        guard let r = Running.load(), r.isAlive else { Running.remove(); print(tr("面板没有在运行", "The panel isn't running")); return 0 }
        kill(r.pid, SIGTERM)
        print(tr("已停止面板（pid \(r.pid)）", "Stopped the panel (pid \(r.pid))"))
        return 0
    }

    /// The token must not appear in another process's arguments, where other users could read it (`/proc/*/cmdline`
    /// is world-readable on Linux). So the browser is pointed at an owner-only file that redirects to the address.
    static func openBrowser(_ url: String) {
        let page = Paths.supportDir.appendingPathComponent("panel-open.html")
        let html = "<!doctype html><meta charset=utf-8><meta http-equiv=refresh content=\"0;url=\(url)\"><title>Mopsy</title>"
        try? FileManager.default.createDirectory(at: page.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: page)
        guard FileManager.default.createFile(atPath: page.path, contents: Data(html.utf8), attributes: [.posixPermissions: 0o600]) else { return }
        #if os(Windows)
        // ShellExecute hands the file to the default browser; the token stays inside the file.
        openWithDefaultApp(page.path)
        #else
        #if os(macOS)
        let opener = ["/usr/bin/open"]
        #else
        guard let xdg = which("xdg-open") else { return }
        let opener = [xdg]
        #endif
        let p = Process()
        p.executableURL = URL(fileURLWithPath: opener[0])
        p.arguments = [page.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        #endif
    }

    static func which(_ name: String) -> String? {
        #if os(Windows)
        return MopsyCore.which(name)
        #else
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin").split(separator: ":") {
            let path = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
        #endif
    }

    static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
