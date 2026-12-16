#if os(Windows)
import CMopsyWin
import Foundation
import WinSDK

// Small Win32 helpers, and the constants whose headers define them as expressions Swift doesn't import.

extension String {
    /// NUL-terminated UTF-16, for W functions.
    var wide: [WCHAR] { Array(utf16) + [0] }
}

/// Copies `s` into a fixed-size WCHAR array of a Win32 struct (`szTip` and the like), cut to fit with its NUL.
func copyWide<T>(_ s: String, into field: inout T) {
    withUnsafeMutableBytes(of: &field) { raw in
        let units = raw.count / 2
        let text = Array(s.utf16.prefix(units - 1)) + [0]
        text.withUnsafeBytes { raw.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(raw.count))) }
    }
}

func loWord<T: BinaryInteger>(_ v: T) -> UInt32 { UInt32(truncatingIfNeeded: v) & 0xFFFF }
func hiWord<T: BinaryInteger>(_ v: T) -> UInt32 { UInt32(truncatingIfNeeded: v >> 16) & 0xFFFF }
/// GET_X_LPARAM / GET_Y_LPARAM: signed, for coordinates on monitors left of or above the primary one.
func signedLo<T: BinaryInteger>(_ v: T) -> Int32 { Int32(Int16(truncatingIfNeeded: v)) }
func signedHi<T: BinaryInteger>(_ v: T) -> Int32 { Int32(Int16(truncatingIfNeeded: v >> 16)) }

enum Win {
    static let user: UINT = 0x0400
    static let ninSelect = user + 0, ninKeySelect = user + 1, ninBalloonUserClick = user + 5
    static let contextMenu: UINT = 0x007B
    static let app: UINT = 0x8000
    static let dpiChanged: UINT = 0x02E0
    static let mouseLeave: UINT = 0x02A3
    static let settingChange: UINT = 0x001A
    static let displayChange: UINT = 0x007E

    static let nimAdd: DWORD = 0, nimModify: DWORD = 1, nimDelete: DWORD = 2, nimSetVersion: DWORD = 4
    static let nifMessage: UINT = 0x1, nifIcon: UINT = 0x2, nifTip: UINT = 0x4, nifInfo: UINT = 0x10, nifShowTip: UINT = 0x80
    static let niiInfo: DWORD = 0x1, niiRespectQuietTime: DWORD = 0x80
    static let notifyIconVersion4: UINT = 4

    static let topmost = HWND(bitPattern: -1)
    static let arrowCursor = UnsafePointer<WCHAR>(bitPattern: 32512)
}

func rect(_ r: RECT) -> ScreenRect { ScreenRect(left: r.left, top: r.top, right: r.right, bottom: r.bottom) }

/// Milliseconds on a monotonic clock, for click-to-frame timing.
func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

/// The monitor around a point, and its work area.
func monitor(at x: Int32, _ y: Int32) -> (monitor: ScreenRect, work: ScreenRect) {
    var mi = MONITORINFO()
    mi.cbSize = DWORD(MemoryLayout<MONITORINFO>.size)
    GetMonitorInfoW(MonitorFromPoint(POINT(x: x, y: y), DWORD(MONITOR_DEFAULTTONEAREST)), &mi)
    return (rect(mi.rcMonitor), rect(mi.rcWork))
}

/// The taskbar's edge as the shell reports it.
func shellTaskbarEdge() -> TaskbarEdge? {
    var abd = APPBARDATA()
    abd.cbSize = DWORD(MemoryLayout<APPBARDATA>.size)
    guard SHAppBarMessage(DWORD(ABM_GETTASKBARPOS), &abd) != 0 else { return nil }
    return TaskbarEdge(appBarEdge: UInt32(abd.uEdge))
}

/// The primary taskbar's rectangle.
func taskbarRect() -> ScreenRect? {
    guard let bar = FindWindowW("Shell_TrayWnd".wide, nil) else { return nil }
    var r = RECT()
    GetWindowRect(bar, &r)
    return rect(r)
}

enum Theme {
    static var appsLight: Bool { mopsy_light_theme(0) != 0 }
    static var taskbarLight: Bool { mopsy_light_theme(1) != 0 }
    static var highContrast: Bool { mopsy_high_contrast() != 0 }

    static func palette() -> Palette {
        if highContrast {
            func sys(_ i: Int32) -> RGBA { RGBA(colorref: UInt32(GetSysColor(i))) }
            return .highContrast(window: sys(COLOR_WINDOW), text: sys(COLOR_WINDOWTEXT), highlight: sys(COLOR_HIGHLIGHT),
                                 highlightText: sys(COLOR_HIGHLIGHTTEXT), button: sys(COLOR_BTNFACE), buttonText: sys(COLOR_BTNTEXT),
                                 grayText: sys(COLOR_GRAYTEXT))
        }
        return .standard(dark: !appsLight, accent: RGBA(hex: mopsy_accent_color()))
    }
}

/// HKCU's Run key, which starts `mopsy tray` at sign-in.
public enum Autostart {
    public static func set(_ command: String) -> Bool { mopsy_run_entry_set(TrayOptions.runValue.wide, command.wide) != 0 }
    public static func remove() -> Bool { mopsy_run_entry_delete(TrayOptions.runValue.wide) != 0 }
    public static var current: String? {
        var buf = [UInt16](repeating: 0, count: 2048)
        guard mopsy_run_entry_get(TrayOptions.runValue.wide, &buf, UInt32(buf.count)) != 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }, as: UTF16.self)
    }
}

/// The user's PATH (HKCU\Environment), as the folders in it.
public enum UserPath {
    public static var folders: [String]? {
        var buf = [UInt16](repeating: 0, count: 32768)
        guard mopsy_user_path_get(&buf, UInt32(buf.count)) != 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }, as: UTF16.self).split(separator: ";").map(String.init)
    }

    public static func set(_ folders: [String]) -> Bool { mopsy_user_path_set(folders.joined(separator: ";").wide) != 0 }
}

public enum Shortcut {
    public static func create(at link: String, target: String, arguments: String, description: String) -> Bool {
        mopsy_shortcut_create(link.wide, target.wide, arguments.wide, description.wide) != 0
    }
}

/// This program's path.
public func executablePath() -> String {
    var buf = [WCHAR](repeating: 0, count: 32768)
    let n = GetModuleFileNameW(nil, &buf, DWORD(buf.count))
    return String(decoding: buf[0..<Int(n)], as: UTF16.self)
}
#endif
