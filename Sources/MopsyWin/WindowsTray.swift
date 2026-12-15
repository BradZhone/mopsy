#if os(Windows)
import CMopsyWin
import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyTray
import WinSDK

/// `mopsy tray` on Windows: a notification-area icon showing memory use, its right-click menu, balloons, and the
/// flyout a left click opens.
///
/// Everything with a window runs on the thread that calls `run` (the message loop). The panel is only read on
/// background queues, since one of its actions can take seconds; results come back through `onUI`.
public final class WindowsTray {
    /// The window procedures are C functions; they reach the tray through this.
    static var shared: WindowsTray?

    public let panel: Panel
    public let options: TrayOptions
    /// Opens the web panel (the menu's "Open in browser").
    public var openWeb: () -> Void = {}
    /// Progress lines for the CI driver (demo only).
    public var log: (String) -> Void = { _ in }

    static let iconID: UINT = 1
    static let callback = Win.app + 1, wake = Win.app + 2
    public static let showMessage = Win.app + 3, quitMessage = Win.app + 4
    static let iconTimer: UINT_PTR = 1, flyoutTimer: UINT_PTR = 2, retryTimer: UINT_PTR = 3

    var hwnd: HWND?
    private var taskbarCreated: UINT = 0
    private var icon: HICON?
    private var iconKey: [Int] = []
    private var tooltip = ""
    private var added = false
    private(set) var latest: Panel.Snapshot?
    private var seenRequests: Set<String>?
    private var refreshing = false
    private var menuActions: [UInt32: WinMenu.Action] = [:]
    lazy var flyout = Flyout(host: self)

    private let lock = NSLock()
    private var inbox: [() -> Void] = []
    let refreshQueue = DispatchQueue(label: "mopsy.wintray.refresh")
    let actionQueue = DispatchQueue(label: "mopsy.wintray.actions")
    let serverQueue = DispatchQueue(label: "mopsy.wintray.servers")

    public init(panel: Panel, options: TrayOptions) {
        self.panel = panel
        self.options = options
    }

    /// Creates the icon and runs the message loop until Quit. Returns the exit code.
    public func run() -> Int32 {
        Self.shared = self
        _ = mopsy_set_dpi_awareness()
        guard createWindow() else { log("ERROR no window"); return 1 }
        taskbarCreated = RegisterWindowMessageW("TaskbarCreated".wide)
        // An elevated tray would otherwise never hear that Explorer restarted.
        ChangeWindowMessageFilterEx(hwnd, taskbarCreated, DWORD(MSGFLT_ALLOW), nil)
        latest = panel.snapshot(scan: false)
        updateIcon()
        addIcon()
        SetTimer(hwnd, Self.iconTimer, 5000, nil)
        // A first collection, so the menu has something to show before the flyout is ever opened.
        refreshQueue.async { [panel] in _ = panel.snapshot(scan: true) }
        log("READY hwnd=\(UInt(bitPattern: hwnd)) icon=\(added) pid=\(GetCurrentProcessId())")
        if options.open { flyout.show(clickedAt: nil) }

        var msg = MSG()
        while GetMessageW(&msg, nil, 0, 0) {
            TranslateMessage(&msg)
            DispatchMessageW(&msg)
        }
        removeIcon()
        if let icon { DestroyIcon(icon) }
        return 0
    }

    /// Runs `f` on the message loop's thread.
    func onUI(_ f: @escaping () -> Void) {
        lock.lock(); inbox.append(f); lock.unlock()
        PostMessageW(hwnd, Self.wake, 0, 0)
    }

    public func quit() {
        flyout.hide(reason: "quit")
        removeIcon()
        PostQuitMessage(0)
    }

    // MARK: Window

    private func createWindow() -> Bool {
        let cls = options.windowClass.wide
        var wc = WNDCLASSEXW()
        wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
        wc.hInstance = GetModuleHandleW(nil)
        wc.lpfnWndProc = { h, msg, w, l in WindowsTray.shared?.handle(h, msg, w, l) ?? DefWindowProcW(h, msg, w, l) }
        return cls.withUnsafeBufferPointer { p in
            wc.lpszClassName = p.baseAddress
            guard RegisterClassExW(&wc) != 0 else { return false }
            // A hidden top-level window rather than a message-only one: only top-level windows hear the
            // TaskbarCreated and WM_SETTINGCHANGE broadcasts, and a second `mopsy tray` finds it with FindWindow.
            hwnd = CreateWindowExW(DWORD(WS_EX_TOOLWINDOW), p.baseAddress, "Mopsy".wide, DWORD(WS_POPUP), 0, 0, 0, 0, nil, nil, wc.hInstance, nil)
            return hwnd != nil
        }
    }

