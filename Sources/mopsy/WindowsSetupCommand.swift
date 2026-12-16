#if os(Windows)
import Foundation
import MopsyCore
import MopsyWin
import WinSDK

/// Installing and removing on Windows, without an installer package:
///
///   mopsy setup [--yes]     copy this folder to %LOCALAPPDATA%\Programs\Mopsy, put it on the user's PATH, add a
///                           Start menu entry, start the tray at sign-in, and start it now. Asks first unless --yes.
///   mopsy remove --yes      undo all of that; settings and history stay
///
/// Double-clicking mopsy.exe (bare, in a console of its own) runs setup the first time and opens the tray after.
enum WindowsSetupCommand {
    static func run(_ args: [String]) -> Int32? {
        if args.first == "setup" { return setup(yes: args.contains("--yes"), waitAtEnd: TrayInstance.ownsConsole) }
        guard args.isEmpty, TrayInstance.ownsConsole else { return nil }
        // Started from Explorer: without this the console flashes up and closes before anything can be read.
        if WindowsSetup.sameFolder(currentFolder, installFolder) { return WindowsTrayCommand.run(["tray"]) }
        return setup(yes: false, waitAtEnd: true)
    }

    static var env: [String: String] { ProcessInfo.processInfo.environment }
    static var installFolder: String {
        WindowsSetup.installFolder(localAppData: env["LOCALAPPDATA"] ?? NSHomeDirectory() + "\\AppData\\Local")
    }
    static var shortcutPath: String {
        WindowsSetup.shortcut(appData: env["APPDATA"] ?? NSHomeDirectory() + "\\AppData\\Roaming")
    }
    static var currentFolder: String { (executablePath() as NSString).deletingLastPathComponent }

    static func pause() {
        print(tr("\n按回车键关闭这个窗口。", "\nPress Enter to close this window."), terminator: "")
        _ = readLine()
    }

    static func setup(yes: Bool, waitAtEnd: Bool) -> Int32 {
        let dest = installFolder, exe = dest + "\\mopsy.exe"
        print("Mopsy \(SweepCommands.version)\n")
        print(tr("""
        要把 Mopsy 装到这台电脑上：
          • 复制到 \(dest)
          • 把这个文件夹加到你的 PATH（新开的终端里就能用 mopsy 命令）
          • 开始菜单里加一个 Mopsy，登录 Windows 时在通知区域启动
          • 现在就启动
        不需要管理员权限；以后用 mopsy remove --yes 可以全部撤销。
        """, """
        This installs Mopsy for you:
          • copies it to \(dest)
          • adds that folder to your PATH (new terminals know the mopsy command)
          • adds Mopsy to the Start menu, and starts it in the notification area when you sign in
          • starts it now
        No administrator rights needed; mopsy remove --yes undoes all of it.
        """))
        if !yes {
            print(tr("\n安装？[Y/n] ", "\nInstall? [Y/n] "), terminator: "")
            let answer = (readLine() ?? "n").trimmingCharacters(in: .whitespaces).lowercased()
            guard answer.isEmpty || answer.hasPrefix("y") || answer == "是" else {
                print(tr("没有安装。", "Nothing was installed."))
                if waitAtEnd { pause() }
                return 1
            }
        }
        var problems: [String] = []
        let opts = TrayOptions([])
        if TrayInstance.isRunning(opts) { TrayInstance.signal(opts, .quit, wait: true) }
        if !WindowsSetup.sameFolder(currentFolder, dest) {
            if let failed = copyFolder(from: currentFolder, to: dest) { problems.append(failed) }
        }
        if let path = UserPath.folders {
            if let changed = WindowsSetup.adding(dest, to: path), !UserPath.set(changed) { problems.append(tr("没能把它加到 PATH", "couldn't add it to PATH")) }
        } else {
            problems.append(tr("读不到你的 PATH", "couldn't read your PATH"))
        }
        if !Shortcut.create(at: shortcutPath, target: exe, arguments: "tray", description: "Mopsy") {
            problems.append(tr("没能加到开始菜单", "couldn't add the Start menu entry"))
        }
        if !Autostart.set(TrayOptions.autostartCommand(exe: exe)) { problems.append(tr("没能设置登录时启动", "couldn't set it to start at sign-in")) }
        let started = TrayInstance.startDetached(["tray"], exe: exe)
        if !started { problems.append(tr("没能启动托盘", "couldn't start the tray")) }

        if problems.isEmpty {
            print(tr("""

            ✓ 装好了。Mopsy 在通知区域（任务栏右下角，可能收在 ^ 里）：单击图标打开面板，右键打开菜单。
              新开一个终端就能用 mopsy 命令，比如 mopsy sweep；接入 AI agent：mopsy mcp config
            """, """

            ✓ Installed. Mopsy is in the notification area (bottom right of the taskbar, maybe under ^): click its icon
              for the panel, right-click for the menu. Open a new terminal to use the mopsy command, e.g. mopsy sweep;
              to connect an AI agent: mopsy mcp config
            """))
        } else {
            print(tr("\n装了一部分，这些没成功：", "\nPartly installed; these failed: ") + problems.joined(separator: tr("；", "; ")))
        }
        if waitAtEnd { pause() }
        return problems.isEmpty ? 0 : 1
    }

