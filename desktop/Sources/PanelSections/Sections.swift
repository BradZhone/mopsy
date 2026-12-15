import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel

/// What the panel window shows, built from `Panel.Snapshot` without any UI, so it can be tested anywhere: the
/// header, agents' requests, and one section per kind of resource in the menu bar panel's order.
public enum Sections {
    /// The header: bars and the one-line diagnosis.
    public struct Header: Equatable {
        public var memory: Bar, swap: Bar, paging: Bar
        /// "Memory pressure: normal" when nothing is wrong, else the diagnosis.
        public var headline: String
        public var detail: String?
        public var level: Level
        /// What the tray icon shows: "72%".
        public var percent: Int
    }

    public enum Level: String, Equatable { case ok, warning, critical }

    public struct Bar: Equatable {
        public var label: String, value: String
        public var fraction: Double
        public var level: Level
    }

    public static func header(_ s: Panel.Snapshot) -> Header {
        let st = s.stats
        func level(_ f: Double) -> Level { f > 0.9 ? .critical : f > 0.75 ? .warning : .ok }
        let memory = Bar(label: tr("内存", "Memory"), value: "\(formatBytes(st.memoryUsed)) / \(formatBytes(st.totalMemory))",
                         fraction: st.memoryFraction, level: level(st.memoryFraction))
        let swapFraction = st.swapTotal == 0 ? 0 : Double(st.swapUsed) / Double(st.swapTotal)
        let swap = Bar(label: tr("交换区", "Swap"), value: st.swapTotal == 0 ? tr("未用", "none") : "\(formatBytes(st.swapUsed)) / \(formatBytes(st.swapTotal))",
                       fraction: swapFraction, level: swapFraction > 0.75 ? .warning : .ok)
        // As the web panel: full at 64 MB/s; past 2 MB/s it shows, past 15 MB/s the machine lags.
        let rate = max(0, s.paging)
        let paging = Bar(label: tr("换页", "Paging"), value: rate < 1_048_576 ? tr("很少", "low") : tr("\(formatBytes(UInt64(rate)))/秒", "\(formatBytes(UInt64(rate)))/s"),
                         fraction: min(1, rate / Double(64 << 20)), level: rate > Double(15 << 20) ? .critical : rate > Double(2 << 20) ? .warning : .ok)
        let risk: Level = s.risk.level == .critical ? .critical : s.risk.level == .high ? .warning : .ok
        let pressure: Level = st.pressure == .critical ? .critical : st.pressure == .warning ? .warning : .ok
        let headline = s.risk.level != .none ? s.risk.headline : tr("内存压力：\(st.pressure.label)", "Memory pressure: \(st.pressure.label)")
        return Header(memory: memory, swap: swap, paging: paging, headline: headline, detail: s.risk.level != .none ? s.risk.detail : nil,
                      level: max(risk, pressure), percent: Int((st.memoryFraction * 100).rounded()))
    }

    // MARK: Requests

    public struct Request: Identifiable, Equatable {
        public var id: String, agent: String, action: String, resource: String, reason: String?
        public var risk: RiskTier, riskLabel: String
        /// Approving it can lose data: it takes an explicit confirmation, as in the menu bar app and the web panel.
        public var needsConfirmation: Bool { risk >= .destructive }
        public var title: String { tr("\(agent)：\(action)「\(resource)」", "\(agent): \(action) “\(resource)”") }
    }

    public static func requests(_ s: Panel.Snapshot) -> [Request] {
        s.pending.map { Request(id: $0.id, agent: $0.agent, action: $0.actionTitle, resource: $0.resourceTitle, reason: $0.reason,
                                risk: $0.risk, riskLabel: $0.risk.label) }
    }

    // MARK: Resources

    public struct Action: Equatable, Hashable {
        public var id: String, title: String
        public var risk: RiskTier, riskLabel: String
        /// Above 可撤销 (reversible) the user confirms first, as everywhere else in Mopsy.
        public var needsConfirmation: Bool { risk >= .restartable }

        public init(id: String, title: String, risk: RiskTier, riskLabel: String) {
            self.id = id; self.title = title; self.risk = risk; self.riskLabel = riskLabel
        }
    }

    public struct Row: Identifiable, Equatable {
        public var id: String, title: String
        public var subtitle: String?
        /// The rule's reasons, or why it is not suggested.
        public var why: String?
        public var blocked = false
        public var cost: String
        public var cpu: String?
        /// "paused", "idle", "system", "other user".
        public var badges: [String] = []
        public var actions: [Action]
        public var memory: UInt64
    }

