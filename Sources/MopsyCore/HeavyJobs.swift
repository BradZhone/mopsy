#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// A task of the user's that is running right now and using a lot of memory or CPU. Not a leftover, so it is
/// never cleaned automatically, but when the Mac stalls this is usually what to pause or end.
public struct HeavyJob: Identifiable {
    public var id: String { root.identity.key }
    public let root: Proc
    public let members: [ProcIdentity]
    public let bytes: UInt64
    /// Percent of one core, summed over the tree. Nil until there are two samples to compare.
    public let cpu: Double?
    /// The tmux session it runs in, if any.
    public let session: String?
    public let name: String

    public init(root: Proc, members: [ProcIdentity], bytes: UInt64, cpu: Double?, session: String?, name: String? = nil) {
        self.root = root; self.members = members; self.bytes = bytes; self.cpu = cpu; self.session = session
        self.name = name ?? jobName(root) ?? shortCommand(root)
    }
}

private let wrapperWords: Set<String> = [".", "source", "cd", "export", "eval", "set", "trap", "exec", "{", "("]

/// `zsh /x/index-cg.sh` → "index-cg.sh"; `bash -c "make all"` → "make"; anything else as `shortCommand`.
/// Nil for a `-c` shell that starts with setup (agents run `zsh -c ". snapshot.sh && cmd"`): the caller names it
/// after the biggest program inside instead.
func jobName(_ p: Proc) -> String? {
    guard shellNames.contains(p.name), p.argv.count >= 2 else { return shortCommand(p) }
    if p.argv[1] == "-c", p.argv.count >= 3 {
        let first = String(p.argv[2].split(whereSeparator: { $0 == " " || $0 == "\n" }).first ?? "")
        return first.isEmpty || wrapperWords.contains(first) ? nil : (first as NSString).lastPathComponent
    }
    let script = p.argv.dropFirst().first { !$0.hasPrefix("-") } ?? p.argv[1]
    return (script as NSString).lastPathComponent
}

private let shellNames: Set<String> = ["zsh", "bash", "sh", "fish", "dash", "login"]
#if os(Windows)
private let systemPrefixes = [windowsDirectory + "\\"]
/// What hosts the user's commands on Windows (the desktop, terminals, shells, editors). Windows keeps every process
/// under whatever started it, so without these the whole desktop would be one task under Explorer.
private let windowsHosts: Set<String> = ["explorer", "windowsterminal", "openconsole", "conhost", "cmd", "pwsh",
                                         "powershell", "bash", "mintty", "code", "cursor", "sshd"]
#else
private let systemPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/usr/bin/"]
#endif

/// A shell waiting for typed commands, as opposed to one running a script (`zsh build.sh`, `bash -c …`).
func isInteractiveShell(_ p: Proc) -> Bool {
    if p.comm.hasPrefix("-") { return true }
    guard shellNames.contains(p.name) || shellNames.contains(p.comm) else { return false }
    return p.argv.count <= 1
}

/// Groups the user's processes into tasks and returns the heaviest. A task is everything under the topmost
/// process that is not a terminal, tmux, an app or an interactive shell: `zsh index.sh` with the `node` it runs
/// is one task; the tmux server holding five such scripts is not.
/// `protect`: trees with a match (databases and other services the user keeps running) are left out.
public func heavyJobs(_ table: ProcTable, before: ProcTable?, uid: uid_t = getuid(), panes: [pid_t: String] = [:],
                      protect: [Pattern] = [], minBytes: UInt64 = 500 << 20, minCPU: Double = 50, limit: Int = 5) -> [HeavyJob] {
    func boundary(_ p: Proc) -> Bool {
        #if os(Windows)
        if windowsHosts.contains(p.name.lowercased()) { return true }
        #endif
        return p.pid <= 1 || p.uid != uid || p.comm == "tmux" || p.name == "tmux" || p.path.contains(".app/")
            || isInteractiveShell(p) || p.comm == "sshd" || p.comm == "login"
    }
    var rootOf: [pid_t: pid_t] = [:]
    func root(_ pid: pid_t) -> pid_t {
        var chain: [pid_t] = [], cur = pid
        while true {
            if let r = rootOf[cur] { chain.forEach { rootOf[$0] = r }; return r }
            chain.append(cur)
            guard let p = table.procs[cur], p.ppid > 1, let parent = table.procs[p.ppid], !boundary(parent), chain.count < 64
            else { break }
            cur = p.ppid
        }
        chain.forEach { rootOf[$0] = cur }
        return cur
    }

    let me = getpid()
    var groups: [pid_t: (bytes: UInt64, nanos: UInt64, members: [ProcIdentity])] = [:]
    for p in table.procs.values where p.uid == uid && p.readable && !p.isZombie && p.pid != me {
        let r = root(p.pid)
        var g = groups[r, default: (0, 0, [])]
        g.bytes += p.footprint
        if let b = before?.procs[p.pid], b.startTime == p.startTime, p.cpuNanos >= b.cpuNanos { g.nanos += p.cpuNanos - b.cpuNanos }
        g.members.append(p.identity)
        groups[r] = g
    }
    let dt = before.map { table.takenAt.timeIntervalSince($0.takenAt) } ?? 0
    var out: [HeavyJob] = []
    for (r, g) in groups {
        guard let p = table.procs[r], !p.path.contains(".app/"), !isInteractiveShell(p),
              !systemPrefixes.contains(where: { pathHasPrefix(p.path, $0) }) else { continue }
        let cpu: Double? = dt > 0 ? Double(g.nanos) / 1e9 / dt * 100 : nil
        guard g.bytes >= minBytes || (cpu ?? 0) >= minCPU else { continue }
        if !protect.isEmpty, g.members.contains(where: { id in
            table.procs[id.pid].map { m in protect.contains { $0.matches(m.commandLine) } } ?? false
        }) { continue }
        let session = panes[r] ?? table.ancestors(r).lazy.compactMap { panes[$0] }.first
        var name = jobName(p)
        if name == nil {
            let biggest = g.members.compactMap { table.procs[$0.pid] }.filter { $0.pid != r }.max { $0.footprint < $1.footprint }
            name = biggest.map { (agentMark(p).map { tr("\($0.name) 命令：", "\($0.name) command: ") } ?? "") + (jobName($0) ?? shortCommand($0)) }
        }
        out.append(HeavyJob(root: p, members: g.members, bytes: g.bytes, cpu: cpu, session: session, name: name))
    }
    return Array(out.sorted { $0.bytes > $1.bytes }.prefix(limit))
}

