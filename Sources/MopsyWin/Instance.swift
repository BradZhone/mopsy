#if os(Windows)
import Foundation
import WinSDK

/// One tray per user session: a named mutex says one is running, and its hidden window (found by class name)
/// takes the requests of a second `mopsy tray`.
public enum TrayInstance {
    /// Held for the life of the process.
    private static var mutex: HANDLE?

    public static func isRunning(_ o: TrayOptions) -> Bool {
        guard let h = OpenMutexW(DWORD(SYNCHRONIZE), false, o.mutexName.wide) else { return false }
        CloseHandle(h)
        return true
    }

    /// Takes the mutex. False if another tray took it first.
    public static func claim(_ o: TrayOptions) -> Bool {
        guard let h = CreateMutexW(nil, false, o.mutexName.wide) else { return false }
        if GetLastError() == DWORD(ERROR_ALREADY_EXISTS) { CloseHandle(h); return false }
        mutex = h
        return true
    }

    /// Asks the running tray to show its flyout or quit. With `wait`, until it has exited (up to 5 s).
    /// False if no tray window turned up within 3 s.
    @discardableResult
    public static func signal(_ o: TrayOptions, _ s: TrayOptions.Signal, wait: Bool = false) -> Bool {
        var window: HWND?
        for _ in 0..<30 {
            window = FindWindowW(o.windowClass.wide, nil)
            if window != nil { break }
            Sleep(100)
        }
        guard let window else { return false }
        var pid: DWORD = 0
        GetWindowThreadProcessId(window, &pid)
        // Lets the running tray bring its flyout to the front; only the foreground process can grant that.
        AllowSetForegroundWindow(pid)
        PostMessageW(window, s == .show ? WindowsTray.showMessage : WindowsTray.quitMessage, 0, 0)
        if wait, let process = OpenProcess(DWORD(SYNCHRONIZE), false, pid) {
            WaitForSingleObject(process, 5000)
            CloseHandle(process)
        }
        return true
    }

    /// The console is this process's alone: Windows made it because mopsy.exe was started from Explorer (a double
    /// click, a shortcut, sign-in) rather than from a terminal, and it closes the moment the process exits.
    public static var ownsConsole: Bool {
        var list = [DWORD](repeating: 0, count: 4)
        return GetConsoleProcessList(&list, DWORD(list.count)) == 1
    }

    /// Started from Explorer (sign-in, a shortcut), Windows gave the tray a console of its own: close it.
    /// Started from a terminal: true, so the caller starts a copy without a console and returns the prompt.
    public static func shouldDetach() -> Bool {
        var list = [DWORD](repeating: 0, count: 4)
        let n = GetConsoleProcessList(&list, DWORD(list.count))
        if n == 1 { FreeConsole() }
        return n > 1
    }

    /// Starts `mopsy.exe` with `args` (plus `--foreground`, so it stays put) without a console, outside this
    /// terminal's job where Windows allows it, so closing the terminal doesn't end it.
    public static func startDetached(_ args: [String], exe: String) -> Bool {
        let quoted = ([exe] + args + ["--foreground"]).map { $0.contains(" ") || $0.isEmpty ? "\"\($0)\"" : $0 }.joined(separator: " ")
        return startDetachedCommand(quoted)
    }

    /// Starts a command line without a console, outside this terminal's job where Windows allows it.
    @discardableResult
    public static func startDetachedCommand(_ quoted: String) -> Bool {
        for flags in [DWORD(DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP | CREATE_BREAKAWAY_FROM_JOB), DWORD(DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP)] {
            var si = STARTUPINFOW()
            si.cb = DWORD(MemoryLayout<STARTUPINFOW>.size)
            var pi = PROCESS_INFORMATION()
            var line = quoted.wide
            let ok = line.withUnsafeMutableBufferPointer { CreateProcessW(nil, $0.baseAddress, nil, nil, false, flags, nil, nil, &si, &pi) }
            if ok {
                AllowSetForegroundWindow(pi.dwProcessId)
                CloseHandle(pi.hThread)
                CloseHandle(pi.hProcess)
                return true
            }
        }
        return false
    }
}
#endif
