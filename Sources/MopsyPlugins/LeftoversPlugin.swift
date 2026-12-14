import Foundation
import MopsyKit
import MopsyCore

/// Leftover process trees: orphan dev servers, test runners, MCP servers, agent tasks, stale helpers.
public final class LeftoversPlugin: ResourcePlugin {
    public static let id = "leftovers"
    public var manifest: PluginManifest { PluginManifest(
        id: Self.id, name: tr("残留进程", "Leftover processes"),
        summary: tr("父进程已经退出、没人在用的开发服务、测试、MCP 和后台任务", "Dev servers, tests, MCP servers and background tasks whose parent exited and that nobody uses"),
        kinds: [.processTree], audience: .everyone,
        capabilities: [.readProcesses, .readEnvironment, .signalProcesses]) }

    public static var end: ActionDescriptor { ActionDescriptor(id: "end", title: tr("清理", "Clean up"), risk: .restartable) }

    private let lock = NSLock()
    private var findings: [String: Finding] = [:]

    public init() {}

    public func capability(for action: String) -> Capability? { action == Self.end.id ? .signalProcesses : nil }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        let result = Scanner(settings: ctx.settings).scan(ctx.inputs)
        let visible = visibleFindings(result.findings, settings: ctx.settings)
        lock.lock(); findings = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); lock.unlock()
        return visible.map { Self.resource($0, ctx.settings) }
    }

    /// The finding behind a resource from the latest collection, for hosts that still show findings directly.
    public func finding(_ r: Resource) -> Finding? {
        lock.lock(); defer { lock.unlock() }
        return findings[r.localID]
    }

    public static func resource(_ f: Finding, _ s: Settings) -> Resource {
        let strength: Suggestion.Strength
        switch s.shownVerdict(f) {
        case .autoClean: strength = .auto
        case .ask: strength = .ask
        case .observe: strength = .info
        }
        var details = ["command": f.root.commandLine, "cwd": f.root.cwd, "processes": String(f.tree.count), "rule": f.rule]
        if !f.listening.isEmpty { details["ports"] = f.listening.map { String($0.port) }.joined(separator: ",") }
        if let why = f.needsConfirmReason { details["needsConfirm"] = why }
        return Resource(plugin: id, localID: f.id, kind: .processTree, title: f.displayName, subtitle: f.subtitle,
                        state: .idle, cost: Cost(memory: f.reclaimBytes),
                        actions: f.cleanable ? [end] : [],
                        suggestion: Suggestion(rule: f.rule, strength: strength, reasons: f.reasons, blockers: f.blockers,
                                               action: f.cleanable ? end.id : nil),
                        details: details)
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        guard action == Self.end.id, let f = finding(r) else { return ActionOutcome(.refused, tr("找不到这一项，请重新扫描", "Can't find this item; scan again")) }
        let report = reap(f.root.identity, sparing: f.keep)
        let auto: Bool
        if case .user = ctx.origin { auto = false } else { auto = true }
        let kind: JournalEntry.Kind = report.alreadyGone || report.succeeded ? (auto ? .autoCleaned : .cleaned) : .failed
        ctx.journal?.append(JournalEntry(kind: kind, finding: f, report: report, note: report.refused ?? (auto ? ctx.origin.label : nil)))
        if report.alreadyGone { return ActionOutcome(.gone, tr("\(f.displayName) 已经结束了", "\(f.displayName) has already ended")) }
        if let why = report.refused { return ActionOutcome(.refused, why) }
        if !report.survivors.isEmpty { return ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没结束", "\(plural(report.survivors.count, "process", "processes")) still running")) }
        return ActionOutcome(.done, tr("已清理 \(f.displayName)", "Cleaned up \(f.displayName)"), freedBytes: f.reclaimBytes)
    }
}
