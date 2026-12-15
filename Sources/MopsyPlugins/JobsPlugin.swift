import Foundation
import MopsyKit
import MopsyCore

/// Running tasks that are slowing the computer down right now: the user's own work, so nothing here is automatic.
/// Pausing is reversible and recorded in a store the app resumes from when it quits or starts.
public final class JobsPlugin: ResourcePlugin {
    public static let id = "jobs"
    public var manifest: PluginManifest { PluginManifest(
        id: Self.id, name: tr("正在拖慢电脑的任务", "Tasks slowing down your computer"),
        summary: tr("占内存或 CPU 很多、仍在运行的命令和脚本（含 tmux 里的）", "Running commands and scripts that use a lot of memory or CPU (including ones in tmux)"),
        kinds: [.job], audience: .everyone,
        capabilities: [.readProcesses, .readEnvironment, .signalProcesses]) }

    /// Fully reversible: SIGSTOP now, SIGCONT later, nothing lost.
    public static var pause: ActionDescriptor { ActionDescriptor(id: "pause", title: tr("暂停", "Pause"), risk: .reversible) }
    public static var resume: ActionDescriptor { ActionDescriptor(id: "resume", title: tr("继续", "Resume"), risk: .reversible) }
    /// Ending live work loses whatever it had not finished, so only a person may do it.
    public static var end: ActionDescriptor { ActionDescriptor(id: "end", title: tr("结束", "End"), risk: .restartable, automatable: false) }

    public let store: PausedJobStore
    private let lock = NSLock()
    private var jobs: [String: HeavyJob] = [:]
    private var panes: [pid_t: String] = [:]
    private var panesRead = Date.distantPast

    public init(store: PausedJobStore = PausedJobStore()) { self.store = store }

    public func capability(for action: String) -> Capability? {
        [Self.pause.id, Self.resume.id, Self.end.id].contains(action) ? .signalProcesses : nil
    }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        let table = ctx.table
        lock.lock()
        if ctx.now.timeIntervalSince(panesRead) > 15 {
            panesRead = ctx.now
            let tmux = table.procs.values.first { $0.name == "tmux" && $0.path.hasPrefix("/") }?.path
            panes = tmux.map(tmuxPanes) ?? [:]
        }
        let panes = self.panes
        lock.unlock()
        store.pruneFinished()
        let paused = Dictionary(store.all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let found = heavyJobs(table, before: ctx.before, panes: panes, protect: ctx.settings.compiledProtectPatterns)
        lock.lock(); jobs = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); lock.unlock()
        ctx.claim(found.flatMap { $0.members.map(\.pid) })

        var out = found.map { j -> Resource in
            var details = ["command": j.root.commandLine, "cwd": j.root.cwd, "processes": String(j.members.count)]
            if let s = j.session { details["tmux"] = s }
            let isPaused = paused[j.id] != nil
            return Resource(plugin: Self.id, localID: j.id, kind: .job, title: j.name,
                            subtitle: [j.session.map { "tmux \($0)" }, projectLabel(j.root.cwd), tr("运行 \(formatAge(j.root.age))", "running \(formatAge(j.root.age))")]
                                .compactMap { $0 }.joined(separator: " · "),
                            state: isPaused ? .paused : .running, cost: Cost(memory: j.bytes, cpu: isPaused ? 0 : j.cpu),
                            actions: [isPaused ? Self.resume : Self.pause, Self.end], details: details)
        }
        // Paused tasks whose memory has mostly moved to swap may no longer count as heavy; keep them listed.
        for p in paused.values where jobs[p.id] == nil {
            out.append(Resource(plugin: Self.id, localID: p.id, kind: .job, title: p.name,
                                subtitle: [p.session.map { "tmux \($0)" }, projectLabel(p.cwd), tr("已暂停 \(formatAge(ctx.now.timeIntervalSince(p.at)))", "paused \(formatAge(ctx.now.timeIntervalSince(p.at)))")]
                                    .compactMap { $0 }.joined(separator: " · "),
                                state: .paused, cost: Cost(memory: p.bytes, cpu: 0),
                                actions: [Self.resume, Self.end], details: ["cwd": p.cwd, "processes": String(p.members.count)]))
        }
        return out
    }

    public func job(_ r: Resource) -> HeavyJob? {
        lock.lock(); defer { lock.unlock() }
        return jobs[r.localID]
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        switch action {
        case Self.pause.id:
            guard let j = job(r) else { return ActionOutcome(.refused, tr("找不到这个任务，请重新扫描", "Can't find this task; scan again")) }
            guard j.root.identity == ProcIdentity(key: r.localID), isAlive(j.root.identity) else { return ActionOutcome(.gone, tr("\(j.name) 已经结束了", "\(j.name) has already ended")) }
            let p = pauseJob(j)
            store.add(p)
            return ActionOutcome(.done, tr("已暂停 \(j.name)（\(p.members.count) 个进程）", "Paused \(j.name) (\(plural(p.members.count, "process", "processes")))"))
        case Self.resume.id:
            guard let p = store.remove(r.localID) else { return ActionOutcome(.refused, tr("这个任务没有被暂停", "This task isn't paused")) }
            let n = resumeJob(p)
            return n > 0 ? ActionOutcome(.done, tr("\(p.name) 已继续运行", "\(p.name) is running again")) : ActionOutcome(.gone, tr("\(p.name) 已经结束了", "\(p.name) has already ended"))
        case Self.end.id:
            guard let id = ProcIdentity(key: r.localID) else { return ActionOutcome(.refused, tr("找不到这个任务", "Can't find this task")) }
            let report = reap(id)
            let note = ctx.origin == .user ? nil : ctx.origin.label
            if let j = job(r) { ctx.journal?.append(JournalEntry(job: j, report: report, note: note)) }
            store.remove(r.localID)
            if report.alreadyGone { return ActionOutcome(.gone, tr("\(r.title) 已经结束了", "\(r.title) has already ended")) }
            if let why = report.refused { return ActionOutcome(.refused, why) }
            if !report.survivors.isEmpty { return ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没结束", "\(plural(report.survivors.count, "process", "processes")) still running")) }
            return ActionOutcome(.done, tr("已结束 \(r.title)", "Ended \(r.title)"), freedBytes: r.cost.memory)
        default:
            return ActionOutcome(.refused, tr("不支持「\(action)」", "“\(action)” isn't supported"))
        }
    }
}
