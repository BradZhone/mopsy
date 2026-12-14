#if os(Windows)
import Foundation
import WinSDK

// Windows kernel: the same data as the macOS sysctl/libproc calls and Linux's /proc, from Toolhelp, the process
// APIs and iphlpapi. A normal user can read the path, start time and memory of most processes; the command line
// only of their own. Environment, working directory and a controlling terminal aren't readable, so they stay empty.

/// FILETIME: 100 ns ticks since 1601.
private func ticks(_ ft: FILETIME) -> UInt64 { UInt64(ft.dwHighDateTime) << 32 | UInt64(ft.dwLowDateTime) }
private func date(_ ft: FILETIME) -> Date { Date(timeIntervalSince1970: Double(ticks(ft)) / 1e7 - 11_644_473_600) }

/// Start time of processes Windows won't let us open (the kernel's own, protected services). Fixed for the run so
/// their identity stays stable; they are never acted on.
private let bootTime = Date().addingTimeInterval(-Double(GetTickCount64()) / 1000)

public let pageSize: UInt64 = {
    var si = SYSTEM_INFO()
    GetSystemInfo(&si)
    return UInt64(si.dwPageSize)
}()

private func openProcess(_ pid: pid_t) -> HANDLE? {
    OpenProcess(DWORD(PROCESS_QUERY_LIMITED_INFORMATION), false, DWORD(bitPattern: pid))
}

private func creationTime(_ h: HANDLE) -> Date? {
    var created = FILETIME(), exited = FILETIME(), kernel = FILETIME(), user = FILETIME()
    guard GetProcessTimes(h, &created, &exited, &kernel, &user) else { return nil }
    return date(created)
}

/// Start time from GetProcessTimes. Nil once the process has exited, even if a handle still keeps it around.
public func startTime(of pid: pid_t) -> Date? {
    guard pid > 0, let h = openProcess(pid) else { return nil }
    defer { CloseHandle(h) }
    var code: DWORD = 0
    guard GetExitCodeProcess(h, &code), code == stillActive else { return nil }
    return creationTime(h)
}

public func systemUptime(now: Date = Date()) -> TimeInterval { Double(GetTickCount64()) / 1000 }

/// The SID of the user running Mopsy, as bytes.
private let mySID: [UInt8]? = tokenUserSID(GetCurrentProcess())

private func tokenUserSID(_ process: HANDLE) -> [UInt8]? {
    var token: HANDLE? = nil
    guard OpenProcessToken(process, DWORD(TOKEN_QUERY), &token), let token else { return nil }
    defer { CloseHandle(token) }
    var len: DWORD = 0
    _ = GetTokenInformation(token, TokenUser, nil, 0, &len)
    guard len > 0 else { return nil }
    var buf = [UInt8](repeating: 0, count: Int(len))
    let capacity = len
    guard GetTokenInformation(token, TokenUser, &buf, capacity, &len) else { return nil }
    return buf.withUnsafeBytes { raw -> [UInt8]? in
        guard let sid = raw.load(as: TOKEN_USER.self).User.Sid else { return nil }
        let n = Int(GetLengthSid(sid))
        return Array(UnsafeRawBufferPointer(start: sid, count: n))
    }
}

/// S-1-5-18, -19 and -20: SYSTEM, LocalService and NetworkService.
private func isServiceAccount(_ sid: [UInt8]) -> Bool {
    sid.count == 12 && sid[0..<8].elementsEqual([1, 1, 0, 0, 0, 0, 0, 5]) && (18...20).contains(sid[8])
        && sid[9..<12].allSatisfy { $0 == 0 }
}

private func owner(_ h: HANDLE) -> uid_t {
    // A token we can't read belongs to SYSTEM or an elevated process: either way not ours to act on.
    guard let sid = tokenUserSID(h) else { return 0 }
    if sid == mySID { return currentUserID }
    return isServiceAccount(sid) ? 0 : otherUserID
}

