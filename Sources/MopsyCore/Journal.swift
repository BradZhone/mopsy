#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// One line of `~/Library/Logs/Mopsy/journal.jsonl`. Environment variables are deliberately not stored:
/// they often hold tokens. argv can too, so the file is created owner-only.
public struct JournalEntry: Codable, Identifiable {
    public enum Kind: String, Codable {
        case cleaned        // the user clicked 清理
        case autoCleaned    // a rule in auto mode did it
        case wouldClean     // shadow mode: auto would have done it
        case failed
        case restarted
        case containersStopped  // a container group stopped from the panel; `argv` holds the container names
        case appExited           // a program from 谁在占内存 exited gracefully
        case appForceKilled      // a program from 谁在占内存 was force-ended
        case appTerminationFailed // a requested exit left survivors or was refused
    }
    public var id: String { "\(time.timeIntervalSince1970)-\(pid)-\(kind.rawValue)" }
    public let time: Date
    public let kind: Kind
    public let rule: String
    public let pid: pid_t
    public let startTime: Date
    public let executable: String
    public let argv: [String]
    public let cwd: String
    public let ports: [Int]
    public let bytes: UInt64
    public let treeSize: Int
    public var reasons: [String] = []
    public var report: ReapReport? = nil
    public var note: String? = nil

    public init(kind: Kind, finding f: Finding, report: ReapReport? = nil, note: String? = nil, time: Date = Date()) {
        self.time = time
        self.kind = kind
        self.rule = f.rule
        self.pid = f.root.pid
        self.startTime = f.root.startTime
        self.executable = f.root.path
        self.argv = f.root.argv
        self.cwd = f.root.cwd
        self.ports = f.listening.map(\.port)
        self.bytes = f.reclaimBytes
        self.treeSize = f.tree.count
        self.reasons = f.reasons
        self.report = report
        self.note = note
    }

    /// A container group stopped from the panel.
    public init(stopped g: ContainerGroup, failures: [String: String], time: Date = Date()) {
        self.time = time
        kind = failures.isEmpty ? .containersStopped : .failed
        rule = "docker"
        pid = 0
        startTime = g.containers.map(\.startedAt).min() ?? time
        executable = "docker"
        argv = g.containers.map(\.name)
        cwd = g.workdir ?? ""
        ports = g.ports
        bytes = g.memory
        treeSize = g.containers.count
        reasons = [tr("项目 \(g.project)", "Project \(g.project)")] + (g.idleFor.map { [tr("\(formatAge($0)) 没有连接", "No connections for \(formatAge($0))")] } ?? [])
        note = failures.isEmpty ? nil : failures.map { tr("\($0.key)：\($0.value)", "\($0.key): \($0.value)") }.joined(separator: tr("；", "; "))
    }

    public init(app: AppUsage, kind: Kind, report: UsageTerminationReport, time: Date = Date()) {
        self.time = time
        self.kind = kind
        self.rule = "app-usage"
        self.pid = app.members.first?.pid ?? app.responsibles.first?.pid ?? 0
        self.startTime = app.members.first?.startTime ?? app.responsibles.first?.startTime ?? time
        self.executable = app.name
        self.argv = [app.name]
        self.cwd = ""
        self.ports = []
        self.bytes = app.bytes
        self.treeSize = report.requested.count
        self.reasons = [tr("谁在占内存：\(formatBytes(app.bytes))", "Memory by app: \(formatBytes(app.bytes))")]
        self.report = nil
        self.note = report.refused ?? (report.survivors.isEmpty ? nil : tr("还有进程未退出：\(report.survivors.map(String.init).joined(separator: ", "))", "Processes still running: \(report.survivors.map(String.init).joined(separator: ", "))"))
    }
    /// A running task from 正在拖慢电脑的任务 that someone ended. Not restartable from history: it was live work.
    public init(job: HeavyJob, report: ReapReport, note: String? = nil, time: Date = Date()) {
        self.time = time
        kind = report.succeeded || report.alreadyGone ? .cleaned : .failed
        rule = "job"
        pid = job.root.pid
        startTime = job.root.startTime
        executable = job.root.path
        argv = job.root.argv
        cwd = job.root.cwd
        ports = []
        bytes = job.bytes
        treeSize = job.members.count
        reasons = [tr("正在运行的任务：\(job.name)", "Running task: \(job.name)")] + (job.session.map { [tr("tmux 会话 \($0)", "tmux session \($0)")] } ?? [])
        self.report = report
        self.note = report.refused ?? note
    }

