import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct Finding: Identifiable {
    public let rule: String
    public let root: Proc
    public let tree: [pid_t]
    public var confidence: Confidence
    /// Evidence that it is a leftover.
    public var reasons: [String]
    /// Signs it is still in use. Any blocker keeps the finding out of cleanup.
    public var blockers: [String]
    public let reclaimBytes: UInt64
    public let listening: [ListenSocket]
    /// False for information-only findings (duplicates, zombies, memory hogs): automation never signals them.
    public let cleanable: Bool
    /// Trees a manual clean would end. For duplicates these are the extra copies; empty for zombies and memory hogs.
    public var targets: [ProcIdentity] = []
    /// Subtrees inside `targets` that must survive the clean (a dev server still running under a stale app host).
    public var keep: [ProcIdentity] = []
    /// How long the finding must stay cleanable, scan after scan, before automation acts on it. Zero means two scans in a row.
    public var autoHold: TimeInterval = 0
    /// Why automation still asks first, when the evidence is not strong enough for 可自动清理.
    public var needsConfirmReason: String? = nil

    /// Stable across scans for the same process; used to dedupe notifications and auto-clean decisions.
    public var id: String { rule + "#" + root.identity.key }
    public var title: String { ruleInfo(rule)?.title ?? rule }

    public var verdict: Verdict {
        if !cleanable || !blockers.isEmpty { return .observe }
        switch confidence {
        case .high: return .autoClean
        case .medium: return .ask
        case .low: return .observe
        }
    }
}

public struct ScanResult {
    public let findings: [Finding]
    public let rootsExamined: Int
    public let takenAt: Date
}

/// Everything the scanner reads from the machine, so tests can feed in a synthetic machine.
public struct ScanInputs {
    public var before: ProcTable
    public var after: ProcTable
    public var sockets: SocketMap
    public var launchd: LaunchdPrograms
    public var uid: uid_t
    public var now: Date
    public var isRegisteredApp: (Proc) -> Bool
    public var isAlive: (pid_t) -> Bool
    public var fileModified: (String) -> Date?

    public init(before: ProcTable, after: ProcTable, sockets: SocketMap, launchd: LaunchdPrograms, uid: uid_t, now: Date,
                isRegisteredApp: @escaping (Proc) -> Bool, isAlive: @escaping (pid_t) -> Bool,
                fileModified: @escaping (String) -> Date?) {
        self.before = before; self.after = after; self.sockets = sockets; self.launchd = launchd; self.uid = uid
        self.now = now; self.isRegisteredApp = isRegisteredApp; self.isAlive = isAlive; self.fileModified = fileModified
    }

    /// Two live snapshots: `before` comes from the caller (the app keeps the last one), or is taken here.
    public static func live(before: ProcTable? = nil, wait: TimeInterval = 1) -> ScanInputs {
        let first = before ?? ProcTable.snapshot(.usage)
        if before == nil { Thread.sleep(forTimeInterval: wait) }
        let table = ProcTable.snapshot(.full)
        let uid = getuid()
        #if os(Windows)
        let windowed = pidsWithVisibleWindows()
        #endif
        return ScanInputs(
            before: first, after: table,
            sockets: SocketMap.scan(table.procs.values.filter { $0.uid == uid }.map(\.pid)),
            launchd: LaunchdPrograms.load(), uid: uid, now: Date(),
            isRegisteredApp: { p in
                #if canImport(AppKit)
                return NSRunningApplication(processIdentifier: p.pid) != nil
                #elseif os(Windows)
                return windowed.contains(p.pid)
                #else
                return false
                #endif
            },
            isAlive: { kill($0, 0) == 0 || errno == EPERM },
            fileModified: { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date })
    }
}

public struct Scanner {
    public let settings: Settings
    public init(settings: Settings = Settings()) { self.settings = settings }

