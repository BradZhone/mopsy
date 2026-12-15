import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel

/// What a menu item does when clicked. These are all the tray can do; everything else stays in the panel.
public enum TrayAction: Equatable {
    case approve(String), deny(String)
    /// The leftovers shown when the menu was built: the click is the confirmation, as with the Mac panel's 清理 button.
    case clean([String])
    case pause(String), resume(String)
    case showPanel, quit
}

/// One menu entry. `key` names what it is (e.g. `clean:leftovers:123@…`), so its D-Bus id stays the same while it is
/// shown, and an id from an older layout never points at a different action.
public struct TrayMenuItem: Equatable {
    public var key: String
    public var label: String
    public var enabled = true
    public var separator = false
    /// A freedesktop icon name from the user's theme, shown before the label by hosts that draw menu icons.
    public var icon: String?
    public var action: TrayAction?
    public var children: [TrayMenuItem] = []

    public init(_ key: String, _ label: String, enabled: Bool = true, icon: String? = nil, action: TrayAction? = nil, children: [TrayMenuItem] = []) {
        self.key = key; self.label = label; self.enabled = enabled; self.icon = icon; self.action = action; self.children = children
    }

    static func separator(_ key: String) -> TrayMenuItem {
        var s = TrayMenuItem(key, "")
        s.separator = true
        return s
    }
}

/// Builds the tray menu from the panel's state. Pure, so tests can feed it made-up state.
public enum TrayMenu {
    public static func items(_ s: Panel.Snapshot) -> [TrayMenuItem] {
        var out = [TrayMenuItem("header", header(s), enabled: false)]
        if s.risk.level != .none { out.append(TrayMenuItem("headline", "⚠ " + s.risk.headline, enabled: false)) }
        out.append(.separator("sep-top"))

        if !s.pending.isEmpty {
            out.append(TrayMenuItem("pending", tr("等你批准 (\(s.pending.count))", "Waiting for you (\(s.pending.count))"),
                                    children: s.pending.map(request)))
        }
        let resources = s.resources ?? []
        let leftovers = resources.filter(isCleanable)
        if !leftovers.isEmpty {
            let freed = leftovers.reduce(UInt64(0)) { $0 + $1.cost.memory }
            out.append(TrayMenuItem("leftovers", tr("可清理的残留 (\(leftovers.count)) · 可腾出 \(formatBytes(freed))",
                                                    "Leftovers to clean (\(leftovers.count)) · frees \(formatBytes(freed))"),
                                    children: [TrayMenuItem("clean-all", tr("全部清理", "Clean up all"), icon: "edit-clear", action: .clean(leftovers.map(\.id))),
                                               .separator("sep-leftovers")]
                                        + leftovers.map { r in
                                            TrayMenuItem("clean:" + r.id, tr("清理「\(short(r.title))」· \(formatBytes(r.cost.memory))",
                                                                             "Clean up “\(short(r.title))” · \(formatBytes(r.cost.memory))"),
                                                         action: .clean([r.id]))
                                        }))
        }
        let jobs = resources.filter { $0.plugin == "jobs" && ($0.action("pause") != nil || $0.action("resume") != nil) }
        if !jobs.isEmpty {
            out.append(TrayMenuItem("jobs", tr("正在跑的任务", "Running tasks"), children: jobs.map { r in
                let size = formatBytes(r.cost.memory)
                return r.action("resume") != nil
                    ? TrayMenuItem("resume:" + r.id, tr("继续「\(short(r.title))」（已暂停）· \(size)", "Resume “\(short(r.title))” (paused) · \(size)"), icon: "media-playback-start", action: .resume(r.id))
                    : TrayMenuItem("pause:" + r.id, tr("暂停「\(short(r.title))」· \(size)", "Pause “\(short(r.title))” · \(size)"), icon: "media-playback-pause", action: .pause(r.id))
            }))
        }
        if s.resources == nil {
            out.append(TrayMenuItem("scanning", tr("正在扫描…", "Scanning…"), enabled: false))
        } else if s.pending.isEmpty && leftovers.isEmpty && jobs.isEmpty {
            out.append(TrayMenuItem("nothing", tr("没有需要处理的东西", "Nothing needs attention"), enabled: false))
        }

        out.append(.separator("sep-bottom"))
        out.append(TrayMenuItem("open", tr("打开面板", "Open the panel"), icon: "utilities-system-monitor", action: .showPanel))
        out.append(TrayMenuItem("quit", tr("退出", "Quit"), icon: "application-exit", action: .quit))
        return out
    }

