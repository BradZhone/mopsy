import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public func formatBytes(_ b: UInt64) -> String {
    let g = Double(b) / 1_073_741_824
    if g >= 10 { return String(format: "%.0fG", g) }
    if g >= 1 { return String(format: "%.1fG", g) }
    return String(format: "%.0fM", Double(b) / 1_048_576)
}

public func formatAge(_ t: TimeInterval) -> String {
    let m = Int(t / 60), h = m / 60, d = h / 24
    if d > 0 { return tr("\(d) 天 \(h % 24) 小时", "\(d)d \(h % 24)h") }
    if h > 0 { return tr("\(h) 小时 \(m % 60) 分", "\(h)h \(m % 60)m") }
    return m > 0 ? tr("\(m) 分钟", "\(m)m") : tr("\(Int(max(0, t))) 秒", "\(Int(max(0, t)))s")
}

public func short(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n)) + "…" : s }

public func appName(fromPath path: String) -> String? {
    guard let r = path.range(of: ".app/") else { return nil }
    return ((String(path[..<r.lowerBound]) as NSString).lastPathComponent)
}

private let wrappers: Set<String> = ["node", "bun", "deno", "python", "python3", "Python", "ruby", "perl", "env", "npx", "tsx", "ts-node"]
private let shells: Set<String> = ["bash", "zsh", "sh", "-zsh", "-bash"]

/// "node /opt/homebrew/bin/pnpm exec next dev -p 3200" → "pnpm exec next dev"
/// "node --import tsx packages/server/src/app/graph-server-main.ts" → "graph-server-main.ts"
/// "bash -c 'trap … ; sleep 1'" → "bash -c trap … ; sleep 1" (shortened)
public func shortCommand(_ p: Proc) -> String { shortCommand(argv: p.argv, fallback: p.name) }

public func shortCommand(argv: [String], fallback: String) -> String {
    guard !argv.isEmpty else { return fallback }
    #if os(Windows)
    let base = { (s: String) in executableName(s) }
    #else
    let base = { (s: String) in s.contains("/") ? (s as NSString).lastPathComponent : s }
    #endif
    var words = argv
    if shells.contains(base(words[0])), words.count >= 3, words[1] == "-c" {
        return short(base(words[0]) + " -c " + words[2], 40)
    }
    while words.count > 1, wrappers.contains(base(words[0])) || base(words[0]).hasPrefix("python3.") {
        words.removeFirst()
        // Interpreter flags and their values: node --import tsx, python -u, etc.
        while words.count > 1, words[0].hasPrefix("-") {
            let flag = words.removeFirst()
            if ["--import", "--require", "-r", "--loader"].contains(flag), words.count > 1 { words.removeFirst() }
        }
    }
    if words.first == "-m", words.count > 1 { words.removeFirst() }
    let head = base(words[0])
    let rest = words.dropFirst().prefix(5).filter { !$0.hasPrefix("-") && $0.count < 32 }.map(base)
    return ([head] + rest.prefix(3)).joined(separator: " ")
}

/// The folder a process works in, short enough for a menu row: ".../shop-app-redesign/frontend".
public func projectLabel(_ cwd: String) -> String? {
    guard cwd.count > 1 else { return nil }
    #if os(Windows)
    // C:\Users\me\code\app, or C:/Users/me as Foundation writes the home folder; the drive alone is no project.
    let split = { (s: String) in s.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init).filter { !$0.hasSuffix(":") } }
    let comps = split(cwd)
    let home = split(NSHomeDirectory()).last
    #else
    let comps = (cwd as NSString).pathComponents.filter { $0 != "/" }
    let home = NSHomeDirectory().split(separator: "/").last.map(String.init)
    #endif
    guard let last = comps.last else { return nil }
    let generic: Set<String> = ["frontend", "backend", "web", "app", "server", "client", "src", "packages", "apps"]
    if generic.contains(last.lowercased()), comps.count >= 2 { return comps[comps.count - 2] + "/" + last }
    return last == home ? "~" : last
}

public extension Finding {
    /// Row title: what it is, in a form the user recognizes.
    var displayName: String {
        let port = listening.first.map { " :\($0.port)" } ?? ""
        switch rule {
        case RuleID.appHelper: return tr("旧的 \(appName(fromPath: root.path) ?? root.name) 后台（\(tree.count) 个进程）",
                                         "Old \(appName(fromPath: root.path) ?? root.name) background (\(plural(tree.count, "process", "processes")))")
        case RuleID.duplicates: return tr("\(root.name) 下的重复实例", "Duplicate instances under \(root.name)")
        case RuleID.zombie: return tr("\(root.name) 的僵尸子进程", "Zombie children of \(root.name)")
        case RuleID.memoryHog: return appName(fromPath: root.path).map { "\($0) · \(root.name)" } ?? root.name
        default: return shortCommand(root) + port
        }
    }

    var subtitle: String {
        var parts: [String] = []
        if let p = projectLabel(root.cwd), rule != RuleID.appHelper, rule != RuleID.memoryHog { parts.append(p) }
        parts.append(tr("运行 \(formatAge(root.age))", "running \(formatAge(root.age))"))
        if tree.count > 1 && rule != RuleID.appHelper { parts.append(tr("\(tree.count) 个进程", "\(plural(tree.count, "process", "processes"))")) }
        return parts.joined(separator: " · ")
    }

    /// The single most useful line when the row is collapsed.
    var headline: String {
        if let b = blockers.first { return "✗ " + b }
        if confidence == .low, let why = needsConfirmReason { return why }
        return reasons.dropFirst(rule == RuleID.duplicates || rule == RuleID.zombie || rule == RuleID.memoryHog ? 0 : 1).prefix(2).joined(separator: " · ")
    }
}