    public func scan(_ input: ScanInputs) -> ScanResult {
        let table = input.after
        let mine = table.procs.values.filter { $0.uid == input.uid }
        let protectRx = settings.compiledProtectPatterns
        let sessions = agentSessions(table, uid: input.uid)
        let runningAgents = Set(sessions.map(\.profile.id))
        func age(_ p: Proc) -> TimeInterval { input.now.timeIntervalSince(p.startTime) }

        func cpuPercent(_ tree: [pid_t]) -> Double {
            let dt = table.takenAt.timeIntervalSince(input.before.takenAt)
            guard dt > 0 else { return 0 }
            var nanos: UInt64 = 0
            for pid in tree {
                guard let now = table.procs[pid], let then = input.before.procs[pid],
                      then.startTime == now.startTime, now.cpuNanos >= then.cpuNanos else { continue }
                nanos += now.cpuNanos - then.cpuNanos
            }
            return Double(nanos) / 1e9 / dt * 100
        }

        func isProtected(_ p: Proc) -> Bool {
            if settings.protectedPathPrefixes.contains(where: { pathHasPrefix(p.path, $0) }) || isMultiplexer(p) { return true }
            if protectRx.contains(where: { $0.matches(p.commandLine) || $0.matches(p.cwd) }) { return true }
            if input.launchd.manages(p) || p.systemdService { return true }
            #if os(Windows)
            // No app bundles: a process with a window on screen is an app the user can see.
            if input.isRegisteredApp(p) && !headlessRx.matches(p.commandLine) { return true }
            #else
            if isAppMainExecutable(p.path) && input.isRegisteredApp(p) && !headlessRx.matches(p.commandLine) { return true }
            #endif
            return false
        }

        /// Windows: apps started from a terminal are children of the shell, so a tree with a window in it is in use.
        func windowedChild(_ p: Proc) -> Bool {
            #if os(Windows)
            return input.isRegisteredApp(p)
            #else
            return false
            #endif
        }

        func logQuietFor(_ tree: [Proc]) -> TimeInterval? {
            let mtimes = tree.compactMap { p -> Date? in
                guard p.stdoutPath.hasPrefix("/"), !p.stdoutPath.hasPrefix("/dev/") else { return nil }
                return input.fileModified(p.stdoutPath)
            }
            return mtimes.max().map { input.now.timeIntervalSince($0) }
        }

        var findings: [Finding] = []
        var covered = Set<pid_t>()
        let roots = mine.filter { $0.ppid == 1 && $0.pid != 1 && !$0.isZombie && $0.readable }
        let orphanCopies = Dictionary(grouping: roots, by: { $0.commandLine + "|" + $0.cwd }).mapValues(\.count)
        // The newest copy of each orphan command whose parent is still alive: the user (or an agent) started it
        // again, so an older orphan copy of the same command in the same folder is what that restart left behind.
        let orphanKeys = Set(orphanCopies.keys)
        var liveCopies: [String: Date] = [:]
        for p in mine where p.ppid > 1 && !p.isZombie {
            let key = p.commandLine + "|" + p.cwd
            guard orphanKeys.contains(key) else { continue }
            liveCopies[key] = max(liveCopies[key] ?? .distantPast, p.startTime)
        }

        for root in roots.sorted(by: { $0.pid < $1.pid }) where !isProtected(root) {
            var treePids = table.tree(root.pid)
            var tree = treePids.compactMap { table.procs[$0] }
            // A protected process anywhere in the tree (say postgres under a dev script) keeps the whole tree untouched.
            if tree.dropFirst().contains(where: { p in
                input.launchd.manages(p) || p.systemdService || isMultiplexer(p) || protectRx.contains { $0.matches(p.commandLine) || $0.matches(p.cwd) }
                    || windowedChild(p)
            }) { continue }
            var helper: HelperStatus? = nil
            guard let kind = kinds.first(where: { k in
                guard k.matches(root, tree) else { return false }
                if k.id == RuleID.appHelper {
                    guard let h = helperStatus(root, table, input.now) else { return false }
                    helper = h
                }
                return true
            }) else { continue }

            var confidence = kind.confidence
            #if os(macOS)
            var reasons = [tr("父进程已退出，现在挂在 launchd 下", "Parent exited; now running under launchd")]
            #else
            var reasons = [tr("父进程已退出", "Parent exited")]
            #endif
            var blockers: [String] = []
            var keep: [Proc] = []
            if let helper {
                reasons.append(helper.note)
                // Background services (OrbStack's VM, Docker's backend) keep running after their window closes on purpose.
                if !helper.appRestarted { confidence = .low }
                // A stale app host is agent plumbing (CLI sessions, MCP servers, tool shells), but the user may have
                // started a dev server or a long job inside one of its sessions. Those subtrees are not part of the
                // leftover: they are spared and judged on their own once the host is gone.
                keep = keptSubtrees(under: root, table, input.sockets)
                if !keep.isEmpty {
                    let spared = Set(keep.flatMap { table.tree($0.pid) })
                    treePids = treePids.filter { !spared.contains($0) }
                    tree = tree.filter { !spared.contains($0.pid) }
                    reasons.append(tr("保留其中仍可能在用的 \(keep.count) 组子进程（\(keep.prefix(3).map { shortCommand($0) }.joined(separator: "、"))），之后单独判断",
                                      "Keeps \(plural(keep.count, "child group", "child groups")) that may still be in use (\(keep.prefix(3).map { shortCommand($0) }.joined(separator: ", "))) to judge on their own later"))
                }
            }
            var confirmReason: String? = confidence == .high ? nil
                : kind.id == RuleID.agentTask ? tr("Agent 放到后台的脚本可能是还在跑的长任务，判断不了是否已经做完",
                                                   "A script an agent put in the background may be a long task still running; there's no way to tell if it's done")
                : tr("只知道它的父进程退出了，看不出它是不是还有用", "All we know is that its parent exited; there's no sign of whether it's still useful")
            let key = root.commandLine + "|" + root.cwd
            let superseded = liveCopies[key].map { $0 > root.startTime } ?? false
            if superseded {
                reasons.append(tr("同目录已重新启动过一份，这是旧副本", "It was started again in the same folder; this is the old copy"))
                confidence = .high
                confirmReason = nil
            } else if let n = orphanCopies[key], n >= settings.duplicateThreshold {
                reasons.append(tr("同样的命令有 \(n) 份孤儿", "\(plural(n, "orphaned copy", "orphaned copies")) of the same command"))
                if confidence == .low { confidence = .medium }
            }

            let clients = input.sockets.externalClients(of: Set(treePids))
            let listening = input.sockets.listening(of: treePids)
            if clients.isEmpty {
                if !listening.isEmpty { reasons.append(tr("监听 \(listening.map { ":\($0.port)" }.joined(separator: " ")) 但没有外部连接",
                                                          "Listening on \(listening.map { ":\($0.port)" }.joined(separator: " ")) with no outside connections")) }
            } else {
                let who = clients.map { pid in pid.flatMap { table.procs[$0]?.comm } ?? tr("外部", "external") }
                blockers.append(tr("还有 \(clients.count) 个外部连接（\(Set(who).sorted().joined(separator: "、"))）",
                                   "\(plural(clients.count, "outside connection", "outside connections")) still open (\(Set(who).sorted().joined(separator: ", ")))"))
            }
            if listening.contains(where: \.wildcard) { reasons.append(tr("绑定在 0.0.0.0，局域网也能访问", "Bound to 0.0.0.0, so the local network can reach it")) }
            // A background script that serves a port nobody is connected to has finished being useful.
            if kind.id == RuleID.agentTask, !listening.isEmpty, clients.isEmpty, confidence == .medium {
                confidence = .high
                confirmReason = nil
            }
            // Talking to a database or a container backend is what a dev server does, not a sign it is driving something.
            let outbound = input.sockets.outboundPeers(of: Set(treePids)).filter { peer in
                guard let p = table.procs[peer.pid] else { return false }
                return !isProtected(p) && !backendRx.matches(p.commandLine)
            }
            if !outbound.isEmpty {
                let who = outbound.prefix(3).map { "\(table.procs[$0.pid]?.comm ?? tr("进程 \($0.pid)", "process \($0.pid)")) :\($0.port)" }
                reasons.append(tr("正连着本机的 \(who.joined(separator: "、"))，可能还在被使用（可信度降一档）",
                                  "Connected to \(who.joined(separator: ", ")) on this Mac, so it may still be in use (confidence lowered one step)"))
                confidence = Confidence(rawValue: max(Confidence.low.rawValue, confidence.rawValue - 1))!
                confirmReason = tr("它还连着本机的 \(who.joined(separator: "、"))，可能在给别的程序干活",
                                   "It's still connected to \(who.joined(separator: ", ")) on this Mac and may be doing work for another program")
            }

            let cpu = cpuPercent(treePids)
            // An old watcher left running next to its restarted copy burns CPU rebuilding the same files: that is waste, not use.
            let wastedCPU = superseded && watcherRx.matches(root.commandLine)
            if cpu > settings.idleCPUPercent && !wastedCPU {
                blockers.append(String(format: tr("CPU 还在用 %.0f%%", "Still using %.0f%% CPU"), cpu))
            } else if cpu > settings.idleCPUPercent {
                reasons.append(String(format: tr("CPU %.0f%% 是重复编译，不算在用", "CPU %.0f%% is duplicate rebuilding, not real use"), cpu))
            } else { reasons.append(String(format: "CPU %.1f%%", cpu)) }

            if let quiet = logQuietFor(tree) {
                if quiet < settings.logQuietMinutes * 60 { blockers.append(tr("日志 \(formatAge(quiet)) 前还在更新", "Log was still updated \(formatAge(quiet)) ago")) }
                else { reasons.append(tr("日志 \(formatAge(quiet)) 没更新", "Log not updated for \(formatAge(quiet))")) }
            }
            if age(root) < settings.minAgeMinutes * 60 { blockers.append(tr("刚启动 \(formatAge(age(root)))", "Started only \(formatAge(age(root))) ago")) }

            if kind.id == RuleID.caffeinate {
                if let w = root.argv.firstIndex(of: "-w"), w + 1 < root.argv.count, let target = pid_t(root.argv[w + 1]), input.isAlive(target) {
                    blockers.append(tr("在等进程 \(target) 结束", "Waiting for process \(target) to end"))
                } else if age(root) < settings.caffeinateMaxHours * 3600 {
                    blockers.append(tr("只运行了 \(formatAge(age(root)))", "Running for only \(formatAge(age(root)))"))
                } else {
                    reasons.append(tr("已经阻止休眠 \(formatAge(age(root)))", "Has kept the Mac awake for \(formatAge(age(root)))"))
                }
            }

            var autoHold: TimeInterval = 0
            if let mark = tree.lazy.compactMap(agentMark).first {
                // "the Claude Code session (abc123)": the session id, when known, is a separate value so the whole
                // sentence stays translatable.
                let who = mark.session.map { tr("\(mark.name) 会话 \($0)", "the \(mark.name) session \($0)") } ?? tr("\(mark.name) 会话", "the \(mark.name) session")
                // When the agent doesn't say which session started it, any running copy of that agent might still want it.
                let live = sessionIsLive(mark, sessions: sessions, isAlive: input.isAlive) ?? runningAgents.contains(mark.agent)
                if live {
                    // Agent sessions stay up for days and every command they run carries their marker, so this says
                    // little about whether the agent still wants the process. It only means: wait longer before acting alone.
                    reasons.append(tr("由仍在运行的 \(who) 启动，自动清理前要先连续闲置 \(Int(settings.liveSessionIdleMinutes)) 分钟",
                                      "Started by \(who), which is still running; it must stay idle for \(Int(settings.liveSessionIdleMinutes)) min in a row before auto-clean"))
                    if !superseded { autoHold = settings.liveSessionIdleMinutes * 60 }
                } else {
                    reasons.append(tr("启动它的 \(who)已经不在了", "Started by \(who), which is gone"))
                }
            }

            covered.formUnion(treePids)
            if confidence == .low && confirmReason == nil { confirmReason = tr("只知道它的父进程退出了，看不出它是不是还有用", "All we know is that its parent exited; there's no sign of whether it's still useful") }
            if helper?.appRestarted == false { confirmReason = tr("它的 App 没在运行，有些 App 会故意让后台服务继续跑", "Its app isn't running, and some apps keep background services running on purpose") }
            findings.append(Finding(rule: kind.id, root: root, tree: treePids, confidence: confidence,
                                    reasons: reasons, blockers: blockers,
                                    reclaimBytes: tree.reduce(0) { $0 + $1.footprint }, listening: listening, cleanable: true,
                                    targets: [root.identity], keep: keep.map(\.identity),
                                    autoHold: autoHold, needsConfirmReason: confidence == .high ? nil : confirmReason))
        }

        findings += duplicateFindings(mine, table, covered: covered)
        findings += zombieFindings(table, uid: input.uid)
        for f in findings { covered.formUnion(f.tree) }
        findings += memoryHogFindings(mine, covered: covered, now: input.now, isProtected: isProtected)

        let order: [Verdict: Int] = [.autoClean: 0, .ask: 1, .observe: 2]
        findings.sort { (order[$0.verdict]!, -Int64($0.reclaimBytes)) < (order[$1.verdict]!, -Int64($1.reclaimBytes)) }
        return ScanResult(findings: findings, rootsExamined: roots.count, takenAt: input.now)
    }

