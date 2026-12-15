#if os(Windows)
import Foundation
import WinSDK

// Windows kernel: the same data as the macOS sysctl/libproc calls and Linux's /proc, from Toolhelp, the process
// APIs and iphlpapi. A normal user can read the path, start time and memory of most processes; the command line,
// working directory and environment only of their own (not elevated) ones. There is no controlling terminal.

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

// MARK: Working directory and environment

/// Offsets in the PEB and RTL_USER_PROCESS_PARAMETERS (phnt's ntpebteb.h / ntrtl.h; psutil reads the same fields).
/// A 64-bit Mopsy reads 64-bit targets with the native layout and 32-bit (WOW64) targets with the 32-bit one.
private struct ParamsLayout {
    let pointer: Int  // pointer size in the target
    let processParameters: Int  // in the PEB
    let length: Int  // RTL_USER_PROCESS_PARAMETERS.Length, the size of the structure as the target has it
    let currentDirectory: Int  // CurrentDirectory.DosPath, a UNICODE_STRING
    let stringBuffer: Int  // offset of Buffer inside a UNICODE_STRING
    let environment: Int
    let environmentSize: Int  // Windows 8 and later; zero or past `length` before that
    static let x64 = ParamsLayout(pointer: 8, processParameters: 0x20, length: 0x4, currentDirectory: 0x38, stringBuffer: 8,
                                  environment: 0x80, environmentSize: 0x3F0)
    static let x86 = ParamsLayout(pointer: 4, processParameters: 0x10, length: 0x4, currentDirectory: 0x24, stringBuffer: 4,
                                  environment: 0x48, environmentSize: 0x290)
}

private let maxEnvironmentBytes = 1 << 20
private let maxDirectoryBytes = 32 * 1024 * 2

/// `count` bytes of another process's memory, or nil if any of it can't be read (it exited, or changed under us).
private func readMemory(_ h: HANDLE, _ address: UInt64, _ count: Int) -> [UInt8]? {
    guard count > 0, address != 0, let base = UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: address)) else { return nil }
    var buf = [UInt8](repeating: 0, count: count)
    var read: SIZE_T = 0
    let ok = buf.withUnsafeMutableBytes { ReadProcessMemory(h, base, $0.baseAddress, SIZE_T(count), &read) }
    return ok && Int(read) == count ? buf : nil
}

/// An environment block of unknown size: page by page until the empty string that ends it, the first page that
/// can't be read, or `maxEnvironmentBytes`.
private func readEnvironmentPages(_ h: HANDLE, _ address: UInt64) -> [UInt8] {
    var out: [UInt8] = [], at = address
    while out.count < maxEnvironmentBytes {
        let toPageEnd = Int(pageSize - at % pageSize)
        guard let chunk = readMemory(h, at, Swift.min(toPageEnd, maxEnvironmentBytes - out.count)) else { break }
        let start = out.count
        out += chunk
        // Two NUL code units in a row, at an even offset: the end of the block.
        var i = Swift.max(0, start - 2) & ~1
        while i + 3 < out.count {
            if out[i] == 0, out[i + 1] == 0, out[i + 2] == 0, out[i + 3] == 0 { return Array(out[..<(i + 4)]) }
            i += 2
        }
        at += UInt64(chunk.count)
    }
    return out
}

private extension Array where Element == UInt8 {
    /// Little-endian unsigned integer of `size` bytes at `offset`; nil past the end.
    func uint(at offset: Int, size: Int) -> UInt64? {
        guard offset >= 0, offset + size <= count else { return nil }
        var v: UInt64 = 0
        for i in (0..<size).reversed() { v = v << 8 | UInt64(self[offset + i]) }
        return v
    }
}

/// Environments already read, by identity. A process's environment is fixed when it starts (agents set their markers
/// then); only the process itself can change it later, so it is read once while the folder, which changes, is read
/// on every snapshot. Pruned to the processes of the latest full snapshot.
private let environmentCache = EnvironmentCache()
private final class EnvironmentCache {
    private let lock = NSLock()
    private var entries: [ProcIdentity: [String: String]] = [:]
    func get(_ id: ProcIdentity) -> [String: String]? { lock.lock(); defer { lock.unlock() }; return entries[id] }
    func set(_ id: ProcIdentity, _ env: [String: String]) { lock.lock(); entries[id] = env; lock.unlock() }
    func keep(_ ids: Set<ProcIdentity>) { lock.lock(); entries = entries.filter { ids.contains($0.key) }; lock.unlock() }
}

