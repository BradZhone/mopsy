#if os(Linux)
import Foundation
import Glibc

// Linux kernel: the same data as the macOS sysctl/libproc calls, read from /proc. Everything here is readable by an
// unprivileged user for their own processes; other users' processes show their memory but not their environment.

private func readText(_ path: String) -> String? {
    guard let d = FileManager.default.contents(atPath: path) else { return nil }
    return String(decoding: d, as: UTF8.self)
}

private func readBytes(_ path: String) -> [UInt8]? {
    FileManager.default.contents(atPath: path).map { [UInt8]($0) }
}

private func link(_ path: String) -> String {
    (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) ?? ""
}

private let clockTicks = Double(sysconf(Int32(_SC_CLK_TCK)))
public let pageSize = UInt64(sysconf(Int32(_SC_PAGESIZE)))

/// Boot time, from /proc/stat's btime.
private let bootTime: Double = {
    for line in (readText("/proc/stat") ?? "").split(separator: "\n") where line.hasPrefix("btime ") {
        return Double(line.dropFirst(6).trimmingCharacters(in: .whitespaces)) ?? 0
    }
    return 0
}()

/// Fields of /proc/<pid>/stat after the command name (which may contain spaces and parentheses).
private func statFields(_ pid: pid_t) -> (comm: String, fields: [Substring])? {
    guard let s = readText("/proc/\(pid)/stat"), let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")") else { return nil }
    let comm = String(s[s.index(after: open)..<close])
    let rest = s[s.index(close, offsetBy: 2)...].split(separator: " ")
    return (comm, rest)
}

/// Start time from /proc/<pid>/stat (field 22, in clock ticks since boot). Nil for zombies and dead pids.
public func startTime(of pid: pid_t) -> Date? {
    guard let (_, f) = statFields(pid), f.count > 19, f[0] != "Z", let ticks = Double(f[19]) else { return nil }
    return Date(timeIntervalSince1970: bootTime + ticks / clockTicks)
}

public func systemUptime(now: Date = Date()) -> TimeInterval {
    guard let s = readText("/proc/uptime"), let up = s.split(separator: " ").first.flatMap({ Double($0) }) else { return 0 }
    return up
}

extension ProcTable {
    public static func snapshot(_ detail: Detail = .full, uid: uid_t = getuid()) -> ProcTable {
        var out: [Proc] = []
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? []
        for e in entries {
            guard let pid = pid_t(e), let (comm, f) = statFields(pid), f.count > 19 else { continue }
            // Fields (0-based, after the command): 0 state, 1 ppid, 2 pgrp, 4 tty_nr, 11 utime, 12 stime, 19 starttime.
            var owner: uid_t = 0
            for line in (readText("/proc/\(pid)/status") ?? "").split(separator: "\n") where line.hasPrefix("Uid:") {
                owner = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).dropFirst().first.flatMap { uid_t($0) } ?? 0
            }
            var p = Proc(pid: pid, ppid: pid_t(f[1]) ?? 0, uid: owner, pgid: pid_t(f[2]) ?? 0,
                         startTime: Date(timeIntervalSince1970: bootTime + (Double(f[19]) ?? 0) / clockTicks),
                         isZombie: f[0] == "Z", hasControllingTTY: (Int(f[4]) ?? 0) != 0, comm: comm)
            if detail != .minimal && !p.isZombie {
                p.path = link("/proc/\(pid)/exe")
                // Memory: resident plus swapped, the closest match to macOS's footprint. Readable for every user.
                p.footprint = linuxFootprint(pid)
                p.cpuNanos = UInt64(((Double(f[11]) ?? 0) + (Double(f[12]) ?? 0)) / clockTicks * 1e9)
                p.readable = p.uid == uid
                if detail == .full && p.readable {
                    let args = readBytes("/proc/\(pid)/cmdline") ?? []
                    p.argv = args.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
                    while p.argv.last == "" { p.argv.removeLast() }
                    for kv in (readBytes("/proc/\(pid)/environ") ?? []).split(separator: 0) {
                        let s = String(decoding: kv, as: UTF8.self)
                        if let eq = s.firstIndex(of: "=") { p.env[String(s[..<eq])] = String(s[s.index(after: eq)...]) }
                    }
                    p.cwd = link("/proc/\(pid)/cwd")
                    p.stdoutPath = link("/proc/\(pid)/fd/1")
                }
            }
            out.append(p)
        }
        // Orphans adopted by the user's systemd count as under pid 1, and services count as managed; see Subreaper.
        let managers = Set(out.filter { Subreaper.isUserManager(comm: $0.comm, uid: $0.uid, ppid: $0.ppid) }.map(\.pid))
        for i in out.indices where out[i].uid == uid && (out[i].ppid == 1 || managers.contains(out[i].ppid)) {
            if Subreaper.isService(cgroup: readText("/proc/\(out[i].pid)/cgroup") ?? "") { out[i].systemdService = true }
            else { out[i].ppid = 1 }
        }
        return ProcTable(procs: out)
    }
}