    /// Copies every file of `src` into `dest`. A file that is in use (an agent's `mopsy mcp` running from the old
    /// copy) can't be overwritten but can be renamed, so it is moved aside first. Returns what went wrong, if anything.
    static func copyFolder(from src: String, to dest: String) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: dest, withIntermediateDirectories: true)
            for old in (try? fm.contentsOfDirectory(atPath: dest)) ?? [] where old.hasSuffix(".old") {
                try? fm.removeItem(atPath: dest + "\\" + old)
            }
            for name in try fm.contentsOfDirectory(atPath: src) {
                let from = src + "\\" + name, to = dest + "\\" + name
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: from, isDirectory: &isDir), !isDir.boolValue else { continue }
                if fm.fileExists(atPath: to) {
                    if (try? fm.removeItem(atPath: to)) == nil {
                        try fm.moveItem(atPath: to, toPath: to + ".\(UUID().uuidString.prefix(6)).old")
                    }
                }
                try fm.copyItem(atPath: from, toPath: to)
            }
            return nil
        } catch {
            return tr("复制失败：\(error.localizedDescription)", "copying failed: \(error.localizedDescription)")
        }
    }

    /// Ends every other mopsy.exe started from `folder`, and waits (up to 5 s) until they are gone.
    static func endCopies(in folder: String) -> Int {
        let me = getpid()
        func copies() -> [Proc] {
            ProcTable.snapshot(.usage).procs.values.filter {
                $0.pid != me && WindowsSetup.sameFolder(($0.path as NSString).deletingLastPathComponent, folder)
            }
        }
        let found = copies()
        for p in found where startTime(of: p.pid) == p.startTime { _ = kill(p.pid, SIGTERM) }
        for _ in 0..<50 where !copies().isEmpty { Thread.sleep(forTimeInterval: 0.1) }
        return found.count
    }

    /// `mopsy remove` on Windows.
    static func remove(yes: Bool) -> Int32 {
        let dest = installFolder
        guard WindowsSetup.sameFolder(currentFolder, dest) || FileManager.default.fileExists(atPath: dest + "\\mopsy.exe") else {
            print(tr("Mopsy 没有装在 \(dest)。这份在 \(currentFolder)：退出 mopsy 后直接删掉这个文件夹即可。",
                     "Mopsy isn't installed in \(dest). This copy is in \(currentFolder): quit mopsy and delete that folder."))
            return 0
        }
        guard yes else {
            print(tr("会停止托盘，删除 \(dest)、开始菜单项、登录启动项和 PATH 里的这一项；设置和清理记录（\(Paths.supportDir.path)）会保留。确认请运行：mopsy remove --yes",
                     "This stops the tray and removes \(dest), the Start menu entry, the sign-in entry and the PATH entry; settings and history (\(Paths.supportDir.path)) are kept. To confirm: mopsy remove --yes"))
            return 3
        }
        let opts = TrayOptions([])
        if TrayInstance.isRunning(opts) { TrayInstance.signal(opts, .quit, wait: true) }
        // Anything else still running from the folder (a tray that was just starting, agents' mopsy mcp) would keep
        // its files from being deleted.
        let others = endCopies(in: dest)
        if others > 0 { print(tr("已结束 \(others) 个还在从 \(dest) 运行的 mopsy。", "Ended \(others) mopsy still running from \(dest).")) }
        Autostart.remove()
        try? FileManager.default.removeItem(atPath: shortcutPath)
        if let path = UserPath.folders, let changed = WindowsSetup.removing(dest, from: path) { _ = UserPath.set(changed) }
        // This exe may be one of the files: a short-lived cmd deletes the folder once we have exited.
        let script = "ping -n 3 127.0.0.1 >nul & rmdir /s /q \"\(dest)\""
        _ = TrayInstance.startDetachedCommand("cmd.exe /d /c \"\(script)\"")
        print(tr("已移除。\(dest) 会在几秒后删除。", "Removed. \(dest) is deleted in a few seconds."))
        return 0
    }
}
#endif