    private func handle(_ h: HWND?, _ msg: UINT, _ w: WPARAM, _ l: LPARAM) -> LRESULT {
        switch msg {
        case Self.callback:
            let event = loWord(l)
            switch event {
            case Win.ninSelect, Win.ninKeySelect: flyout.toggle(clickedAt: nowMs())
            case Win.contextMenu: showMenu(x: signedLo(w), y: signedHi(w))
            case Win.ninBalloonUserClick: flyout.show(clickedAt: nil)
            default: break
            }
            return 0
        case Self.wake:
            lock.lock(); let work = inbox; inbox = []; lock.unlock()
            work.forEach { $0() }
            return 0
        case UINT(WM_COMMAND):
            if let a = menuActions[loWord(w)] { perform(a) }
            menuActions = [:]
            return 0
        case Self.showMessage:
            flyout.show(clickedAt: nil)
            return 0
        case Self.quitMessage:
            quit()
            return 0
        case UINT(WM_TIMER):
            switch w {
            case Self.iconTimer: tick()
            case Self.flyoutTimer: flyout.refresh()
            case Self.retryTimer: addIcon()
            default: break
            }
            return 0
        case Win.settingChange, Win.displayChange:
            updateIcon()
            flyout.themeChanged()
            return 0
        case taskbarCreated where taskbarCreated != 0:
            // Explorer restarted: the icon is gone with it.
            added = false
            addIcon()
            log("TASKBAR_CREATED icon=\(added)")
            return 0
        default:
            return DefWindowProcW(h, msg, w, l)
        }
    }

    // MARK: Icon

    private func notifyData() -> NOTIFYICONDATAW {
        var nid = NOTIFYICONDATAW()
        nid.cbSize = DWORD(MemoryLayout<NOTIFYICONDATAW>.size)
        nid.hWnd = hwnd
        nid.uID = Self.iconID
        return nid
    }

    private func addIcon() {
        guard !added else { return }
        var nid = notifyData()
        nid.uFlags = Win.nifMessage | Win.nifIcon | Win.nifTip | Win.nifShowTip
        nid.uCallbackMessage = Self.callback
        nid.hIcon = icon
        copyWide(tooltip, into: &nid.szTip)
        // A stale icon of ours (an earlier instance on this window) would make NIM_ADD fail.
        Shell_NotifyIconW(Win.nimDelete, &nid)
        added = Shell_NotifyIconW(Win.nimAdd, &nid)
        if added {
            nid.uVersion = Win.notifyIconVersion4
            Shell_NotifyIconW(Win.nimSetVersion, &nid)
            KillTimer(hwnd, Self.retryTimer)
        } else {
            // At sign-in the shell may not be ready yet; TaskbarCreated or this retry adds it.
            SetTimer(hwnd, Self.retryTimer, 2000, nil)
        }
    }

    private func removeIcon() {
        guard added else { return }
        var nid = notifyData()
        Shell_NotifyIconW(Win.nimDelete, &nid)
        added = false
    }

    /// The icon follows the taskbar's DPI and light or dark setting; redrawn only when its number, colour, size or
    /// theme changes.
    private func updateIcon() {
        guard let s = latest else { return }
        let look = TrayLook(s)
        let bar = taskbarRect()
        let dpi = bar.map { mopsy_dpi_for_point(($0.left + $0.right) / 2, ($0.top + $0.bottom) / 2) } ?? 96
        let size = IconBitmap.size(dpi: dpi), light = Theme.taskbarLight
        let key = [look.percent, look.level.rawValue, size, light ? 1 : 0]
        var flags: UINT = 0
        if key != iconKey {
            let px = IconBitmap.bgra(percent: look.percent, level: look.level, size: size, light: light)
            if let raw = px.withUnsafeBufferPointer({ mopsy_make_icon($0.baseAddress, Int32(size)) }) {
                let old = icon
                icon = HICON(OpaquePointer(raw))
                iconKey = key
                flags |= Win.nifIcon
                defer { if let old { DestroyIcon(old) } }
            }
        }
        if look.tooltip != tooltip { tooltip = look.tooltip; flags |= Win.nifTip | Win.nifShowTip }
        guard added, flags != 0 else { return }
        var nid = notifyData()
        nid.uFlags = flags
        nid.hIcon = icon
        copyWide(tooltip, into: &nid.szTip)
        Shell_NotifyIconW(Win.nimModify, &nid)
    }

    func balloon(_ title: String, _ text: String) {
        guard added else { return }
        var nid = notifyData()
        nid.uFlags = Win.nifInfo
        nid.dwInfoFlags = Win.niiInfo | Win.niiRespectQuietTime
        copyWide(title, into: &nid.szInfoTitle)
        copyWide(text, into: &nid.szInfo)
        Shell_NotifyIconW(Win.nimModify, &nid)
        log("BALLOON \(title) | \(text.replacingOccurrences(of: "\n", with: " "))")
    }

    // MARK: State

    /// Every 5 s: memory and requests only, never a scan, so a closed flyout costs next to nothing.
    private func tick() {
        guard !refreshing else { return }
        refreshing = true
        refreshQueue.async { [weak self, panel] in
            let s = panel.snapshot(scan: false)
            self?.onUI { self?.refreshing = false; self?.apply(s) }
        }
    }

    /// A fresh snapshot, from the icon timer or the flyout's.
    func apply(_ s: Panel.Snapshot) {
        var s = s
        // The icon timer reads no collection while none has finished; keep the last one for the menu.
        if s.resources == nil { s.resources = latest?.resources }
        latest = s
        updateIcon()
        notifyNewRequests(s.pending)
    }