    init(kind: Kind, copying e: JournalEntry, note: String?, time: Date = Date()) {
        self.time = time; self.kind = kind; self.rule = e.rule; self.pid = e.pid; self.startTime = e.startTime
        self.executable = e.executable; self.argv = e.argv; self.cwd = e.cwd; self.ports = e.ports
        self.bytes = e.bytes; self.treeSize = e.treeSize; self.note = note
    }

    public var canRestart: Bool {
        rule != "app-usage" && rule != "job" && (kind == .cleaned || kind == .autoCleaned || kind == .containersStopped)
            && !executable.isEmpty && !argv.isEmpty
    }
    public var isContainers: Bool { rule == "docker" }
    public var commandLine: String { argv.isEmpty ? executable : argv.joined(separator: " ") }
}

public final class Journal {
    public let url: URL
    private let maxBytes: Int
    private let lock = NSLock()

    public init(url: URL = Paths.journalFile, maxBytes: Int = 5 << 20) {
        self.url = url
        self.maxBytes = maxBytes
    }

    public func append(_ entry: JournalEntry) {
        lock.lock(); defer { lock.unlock() }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard var line = try? enc.encode(entry) else { return }
        line.append(0x0A)
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxBytes {
            let old = url.appendingPathExtension("1")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: url, to: old)
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: line)
    }

    /// Newest first.
    public func recent(_ limit: Int = 200) -> [JournalEntry] {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return text.split(separator: "\n").suffix(limit).reversed().compactMap { try? dec.decode(JournalEntry.self, from: Data($0.utf8)) }
    }
}

/// Starts a cleaned command again, detached, with output to a new log file. Best effort: the original
/// environment and terminal are not recorded, so PATH is rebuilt from the executable's folder and common tool dirs.
public func restart(_ e: JournalEntry, journal: Journal? = nil) throws -> pid_t {
    if e.isContainers {
        try DockerMonitor.start(names: e.argv)
        journal?.append(JournalEntry(kind: .restarted, copying: e, note: tr("已启动 \(e.argv.count) 个容器", "Started \(plural(e.argv.count, "container", "containers"))")))
        return 0
    }
    let fm = FileManager.default
    try fm.createDirectory(at: Paths.restartLogsDir, withIntermediateDirectories: true)
    let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
    let log = Paths.restartLogsDir.appendingPathComponent("\(executableName(e.executable))-\(stamp).log")
    fm.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])

    let p = Process()
    p.executableURL = URL(fileURLWithPath: e.executable)
    p.arguments = Array(e.argv.dropFirst())
    if !e.cwd.isEmpty && fm.fileExists(atPath: e.cwd) { p.currentDirectoryURL = URL(fileURLWithPath: e.cwd) }
    #if !os(Windows)
    var env = ProcessInfo.processInfo.environment
    let dirs = [(e.executable as NSString).deletingLastPathComponent, "/opt/homebrew/bin", "/usr/local/bin",
                NSHomeDirectory() + "/.local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    env["PATH"] = (dirs + (env["PATH"]?.split(separator: ":").map(String.init) ?? [])).reduce(into: [String]()) {
        if !$0.contains($1) { $0.append($1) }
    }.joined(separator: ":")
    p.environment = env
    #endif
    let out = try FileHandle(forWritingTo: log)
    p.standardOutput = out
    p.standardError = out
    p.standardInput = FileHandle.nullDevice
    try p.run()
    journal?.append(JournalEntry(kind: .restarted, copying: e, note: tr("输出写到 \(log.path)", "Output goes to \(log.path)")))
    return p.processIdentifier
}