    private func duplicateFindings(_ mine: [Proc], _ table: ProcTable, covered: Set<pid_t>) -> [Finding] {
        var groups: [String: [Proc]] = [:]
        for p in mine where !covered.contains(p.pid) && p.ppid > 1 {
            groups["\(p.ppid)|\(p.commandLine)", default: []].append(p)
        }
        // Group first, regex second: only a handful of groups reach the threshold, so few command lines get matched.
        let dupGroups = groups.values.filter { g in
            guard g.count >= settings.duplicateThreshold else { return false }
            let cl = g[0].commandLine
            return mcpRx.matches(cl) || devServerRx.matches(cl)
        }
        return Dictionary(grouping: dupGroups, by: { $0[0].ppid }).compactMap { ppid, gs in
            guard let parent = table.procs[ppid] else { return nil }
            var reasons: [String] = [], extraPids: [pid_t] = [], extraRoots: [ProcIdentity] = []
            for g in gs.sorted(by: { $0.count > $1.count }) {
                reasons.append(tr("\(g.count) 份「\(short(g[0].commandLine, 60))」", "\(plural(g.count, "copy", "copies")) of “\(short(g[0].commandLine, 60))”"))
                let extras = g.sorted { $0.startTime > $1.startTime }.dropLast()
                extraRoots += extras.map(\.identity)
                extraPids += extras.flatMap { table.tree($0.pid) }
            }
            let extraBytes = extraPids.reduce(UInt64(0)) { $0 + (table.procs[$1]?.footprint ?? 0) }
            reasons.append(tr("只留最早的一份，其余共占 \(formatBytes(extraBytes))", "Keeping only the oldest copy; the rest use \(formatBytes(extraBytes)) in total"))
            return Finding(rule: RuleID.duplicates, root: parent, tree: gs.flatMap { $0.flatMap { table.tree($0.pid) } },
                           confidence: .low, reasons: reasons, blockers: [tr("父进程还活着，可能确实在用", "The parent is still alive and may really be using them")],
                           reclaimBytes: extraBytes, listening: [], cleanable: false, targets: extraRoots)
        }
    }