private func imagePath(_ h: HANDLE) -> String {
    var buf = [WCHAR](repeating: 0, count: 1024)
    var size = DWORD(buf.count)
    guard QueryFullProcessImageNameW(h, 0, &buf, &size) else { return "" }
    return String(decoding: buf[..<Int(size)], as: UTF16.self)
}

private typealias QueryInformationProcess = @convention(c) (HANDLE?, Int32, UnsafeMutableRawPointer?, ULONG, UnsafeMutablePointer<ULONG>?) -> LONG
private let ntQueryInformationProcess: QueryInformationProcess? = {
    guard let module = "ntdll.dll".withCString(encodedAs: UTF16.self, { GetModuleHandleW($0) }),
          let proc = GetProcAddress(module, "NtQueryInformationProcess") else { return nil }
    return unsafeBitCast(proc, to: QueryInformationProcess.self)
}()

/// ProcessCommandLineInformation (Windows 8.1+): a UNICODE_STRING followed by the text, readable with
/// PROCESS_QUERY_LIMITED_INFORMATION, so no reading of the other process's memory.
private func commandLine(_ h: HANDLE) -> String? {
    guard let query = ntQueryInformationProcess else { return nil }
    var len: ULONG = 0
    _ = query(h, 60, nil, 0, &len)
    guard len > 16, len < 1 << 20 else { return nil }
    var buf = [UInt8](repeating: 0, count: Int(len))
    let capacity = len
    return buf.withUnsafeMutableBytes { raw -> String? in
        guard query(h, 60, raw.baseAddress, capacity, &len) >= 0 else { return nil }
        let bytes = Int(raw.load(as: UInt16.self))
        guard let text = UnsafePointer<UInt16>(bitPattern: raw.load(fromByteOffset: 8, as: UInt.self)) else { return nil }
        return String(decoding: UnsafeBufferPointer(start: text, count: bytes / 2), as: UTF16.self)
    }
}

extension ProcTable {
    public static func snapshot(_ detail: Detail = .full, uid: uid_t = getuid()) -> ProcTable {
        var entries: [(pid: pid_t, ppid: pid_t, exe: String)] = []
        let snap = CreateToolhelp32Snapshot(DWORD(TH32CS_SNAPPROCESS), 0)
        guard let snap, snap != INVALID_HANDLE_VALUE else { return ProcTable(procs: []) }
        defer { CloseHandle(snap) }
        var pe = PROCESSENTRY32W()
        pe.dwSize = DWORD(MemoryLayout<PROCESSENTRY32W>.size)
        var more = Process32FirstW(snap, &pe)
        while more {
            let exe = withUnsafeBytes(of: pe.szExeFile) { String(decoding: $0.bindMemory(to: UInt16.self).prefix { $0 != 0 }, as: UTF16.self) }
            entries.append((pid_t(bitPattern: pe.th32ProcessID), pid_t(bitPattern: pe.th32ParentProcessID), exe))
            more = Process32NextW(snap, &pe)
        }

        struct Info { var start = bootTime, uid: uid_t = 0, path = "", footprint: UInt64 = 0, cpu: UInt64 = 0, argv: [String] = [] }
        var info: [pid_t: Info] = [:]
        for e in entries {
            var i = Info()
            if e.pid > 4, let h = openProcess(e.pid) {
                defer { CloseHandle(h) }
                var created = FILETIME(), exited = FILETIME(), kernel = FILETIME(), user = FILETIME()
                if GetProcessTimes(h, &created, &exited, &kernel, &user) {
                    i.start = date(created)
                    i.cpu = (ticks(kernel) + ticks(user)) * 100
                }
                i.uid = owner(h)
                if detail != .minimal {
                    i.path = imagePath(h)
                    var pmc = PROCESS_MEMORY_COUNTERS_EX()
                    let cb = DWORD(MemoryLayout<PROCESS_MEMORY_COUNTERS_EX>.size)
                    pmc.cb = cb
                    // Private bytes, committed for this process alone (paged out or not): the closest match to
                    // macOS's footprint and Linux's resident + swapped.
                    let ok = withUnsafeMutablePointer(to: &pmc) {
                        $0.withMemoryRebound(to: PROCESS_MEMORY_COUNTERS.self, capacity: 1) { K32GetProcessMemoryInfo(h, $0, cb) }
                    }
                    if ok { i.footprint = UInt64(pmc.PrivateUsage) }
                    if detail == .full && i.uid == uid, let cl = commandLine(h) { i.argv = windowsCommandLineArguments(cl) }
                }
            }
            info[e.pid] = i
        }

        var out: [Proc] = []
        out.reserveCapacity(entries.count)
        for e in entries {
            let i = info[e.pid] ?? Info()
            // Windows never reparents: a child keeps its dead parent's pid, which may since belong to a newer
            // process. Either way it is an orphan, so it is filed under pid 1 (never a real pid on Windows, where
            // pids are multiples of 4), as launchd and init adopt orphans elsewhere.
            var ppid = e.ppid
            if e.pid > 4, ppid != 0, ppid == e.pid || !(info[ppid].map { $0.start <= i.start } ?? false) { ppid = 1 }
            let comm = e.exe.lowercased().hasSuffix(".exe") ? String(e.exe.dropLast(4)) : e.exe
            var p = Proc(pid: e.pid, ppid: ppid, uid: i.uid, pgid: 0, startTime: i.start, isZombie: false,
                         hasControllingTTY: false, comm: comm)
            if detail != .minimal {
                p.path = i.path
                p.footprint = i.footprint
                p.cpuNanos = i.cpu
                p.readable = i.uid == uid
                p.argv = i.argv
            }
            out.append(p)
        }
        return ProcTable(procs: out)
    }
}