/// The working directory and environment of a process of this user, read from its PEB as psutil and Process
/// Explorer do. `knownEnvironment`: skip reading the environment and return this one. Needs PROCESS_VM_READ, which Windows grants for the user's own processes at the same or lower
/// integrity; elevated and other users' processes fail to open and keep both empty. Everything read is bounded
/// and checked, since the target can change or exit while we read.
private func directoryAndEnvironment(_ pid: pid_t, knownEnvironment: [String: String]?) -> (cwd: String, env: [String: String])? {
    guard let query = ntQueryInformationProcess,
          let h = OpenProcess(DWORD(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ), false, DWORD(bitPattern: pid)) else { return nil }
    defer { CloseHandle(h) }
    var layout = ParamsLayout.x64
    var peb: UInt64 = 0
    // ProcessWow64Information (26): the PEB32's address for a 32-bit process, zero for a native one.
    var peb32: UInt = 0
    var len: ULONG = 0
    if query(h, 26, &peb32, ULONG(MemoryLayout<UInt>.size), &len) >= 0, peb32 != 0 {
        layout = .x86
        peb = UInt64(peb32)
    } else {
        // ProcessBasicInformation (0): PebBaseAddress is the second field, after the padded exit status.
        var pbi = [UInt8](repeating: 0, count: 48)
        let ok = pbi.withUnsafeMutableBytes { query(h, 0, $0.baseAddress, 48, &len) } >= 0
        guard ok, let address = pbi.uint(at: 8, size: 8) else { return nil }
        peb = address
    }
    guard let pp = readMemory(h, peb + UInt64(layout.processParameters), layout.pointer),
          let params = pp.uint(at: 0, size: layout.pointer), params != 0 else { return nil }
    // The whole structure up to EnvironmentSize when the target has it, else just the fields before it.
    let full = layout.environmentSize + layout.pointer
    guard let block = readMemory(h, params, full) ?? readMemory(h, params, layout.environment + layout.pointer) else { return nil }

    var cwd = ""
    if let bytes = block.uint(at: layout.currentDirectory, size: 2),
       let buffer = block.uint(at: layout.currentDirectory + layout.stringBuffer, size: layout.pointer),
       bytes > 0, bytes % 2 == 0, bytes <= maxDirectoryBytes, let raw = readMemory(h, buffer, Int(bytes)) {
        cwd = String(decoding: stride(from: 0, to: raw.count - 1, by: 2).map { UInt16(raw[$0]) | UInt16(raw[$0 + 1]) << 8 }, as: UTF16.self)
        // Windows keeps a trailing backslash on the folder (C:\work\app\); only a drive root needs it.
        if cwd.count > 3, cwd.hasSuffix("\\") { cwd.removeLast() }
    }

    var env = knownEnvironment ?? [:]
    if knownEnvironment == nil, let address = block.uint(at: layout.environment, size: layout.pointer), address != 0 {
        let structSize = block.uint(at: layout.length, size: 4).map(Int.init) ?? 0
        let declared = block.count == full && structSize >= full ? Int(block.uint(at: layout.environmentSize, size: layout.pointer) ?? 0) : 0
        var raw: [UInt8]? = nil
        if declared > 0, declared <= maxEnvironmentBytes { raw = readMemory(h, address, declared & ~1) }
        let bytes = raw ?? readEnvironmentPages(h, address)
        env = parseWindowsEnvironmentBlock(stride(from: 0, to: bytes.count - 1, by: 2).lazy.map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 })
    }
    return (cwd, env)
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

        struct Info {
            var start = bootTime, uid: uid_t = 0, path = "", footprint: UInt64 = 0, cpu: UInt64 = 0, argv: [String] = []
            var cwd = "", env: [String: String] = [:]
        }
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
                    if detail == .full && i.uid == uid {
                        if let cl = commandLine(h) { i.argv = windowsCommandLineArguments(cl) }
                        let id = ProcIdentity(pid: e.pid, startTime: i.start)
                        if let (cwd, env) = directoryAndEnvironment(e.pid, knownEnvironment: environmentCache.get(id)) {
                            i.cwd = cwd
                            i.env = env
                            environmentCache.set(id, env)
                        }
                    }
                }
            }
            info[e.pid] = i
        }
        if detail == .full { environmentCache.keep(Set(info.map { ProcIdentity(pid: $0.key, startTime: $0.value.start) })) }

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
                p.cwd = i.cwd
                p.env = i.env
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