    public struct Section: Identifiable, Equatable {
        public var id: String, title: String
        public var note: String?
        public var rows: [Row]
        /// Leftovers only: the ones 全部清理 ends (not the info-only ones).
        public var cleanAll: [String] = []
        public var cleanAllBytes: UInt64 = 0
        /// Rows beyond `rows` not shown (apps are cut to the largest few).
        public var more = 0
    }

    /// How many apps are listed; the rest are summed in the section's note.
    public static let appLimit = 10

    /// Sections in the menu bar panel's order: leftovers, running tasks, apps, AI tools, dev services and VMs,
    /// containers, developer caches, then any pack plugin's. Empty sections are left out.
    public static func build(_ s: Panel.Snapshot) -> [Section] {
        let resources = s.resources ?? []
        let byPlugin = Dictionary(grouping: resources, by: \.plugin)
        func rows(_ ids: [String]) -> [Resource] {
            ids.flatMap { byPlugin[$0] ?? [] }.sorted { max($0.cost.memory, $0.cost.disk ?? 0) > max($1.cost.memory, $1.cost.disk ?? 0) }
        }
        var out: [Section] = []

        let leftovers = rows(["leftovers"])
        if !leftovers.isEmpty {
            let cleanable = leftovers.filter(isCleanable), info = leftovers.filter { !isCleanable($0) }
            let bytes = cleanable.reduce(UInt64(0)) { $0 + $1.cost.memory }
            var sec = Section(id: "leftovers", title: tr("可以清理", "Ready to clean"),
                              note: cleanable.isEmpty ? tr("只有提示，没有建议清理的", "Hints only; nothing suggested for clean-up")
                                  : tr("\(cleanable.count) 个残留，约 \(formatBytes(bytes))", "\(plural(cleanable.count, "leftover", "leftovers")), about \(formatBytes(bytes))"),
                              rows: (cleanable + info).map(row))
            sec.cleanAll = cleanable.map(\.id)
            sec.cleanAllBytes = bytes
            out.append(sec)
        }
        let jobs = rows(["jobs"])
        if !jobs.isEmpty {
            out.append(Section(id: "jobs", title: tr("正在跑的任务", "Running tasks"),
                               note: tr("不是垃圾；内存紧张时可以先暂停", "Not leftovers; pause one when memory is tight"), rows: jobs.map(row)))
        }
        let apps = rows(["apps"])
        if !apps.isEmpty {
            let rest = apps.dropFirst(appLimit)
            var sec = Section(id: "apps", title: tr("按内存排的 App", "Apps by memory"),
                              note: rest.isEmpty ? nil : tr("还有 \(rest.count) 个，共 \(formatBytes(rest.reduce(0) { $0 + $1.cost.memory }))",
                                                            "\(rest.count) more, \(formatBytes(rest.reduce(0) { $0 + $1.cost.memory })) together"),
                              rows: apps.prefix(appLimit).map(row))
            sec.more = rest.count
            out.append(sec)
        }
        let ai = rows(["ai-agents", "local-models"])
        if !ai.isEmpty || !s.tasks.isEmpty {
            out.append(Section(id: "ai", title: tr("AI 工具", "AI tools"), note: tr("会话和本地模型", "Sessions and local models"),
                               rows: ai.map(row) + s.tasks.map(task)))
        }
        let dev = rows(["dev-services", "vms"])
        if !dev.isEmpty {
            out.append(Section(id: "dev", title: tr("开发服务与虚拟机", "Dev services and VMs"),
                               note: tr("你启动的服务和虚拟机，停掉就能腾出内存", "Services and VMs you started; stopping them frees memory"), rows: dev.map(row)))
        }
        let containers = rows(["containers"])
        if !containers.isEmpty {
            out.append(Section(id: "containers", title: tr("容器", "Containers"), note: nil, rows: containers.map(row)))
        }
        let disk = rows(["disk"])
        if !disk.isEmpty {
            let total = disk.reduce(UInt64(0)) { $0 + ($1.cost.disk ?? 0) }
            out.append(Section(id: "disk", title: tr("磁盘：开发缓存", "Disk: developer caches"),
                               note: tr("共 \(formatBytes(total))，都能重建", "\(formatBytes(total)) in total, all rebuildable"), rows: disk.map(row)))
        }
        let known: Set = ["leftovers", "jobs", "apps", "ai-agents", "local-models", "dev-services", "vms", "containers", "disk"]
        for p in s.plugins where !known.contains(p.id) {
            let r = rows([p.id])
            if !r.isEmpty { out.append(Section(id: "plugin:" + p.id, title: p.name, note: nil, rows: r.map(row))) }
        }
        return out
    }

    /// The leftovers 全部清理 ends: the same rule as the tray's and the Mac panel's 清理 button.
    public static func isCleanable(_ r: Resource) -> Bool {
        r.plugin == "leftovers" && r.action("end") != nil && r.suggestion?.strength != .info
    }