/// VmRSS + VmSwap from /proc/<pid>/status, in bytes.
func linuxFootprint(_ pid: pid_t) -> UInt64 {
    var kb: UInt64 = 0
    for line in (readText("/proc/\(pid)/status") ?? "").split(separator: "\n") where line.hasPrefix("VmRSS:") || line.hasPrefix("VmSwap:") {
        kb += line.split(whereSeparator: { $0 == " " || $0 == "\t" }).dropFirst().first.flatMap { UInt64($0) } ?? 0
    }
    return kb * 1024
}

extension SystemStats {
    /// /proc/meminfo, /proc/vmstat, PSI memory pressure and /proc/loadavg.
    public static func read() -> SystemStats {
        var m: [String: UInt64] = [:]
        for line in (readText("/proc/meminfo") ?? "").split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == ":" || $0 == " " })
            if parts.count >= 2, let v = UInt64(parts[1]) { m[String(parts[0])] = v * 1024 }
        }
        var vm: [String: UInt64] = [:]
        for line in (readText("/proc/vmstat") ?? "").split(separator: "\n") {
            let parts = line.split(separator: " ")
            if parts.count == 2, let v = UInt64(parts[1]) { vm[String(parts[0])] = v }
        }
        let total = m["MemTotal"] ?? 0, available = m["MemAvailable"] ?? 0
        // Pressure from PSI: the share of time tasks stalled waiting for memory over the last 10 s.
        var pressure = PressureLevel.normal
        if let psi = readText("/proc/pressure/memory"), let some = psi.split(separator: "\n").first,
           let avg = some.split(separator: " ").first(where: { $0.hasPrefix("avg10=") }).flatMap({ Double($0.dropFirst(6)) }) {
            pressure = avg >= 10 ? .critical : avg >= 1 ? .warning : .normal
        }
        let load = (readText("/proc/loadavg") ?? "").split(separator: " ").prefix(3).map { Double($0) ?? 0 }
        let used = total > available ? total - available : 0
        let swapTotal = m["SwapTotal"] ?? 0, swapFree = m["SwapFree"] ?? 0
        return SystemStats(totalMemory: total, appMemory: used, wired: 0, compressed: 0,
                           swapUsed: swapTotal > swapFree ? swapTotal - swapFree : 0, swapTotal: swapTotal,
                           pressure: pressure, loadAverage: (load.count > 0 ? load[0] : 0, load.count > 1 ? load[1] : 0, load.count > 2 ? load[2] : 0),
                           swapIns: vm["pswpin"] ?? 0, swapOuts: vm["pswpout"] ?? 0)
    }
}

/// Busy and total CPU ticks since boot, all cores, from the first line of /proc/stat.
func cpuTicks() -> (busy: UInt64, total: UInt64)? {
    guard let line = (readText("/proc/stat") ?? "").split(separator: "\n").first, line.hasPrefix("cpu ") else { return nil }
    let v = line.split(separator: " ").dropFirst().compactMap { UInt64($0) }
    guard v.count >= 4 else { return nil }
    let idle = v[3] + (v.count > 4 ? v[4] : 0)  // idle + iowait
    let total = v.prefix(8).reduce(0, +)
    return (busy: total - idle, total: total)
}

extension SocketMap {
    /// TCP sockets of the given pids: /proc/net/tcp{,6} rows matched to each pid's socket inodes.
    public static func scan(_ pids: [pid_t]) -> SocketMap {
        // inode → (state, local port, remote port, wildcard)
        var rows: [String: (state: String, local: Int, remote: Int, wildcard: Bool)] = [:]
        for file in ["/proc/net/tcp", "/proc/net/tcp6"] {
            for line in (readText(file) ?? "").split(separator: "\n").dropFirst() {
                let c = line.split(separator: " ")
                guard c.count > 9 else { continue }
                let local = c[1].split(separator: ":"), remote = c[2].split(separator: ":")
                guard local.count == 2, remote.count == 2, let lp = Int(local[1], radix: 16), let rp = Int(remote[1], radix: 16) else { continue }
                rows[String(c[9])] = (String(c[3]), lp, rp, local[0].allSatisfy { $0 == "0" })
            }
        }
        var byPid: [pid_t: SocketInfo] = [:]
        for pid in pids {
            let dir = "/proc/\(pid)/fd"
            guard let fds = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            var info = SocketInfo()
            for fd in fds {
                let target = link(dir + "/" + fd)
                guard target.hasPrefix("socket:["), let row = rows[String(target.dropFirst(8).dropLast())] else { continue }
                // States: 0A listen, 01 established.
                if row.state == "0A" { info.listening.append(ListenSocket(port: row.local, wildcard: row.wildcard)) }
                else if row.state == "01" { info.established.append(TCPEndpoint(localPort: row.local, remotePort: row.remote)) }
            }
            byPid[pid] = info
        }
        return SocketMap(byPid: byPid)
    }
}

func linuxOtherUsersBigProcesses(minBytes: UInt64, limit: Int) -> [AppUsage] {
    bigProcessesOfOtherUsers(ProcTable.snapshot(.usage), me: getuid(), minBytes: minBytes, limit: limit)
}
#endif
