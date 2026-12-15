import Foundation
import MopsyKit
import MopsyCore

/// Memory grouped by the app responsible for it (谁在占内存), with quit and force quit for the user's own apps.
public final class AppsPlugin: ResourcePlugin {
    public static let id = "apps"
    public var manifest: PluginManifest { PluginManifest(
        id: Self.id, name: tr("谁在占内存", "What's using memory"),
        summary: tr("按 App 汇总的内存，含它的辅助进程和命令行子进程", "Memory totaled by app, including its helpers and command-line child processes"),
        kinds: [.app], audience: .everyone,
        capabilities: [.readProcesses, .quitApps, .signalProcesses]) }

    /// The user is probably using it, so quitting is never automatic.
    public static var quit: ActionDescriptor { ActionDescriptor(id: "quit", title: tr("退出", "Quit"), risk: .restartable, automatable: false) }
    public static var forceQuit: ActionDescriptor { ActionDescriptor(id: "force-quit", title: tr("强制结束", "Force quit"), risk: .destructive, automatable: false) }

    private let lock = NSLock()
    private let cache = AppUsageCache()
    private var apps: [String: AppUsage] = [:]

    public init() {}

    public func capability(for action: String) -> Capability? {
        switch action {
        case Self.quit.id: return .quitApps
        case Self.forceQuit.id: return .signalProcesses
        default: return nil
        }
    }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        lock.lock()
        var found = cache.usage(ctx.table, excluding: ctx.claimed)
        lock.unlock()
        if ctx.includeOtherUsers { found += otherUsersBigProcesses() }
        found.sort { $0.bytes > $1.bytes }
        lock.lock(); apps = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); lock.unlock()
        return found.map { a in
            Resource(plugin: Self.id, localID: a.id, kind: .app, title: a.name,
                     subtitle: tr("\(a.processes) 个进程", "\(plural(a.processes, "process", "processes"))") + (a.ownerGone ? tr(" · 主程序已退出", " · main app has quit") : ""),
                     owner: a.otherUser ? .otherUser : .user, cost: Cost(memory: a.bytes),
                     actions: a.members.isEmpty ? [] : [Self.quit, Self.forceQuit],
                     details: ["processes": String(a.processes)])
        }
    }

    public func app(_ r: Resource) -> AppUsage? {
        lock.lock(); defer { lock.unlock() }
        return apps[r.localID]
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        guard let a = app(r), action == Self.quit.id || action == Self.forceQuit.id else {
            return ActionOutcome(.refused, tr("找不到这个 App，请重新扫描", "Can't find this app; scan again"))
        }
        let force = action == Self.forceQuit.id
        let report = terminateAppUsage(a, force: force)
        let kind: JournalEntry.Kind = report.refused != nil || !report.survivors.isEmpty
            ? .appTerminationFailed : force ? .appForceKilled : .appExited
        ctx.journal?.append(JournalEntry(app: a, kind: kind, report: report))
        if let why = report.refused { return ActionOutcome(.refused, why) }
        if !report.survivors.isEmpty {
            return ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没有退出", "\(plural(report.survivors.count, "process", "processes")) still running")
                                   + (force ? "" : tr("，可以再选「强制结束」", "; you can choose “Force quit” next")))
        }
        return ActionOutcome(.done, force ? tr("已强制结束 \(a.name)", "Force quit \(a.name)") : tr("已退出 \(a.name)", "Quit \(a.name)"), freedBytes: a.bytes)
    }
}
