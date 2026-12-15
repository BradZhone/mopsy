import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyTray

/// What the flyout shows, from the panel's state: the Mac panel's sections that Windows has. Pure, so tests can feed
/// it made-up state; `FlyoutLayout` places it and the Windows code only draws.
public struct FlyoutContent: Equatable {
    public struct Bar: Equatable {
        public var label, value: String
        /// Nil: a value without a bar.
        public var fraction: Double?
        public var ink: Ink
    }

    public struct Row: Equatable {
        public var key: String
        public var title: String
        public var subtitle: String?
        public var value: String?
        public var dot: Ink?
        public var indent = false
        /// The question of a confirm step showing on this row, beside its Yes and Cancel buttons.
        public var question: String?
        public var questionInk: Ink = .text
        public var buttons: [FlyoutButton] = []
        /// The whole row is a button (a server, opened in place).
        public var whole: FlyoutButton?
    }

    public struct Section: Equatable {
        public var key, title: String
        public var note: String?
        /// A button in the section's title line ("Clean all"), with its confirm step.
        public var action: FlyoutButton?
        public var question: String?
        public var questionButtons: [FlyoutButton] = []
        public var rows: [Row] = []
        /// Shown when there are no rows.
        public var empty: String?
    }

    public var title: String
    public var pill: String
    public var pillInk: Ink
    public var bars: [Bar]
    public var diagnosis: String
    public var diagnosisInk: Ink
    public var sections: [Section]
    public var status: String?
    public var footer: [FlyoutButton]

    /// Every leftover the Mac panel's 清理 button (and the Linux menu) would end.
    public static func cleanable(_ resources: [Resource]) -> [Resource] {
        resources.filter { $0.plugin == "leftovers" && $0.action("end") != nil && $0.suggestion?.strength != .info }
    }

    public static func make(_ s: Panel.Snapshot, cpu: Double?, servers: [FlyoutServer], serverItems: [FlyoutServerItem],
                            state: FlyoutState) -> FlyoutContent {
        let st = s.stats
        let pressureInk: Ink = st.pressure == .critical ? .critical : st.pressure == .warning ? .warning : .ok
        let paging = formatBytes(UInt64(max(0, s.paging)))
        var bars = [
            Bar(label: tr("内存", "Memory"), value: "\(TrayIcon.percent(st.memoryFraction))%", fraction: st.memoryFraction, ink: pressureInk),
            Bar(label: tr("页面文件", "Page file"), value: st.swapTotal == 0 ? tr("未用", "none") : "\(formatBytes(st.swapUsed)) / \(formatBytes(st.swapTotal))",
                fraction: st.swapTotal == 0 ? 0 : Double(st.swapUsed) / Double(st.swapTotal), ink: .accent),
        ]
        if let cpu { bars.append(Bar(label: "CPU", value: String(format: "%.0f%%", cpu * 100), fraction: cpu, ink: .accent)) }
        bars.append(Bar(label: tr("换页", "Paging"), value: s.paging < 1_048_576 ? tr("很少", "low") : tr("\(paging)/秒", "\(paging)/s"), fraction: nil, ink: .text))

        let diagnosis: String, diagnosisInk: Ink
        switch s.risk.level {
        case .none: diagnosis = tr("内存够用，没有发现会让电脑变慢的东西", "Memory is fine; nothing is slowing this PC down"); diagnosisInk = .secondary
        case .high: diagnosis = "⚠ " + s.risk.headline; diagnosisInk = .warning
        case .critical: diagnosis = "⚠ " + s.risk.headline; diagnosisInk = .critical
        }

        let b = Builder(state: state)
        let resources = s.resources ?? []
        var sections: [Section] = []
        if !s.pending.isEmpty { sections.append(b.requests(s.pending)) }
        sections.append(b.leftovers(cleanable(resources), scanning: s.resources == nil))
        let jobs = resources.filter { $0.plugin == "jobs" && !$0.actions.isEmpty }
        if !jobs.isEmpty { sections.append(b.plugin("jobs", tr("正在跑的任务", "Running tasks"), nil, jobs)) }
        let apps = resources.filter { $0.plugin == "apps" }.sorted { $0.cost.memory > $1.cost.memory }
        if !apps.isEmpty { sections.append(b.plugin("apps", tr("按内存排的 App", "Apps by memory"), nil, Array(apps.prefix(6)))) }
        let ai = resources.filter { $0.plugin == "ai-agents" || $0.plugin == "local-models" }
        if !ai.isEmpty || !s.tasks.isEmpty {
            var section = b.plugin("ai", tr("AI 工具", "AI tools"), tr("会话和本地模型", "Sessions and local models"), ai)
            section.rows += s.tasks.map { t in
                Row(key: "task:" + t.id, title: t.name,
                    subtitle: t.expectedBytes.map { b in tr("\(t.agent) · 预计 \(formatBytes(b))", "\(t.agent) · expects \(formatBytes(b))") } ?? t.agent,
                    value: t.priority == .low ? tr("低优先级", "low priority") : nil)
            }
            sections.append(section)
        }
        let dev = resources.filter { ["dev-services", "vms", "containers"].contains($0.plugin) }
        if !dev.isEmpty { sections.append(b.plugin("dev", tr("开发服务与容器", "Dev services and containers"), nil, dev)) }
        let disk = resources.filter { $0.plugin == "disk" }
        if !disk.isEmpty {
            let total = disk.reduce(UInt64(0)) { $0 + ($1.cost.disk ?? 0) }
            sections.append(b.plugin("disk", tr("开发缓存", "Developer caches"), tr("共 \(formatBytes(total))，都能重建", "\(formatBytes(total)) in total, all rebuildable"), disk))
        }
        if !servers.isEmpty { sections.append(b.servers(servers, items: serverItems)) }

        return FlyoutContent(
            title: tr("内存 \(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory))", "Memory \(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory))"),
            pill: tr("压力\(st.pressure.label)", "Pressure: \(st.pressure.label.lowercased())"), pillInk: pressureInk,
            bars: bars, diagnosis: diagnosis, diagnosisInk: diagnosisInk, sections: sections, status: state.status,
            footer: [FlyoutButton("open-web", tr("在浏览器里打开", "Open in browser"), .openWeb),
                     FlyoutButton("quit", tr("退出 Mopsy", "Quit Mopsy"), .quit)])
    }

