#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

public struct Proc {
    public let pid: pid_t
    /// Linux rewrites it to 1 for orphans adopted by `systemd --user` (see Subreaper).
    public internal(set) var ppid: pid_t
    public let uid: uid_t
    public let pgid: pid_t
    public let startTime: Date
    public let isZombie: Bool
    public let hasControllingTTY: Bool
    public let comm: String
    public var path: String = ""
    public var argv: [String] = []
    public var env: [String: String] = [:]
    public var cwd: String = ""
    public var stdoutPath: String = ""
    /// Same metric as top's MEM column and Activity Monitor's "Memory" (includes compressed pages).
    public var footprint: UInt64 = 0
    public var cpuNanos: UInt64 = 0
    public var readable = false
    /// Linux: part of a systemd service (its cgroup is a .service unit), which systemd keeps running on purpose.
    public var systemdService = false

    public var identity: ProcIdentity { ProcIdentity(pid: pid, startTime: startTime) }
    public var commandLine: String { argv.isEmpty ? (path.isEmpty ? comm : path) : argv.joined(separator: " ") }
    public var age: TimeInterval { Date().timeIntervalSince(startTime) }
    public var name: String { path.isEmpty ? comm : executableName(path) }

    /// One environment variable. Windows names are case-insensitive: `ClaudeCode` there is `CLAUDECODE`.
    public func environment(_ variable: String) -> String? {
        if let v = env[variable] { return v }
        #if os(Windows)
        guard !env.isEmpty else { return nil }
        let upper = variable.uppercased()
        return env.first { $0.key.uppercased() == upper }?.value
        #else
        return nil
        #endif
    }
}

/// The program name in a path: `node` for /usr/local/bin/node, and on Windows also for C:\nodejs\node.exe.
public func executableName(_ path: String) -> String {
    #if os(Windows)
    let base = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? path
    return base.lowercased().hasSuffix(".exe") ? String(base.dropLast(4)) : base
    #else
    return (path as NSString).lastPathComponent
    #endif
}

/// Path prefix test; Windows paths are case-insensitive (C:\Windows and C:\WINDOWS are the same folder).
public func pathHasPrefix(_ path: String, _ prefix: String) -> Bool {
    #if os(Windows)
    return path.lowercased().hasPrefix(prefix.lowercased())
    #else
    return path.hasPrefix(prefix)
    #endif
}

/// Splits a Windows command line the way the C runtime builds argv: spaces separate arguments outside double
/// quotes, `\"` is a literal quote, and backslashes are literal unless they precede a quote.
func windowsCommandLineArguments(_ line: String) -> [String] {
    var out: [String] = [], current = "", quoted = false, started = false, slashes = 0
    for ch in line {
        if ch == "\\" { slashes += 1; continue }
        if ch == "\"" {
            current += String(repeating: "\\", count: slashes / 2)
            if slashes % 2 == 1 { current.append("\"") } else { quoted.toggle() }
            slashes = 0
            started = true
            continue
        }
        if slashes > 0 { current += String(repeating: "\\", count: slashes); slashes = 0; started = true }
        if (ch == " " || ch == "\t") && !quoted {
            if started { out.append(current); current = ""; started = false }
        } else {
            current.append(ch)
            started = true
        }
    }
    current += String(repeating: "\\", count: slashes)
    if started || slashes > 0 { out.append(current) }
    return out
}

/// A Windows environment block, as read from another process: "NAME=value" UTF-16 strings, each ending in NUL,
/// with an empty string after the last. The bytes are untrusted: parsing stops at the end of the buffer even
/// without the closing NUL, entries without a name are skipped (including the "=C:=C:\\dir" ones cmd.exe keeps
/// for each drive's folder), and a name that differs only in case from an earlier one is ignored, as Windows treats
/// them as the same variable.
func parseWindowsEnvironmentBlock<C: Collection>(_ units: C, maxEntries: Int = 4096) -> [String: String] where C.Element == UInt16 {
    var env: [String: String] = [:], seen = Set<String>()
    var entry: [UInt16] = []
    func finish() -> Bool {
        defer { entry.removeAll(keepingCapacity: true) }
        guard !entry.isEmpty else { return false }  // an empty string ends the block
        let s = String(decoding: entry, as: UTF16.self)
        if let eq = s.firstIndex(of: "="), eq != s.startIndex {
            let name = String(s[..<eq])
            if seen.insert(name.uppercased()).inserted { env[name] = String(s[s.index(after: eq)...]) }
        }
        return env.count < maxEntries
    }
    for u in units {
        if u == 0 { if !finish() { return env } } else { entry.append(u) }
    }
    _ = finish()
    return env
}

/// A pid alone can be reused; pid + start time cannot.
public struct ProcIdentity: Hashable, Codable {
    public let pid: pid_t
    public let startTime: Date
    public init(pid: pid_t, startTime: Date) { self.pid = pid; self.startTime = startTime }
    public init?(key: String) {
        let parts = key.split(separator: "@")
        guard parts.count == 2, let pid = pid_t(parts[0]), let t = Double(parts[1]) else { return nil }
        self.init(pid: pid, startTime: Date(timeIntervalSince1970: t))
    }
    public var key: String { "\(pid)@\(String(format: "%.6f", startTime.timeIntervalSince1970))" }
}