    private func zombieFindings(_ table: ProcTable, uid: uid_t) -> [Finding] {
        let zombies = table.procs.values.filter { $0.isZombie && $0.uid == uid }
        return Dictionary(grouping: zombies, by: \.ppid).compactMap { ppid, zs in
            guard ppid != 1, let parent = table.procs[ppid] else { return nil }
            return Finding(rule: RuleID.zombie, root: parent, tree: zs.map(\.pid), confidence: .low,
                           reasons: [tr("\(zs.count) 个僵尸进程（\(zs.map { String($0.pid) }.joined(separator: ","))）在等 \(parent.comm) 回收",
                                        "\(plural(zs.count, "zombie process", "zombie processes")) (\(zs.map { String($0.pid) }.joined(separator: ","))) waiting for \(parent.comm) to reap them"),
                                     tr("僵尸进程已经退出，不占内存，kill 它没用；要处理只能结束父进程",
                                        "Zombies have already exited and use no memory, so kill does nothing; only ending the parent clears them")],
                           blockers: [], reclaimBytes: 0, listening: [], cleanable: false)
        }
    }

    private func memoryHogFindings(_ mine: [Proc], covered: Set<pid_t>, now: Date, isProtected: (Proc) -> Bool) -> [Finding] {
        let limit = UInt64(settings.memoryHogGB * 1_073_741_824)
        return mine.filter { $0.footprint >= limit && !covered.contains($0.pid) }.map { p in
            Finding(rule: RuleID.memoryHog, root: p, tree: [p.pid], confidence: .low,
                    reasons: [tr("占 \(formatBytes(p.footprint))，已运行 \(formatAge(now.timeIntervalSince(p.startTime)))",
                                 "Using \(formatBytes(p.footprint)), running for \(formatAge(now.timeIntervalSince(p.startTime)))"),
                              tr("所属：\(appName(fromPath: p.path) ?? p.comm)，重启它通常能把内存还回来",
                                 "Belongs to \(appName(fromPath: p.path) ?? p.comm); restarting it usually gives the memory back")],
                    blockers: [tr("可能正在使用", "May be in use")], reclaimBytes: p.footprint, listening: [], cleanable: false)
        }
    }
}

