#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// How close the Mac is to the "Your system has run out of application memory" dialog, where macOS pauses
/// apps and asks you to force quit one. It shows up once physical memory, the compressor and swap are all full.
public struct MemoryRisk: Equatable {
    public enum Level: Int, Comparable {
        case none = 0, high, critical
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    public let level: Level
    public let headline: String
    public let detail: String
    /// Set when the machine has been up for a long time with a lot in swap: only quitting the programs that own those
    /// pages gives them back, and a restart is the one way to do that for all of them.
    public let restartHint: String?

    /// `paging`: bytes per second moved between RAM and swap (see `PagingSampler`).
    public static func assess(_ s: SystemStats, uptime: TimeInterval, paging: Double = 0) -> MemoryRisk {
        let gb = 1_073_741_824.0, mb = 1_048_576.0
        let swapUsedFraction = s.swapTotal == 0 ? 0 : Double(s.swapUsed) / Double(s.swapTotal)
        let level: Level
        if s.pressure >= .critical || (s.swapTotal > 0 && s.swapFreeFraction < 0.1) || paging >= 60 * mb { level = .critical }
        else if swapUsedFraction >= 0.6 || (s.pressure >= .warning && Double(s.swapUsed) > 2 * gb) || paging >= 15 * mb { level = .high }
        else { level = .none }

        let headline: String
        if paging >= 15 * mb { headline = tr("正在频繁换页（每秒 \(formatBytes(UInt64(paging)))），所以会卡", "Swapping heavily (\(formatBytes(UInt64(paging)))/s), which is why things lag") }
        else if s.pressure >= .critical { headline = tr("系统内存压力严重，随时可能有 App 卡住", "Memory pressure is critical; apps may freeze at any moment") }
        else if level == .critical { headline = tr("swap 快满了（只剩 \(Int(s.swapFreeFraction * 100))%），随时可能有 App 卡住", "Swap is almost full (\(Int(s.swapFreeFraction * 100))% left); apps may freeze at any moment") }
        else { headline = tr("内存紧张，再多开几个程序就可能卡住", "Memory is tight; opening a few more programs could make things freeze") }
        var detail = tr("\(formatBytes(s.totalMemory)) 内存已用 \(formatBytes(s.memoryUsed))（含压缩的 \(formatBytes(s.compressed))），另有 \(formatBytes(s.swapUsed)) 写到了磁盘 swap。",
                    "\(formatBytes(s.memoryUsed)) of \(formatBytes(s.totalMemory)) memory used (\(formatBytes(s.compressed)) of it compressed), plus \(formatBytes(s.swapUsed)) written to swap on disk. ")
        #if os(macOS)
        let worst = tr("严重时 macOS 会暂停 App 并弹出「强制退出」窗口。", "At worst, macOS pauses apps and shows the Force Quit window.")
        let full = tr("这些都满了以后，macOS 会暂停 App 并弹出「强制退出」窗口。", "Once all of these are full, macOS pauses apps and shows the Force Quit window.")
        #elseif os(Windows)
        let worst = tr("严重时提交内存会用完，程序申请不到内存就会出错或崩溃。", "At worst, the commit limit runs out and programs that can't get memory fail or crash.")
        let full = tr("这些都满了以后，程序申请不到内存就会出错或崩溃。", "Once all of these are full, programs that can't get memory fail or crash.")
        #else
        let worst = tr("严重时内核会直接结束占内存最多的进程（OOM killer）。", "At worst, the kernel ends the biggest process outright (the OOM killer).")
        let full = tr("这些都满了以后，内核会直接结束占内存最多的进程（OOM killer）。", "Once all of these are full, the kernel ends the biggest process outright (the OOM killer).")
        #endif
        detail += paging >= 15 * mb
            ? tr("内存不够时，系统要不停地把数据在内存和磁盘之间搬来搬去，所有程序都会跟着变慢；", "When memory runs short, the system keeps moving data between memory and disk, and every program slows down. ") + worst
            : full
        var hint: String? = nil
        let days = Int(uptime / 86400)
        if days >= 7 && Double(s.swapUsed) > 0.25 * Double(s.totalMemory) {
            hint = tr("已经 \(days) 天没重启，swap 里积了 \(formatBytes(s.swapUsed))。swap 要等占用它的程序退出才会释放，重启一次最彻底。",
                      "No restart in \(days) days, and \(formatBytes(s.swapUsed)) has piled up in swap. Swap is only freed when the programs using it quit, so a restart clears it most thoroughly.")
        }
        return MemoryRisk(level: level, headline: headline, detail: detail, restartHint: hint)
    }
}

#if os(macOS)
public func systemUptime(now: Date = Date()) -> TimeInterval {
    var tv = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else { return 0 }
    return now.timeIntervalSince1970 - Double(tv.tv_sec)
}
#endif

/// Big processes owned by other users (root services, other accounts). proc_pid_rusage refuses those for an
/// unprivileged app, but `top` is setuid root and reports the same footprint number Activity Monitor shows.
/// About 0.4 s of CPU, so callers run it at most once a minute.
public func otherUsersBigProcesses(minBytes: UInt64 = 300 << 20, limit: Int = 4) -> [AppUsage] {
    #if os(Linux)
    return linuxOtherUsersBigProcesses(minBytes: minBytes, limit: limit)
    #elseif os(Windows)
    return windowsOtherUsersBigProcesses(minBytes: minBytes, limit: limit)
    #else
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/top")
    task.arguments = ["-l", "1", "-o", "mem", "-n", "25", "-stats", "pid,uid,mem"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { return [] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return parseTopOtherUsers(String(decoding: data, as: UTF8.self), me: getuid(), minBytes: minBytes, limit: limit,
                              path: pidPath)
    #endif
}

func parseTopOtherUsers(_ text: String, me: uid_t, minBytes: UInt64, limit: Int, path: (pid_t) -> String?) -> [AppUsage] {
    var out: [AppUsage] = []
    var inTable = false
    for line in text.split(separator: "\n") {
        let cols = line.split(separator: " ", omittingEmptySubsequences: true)
        if cols.first == "PID" { inTable = true; continue }
        guard inTable, cols.count >= 3, let pid = pid_t(cols[0]), let uid = UInt32(cols[1]), uid != me,
              let bytes = parseTopSize(String(cols[2])), bytes >= minBytes,
              let p = path(pid), !systemOwned(p) else { continue }
        let base = appName(fromPath: p) ?? (p as NSString).lastPathComponent
        out.append(AppUsage(name: base + (uid == 0 ? tr("（系统服务）", " (system service)") : tr("（其他用户）", " (other user)")), bytes: bytes, processes: 1,
                            ownerGone: false, otherUser: true))
        if out.count == limit { break }
    }
    return out
}

/// "1550M", "2280M+", "12G-", "820K"
func parseTopSize(_ s: String) -> UInt64? {
    let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
    guard let unit = t.last, let n = Double(t.dropLast()) else { return UInt64(t) }
    switch unit {
    case "K": return UInt64(n * 1024)
    case "M": return UInt64(n * 1_048_576)
    case "G": return UInt64(n * 1_073_741_824)
    case "B": return UInt64(n)
    default: return nil
    }
}

/// The kernel, WindowServer and other OS parts: large, but nothing the user can act on.
private func systemOwned(_ path: String) -> Bool {
    #if os(Windows)
    // Without a readable path (protected processes) it is the OS's too.
    return path.isEmpty || pathHasPrefix(path, windowsDirectory + "\\")
    #else
    return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/usr/bin/"].contains { path.hasPrefix($0) }
    #endif
}

#if os(macOS)
private func pidPath(_ pid: pid_t) -> String? {
    var buf = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &buf, 4096) > 0 ? String(cString: buf) : nil
}
#endif

/// Other users' big processes from a process table (Linux: /proc shows every user's memory without root).
func bigProcessesOfOtherUsers(_ table: ProcTable, me: uid_t, minBytes: UInt64, limit: Int) -> [AppUsage] {
    table.procs.values.filter { $0.uid != me && $0.footprint >= minBytes && !systemOwned($0.path) }
        .sorted { $0.footprint > $1.footprint }.prefix(limit)
        .map { p in AppUsage(name: p.name + (p.uid == 0 ? tr("（系统服务）", " (system service)") : tr("（其他用户）", " (other user)")),
                             bytes: p.footprint, processes: 1, ownerGone: false, otherUser: true) }
}