public struct ProcTable {
    public enum Detail {
        /// kinfo only: pid tree, uid, start time, zombie flag. What the reaper needs.
        case minimal
        /// + executable path for everyone, + memory and CPU time for our own processes.
        case usage
        /// + argv, environment, cwd and stdout path for our own processes. What the scanner needs.
        case full
    }

    public let procs: [pid_t: Proc]
    public let children: [pid_t: [pid_t]]
    public let takenAt: Date

    public init(procs: [Proc], takenAt: Date = Date()) {
        var byPid: [pid_t: Proc] = [:]
        byPid.reserveCapacity(procs.count)
        for p in procs { byPid[p.pid] = p }
        var kids: [pid_t: [pid_t]] = [:]
        kids.reserveCapacity(procs.count / 2)
        for p in procs where p.pid != p.ppid { kids[p.ppid, default: []].append(p.pid) }
        self.procs = byPid
        self.children = kids
        self.takenAt = takenAt
    }

    public func tree(_ root: pid_t) -> [pid_t] {
        var out: [pid_t] = [], stack = [root]
        while let p = stack.popLast() { out.append(p); stack.append(contentsOf: children[p] ?? []) }
        return out
    }

    public func ancestors(_ pid: pid_t) -> [pid_t] {
        var out: [pid_t] = [], cur = procs[pid]?.ppid ?? 0
        while cur > 1, let p = procs[cur], !out.contains(cur) { out.append(cur); cur = p.ppid }
        return out
    }
}

#if os(macOS)
extension ProcTable {
    public static func snapshot(_ detail: Detail = .full, uid: uid_t = getuid()) -> ProcTable {
        var out: [Proc] = []
        for kp in kinfoAll() {
            var p = Proc(
                pid: kp.kp_proc.p_pid,
                ppid: kp.kp_eproc.e_ppid,
                uid: kp.kp_eproc.e_ucred.cr_uid,
                pgid: kp.kp_eproc.e_pgid,
                startTime: Date(timeIntervalSince1970: Double(kp.kp_proc.p_un.__p_starttime.tv_sec)
                                + Double(kp.kp_proc.p_un.__p_starttime.tv_usec) / 1e6),
                isZombie: kp.kp_proc.p_stat == SZOMB,
                hasControllingTTY: (kp.kp_proc.p_flag & P_CONTROLT) != 0,
                comm: withUnsafeBytes(of: kp.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            )
            if detail != .minimal && !p.isZombie {
                p.path = pidPath(p.pid)
                if p.uid == uid { fillUsage(&p) }
                if detail == .full && p.readable { fillDetails(&p) }
            }
            out.append(p)
        }
        return ProcTable(procs: out)
    }
}

private func kinfoAll() -> [kinfo_proc] {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
    var size = 0
    guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
    size += size / 8
    var buf = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
    guard sysctl(&mib, 4, &buf, &size, nil, 0) == 0 else { return [] }
    return Array(buf.prefix(size / MemoryLayout<kinfo_proc>.stride))
}

private func pidPath(_ pid: pid_t) -> String {
    var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
}

/// rusage CPU times are Mach ticks on Apple Silicon (125/3 ns each), not nanoseconds.
private let timebase: mach_timebase_info_data_t = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return t }()

private func fillUsage(_ p: inout Proc) {
    var ri = rusage_info_v4()
    let rr = withUnsafeMutablePointer(to: &ri) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p.pid, RUSAGE_INFO_V4, $0) }
    }
    guard rr == 0 else { return }
    p.readable = true
    p.footprint = ri.ri_phys_footprint
    p.cpuNanos = (ri.ri_user_time + ri.ri_system_time) * UInt64(timebase.numer) / UInt64(timebase.denom)
}

private func fillDetails(_ p: inout Proc) {
    var vp = proc_vnodepathinfo()
    if proc_pidinfo(p.pid, PROC_PIDVNODEPATHINFO, 0, &vp, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 {
        p.cwd = withUnsafeBytes(of: vp.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    var fdv = vnode_fdinfowithpath()
    if proc_pidfdinfo(p.pid, 1, PROC_PIDFDVNODEPATHINFO, &fdv, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 {
        p.stdoutPath = withUnsafeBytes(of: fdv.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, p.pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return }
    (p.argv, p.env) = parseProcArgs(Array(buf.prefix(size)))
}
#endif

/// KERN_PROCARGS2 layout: int32 argc, exec path, NUL padding, argv[argc], env..., then "apple" strings.
func parseProcArgs(_ buf: [UInt8]) -> ([String], [String: String]) {
    guard buf.count > 4 else { return ([], [:]) }
    let argc = buf.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
    var i = 4
    while i < buf.count && buf[i] != 0 { i += 1 }
    while i < buf.count && buf[i] == 0 { i += 1 }
    var strings: [String] = []
    while i < buf.count {
        let start = i
        while i < buf.count && buf[i] != 0 { i += 1 }
        if i == start { break }
        strings.append(String(decoding: buf[start..<i], as: UTF8.self))
        i += 1
    }
    let n = max(0, min(Int(argc), strings.count))
    var env: [String: String] = [:]
    for kv in strings[n...] {
        guard let eq = kv.firstIndex(of: "=") else { continue }
        env[String(kv[..<eq])] = String(kv[kv.index(after: eq)...])
    }
    return (Array(strings[..<n]), env)
}