/// pane pid → session name for every tmux pane. Empty when tmux is not running.
public func tmuxPanes(tmux: String) -> [pid_t: String] {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: tmux)
    task.arguments = ["list-panes", "-a", "-F", "#{pane_pid} #{session_name}"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { return [:] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    var out: [pid_t: String] = [:]
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
        let parts = line.split(separator: " ", maxSplits: 1)
        if parts.count == 2, let pid = pid_t(parts[0]) { out[pid] = String(parts[1]) }
    }
    return out
}

// MARK: - Pause and resume

/// A task stopped with SIGSTOP. It keeps its memory and its progress; macOS can move its pages to swap while it
/// sleeps and give the RAM to whatever you are using. SIGCONT picks up exactly where it left off.
public struct PausedJob: Codable, Identifiable {
    public var id: String { root }
    public let root: String
    public let name: String
    public let session: String?
    public let cwd: String
    public let bytes: UInt64
    public let at: Date
    public let members: [String]
}

public func pauseJob(_ job: HeavyJob, now: Date = Date()) -> PausedJob {
    var stopped: [ProcIdentity] = []
    for id in job.members where isAlive(id) { kill(id.pid, SIGSTOP); stopped.append(id) }
    // Anything forked between the snapshot and the first SIGSTOP.
    let snap = ProcTable.snapshot(.minimal)
    let known = Set(stopped.map(\.pid))
    for pid in snap.tree(job.root.pid) where !known.contains(pid) {
        guard let p = snap.procs[pid], p.uid == job.root.uid, !p.isZombie else { continue }
        kill(pid, SIGSTOP)
        stopped.append(p.identity)
    }
    return PausedJob(root: job.root.identity.key, name: job.name, session: job.session, cwd: job.root.cwd,
                     bytes: job.bytes, at: now, members: stopped.map(\.key))
}

/// Resumes every member that is still the same process. Returns how many were resumed.
@discardableResult
public func resumeJob(_ job: PausedJob) -> Int {
    var n = 0
    for key in job.members {
        guard let id = ProcIdentity(key: key), isAlive(id) else { continue }
        kill(id.pid, SIGCONT)
        n += 1
    }
    return n
}

public extension PausedJob {
    /// The paused task's root process is still the one that was paused.
    var isAlive: Bool { ProcIdentity(key: root).map(MopsyCore.isAlive) ?? false }
}

/// Paused tasks, shared by the app and the CLI through one file, so whoever paused a task, the app resumes it
/// when it quits or next starts: nothing stays frozen behind the user's back.
public final class PausedJobStore {
    private let url: URL?
    private let lock = NSLock()
    private var memory: [PausedJob] = []

    /// `url` nil: kept in memory only (tests, read-only snapshots).
    public init(url: URL? = Paths.supportDir.appendingPathComponent("paused-jobs.json")) { self.url = url }

    public var all: [PausedJob] {
        lock.lock(); defer { lock.unlock() }
        return load()
    }

    public func add(_ job: PausedJob) {
        lock.lock(); defer { lock.unlock() }
        save(load().filter { $0.id != job.id } + [job])
    }

    @discardableResult
    public func remove(_ id: String) -> PausedJob? {
        lock.lock(); defer { lock.unlock() }
        let jobs = load()
        save(jobs.filter { $0.id != id })
        return jobs.first { $0.id == id }
    }

    /// Resumes everything and empties the store. Returns how many processes were continued.
    @discardableResult
    public func resumeAll() -> Int {
        lock.lock(); defer { lock.unlock() }
        let n = load().reduce(0) { $0 + resumeJob($1) }
        save([])
        return n
    }

    /// Forgets tasks that have exited on their own (or been ended some other way).
    public func pruneFinished() {
        lock.lock(); defer { lock.unlock() }
        let jobs = load()
        let alive = jobs.filter(\.isAlive)
        if alive.count != jobs.count { save(alive) }
    }

    private func load() -> [PausedJob] {
        guard let url else { return memory }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? dec.decode([PausedJob].self, from: data)) ?? []
    }

    private func save(_ jobs: [PausedJob]) {
        guard let url else { memory = jobs; return }
        if jobs.isEmpty { try? FileManager.default.removeItem(at: url); return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(jobs).write(to: url, options: .atomic)
    }
}
