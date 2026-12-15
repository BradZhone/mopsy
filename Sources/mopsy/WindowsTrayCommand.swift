#if os(Windows)
import Foundation
import MopsyCore
import MopsyWin

/// `mopsy tray` on Windows: the notification-area icon and its flyout, with the web panel and request balloons, in
/// one process.
///
///   mopsy tray                  start it in the background (or show the flyout of the one already running)
///   mopsy tray --no-open        start it without showing the flyout (what sign-in runs)
///   mopsy tray --install        start it at sign-in (HKCU\…\Run); --uninstall removes that
///   mopsy tray --stop           stop it
///   mopsy tray --foreground     stay attached to this console
///   mopsy tray --demo           made-up data, nothing real is acted on (CI); stays in the foreground and logs
enum WindowsTrayCommand {
    static func run(_ args: [String]) -> Int32 {
        let o = TrayOptions(args)
        switch o.command {
        case .install:
            let command = TrayOptions.autostartCommand(exe: executablePath())
            guard Autostart.set(command) else {
                fputs(tr("写入登录启动项失败\n", "Couldn't add the sign-in entry\n"), stderr); return 1
            }
            print(tr("登录 Windows 后，Mopsy 会在通知区域启动：\(command)", "Mopsy now starts in the notification area when you sign in: \(command)"))
            print(tr("现在就启动：mopsy tray", "To start it now: mopsy tray"))
            return 0
        case .uninstall:
            print(Autostart.remove() ? tr("已移除登录启动项", "Removed the sign-in entry") : tr("没有找到需要移除的项", "Nothing to remove"))
            return 0
        case .stop:
            guard TrayInstance.isRunning(o), TrayInstance.signal(o, .quit, wait: true) else {
                print(tr("托盘没有在运行", "The tray isn't running")); return 0
            }
            print(tr("已停止托盘", "Stopped the tray"))
            return 0
        case .run:
            break
        }
        if TrayInstance.isRunning(o) {
            TrayInstance.signal(o, .show)
            print(tr("托盘已经在运行，已打开它的面板", "The tray is already running; showing its panel"))
            return 0
        }
        if !o.demo, let running = PanelCommand.Running.load(), running.isAlive, running.tray != true {
            fputs(tr("mopsy panel 已经在运行（pid \(running.pid)）。先用 mopsy panel --stop 停止它，再启动托盘。\n",
                     "mopsy panel is already running (pid \(running.pid)). Stop it with mopsy panel --stop, then start the tray.\n"), stderr)
            return 1
        }
        if !o.foreground, TrayInstance.shouldDetach() {
            guard TrayInstance.startDetached(Array(args), exe: executablePath()) else {
                fputs(tr("无法在后台启动托盘；可以加 --foreground 在这个窗口里运行\n", "Couldn't start the tray in the background; --foreground runs it in this window\n"), stderr)
                return 1
            }
            print(tr("Mopsy 已在通知区域启动。点图标打开面板，右键打开菜单；mopsy tray --stop 停止。",
                     "Mopsy is running in the notification area. Click its icon for the panel, right-click for the menu; mopsy tray --stop stops it."))
            return 0
        }
        guard TrayInstance.claim(o) else {
            TrayInstance.signal(o, .show)
            return 0
        }
        return PanelCommand.serve(demo: o.demo, port: 0, open: false, tray: true) { panel in
            let tray = WindowsTray(panel: panel, options: o)
            tray.openWeb = { PanelCommand.openBrowser(panel.url) }
            if o.demo { tray.log = { print("TRAY " + $0); fflush(stdout) } }
            // The message loop runs here, on the main thread, instead of serve's dispatchMain.
            let code = tray.run()
            if !o.demo { PanelCommand.Running.remove() }
            exit(code)
        }
    }
}
#endif