    /// Builds rows, swapping a button for its confirm step while that is showing.
    struct Builder {
        let state: FlyoutState

        func confirmable(_ row: inout Row, _ buttons: [FlyoutButton]) {
            if state.busy.contains(where: { k in buttons.contains { $0.key == k } }) {
                row.question = tr("正在处理…", "Working…")
                row.questionInk = .secondary
                return
            }
            guard let asking = buttons.first(where: { $0.key == state.confirming }), let question = asking.confirm else {
                row.buttons = buttons
                return
            }
            row.question = question
            row.questionInk = asking.style == .danger ? .critical : .text
            row.buttons = Self.confirmStep(asking)
        }

        /// Yes (the same command, now confirmed) and Cancel.
        static func confirmStep(_ asking: FlyoutButton) -> [FlyoutButton] {
            var yes = FlyoutButton("yes:" + asking.key, tr("确定", "Yes"), confirmed(asking.command), style: asking.style == .danger ? .danger : .primary)
            yes.confirm = nil
            return [yes, FlyoutButton("cancel:" + asking.key, tr("取消", "Cancel"), .cancel)]
        }

        static func confirmed(_ c: FlyoutCommand) -> FlyoutCommand {
            switch c {
            case .act(let id, let action, _): return .act(id: id, action: action, confirmed: true)
            case .answer(let id, let approve, _): return .answer(id: id, approve: approve, confirmed: true)
            case .serverAnswer(let server, let id, let approve, _): return .serverAnswer(server: server, id: id, approve: approve, confirmed: true)
            default: return c
            }
        }

        /// A question for an action above 可撤销, which the broker only runs for the user once confirmed.
        static func question(_ a: ActionDescriptor) -> String? {
            switch a.risk {
            case .observe, .reversible: return nil
            case .restartable: return tr("\(a.title)？", "\(a.title)?")
            case .destructive: return tr("\(a.title)？可能丢数据", "\(a.title)? May lose data")
            }
        }

        func requests(_ pending: [PendingAction]) -> Section {
            var section = Section(key: "pending", title: tr("等你批准", "Waiting for you"), note: tr("agent 的请求", "agents' requests"))
            for p in pending {
                var row = Row(key: "request:" + p.id, title: tr("\(p.agent)：\(p.actionTitle)「\(p.resourceTitle)」", "\(p.agent): \(p.actionTitle) “\(p.resourceTitle)”"),
                              subtitle: p.reason.map { r in tr("理由：\(r)", "Why: \(r)") } ?? p.risk.label)
                let destructive = p.risk == .destructive
                confirmable(&row, [
                    FlyoutButton("approve:" + p.id, tr("批准", "Approve"), .answer(id: p.id, approve: true, confirmed: false),
                                 style: destructive ? .danger : .primary, confirm: destructive ? tr("批准？可能丢数据", "Approve? May lose data") : nil),
                    FlyoutButton("deny:" + p.id, tr("拒绝", "Deny"), .answer(id: p.id, approve: false, confirmed: false)),
                ])
                section.rows.append(row)
            }
            return section
        }

