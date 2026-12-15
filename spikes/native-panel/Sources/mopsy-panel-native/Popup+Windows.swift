#if os(Windows)
    import Foundation
    import UWP
    import WinAppSDK
    import WinSDK
    import WinUI
    import WinUIBackend

    private let trayMessage = UINT(WM_APP + 1)
    private let iconID: UINT = 1

    private extension String {
        var wide: [WCHAR] { Array(utf16) + [0] }
    }

    /// The panel as a flyout over the notification area, like Windows' own network and volume flyouts: no title bar,
    /// always on top, not in the taskbar or Alt-Tab, opened by a left click on the tray icon, hidden when another
    /// window takes the foreground.
    @MainActor enum Popup {
        static var hwnd: HWND?
        static var tray: HWND?
        static var isVisible = false
        static var painted = false
        static var hiddenAt = Date.distantPast
        static var hook: HWINEVENTHOOK?

        static func attach(_ window: WinUI.Window) {
            guard hwnd == nil, let appWindow = window.appWindow, let h = window.getHWND() else { return }
            hwnd = h
            if let p = appWindow.presenter as? OverlappedPresenter {
                try? p.setBorderAndTitleBar(true, false)
                p.isAlwaysOnTop = true
                p.isMaximizable = false
                p.isMinimizable = false
                p.isResizable = false
            }
            appWindow.isShownInSwitchers = false
            // SwiftCrossUI shows the window right after this; keep it off-screen until the tray opens it.
            try? appWindow.move(UWP.PointInt32(x: -32000, y: -32000))
            installTray()
            hook = SetWinEventHook(DWORD(EVENT_SYSTEM_FOREGROUND), DWORD(EVENT_SYSTEM_FOREGROUND), nil, { _, _, fg, _, _, _, _ in
                MainActor.assumeIsolated { Popup.foregroundChanged(fg) }
            }, 0, 0, DWORD(WINEVENT_OUTOFCONTEXT))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 50_000_000)
                ShowWindow(h, SW_HIDE)
                isVisible = false
                SelfTest.log("ATTACHED hook=\(hook != nil)")
                SelfTest.start()
            }
        }

        static func foregroundChanged(_ fg: HWND?) {
            guard isVisible, let hwnd, fg != hwnd else { return }
            // Child windows of the flyout (menus, tooltips) keep it open.
            if let fg, GetAncestor(fg, UINT(GA_ROOTOWNER)) == hwnd { return }
            hide(reason: "foreground moved to \(className(fg))")
        }

        static func className(_ h: HWND?) -> String {
            guard let h else { return "nil" }
            var buf = [WCHAR](repeating: 0, count: 128)
            let n = GetClassNameW(h, &buf, 128)
            return String(decoding: buf[0..<Int(n)], as: UTF16.self)
        }

        // MARK: Tray icon

        static func installTray() {
            let cls = "MopsySpikeTray".wide
            var wc = WNDCLASSEXW()
            wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            wc.hInstance = GetModuleHandleW(nil)
            wc.lpfnWndProc = { h, msg, w, l in
                if msg == trayMessage {
                    let event = UINT(UInt(bitPattern: Int(l)) & 0xFFFF)
                    if event != UINT(WM_MOUSEMOVE) { SelfTest.log("TRAY_MSG event=0x\(String(event, radix: 16))") }
                    if event == UINT(WM_LBUTTONUP) { MainActor.assumeIsolated { Popup.trayClicked() } }
                    return 0
                }
                return DefWindowProcW(h, msg, w, l)
            }
            cls.withUnsafeBufferPointer { p in
                wc.lpszClassName = p.baseAddress
                RegisterClassExW(&wc)
                // A hidden top-level window: it owns the icon and receives its messages on this (the UI) thread,
                // through WinUI's own message loop.
                tray = CreateWindowExW(0, p.baseAddress, p.baseAddress, 0, 0, 0, 0, 0, nil, nil, wc.hInstance, nil)
            }
            var nid = NOTIFYICONDATAW()
            nid.cbSize = DWORD(MemoryLayout<NOTIFYICONDATAW>.size)
            nid.hWnd = tray
            nid.uID = iconID
            nid.uFlags = UINT(NIF_ICON | NIF_MESSAGE | NIF_TIP)
            nid.uCallbackMessage = trayMessage
            nid.hIcon = LoadIconW(nil, UnsafePointer<WCHAR>(bitPattern: 32512))  // IDI_APPLICATION
            let tip = Array("Mopsy \(Shared.model.snap.trayText)".utf16.prefix(127)) + [0]
            withUnsafeMutableBytes(of: &nid.szTip) { raw in
                tip.withUnsafeBytes { raw.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(raw.count))) }
            }
            let ok = Shell_NotifyIconW(DWORD(NIM_ADD), &nid)
            SelfTest.log("TRAY added=\(ok) window=\(tray != nil)")
        }

        static func iconRect() -> RECT? {
            var id = NOTIFYICONIDENTIFIER()
            id.cbSize = DWORD(MemoryLayout<NOTIFYICONIDENTIFIER>.size)
            id.hWnd = tray
            id.uID = iconID
            var r = RECT()
            let hr = Shell_NotifyIconGetRect(&id, &r)
            SelfTest.log("ICON_RECT hr=0x\(String(UInt32(bitPattern: hr), radix: 16)) rect=\(r.left),\(r.top),\(r.right),\(r.bottom)")
            return hr == S_OK && r.right > r.left ? r : nil
        }

        /// The notification area itself, for when the icon sits in the overflow flyout (Windows 11's default for a
        /// new icon) and Shell_NotifyIconGetRect has no rectangle to give.
        static func notificationAreaRect() -> RECT? {
            guard let taskbar = FindWindowW("Shell_TrayWnd".wide, nil) else { return nil }
            var r = RECT()
            if let notify = FindWindowExW(taskbar, nil, "TrayNotifyWnd".wide, nil) { GetWindowRect(notify, &r) } else { GetWindowRect(taskbar, &r) }
            return r
        }

        static func trayClicked() {
            // The click that hides the flyout (focus moves to the taskbar) arrives again here as a tray click.
            if isVisible { hide(reason: "tray click"); return }
            if Date().timeIntervalSince(hiddenAt) < 0.3 { return }
            show()
        }

        // MARK: Placement

        enum Edge: UInt32 { case left = 0, top = 1, right = 2, bottom = 3 }

        /// Where a w×h flyout goes for an icon at `icon`, inside the monitor's work area (the screen minus the
        /// taskbar), on the side away from the taskbar. Pure, so it can be checked for every edge.
        static func place(icon: RECT, work: RECT, edge: Edge, w: Int32, h: Int32, gap: Int32 = 12) -> (x: Int32, y: Int32) {
            func clamp(_ v: Int32, _ lo: Int32, _ hi: Int32) -> Int32 { max(lo, min(v, hi)) }
            let cx = (icon.left + icon.right) / 2, cy = (icon.top + icon.bottom) / 2
            let x = clamp(cx - w / 2, work.left + gap, work.right - w - gap)
            let y = clamp(cy - h / 2, work.top + gap, work.bottom - h - gap)
            switch edge {
            case .bottom: return (x, work.bottom - h - gap)
            case .top: return (x, work.top + gap)
            case .left: return (work.left + gap, y)
            case .right: return (work.right - w - gap, y)
            }
        }

        static func taskbarEdge() -> Edge {
            var abd = APPBARDATA()
            abd.cbSize = DWORD(MemoryLayout<APPBARDATA>.size)
            SHAppBarMessage(DWORD(ABM_GETTASKBARPOS), &abd)
            return Edge(rawValue: abd.uEdge) ?? .bottom
        }

        static func show() {
            guard let hwnd else { return }
            let anchor = iconRect() ?? notificationAreaRect() ?? RECT(left: 0, top: 0, right: 0, bottom: 0)
            var mi = MONITORINFO()
            mi.cbSize = DWORD(MemoryLayout<MONITORINFO>.size)
            GetMonitorInfoW(MonitorFromPoint(POINT(x: anchor.left, y: anchor.top), DWORD(MONITOR_DEFAULTTONEAREST)), &mi)
            var wr = RECT()
            GetWindowRect(hwnd, &wr)
            let edge = taskbarEdge()
            let p = place(icon: anchor, work: mi.rcWork, edge: edge, w: wr.right - wr.left, h: wr.bottom - wr.top)
            SelfTest.log("SHOW edge=\(edge) work=\(mi.rcWork.left),\(mi.rcWork.top),\(mi.rcWork.right),\(mi.rcWork.bottom) size=\(wr.right - wr.left)x\(wr.bottom - wr.top) at=\(p.x),\(p.y)")
            SetWindowPos(hwnd, HWND(bitPattern: -1), p.x, p.y, 0, 0, UINT(SWP_NOSIZE | SWP_SHOWWINDOW))  // HWND_TOPMOST
            let fg = SetForegroundWindow(hwnd)
            isVisible = true
            SelfTest.log("FOREGROUND set=\(fg) is_foreground=\(GetForegroundWindow() == hwnd)")
            if !painted {
                // WinUI renders on its own schedule; the next main-loop turn after showing is the best this spike
                // measures for the first frame.
                Task { @MainActor in
                    painted = true
                    SelfTest.log("FIRST_FRAME since_process_start_ms=\(SelfTest.sinceProcessStartMs()) (approx: next loop turn after show)")
                }
            }
        }

        static func hide(reason: String) {
            guard let hwnd else { return }
            ShowWindow(hwnd, SW_HIDE)
            isVisible = false
            hiddenAt = Date()
            SelfTest.log("HIDE reason=\(reason)")
        }

        // MARK: Self-test

        static func click(_ x: Int32, _ y: Int32) {
            SetCursorPos(x, y)
            var inputs = [INPUT(), INPUT()]
            inputs[0].type = DWORD(INPUT_MOUSE)
            inputs[0].mi.dwFlags = DWORD(MOUSEEVENTF_LEFTDOWN)
            inputs[1].type = DWORD(INPUT_MOUSE)
            inputs[1].mi.dwFlags = DWORD(MOUSEEVENTF_LEFTUP)
            let sent = SendInput(2, &inputs, Int32(MemoryLayout<INPUT>.size))
            SelfTest.log("CLICK \(x),\(y) sent=\(sent)")
        }

        /// Real clicks, as a user would: on the icon if it's on the taskbar. Windows 11 puts a new icon in the overflow
        /// flyout, and Shell_NotifyIconGetRect then gives the chevron's rectangle; clicking that opens the overflow,
        /// after which the call gives the icon's place inside it. Last resort: the message the shell would send.
        static func openFromTray() async {
            var tried: [RECT] = []
            for attempt in 1...3 {
                guard let r = iconRect() else { break }
                if tried.contains(where: { $0.left == r.left && $0.top == r.top }) { break }
                tried.append(r)
                click((r.left + r.right) / 2, (r.top + r.bottom) / 2)
                try? await Task.sleep(nanoseconds: 900_000_000)
                if isVisible { SelfTest.log("OPEN by real click, attempt \(attempt)"); return }
                SelfTest.log("OPEN attempt \(attempt): no tray message (that rectangle was the overflow chevron?)")
            }
            SelfTest.log("OPEN via posted tray message")
            PostMessageW(tray, trayMessage, WPARAM(iconID), LPARAM(WM_LBUTTONUP))
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        /// A real click on the desktop, away from the flyout.
        static func clickElsewhere() { click(60, 60) }

        static func selfChecks() {
            let work = RECT(left: 0, top: 0, right: 1920, bottom: 1032)
            let cases: [(Edge, RECT, RECT)] = [
                (.bottom, RECT(left: 1780, top: 1040, right: 1804, bottom: 1072), work),
                (.top, RECT(left: 1780, top: 8, right: 1804, bottom: 40), RECT(left: 0, top: 48, right: 1920, bottom: 1080)),
                (.left, RECT(left: 8, top: 1000, right: 40, bottom: 1024), RECT(left: 48, top: 0, right: 1920, bottom: 1080)),
                (.right, RECT(left: 1880, top: 1000, right: 1912, bottom: 1024), RECT(left: 0, top: 0, right: 1872, bottom: 1080)),
            ]
            for (edge, icon, work) in cases {
                let p = place(icon: icon, work: work, edge: edge, w: 400, h: 600)
                SelfTest.log("PLACE_CHECK edge=\(edge) icon=\(icon.left),\(icon.top) work=\(work.left),\(work.top),\(work.right),\(work.bottom) -> \(p.x),\(p.y)")
            }
        }
    }
#endif