    static func row(_ r: Resource) -> Row {
        var badges: [String] = []
        if r.state == .paused { badges.append(tr("已暂停", "paused")) }
        if r.state == .idle { badges.append(tr("空闲", "idle")) }
        if r.owner == .system { badges.append(tr("系统", "system")) }
        if r.owner == .otherUser { badges.append(tr("其他用户", "other user")) }
        var why: String?, blocked = false
        if let s = r.suggestion {
            if let b = s.blockers.first { why = b; blocked = true } else if !s.reasons.isEmpty { why = s.reasons.prefix(2).joined(separator: " · ") }
        }
        let cost = r.cost.memory > 0 ? formatBytes(r.cost.memory) : r.cost.disk.map(formatBytes) ?? ""
        let cpu = r.cost.cpu.flatMap { $0 >= 1 ? String(format: "CPU %.0f%%", $0) : nil }
        return Row(id: r.id, title: r.title, subtitle: r.subtitle, why: why, blocked: blocked, cost: cost, cpu: cpu, badges: badges,
                   actions: r.actions.map { Action(id: $0.id, title: $0.title, risk: $0.risk, riskLabel: $0.risk.label) },
                   memory: r.cost.memory)
    }

    static func task(_ t: AgentTask) -> Row {
        var bits = [t.agent]
        if t.priority == .low { bits.append(tr("低优先级", "low priority")) }
        if t.priority == .high { bits.append(tr("高优先级", "high priority")) }
        if let n = t.note { bits.append(n) }
        return Row(id: "task:" + t.id, title: t.name, subtitle: bits.joined(separator: " · "), why: nil, cost: t.expectedBytes.map { b in tr("预计 \(formatBytes(b))", "expects \(formatBytes(b))") } ?? "",
                   cpu: nil, badges: [tr("agent 登记", "registered by an agent")], actions: [], memory: 0)
    }

    // MARK: Confirmations

    /// The question asked before an action, as the menu bar app's alert words it.
    public struct Confirmation: Equatable {
        public var question: String, detail: String, button: String
        /// Can lose data: shown in red.
        public var destructive: Bool
    }

    public static func confirmation(_ a: Action, on row: Row) -> Confirmation {
        let detail = a.risk >= .destructive
            ? tr("这个操作可能丢失未保存的数据。", "This can lose unsaved data.")
            : row.memory > 0 ? tr("约占 \(formatBytes(row.memory))。之后需要的话可以重新启动它。", "Uses about \(formatBytes(row.memory)). You can start it again later if you need it.")
            : tr("风险：\(a.riskLabel)", "Risk: \(a.riskLabel)")
        return Confirmation(question: tr("\(a.title)「\(row.title)」？", "\(a.title) “\(row.title)”?"), detail: detail, button: a.title,
                            destructive: a.risk >= .destructive)
    }

    public static func confirmation(cleanAll s: Section) -> Confirmation {
        Confirmation(question: tr("结束这 \(s.cleanAll.count) 个残留？", "End \(plural(s.cleanAll.count, "leftover", "leftovers"))?"),
                     detail: tr("约腾出 \(formatBytes(s.cleanAllBytes))。它们都可以重新启动。", "Frees about \(formatBytes(s.cleanAllBytes)). Each can be started again."),
                     button: tr("全部清理", "Clean up all"), destructive: false)
    }

    public static func confirmation(_ r: Request) -> Confirmation {
        Confirmation(question: tr("批准 \(r.agent)：\(r.action)「\(r.resource)」？", "Approve \(r.agent): \(r.action) “\(r.resource)”?"),
                     detail: tr("这是 agent 请求的操作，可能会丢失未保存的数据。", "An agent asked for this. It can lose unsaved data."),
                     button: tr("批准", "Approve"), destructive: true)
    }

    /// What several clean-ups did, in one line.
    public static func summary(_ outcomes: [ActionOutcome]) -> String {
        if outcomes.count == 1 { return outcomes[0].message }
        let done = outcomes.filter(\.succeeded).count, freed = formatBytes(outcomes.reduce(UInt64(0)) { $0 + $1.freedBytes })
        let failed = outcomes.count - done
        return failed == 0
            ? tr("已清理 \(done) 项，约 \(freed)", "Cleaned up \(plural(done, "item", "items")), about \(freed)")
            : tr("已清理 \(done) 项，约 \(freed)；\(failed) 项失败", "Cleaned up \(plural(done, "item", "items")), about \(freed); \(failed) failed")
    }
}

extension Sections.Level: Comparable {
    public static func < (a: Self, b: Self) -> Bool {
        let order: [Self] = [.ok, .warning, .critical]
        return order.firstIndex(of: a)! < order.firstIndex(of: b)!
    }
}