    /// A balloon for each request an agent left since the last look. Not for the ones already waiting at start,
    /// except in the demo, which shows one.
    private func notifyNewRequests(_ pending: [PendingAction]) {
        guard var seen = seenRequests else {
            seenRequests = options.demo ? [] : Set(pending.map(\.id))
            if options.demo { notifyNewRequests(pending) }
            return
        }
        for p in pending where !seen.contains(p.id) {
            seen.insert(p.id)
            let about = p.reason.map { "\(p.resourceTitle)\n\($0)" } ?? p.resourceTitle
            balloon(tr("\(p.agent) 请求\(p.actionTitle)", "\(p.agent) asks to \(p.actionTitle.lowercased())"),
                    tr("\(about)\n点托盘图标批准或拒绝。", "\(about)\nClick the tray icon to approve or deny it."))
        }
        seenRequests = seen
    }

    // MARK: Menu

    private func showMenu(x: Int32, y: Int32) {
        flyout.hide(reason: "menu")
        let s = latest ?? panel.snapshot(scan: false)
        // The menu shows the last collection; start a new one if that is old, for the next time.
        refreshQueue.async { [panel] in _ = panel.snapshot(scan: true) }
        let (entries, actions) = WinMenu.build(TrayMenu.items(s))
        guard let menu = CreatePopupMenu() else { return }
        defer { DestroyMenu(menu) }
        fill(menu, entries)
        let edge = shellTaskbarEdge() ?? .bottom
        // Swift sees TrackPopupMenuEx's BOOL as a Bool, so the chosen id comes as WM_COMMAND rather than TPM_RETURNCMD.
        menuActions = actions
        var flags = UINT(TPM_RIGHTBUTTON)
        if edge == .bottom { flags |= UINT(TPM_BOTTOMALIGN) }
        if edge == .right || edge == .bottom { flags |= UINT(TPM_RIGHTALIGN) }
        // Without the foreground the menu wouldn't close on a click elsewhere; WM_NULL lets the next click through.
        SetForegroundWindow(hwnd)
        log("MENU items=\(entries.count)")
        TrackPopupMenuEx(menu, flags, x, y, hwnd, nil)
        PostMessageW(hwnd, UINT(WM_NULL), 0, 0)
    }

    private func fill(_ menu: HMENU, _ entries: [WinMenu.Entry]) {
        for e in entries {
            switch e {
            case .separator:
                AppendMenuW(menu, UINT(MF_SEPARATOR), 0, nil)
            case .item(let id, let label, let enabled):
                AppendMenuW(menu, UINT(MF_STRING) | (enabled ? 0 : UINT(MF_GRAYED)), UINT_PTR(id), label.wide)
            case .submenu(let label, let children):
                guard let sub = CreatePopupMenu() else { continue }
                fill(sub, children)
                AppendMenuW(menu, UINT(MF_POPUP), UINT_PTR(UInt(bitPattern: sub)), label.wide)
            }
        }
    }

    /// A menu click; outcomes are shown as balloons, the flyout being closed.
    private func perform(_ a: WinMenu.Action) {
        switch a {
        case .openWeb: openWeb(); return
        case .tray(.showPanel): flyout.show(clickedAt: nil); return
        case .tray(.quit): quit(); return
        default: break
        }
        actionQueue.async { [weak self, panel] in
            guard case .tray(let action) = a else { return }
            let message: String?
            switch action {
            case .approve(let id), .deny(let id):
                let approve = { if case .approve = action { return true }; return false }()
                message = WindowsTray.describe(panel.answer(id, approve: approve))
            case .clean(let ids): message = cleanMessage(ids.map { panel.perform($0, "end", confirmed: true) })
            case .pause(let id): message = panel.perform(id, "pause", confirmed: false).message
            case .resume(let id): message = panel.perform(id, "resume", confirmed: false).message
            case .showPanel, .quit: message = nil
            }
            self?.onUI {
                if let message { self?.balloon("Mopsy", message) }
                self?.tick()
            }
        }
    }

    static func describe(_ a: Panel.Answer) -> String {
        switch a {
        case .stale: return tr("这个请求已经处理过或过期了", "This request was already answered or has expired")
        case .needsConfirmation: return tr("这个请求可能丢数据，需要在 Mopsy 里确认", "This request can lose data; confirm it in Mopsy")
        case .denied: return tr("已拒绝", "Denied")
        case .acted(let o): return tr("已批准：\(o.message)", "Approved: \(o.message)")
        }
    }

    /// The icon's rectangle, from the shell. In the overflow, Windows 11 gives the chevron's and Windows 10 none.
    func iconRect() -> ScreenRect? {
        var id = NOTIFYICONIDENTIFIER()
        id.cbSize = DWORD(MemoryLayout<NOTIFYICONIDENTIFIER>.size)
        id.hWnd = hwnd
        id.uID = Self.iconID
        var r = RECT()
        guard Shell_NotifyIconGetRect(&id, &r) == S_OK else { return nil }
        let s = rect(r)
        return s.isEmpty ? nil : s
    }
}
#endif
