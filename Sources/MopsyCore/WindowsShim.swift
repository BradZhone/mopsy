#if os(Windows)
import Foundation
import WinSDK

// The POSIX calls the kernel is written against, on top of Win32, so the shared code needs few `#if`s.
// Signals map to what Windows can do to a process: 0 checks it exists, TERM asks its windows to close (or ends it
// when it has none), KILL ends it, STOP and CONT suspend and resume all its threads.

public typealias pid_t = Int32
public typealias uid_t = UInt32

/// Windows has no uids. A process whose token belongs to the user running Mopsy gets this one; SYSTEM and the
/// service accounts get 0, any other account `otherUserID`, so "only the current user's processes" still holds.
public let currentUserID: uid_t = 1000
public let otherUserID: uid_t = 2
public func getuid() -> uid_t { currentUserID }

/// The process that started this one (Windows keeps it even after that one has exited).
public func getppid() -> pid_t { ProcTable.snapshot(.minimal).procs[getpid()]?.ppid ?? 0 }

public let SIGKILL: Int32 = 9
public let SIGCONT: Int32 = 18
public let SIGSTOP: Int32 = 19

/// GetExitCodeProcess reports this while the process is running.
let stillActive: DWORD = 259

@discardableResult
public func usleep(_ microseconds: UInt32) -> Int32 {
    Sleep(DWORD(microseconds / 1000))
    return 0
}

@discardableResult
public func setenv(_ name: String, _ value: String, _ overwrite: Int32) -> Int32 {
    let ok = name.withCString(encodedAs: UTF16.self) { n in value.withCString(encodedAs: UTF16.self) { v in SetEnvironmentVariableW(n, v) } }
    return ok ? 0 : -1
}

private typealias NtProcessCall = @convention(c) (HANDLE?) -> LONG

/// Undocumented but stable since XP; what Process Explorer and Resource Monitor use to suspend a whole process.
private func ntdll(_ name: String) -> NtProcessCall? {
    guard let module = "ntdll.dll".withCString(encodedAs: UTF16.self, { GetModuleHandleW($0) }),
          let proc = GetProcAddress(module, name) else { return nil }
    return unsafeBitCast(proc, to: NtProcessCall.self)
}
private let ntSuspendProcess = ntdll("NtSuspendProcess")
private let ntResumeProcess = ntdll("NtResumeProcess")

private func fail(_ code: Int32) -> Int32 { errno = code; return -1 }

@discardableResult
public func kill(_ pid: pid_t, _ sig: Int32) -> Int32 {
    let access = sig == 0 ? PROCESS_QUERY_LIMITED_INFORMATION
        : PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE | PROCESS_SUSPEND_RESUME
    guard pid > 0, let h = OpenProcess(DWORD(access), false, DWORD(bitPattern: pid)) else {
        return fail(GetLastError() == DWORD(ERROR_ACCESS_DENIED) ? EPERM : ESRCH)
    }
    defer { CloseHandle(h) }
    var code: DWORD = 0
    guard GetExitCodeProcess(h, &code), code == stillActive else { return fail(ESRCH) }
    switch sig {
    case 0:
        return 0
    case SIGTERM where postClose(to: pid):
        return 0
    case SIGTERM, SIGKILL:
        return TerminateProcess(h, 1) ? 0 : fail(EPERM)
    case SIGSTOP:
        guard let call = ntSuspendProcess else { return fail(EINVAL) }
        return call(h) >= 0 ? 0 : fail(EPERM)
    case SIGCONT:
        guard let call = ntResumeProcess else { return fail(EINVAL) }
        return call(h) >= 0 ? 0 : fail(EPERM)
    default:
        return fail(EINVAL)
    }
}

private final class WindowSearch {
    let pid: DWORD?
    let close: Bool
    var owners = Set<DWORD>()
    init(pid: DWORD?, close: Bool) { self.pid = pid; self.close = close }
}

/// Visible top-level windows, optionally of one process, optionally sent WM_CLOSE (the polite quit a window's
/// close button sends). Returns the pids that own them.
private func visibleWindows(of pid: pid_t?, close: Bool) -> Set<DWORD> {
    let search = WindowSearch(pid: pid.map { DWORD(bitPattern: $0) }, close: close)
    let ref = Unmanaged.passRetained(search)
    defer { ref.release() }
    EnumWindows({ hwnd, context in
        let s = Unmanaged<WindowSearch>.fromOpaque(UnsafeRawPointer(bitPattern: Int(context))!).takeUnretainedValue()
        var owner: DWORD = 0
        GetWindowThreadProcessId(hwnd, &owner)
        guard IsWindowVisible(hwnd), s.pid == nil || s.pid == owner else { return true }
        if s.close { PostMessageW(hwnd, UINT(WM_CLOSE), 0, 0) }
        s.owners.insert(owner)
        return true
    }, LPARAM(Int(bitPattern: ref.toOpaque())))
    return search.owners
}

