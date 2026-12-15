#if os(Linux)
import Foundation
import Glibc
import MopsyCore
import MopsyPanel
import MopsyTray

/// The tray with `mopsy-desktop` installed: a left click opens the native panel window by the icon, the next click
/// closes it, and the menu moves to the right button. Without it the tray keeps its menu and the web panel.
enum TrayDesktop {
    /// The window processes this tray started, until they exit.
    private static var children: [Process] = []
    private static let lock = NSLock()

    /// Hands the tray's clicks to `mopsy-desktop`, if it can be found. Before `tray.start()`.
    static func attach(_ tray: Tray, demo: Bool) {
        guard let exe = DesktopPanel.executable() else {
            tray.log(tr("没找到 mopsy-desktop，点托盘图标会打开菜单，面板在浏览器里打开",
                        "mopsy-desktop not found: clicking the tray icon opens the menu, and the panel opens in the browser"))
            return
        }
        tray.leftClickShowsPanel = true
        tray.showPanelAt = { x, y in click(exe, at: DesktopPanel.anchor(x: x, y: y), demo: demo, tray: tray) }
        // The menu's 打开面板 (and a request that needs the panel's confirmation) only ever opens it.
        tray.showPanel = { click(exe, at: nil, demo: demo, tray: tray, openOnly: true) }
        tray.log(tr("左键点托盘图标打开面板窗口（\(exe)），右键打开菜单", "Left-click the tray icon for the panel window (\(exe)); right-click for the menu"))
    }

    /// For `mopsy tray` run again while one is running (the app menu entry): opens the window if it isn't open.
    static func openIfInstalled(demo: Bool = false) -> Bool {
        guard let exe = DesktopPanel.executable() else { return false }
        click(exe, at: nil, demo: demo, tray: nil, openOnly: true)
        return true
    }

    static func click(_ exe: String, at: DesktopPanel.Point?, demo: Bool, tray: Tray?, openOnly: Bool = false) {
        let file = DesktopPanel.Lock.file
        if openOnly, let l = DesktopPanel.Lock.load(file), l.closedAt == nil, isAlive(l.identity) { return }
        DesktopPanel.toggle(lockFile: file) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = DesktopPanel.Options(popup: true, at: at, demo: demo).arguments
            p.terminationHandler = { done in
                lock.lock(); children.removeAll { $0 === done }; lock.unlock()
                // What the window did (ended a leftover, answered a request) shows in the icon and menu now.
                tray?.refreshSoon()
            }
            do { try p.run() } catch {
                tray?.log(tr("打不开 mopsy-desktop：\(error)", "Can't start mopsy-desktop: \(error)"))
                return nil
            }
            lock.lock(); children.append(p); lock.unlock()
            return p.processIdentifier
        }
    }
}
#endif