struct HelperStatus {
    let note: String
    /// The app's main process started after this helper: the app restarted and this one was left behind.
    /// False means the app is simply not running, which some apps intend for their background services.
    let appRestarted: Bool
}

/// nil means "not an orphan helper": its app's main process is still the one that started it.
func helperStatus(_ helper: Proc, _ table: ProcTable, _ now: Date) -> HelperStatus? {
    guard let r = helper.path.range(of: ".app/Contents/") else { return nil }
    let bundle = String(helper.path[..<r.lowerBound]) + ".app"
    let mains = table.procs.values.filter { $0.path.hasPrefix(bundle + "/Contents/MacOS/") }
    let name = (bundle as NSString).lastPathComponent
    guard let main = mains.max(by: { $0.startTime < $1.startTime }) else {
        return HelperStatus(note: tr("\(name) 的主程序没在运行（有些 App 关掉窗口后会故意让后台服务继续跑）",
                                     "\(name)'s main program isn't running (some apps keep background services running on purpose after you close the window)"),
                            appRestarted: false)
    }
    guard main.startTime > helper.startTime else { return nil }
    return HelperStatus(note: tr("\(name) 在 \(formatAge(now.timeIntervalSince(main.startTime))) 前重启过（新进程 \(main.pid)），这个是旧的",
                                 "\(name) restarted \(formatAge(now.timeIntervalSince(main.startTime))) ago (new process \(main.pid)); this is the old one"),
                        appRestarted: true)
}

