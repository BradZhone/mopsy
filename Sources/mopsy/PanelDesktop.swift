import Foundation
import MopsyCore
import MopsyKit

/// Linux desktop integration: an app-menu entry and an optional login item that start `mopsy tray` (the tray icon
/// with the panel; `mopsy panel --install` and `mopsy tray --install` write the same entries), and a desktop
/// notification when an agent asks for something that needs the user.
extension PanelCommand {
    static let desktopID = "io.github.bradzhone.mopsy.desktop"
    static var applicationsDir: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? NSHomeDirectory() + "/.local/share").appendingPathComponent("applications")
    }
    static var autostartDir: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? NSHomeDirectory() + "/.config").appendingPathComponent("autostart")
    }

    static func desktopEntry(exec: String, noOpen: Bool) -> String {
        """
        [Desktop Entry]
        Type=Application
        Name=Mopsy
        GenericName=\(tr("资源管家", "Resource monitor"))
        Comment=\(tr("看清是什么让电脑变慢，安全清理残留进程", "See what slows the computer down and clean up leftover processes safely"))
        Exec="\(exec)" tray\(noOpen ? " --no-open" : "")
        Icon=utilities-system-monitor
        Terminal=false
        Categories=System;Monitor;Utility;
        Keywords=memory;process;cleanup;agent;
        """ + "\n"
    }

    static func install(autostart: Bool) -> Int32 {
        #if os(macOS)
        print(tr("在 Mac 上用菜单栏里的 Mopsy 就行；mopsy panel 可以直接运行，不需要安装。",
                 "On a Mac, use Mopsy in the menu bar; mopsy panel runs without installing anything."))
        return 0
        #elseif os(Windows)
        print(tr("Windows 上不需要安装：直接运行 mopsy panel 就会在浏览器里打开面板。",
                 "Not needed on Windows: run mopsy panel and it opens in the browser."))
        return 0
        #else
        let exe = Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? "mopsy"
        var written: [String] = []
        for (dir, noOpen) in [(applicationsDir, false)] + (autostart ? [(autostartDir, true)] : []) {
            let file = dir.appendingPathComponent(desktopID)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try desktopEntry(exec: exe, noOpen: noOpen).write(to: file, atomically: true, encoding: .utf8)
                written.append(file.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
            } catch {
                fputs(tr("写入 \(file.path) 失败：\(error)\n", "Couldn't write \(file.path): \(error)\n"), stderr); return 1
            }
        }
        print(tr("已添加：", "Added: ") + written.joined(separator: ", "))
        print(tr("从应用菜单打开 Mopsy 会启动托盘图标（mopsy tray）并打开面板。", "Opening Mopsy from the app menu starts the tray icon (mopsy tray) and opens the panel."))
        if autostart { print(tr("登录后托盘会在后台启动，agent 请求批准时会发桌面通知。", "The tray starts in the background at login and sends a desktop notification when an agent asks for approval.")) }
        return 0
        #endif
    }

    static func uninstall() -> Int32 {
        var removed = 0
        for dir in [applicationsDir, autostartDir] where (try? FileManager.default.removeItem(at: dir.appendingPathComponent(desktopID))) != nil {
            removed += 1
        }
        print(removed > 0 ? tr("已移除菜单项和登录项", "Removed the menu entry and login item") : tr("没有找到需要移除的项", "Nothing to remove"))
        return 0
    }
}

#if os(Linux)
/// Polls the requests agents left and shows each new one as a desktop notification (`notify-send`, if installed).
/// The notification carries no token or link: approving happens in the panel.
final class RequestNotifier {
    private let store = PendingActionStore()
    private var seen = Set<String>()
    private var timer: DispatchSourceTimer?

    func start() {
        guard let notify = PanelCommand.which("notify-send") else { return }
        seen = Set(store.waiting.map(\.id))
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + 5, repeating: 5)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            for p in self.store.waiting where !self.seen.contains(p.id) {
                self.seen.insert(p.id)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: notify)
                proc.arguments = ["--app-name=Mopsy", "--icon=utilities-system-monitor",
                                  tr("\(p.agent) 请求\(p.actionTitle)", "\(p.agent) asks to \(p.actionTitle.lowercased())"),
                                  "\(p.resourceTitle)" + (p.reason.map { "\n" + $0 } ?? "") + tr("\n在 Mopsy 的托盘菜单或面板里批准或拒绝。", "\nApprove or deny it from Mopsy's tray menu or panel.")]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                try? proc.run()
            }
        }
        t.resume()
        timer = t
    }
}
#endif