extension SystemStats {
    /// GlobalMemoryStatusEx for RAM and load; the commit charge beyond physical memory stands in for swap.
    public static func read() -> SystemStats {
        var ms = MEMORYSTATUSEX()
        ms.dwLength = DWORD(MemoryLayout<MEMORYSTATUSEX>.size)
        _ = GlobalMemoryStatusEx(&ms)
        var perf = PERFORMANCE_INFORMATION()
        let cb = DWORD(MemoryLayout<PERFORMANCE_INFORMATION>.size)
        perf.cb = cb
        _ = K32GetPerformanceInfo(&perf, cb)
        let page = UInt64(perf.PageSize)
        let physical = UInt64(perf.PhysicalTotal) * page
        let commit = UInt64(perf.CommitTotal) * page, limit = UInt64(perf.CommitLimit) * page
        // Windows has no swap partition: the pagefile backs committed memory that doesn't fit in RAM. Commit beyond
        // physical memory is what can only live in the pagefile, and the commit limit beyond it is the pagefile's room.
        let swapUsed = commit > physical ? commit - physical : 0
        let swapTotal = limit > physical ? limit - physical : 0
        let load = ms.dwMemoryLoad
        let pressure: PressureLevel = load >= 95 ? .critical : load >= 85 ? .warning : .normal
        let total = ms.ullTotalPhys, available = ms.ullAvailPhys
        return SystemStats(totalMemory: total, appMemory: total > available ? total - available : 0, wired: 0, compressed: 0,
                           swapUsed: swapUsed, swapTotal: swapTotal, pressure: pressure, loadAverage: (0, 0, 0))
    }
}

/// Busy and total CPU time since boot, all cores, in 100 ns units. Kernel time includes idle time.
func cpuTicks() -> (busy: UInt64, total: UInt64)? {
    var idle = FILETIME(), kernel = FILETIME(), user = FILETIME()
    guard GetSystemTimes(&idle, &kernel, &user) else { return nil }
    let total = ticks(kernel) + ticks(user), i = ticks(idle)
    return (busy: total > i ? total - i : 0, total: total)
}