/// Shallowest descendants of a stale app host that look like the user's own work rather than the app's plumbing:
/// they listen on a port, look like a dev server / static server / test run, or write output to a log file.
func keptSubtrees(under root: Proc, _ table: ProcTable, _ sockets: SocketMap) -> [Proc] {
    func plumbing(_ p: Proc) -> Bool {
        p.path.contains(".app/Contents/") || mcpRx.matches(p.commandLine)
    }
    func userWork(_ p: Proc) -> Bool {
        guard !plumbing(p) else { return false }
        if !(sockets.byPid[p.pid]?.listening.isEmpty ?? true) { return true }
        let cl = p.commandLine
        if devServerRx.matches(cl) || staticServerRx.matches(cl) || testRunnerRx.matches(cl) { return true }
        return p.stdoutPath.hasPrefix("/") && !p.stdoutPath.hasPrefix("/dev/")
    }
    var out: [Proc] = [], stack = table.children[root.pid] ?? []
    while let pid = stack.popLast() {
        guard let p = table.procs[pid] else { continue }
        if userWork(p) { out.append(p) } else { stack.append(contentsOf: table.children[pid] ?? []) }
    }
    return out.sorted { $0.pid < $1.pid }
}

/// The outermost bundle's main binary. Homebrew Python runs from `Python.framework/.../Python.app/Contents/MacOS/Python`,
/// which matches this too, so callers must also ask LaunchServices.
func isAppMainExecutable(_ path: String) -> Bool {
    guard let r = path.range(of: ".app/Contents/MacOS/", options: .backwards) else { return false }
    return !path[..<r.lowerBound].contains(".app/")
}