/// Memory grouped by the app responsible for each process (helpers and CLI children count toward their app).
public struct AppUsage: Identifiable {
    public var id: String { name + (otherUser ? "|other" : "|own") }
    public let name: String
    public let bytes: UInt64
    public let processes: Int
    /// Every process represented by this row, captured with its start time so actions cannot hit a recycled pid.
    public let members: [ProcIdentity]
    /// Responsible app identities. There can be more than one when two instances share a display name.
    public let responsibles: [ProcIdentity]
    /// True when the responsible app is no longer running: its processes outlived it.
    public let ownerGone: Bool
    /// Runs as another user (root services, WindowServer): shown for the full picture, not something to clean.
    public var otherUser = false

    public init(name: String, bytes: UInt64, processes: Int, ownerGone: Bool,
                members: [ProcIdentity] = [], responsibles: [ProcIdentity] = [], otherUser: Bool = false) {
        self.name = name; self.bytes = bytes; self.processes = processes
        self.members = members; self.responsibles = responsibles
        self.ownerGone = ownerGone; self.otherUser = otherUser
    }
}

#if os(macOS)
private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
private let responsibleFn: ResponsibleFn? = {
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
    return unsafeBitCast(sym, to: ResponsibleFn.self)
}()

/// Private API (Stats uses it too). If it disappears we fall back to grouping by .app path.
public func responsiblePid(_ pid: pid_t) -> pid_t {
    guard let fn = responsibleFn else { return pid }
    let r = fn(pid)
    return r > 0 ? r : pid
}
#else
/// Linux and Windows have no app ownership to look up: each process is its own group.
public func responsiblePid(_ pid: pid_t) -> pid_t { pid }
#endif

/// Groups processes by responsible app. The group a process belongs to never changes during its life,
/// so it is looked up once per process identity: LaunchServices queries were most of the app's idle CPU.
public final class AppUsageCache {
    private struct Owner {
        let base: String
        /// nil: no label. Otherwise a bundled helper whose app is not running: true when the app restarted after it.
        let restarted: Bool?
        let gone: Bool
        let responsible: ProcIdentity?
        /// Built on each read, not cached, so a language change also relabels processes looked up earlier.
        var name: String {
            guard let restarted else { return base }
            return base + (restarted ? tr("（已退出的旧实例）", " (old instance, exited)") : tr("（后台）", " (background)"))
        }
    }
    private var owners: [ProcIdentity: Owner] = [:]
    public init() {}

    /// `excluding`: pids already shown elsewhere (running tasks), so they are not counted twice.
    public func usage(_ table: ProcTable, uid: uid_t = getuid(), top: Int = 6, excluding: Set<pid_t> = []) -> [AppUsage] {
        var groups: [String: (bytes: UInt64, members: [ProcIdentity], responsibles: Set<ProcIdentity>, gone: Bool)] = [:]
        var seen = Set<ProcIdentity>()
        for p in table.procs.values where p.uid == uid && p.readable && p.footprint > 0 && !excluding.contains(p.pid) {
            let id = p.identity
            seen.insert(id)
            // Looked up again once the responsible process is gone: that is when a helper becomes a leftover.
            let cached = owners[id].flatMap { o in o.responsible.map { r in table.procs[r.pid]?.identity == r } ?? true ? o : nil }
            let o = cached ?? lookup(p, table)
            owners[id] = o
            var g = groups[o.name, default: (0, [], [], o.gone)]
            g.bytes += p.footprint
            g.members.append(id)
            if let responsible = o.responsible { g.responsibles.insert(responsible) }
            g.gone = g.gone || o.gone
            groups[o.name] = g
        }
        owners = owners.filter { seen.contains($0.key) }
        return groups.map { AppUsage(name: $0.key, bytes: $0.value.bytes, processes: $0.value.members.count,
                                     ownerGone: $0.value.gone, members: $0.value.members,
                                     responsibles: Array($0.value.responsibles)) }
            .sorted { $0.bytes > $1.bytes }.prefix(top).map { $0 }
    }

    private func lookup(_ p: Proc, _ table: ProcTable) -> Owner {
        #if !canImport(AppKit)
        // No app bundles: group by program name (all the `node` processes together, and so on).
        return Owner(base: p.name, restarted: nil, gone: false, responsible: nil)
        #else
        let rp = responsiblePid(p.pid)
        let owner = table.procs[rp]
        let live = NSRunningApplication(processIdentifier: rp)
        let name = live?.localizedName ?? owner.flatMap { appName(fromPath: $0.path) } ?? appName(fromPath: p.path) ?? owner?.name ?? p.name
        // Only helpers that were detached from whatever started them (adopted by launchd) get a label.
        guard live == nil, appName(fromPath: p.path) != nil, let r = p.path.range(of: ".app/"),
              owner.map({ $0.ppid == 1 }) ?? true else {
            return Owner(base: name, restarted: nil, gone: false, responsible: owner?.identity)
        }
        // A bundled helper whose app is not running. If the app was started again after it, this one was left behind;
        // otherwise it is a background service the app keeps on purpose (OrbStack's VM, Docker's backend).
        let mains = String(p.path[..<r.lowerBound]) + ".app/Contents/MacOS/"
        let restarted = table.procs.values.contains { $0.path.hasPrefix(mains) && $0.startTime > p.startTime }
        return Owner(base: name, restarted: restarted, gone: restarted, responsible: owner?.identity)
        #endif
    }
}

public func appUsage(_ table: ProcTable, uid: uid_t = getuid(), top: Int = 6) -> [AppUsage] {
    AppUsageCache().usage(table, uid: uid, top: top)
}