extension SocketMap {
    /// TCP sockets of the given pids from GetExtendedTcpTable, which names the owning pid of every row.
    public static func scan(_ pids: [pid_t]) -> SocketMap {
        let wanted = Set(pids)
        var byPid: [pid_t: SocketInfo] = [:]
        for layout in [TCPRowLayout.v4, .v6] {
            for row in tcpTable(family: layout.family, rowSize: layout.size) {
                let pid = pid_t(bitPattern: row.load(at: layout.owner))
                guard wanted.contains(pid) else { continue }
                let local = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: row.load(at: layout.localPort))))
                let remote = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: row.load(at: layout.remotePort))))
                let state = row.load(at: layout.state)
                var info = byPid[pid] ?? SocketInfo()
                // MIB_TCP_STATE_LISTEN 2, MIB_TCP_STATE_ESTAB 5.
                if state == 2 {
                    let wildcard = row.dropFirst(layout.localAddr).prefix(layout.addrLength).allSatisfy { $0 == 0 }
                    info.listening.append(ListenSocket(port: local, wildcard: wildcard))
                } else if state == 5 {
                    info.established.append(TCPEndpoint(localPort: local, remotePort: remote))
                }
                byPid[pid] = info
            }
        }
        for pid in pids where byPid[pid] == nil { byPid[pid] = SocketInfo() }
        return SocketMap(byPid: byPid)
    }
}

/// Byte offsets in MIB_TCPROW_OWNER_PID (24 bytes) and MIB_TCP6ROW_OWNER_PID (56 bytes). Ports sit in the low
/// 16 bits of a DWORD, in network byte order.
private struct TCPRowLayout {
    let family: Int32, size: Int, state: Int, localAddr: Int, addrLength: Int, localPort: Int, remotePort: Int, owner: Int
    static let v4 = TCPRowLayout(family: Int32(AF_INET), size: 24, state: 0, localAddr: 4, addrLength: 4, localPort: 8, remotePort: 16, owner: 20)
    static let v6 = TCPRowLayout(family: Int32(AF_INET6), size: 56, state: 48, localAddr: 0, addrLength: 16, localPort: 20, remotePort: 44, owner: 52)
}

private extension ArraySlice where Element == UInt8 {
    func load(at offset: Int) -> UInt32 {
        let i = startIndex + offset
        return UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }
}

/// Rows of the owner-pid TCP table for one address family, as raw bytes.
private func tcpTable(family: Int32, rowSize: Int) -> [ArraySlice<UInt8>] {
    var size: DWORD = 0
    _ = GetExtendedTcpTable(nil, &size, false, ULONG(family), TCP_TABLE_OWNER_PID_ALL, 0)
    for _ in 0..<3 {
        var buf = [UInt8](repeating: 0, count: Int(size) + 4096)
        size = DWORD(buf.count)
        let rc = buf.withUnsafeMutableBytes { GetExtendedTcpTable($0.baseAddress, &size, false, ULONG(family), TCP_TABLE_OWNER_PID_ALL, 0) }
        if rc == DWORD(ERROR_INSUFFICIENT_BUFFER) { continue }
        guard rc == DWORD(NO_ERROR), buf.count >= 4 else { return [] }
        let count = Int(buf[0...].load(at: 0))
        // The rows start after dwNumEntries, aligned to 4 bytes.
        return (0..<count).compactMap { n in
            let start = 4 + n * rowSize
            return start + rowSize <= buf.count ? buf[start..<(start + rowSize)] : nil
        }
    }
    return []
}

func windowsOtherUsersBigProcesses(minBytes: UInt64, limit: Int) -> [AppUsage] {
    bigProcessesOfOtherUsers(ProcTable.snapshot(.usage), me: getuid(), minBytes: minBytes, limit: limit)
}
#endif