private func postClose(to pid: pid_t) -> Bool { !visibleWindows(of: pid, close: true).isEmpty }

/// Processes with a window on screen: Windows' nearest thing to a registered app.
public func pidsWithVisibleWindows() -> Set<pid_t> { Set(visibleWindows(of: nil, close: false).map { pid_t(bitPattern: $0) }) }

/// An exclusive lock on `path` (created if missing) that other processes wait for. Nil if it can't be taken.
public func lockFileExclusive(_ path: String) -> (() -> Void)? {
    let handle = path.withCString(encodedAs: UTF16.self) {
        CreateFileW($0, DWORD(GENERIC_READ) | DWORD(GENERIC_WRITE), DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE), nil,
                    DWORD(OPEN_ALWAYS), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
    }
    guard let h = handle, h != INVALID_HANDLE_VALUE else { return nil }
    var ov = OVERLAPPED()
    guard LockFileEx(h, DWORD(LOCKFILE_EXCLUSIVE_LOCK), 0, 1, 0, &ov) else { CloseHandle(h); return nil }
    return {
        var ov = OVERLAPPED()
        UnlockFileEx(h, 0, 1, 0, &ov)
        CloseHandle(h)
    }
}

/// Reads a line from the console without echoing it (getpass). Piped input is read as is.
public func readSecretLine(_ prompt: String) -> String? {
    let input = GetStdHandle(STD_INPUT_HANDLE)
    var mode: DWORD = 0
    let console = GetConsoleMode(input, &mode)
    if console { SetConsoleMode(input, mode & ~DWORD(ENABLE_ECHO_INPUT)) }
    fputs(prompt, stderr)
    fflush(stderr)
    defer { if console { SetConsoleMode(input, mode); fputs("\n", stderr) } }
    return readLine(strippingNewline: true)
}

/// UTF-8 output, so Chinese text and symbols show correctly in the console.
public func prepareConsole() { SetConsoleOutputCP(UINT(CP_UTF8)) }

/// Opens a file with its default program (an .html file in the browser), without a shell in between.
@discardableResult
public func openWithDefaultApp(_ path: String) -> Bool {
    let result = "open".withCString(encodedAs: UTF16.self) { verb in
        path.withCString(encodedAs: UTF16.self) { file in ShellExecuteW(nil, verb, file, nil, nil, Int32(SW_SHOWNORMAL)) }
    }
    // ShellExecute returns a pseudo-handle greater than 32 on success.
    return Int(bitPattern: result) > 32
}

/// Windows has no du: adds up file sizes under `path` with FindFirstFileEx (far faster than FileManager there), not
/// following junctions or symlinks. Nil if it runs past `deadline`, so a huge cache never stalls a scan.
public func directorySize(_ path: String, deadline: Date) -> UInt64? {
    var total: UInt64 = 0, seen = 0, stack = [path]
    var data = WIN32_FIND_DATAW()
    while let dir = stack.popLast() {
        let found = (dir + #"\*"#).withCString(encodedAs: UTF16.self) {
            FindFirstFileExW($0, FindExInfoBasic, &data, FindExSearchNameMatch, nil, DWORD(FIND_FIRST_EX_LARGE_FETCH))
        }
        guard let h = found, h != INVALID_HANDLE_VALUE else { continue }
        defer { FindClose(h) }
        repeat {
            let name = withUnsafeBytes(of: data.cFileName) { String(decoding: $0.bindMemory(to: UInt16.self).prefix { $0 != 0 }, as: UTF16.self) }
            if name == "." || name == ".." { continue }
            let attributes = data.dwFileAttributes
            if attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0 {
                if attributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) == 0 { stack.append(dir + #"\"# + name) }
            } else {
                total += UInt64(data.nFileSizeHigh) << 32 | UInt64(data.nFileSizeLow)
            }
            seen += 1
            if seen % 1024 == 0 && Date() > deadline { return nil }
        } while FindNextFileW(h, &data)
    }
    return total
}

/// The Windows folder (C:\Windows), where the OS's own programs live.
public let windowsDirectory: String = ProcessInfo.processInfo.environment["SystemRoot"] ?? #"C:\Windows"#
#endif