    public static func header(_ s: Panel.Snapshot) -> String {
        let paging = formatBytes(UInt64(max(0, s.paging)))
        return tr("内存 \(formatBytes(s.stats.memoryUsed)) / \(formatBytes(s.stats.totalMemory)) · 换页 \(paging)/s",
                  "Memory \(formatBytes(s.stats.memoryUsed)) / \(formatBytes(s.stats.totalMemory)) · paging \(paging)/s")
    }

    /// A leftover the Mac panel's 清理 button would end: one with a clean-up action that isn't "info only".
    static func isCleanable(_ r: Resource) -> Bool {
        r.plugin == "leftovers" && r.action("end") != nil && r.suggestion?.strength != .info
    }

    static func request(_ p: PendingAction) -> TrayMenuItem {
        var children: [TrayMenuItem] = []
        if let why = p.reason { children.append(TrayMenuItem("why:" + p.id, tr("理由：", "Why: ") + short(why, 80), enabled: false)) }
        // Approving something that can lose data takes the page's own confirmation, never one menu click.
        if p.risk == .destructive {
            children.append(TrayMenuItem("in-panel:" + p.id, tr("在面板里处理…", "Handle in the panel…"), action: .showPanel))
        } else {
            children.append(TrayMenuItem("approve:" + p.id, tr("批准", "Approve"), action: .approve(p.id)))
            children.append(TrayMenuItem("deny:" + p.id, tr("拒绝", "Deny"), action: .deny(p.id)))
        }
        return TrayMenuItem("request:" + p.id, tr("\(p.agent)：\(p.actionTitle)「\(short(p.resourceTitle))」",
                                                  "\(p.agent): \(p.actionTitle) “\(short(p.resourceTitle))”"), children: children)
    }

    static func short(_ s: String, _ max: Int = 48) -> String {
        s.count <= max ? s : String(s.prefix(max - 1)) + "…"
    }
}

extension StatusNotifierItem.Look {
    /// The icon's colour follows memory pressure and the diagnosis; it asks for attention while agents wait or memory is critical.
    public init(_ s: Panel.Snapshot) {
        let risk: PressureLevel = s.risk.level == .critical ? .critical : s.risk.level == .high ? .warning : .normal
        let level = max(s.stats.pressure, risk)
        let st = s.stats, percent = TrayIcon.percent(st.memoryFraction)
        let paging = formatBytes(UInt64(max(0, s.paging)))
        var tip = tr("内存 \(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory))（\(percent)%）· 压力\(st.pressure.label)",
                     "Memory \(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory)) (\(percent)%) · pressure \(st.pressure.label.lowercased())")
        tip += "\n" + tr("交换区 \(formatBytes(st.swapUsed)) / \(formatBytes(st.swapTotal)) · 换页 \(paging)/s",
                         "Swap \(formatBytes(st.swapUsed)) / \(formatBytes(st.swapTotal)) · paging \(paging)/s")
        if s.risk.level != .none { tip += "\n⚠ " + s.risk.headline }
        if !s.pending.isEmpty { tip += "\n" + tr("\(s.pending.count) 个 agent 请求等你批准", "\(plural(s.pending.count, "agent request", "agent requests")) waiting for you") }
        self.init(needsAttention: !s.pending.isEmpty || level == .critical, percent: percent, level: level, tooltip: tip)
    }
}