        func leftovers(_ items: [Resource], scanning: Bool) -> Section {
            let total = items.reduce(UInt64(0)) { $0 + $1.cost.memory }
            var section = Section(key: "leftovers", title: tr("可以清理", "Ready to clean"),
                                  note: items.isEmpty ? nil : tr("约 \(formatBytes(total))", "about \(formatBytes(total))"))
            section.empty = scanning ? tr("正在扫描…", "Scanning…") : tr("没有发现需要清理的残留进程", "No leftover processes to clean")
            if items.count > 1 {
                let all = FlyoutButton("clean-all", tr("全部清理 (\(items.count))", "Clean all (\(items.count))"), .clean(ids: items.map(\.id)),
                                       style: .primary, confirm: tr("清理 \(items.count) 项，约 \(formatBytes(total))？", "Clean \(plural(items.count, "item", "items")), about \(formatBytes(total))?"))
                if state.busy.contains(all.key) {
                    section.question = tr("正在清理…", "Cleaning…")
                } else if state.confirming == all.key {
                    section.question = all.confirm
                    section.questionButtons = Self.confirmStep(all)
                } else {
                    section.action = all
                }
            }
            section.rows = items.prefix(8).map { resourceRow($0) }
            return section
        }

        func plugin(_ key: String, _ title: String, _ note: String?, _ items: [Resource]) -> Section {
            Section(key: key, title: title, note: note, rows: items.prefix(8).map { resourceRow($0) })
        }

        func resourceRow(_ r: Resource) -> Row {
            var sub = r.subtitle ?? r.suggestion?.reasons.first
            if let cpu = r.cost.cpu, cpu >= 1 { sub = (sub.map { $0 + " · " } ?? "") + "CPU \(Int(cpu))%" }
            let value = r.cost.memory > 0 ? formatBytes(r.cost.memory) : (r.cost.disk ?? 0) > 0 ? formatBytes(r.cost.disk!) : nil
            var row = Row(key: "resource:" + r.id, title: r.title, subtitle: sub, value: value)
            confirmable(&row, r.actions.filter { $0.risk > .observe }.map { a in
                FlyoutButton("act:\(r.id):\(a.id)", a.title, .act(id: r.id, action: a.id, confirmed: false),
                             style: a.risk == .destructive ? .danger : .normal, confirm: Self.question(a))
            })
            return row
        }

        func servers(_ servers: [FlyoutServer], items: [FlyoutServerItem]) -> Section {
            var section = Section(key: "servers", title: tr("服务器", "Servers"), note: tr("通过 SSH；mopsy remote add 添加", "over SSH; add with mopsy remote add"))
            for s in servers {
                let opened = state.openedServer == s.name
                var row = Row(key: "server:" + s.name, title: (opened ? "▾ " : "▸ ") + s.name)
                row.dot = s.status == "error" ? .critical : s.status != "ok" ? .tertiary : s.risk == "critical" ? .critical : s.risk == "high" ? .warning : .ok
                if s.status == "ok" {
                    var sub = s.leftovers > 0 ? tr("\(s.leftovers) 个残留", "\(plural(s.leftovers, "leftover", "leftovers"))") : tr("没有残留", "no leftovers")
                    if s.pending > 0 { sub += tr(" · \(s.pending) 个等你批准", " · \(s.pending) waiting") }
                    row.subtitle = sub
                    row.value = "\(formatBytes(s.memoryUsed)) / \(formatBytes(s.memoryTotal))"
                } else {
                    row.subtitle = s.status == "error" ? (s.error ?? "") : tr("连接中…", "Connecting…")
                }
                row.whole = FlyoutButton("server:" + s.name, "", .toggleServer(s.name), style: .row)
                section.rows.append(row)
                guard opened else { continue }
                if items.isEmpty {
                    section.rows.append(Row(key: "server-empty:" + s.name, title: s.status == "ok" ? tr("没有需要处理的东西", "Nothing needs attention") : (s.error ?? tr("连接中…", "Connecting…")), indent: true))
                }
                for item in items { section.rows.append(serverRow(item, on: s.name)) }
            }
            return section
        }

        func serverRow(_ item: FlyoutServerItem, on server: String) -> Row {
            var row = Row(key: "sitem:\(server):\(item.id)", title: item.title, subtitle: item.subtitle, value: item.memory > 0 ? formatBytes(item.memory) : nil, indent: true)
            switch item.kind {
            case .request(let agent):
                row.title = tr("\(agent)：\(item.title)", "\(agent): \(item.title)")
                let destructive = item.risk >= RiskTier.destructive.rawValue
                confirmable(&row, [
                    FlyoutButton("sapprove:\(server):\(item.id)", tr("批准", "Approve"), .serverAnswer(server: server, id: item.id, approve: true, confirmed: false),
                                 style: destructive ? .danger : .primary, confirm: destructive ? tr("批准？可能丢数据", "Approve? May lose data") : nil),
                    FlyoutButton("sdeny:\(server):\(item.id)", tr("拒绝", "Deny"), .serverAnswer(server: server, id: item.id, approve: false, confirmed: false)),
                ])
            case .leftover(let action, let title):
                confirmable(&row, [FlyoutButton("sact:\(server):\(item.id)", title, .serverAct(server: server, id: item.id, action: action),
                                                style: item.risk >= RiskTier.destructive.rawValue ? .danger : .normal,
                                                confirm: tr("在 \(server) 上\(title)？", "\(title) on \(server)?"))])
            }
            return row
        }
    }
}
