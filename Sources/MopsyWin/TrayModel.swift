import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyTray

/// The notification-area icon's pixels: the Linux tray's drawing (`TrayIcon`), as a 32-bit DIB wants them.
public enum IconBitmap {
    /// Windows' small-icon size at `dpi`: 16 px at 100 %, 20 at 125 %, 24 at 150 %, 32 at 200 %.
    public static func size(dpi: UInt32) -> Int { max(16, Int((16 * Double(dpi) / 96).rounded())) }

    /// DirectWrite's locale for the interface language, which picks the right CJK glyphs in font fallback.
    public static func localeName(_ lang: Language) -> String {
        switch lang {
        case .system, .en: return "en-us"
        case .zh: return "zh-cn"
        case .zhHant: return "zh-tw"
        default: return lang.rawValue.lowercased()
        }
    }

    /// BGRA rows top to bottom, straight alpha (icons are not premultiplied).
    public static func bgra(percent: Int, level: PressureLevel, size: Int, light: Bool) -> [UInt8] {
        var px = TrayIcon.pixels(size: size, percent: percent, level: level, light: light)
        var i = 0
        while i < px.count {
            let a = px[i], r = px[i + 1], g = px[i + 2], b = px[i + 3]
            px[i] = b; px[i + 1] = g; px[i + 2] = r; px[i + 3] = a
            i += 4
        }
        return px
    }
}

/// What the icon shows and its tooltip, from the panel's state. Equal looks need no redraw.
public struct TrayLook: Equatable {
    public var percent: Int
    public var level: PressureLevel
    public var tooltip: String

    public init(_ s: Panel.Snapshot) {
        let risk: PressureLevel = s.risk.level == .critical ? .critical : s.risk.level == .high ? .warning : .normal
        let st = s.stats
        percent = TrayIcon.percent(st.memoryFraction)
        level = max(st.pressure, risk)
        let rate = formatBytes(UInt64(max(0, s.paging)))
        let paging = s.paging < 1_048_576 ? tr("换页很少", "paging low") : tr("换页 \(rate)/秒", "paging \(rate)/s")
        let swap = st.swapTotal == 0 ? tr("页面文件未用", "Page file unused")
            : tr("页面文件 \(formatBytes(st.swapUsed)) / \(formatBytes(st.swapTotal))", "Page file \(formatBytes(st.swapUsed)) / \(formatBytes(st.swapTotal))")
        var tip = tr("Mopsy · 内存 \(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory))（\(percent)%）",
                     "Mopsy · Memory \(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory)) (\(percent)%)")
        tip += "\n\(swap) · \(paging)"
        if !s.pending.isEmpty {
            tip += "\n" + tr("\(s.pending.count) 个请求等你批准", "\(plural(s.pending.count, "request", "requests")) waiting for you")
        }
        // The shell cuts a tooltip at 127 characters.
        tooltip = tip.count > 127 ? String(tip.prefix(126)) + "…" : tip
    }
}

/// The right-click menu: the Linux tray's menu (`TrayMenu`) as Win32 menu items with numeric command ids.
public enum WinMenu {
    public indirect enum Entry: Equatable {
        case item(id: UInt32, label: String, enabled: Bool)
        case separator
        case submenu(label: String, [Entry])
    }

    /// What a menu id does: the Linux menu's actions (`showPanel` opens the flyout), plus opening the web panel,
    /// the one item Windows adds.
    public enum Action: Equatable { case tray(TrayAction), openWeb }

    public static let firstID: UInt32 = 100

    public static func build(_ items: [TrayMenuItem]) -> (entries: [Entry], actions: [UInt32: Action]) {
        var next = firstID
        var actions: [UInt32: Action] = [:]
        func add(_ label: String, enabled: Bool, _ action: Action?) -> Entry {
            let id = next
            next += 1
            if let action { actions[id] = action }
            return .item(id: id, label: escape(label), enabled: enabled && action != nil)
        }
        func convert(_ items: [TrayMenuItem]) -> [Entry] {
            items.flatMap { i -> [Entry] in
                if i.separator { return [.separator] }
                if !i.children.isEmpty { return [.submenu(label: escape(i.label), convert(i.children))] }
                let entry = add(i.label, enabled: i.enabled, i.action.map(Action.tray))
                return i.key == "open" ? [entry, add(tr("在浏览器里打开", "Open in browser"), enabled: true, .openWeb)] : [entry]
            }
        }
        return (convert(items), actions)
    }

    /// `&` marks a menu mnemonic; a literal one is doubled.
    public static func escape(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&&") }
}

/// `mopsy tray` on Windows: what was asked, and the names a running tray is found by.
public struct TrayOptions: Equatable {
    public enum Command: Equatable { case run, install, uninstall, stop }
    public var command: Command = .run
    /// Made-up data (PanelDemo), nothing real is acted on; a separate instance from the real tray.
    public var demo = false
    /// Show the flyout once started (not at sign-in).
    public var open = true
    /// Stay attached to the console (CI, debugging); otherwise a tray started from a terminal moves to the background.
    public var foreground = false

    public init(_ args: [String]) {
        if args.contains("--install") { command = .install }
        else if args.contains("--uninstall") { command = .uninstall }
        else if args.contains("--stop") { command = .stop }
        demo = args.contains("--demo")
        open = !args.contains("--no-open")
        foreground = args.contains("--foreground") || demo
    }

    /// Per session (the `Local\` namespace), so another user signed in on the same PC runs their own.
    public var mutexName: String { demo ? #"Local\Mopsy.Tray.Demo"# : #"Local\Mopsy.Tray"# }
    /// The hidden window's class: a second `mopsy tray` finds the first by it.
    public var windowClass: String { demo ? "MopsyTrayDemo" : "MopsyTray" }

    /// What a second `mopsy tray` asks of the running one.
    public enum Signal: Equatable { case show, quit }
    public var signal: Signal? {
        switch command {
        case .run: return .show
        case .stop: return .quit
        case .install, .uninstall: return nil
        }
    }

    /// The command line run at sign-in: no flyout, in the background.
    public static func autostartCommand(exe: String) -> String { "\"\(exe)\" tray --no-open" }
    public static let runKey = #"Software\Microsoft\Windows\CurrentVersion\Run"#
    public static let runValue = "Mopsy"
}
