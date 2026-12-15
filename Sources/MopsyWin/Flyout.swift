#if os(Windows)
import CMopsyWin
import Foundation
import MopsyCore
import MopsyPanel
import WinSDK

/// The panel as a flyout over the notification area, like Windows' own volume and network flyouts: a borderless
/// topmost window with no taskbar button, drawn with Direct2D, closed by a click elsewhere, Esc or the icon.
///
/// While it is hidden it holds no Direct2D or DirectWrite objects and nothing refreshes it.
final class Flyout {
    unowned let host: WindowsTray
    private var hwnd: HWND?
    private var canvas: OpaquePointer?
    private(set) var visible = false
    private var shownAt = 0.0, hiddenAt = 0.0
    private var state = FlyoutState()
    private let cpu = CPUSampler()
    private var cpuValue: Double?
    private var servers: [FlyoutServer] = []
    private var serverItems: [FlyoutServerItem] = []
    private var layout: FlyoutLayout?
    private var dpi: UInt32 = 96
    private var palette = Theme.palette()
    private var placement: (anchor: ScreenRect, work: ScreenRect, edge: TaskbarEdge)?
    private var clickedAt: Double?
    private var frames = 0
    private var measured: [String: Double] = [:]
    private var tracking = false
    private var drag: (y: Double, scroll: Double)?
    private var foregroundHook: HWINEVENTHOOK?
    private var refreshing = false, loadingServers = false
    private var ticks = 0
    private var loggedButtons = ""
    private static var registered = false

    init(host: WindowsTray) { self.host = host }

    private var scale: Double { Double(dpi) / 96 }

    // MARK: Showing and hiding

    /// A click on the icon (or Enter on it). `clickedAt`: when the click arrived, for the first frame's timing.
    func toggle(clickedAt: Double) {
        let now = nowMs()
        if visible {
            // Enter on the icon sends two selects; the second must not close what the first opened.
            if now - shownAt > 300 { hide(reason: "icon") }
            return
        }
        // This click took the foreground from the flyout, which closed it; it must not open it again.
        if now - hiddenAt < 300 { return }
        show(clickedAt: clickedAt)
    }

    func show(clickedAt: Double?) {
        if visible { SetForegroundWindow(hwnd); return }
        guard createWindow(), let hwnd else { return }
        self.clickedAt = clickedAt
        let icon = host.iconRect()
        var cursor = POINT()
        GetCursorPos(&cursor)
        let probe = icon.map { (($0.left + $0.right) / 2, ($0.top + $0.bottom) / 2) } ?? (cursor.x, cursor.y)
        let screen = monitor(at: probe.0, probe.1)
        let edge = FlyoutPlacement.edge(monitor: screen.monitor, work: screen.work, fallback: shellTaskbarEdge())
        let anchor = FlyoutPlacement.anchor(icon: icon, cursor: (cursor.x, cursor.y), monitor: screen.monitor, edge: edge)
        placement = (anchor, screen.work, edge)
        dpi = mopsy_dpi_for_point((anchor.left + anchor.right) / 2, (anchor.top + anchor.bottom) / 2)
        // MOPSY_D2D_SOFTWARE=1: Direct2D's CPU rasterizer, to compare its memory with the GPU's.
        let software = ProcessInfo.processInfo.environment["MOPSY_D2D_SOFTWARE"] == "1" ? 1 : 0
        canvas = mopsy_canvas_create(UnsafeMutableRawPointer(hwnd), (L10n.isChinese ? "zh-cn" : "en-us").wide, Int32(software))
        guard canvas != nil else { host.log("ERROR no Direct2D"); return }
        applyTheme()
        _ = cpu.sample()
        relayout()
        place(show: true)
        visible = true
        shownAt = nowMs()
        frames = 0
        let foreground = SetForegroundWindow(hwnd)
        // A flyout shown without the foreground (a posted message rather than a click) gets no WM_ACTIVATE when the
        // user clicks elsewhere; the foreground hook closes it then.
        foregroundHook = SetWinEventHook(DWORD(EVENT_SYSTEM_FOREGROUND), DWORD(EVENT_SYSTEM_FOREGROUND), nil, { _, _, fg, _, _, _, _ in
            WindowsTray.shared?.flyout.foregroundChanged(fg)
        }, 0, 0, DWORD(WINEVENT_OUTOFCONTEXT))
        render()
        SetTimer(host.hwnd, WindowsTray.flyoutTimer, 2000, nil)
        ticks = 0
        refresh()
        var wr = RECT()
        GetWindowRect(hwnd, &wr)
        host.log("SHOWN edge=\(edge) icon=\(icon.map { "\($0.left),\($0.top),\($0.right),\($0.bottom)" } ?? "none") work=\(screen.work.left),\(screen.work.top),\(screen.work.right),\(screen.work.bottom) rect=\(wr.left),\(wr.top),\(wr.right),\(wr.bottom) dpi=\(dpi) foreground=\(foreground)")
    }

    func hide(reason: String) {
        guard visible else { return }
        visible = false
        hiddenAt = nowMs()
        ShowWindow(hwnd, SW_HIDE)
        KillTimer(host.hwnd, WindowsTray.flyoutTimer)
        if let h = foregroundHook { UnhookWinEvent(h); foregroundHook = nil }
        if let c = canvas { mopsy_canvas_destroy(c); canvas = nil }
        layout = nil
        measured = [:]
        loggedButtons = ""
        let busy = state.busy
        state = FlyoutState()
        state.busy = busy
        serverItems = []
        drag = nil
        tracking = false
        host.log("HIDDEN reason=\(reason)")
    }

    func foregroundChanged(_ fg: HWND?) {
        guard visible, let fg, fg != hwnd else { return }
        hide(reason: "foreground")
    }

    func themeChanged() {
        guard visible else { return }
        applyTheme()
        render()
    }

    private func applyTheme() {
        palette = Theme.palette()
        mopsy_style_popup(UnsafeMutableRawPointer(hwnd), palette.highContrast ? 0 : (Theme.appsLight ? 0 : 1))
    }

    private func createWindow() -> Bool {
        if hwnd != nil { return true }
        let cls = "MopsyFlyout".wide
        return cls.withUnsafeBufferPointer { p in
            if !Self.registered {
                var wc = WNDCLASSEXW()
                wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
                wc.style = UINT(CS_DROPSHADOW)
                wc.hInstance = GetModuleHandleW(nil)
                wc.hCursor = LoadCursorW(nil, Win.arrowCursor)
                wc.lpszClassName = p.baseAddress
                wc.lpfnWndProc = { h, msg, w, l in
                    WindowsTray.shared?.flyout.handle(h, msg, w, l) ?? DefWindowProcW(h, msg, w, l)
                }
                guard RegisterClassExW(&wc) != 0 else { return false }
                Self.registered = true
            }
            hwnd = CreateWindowExW(DWORD(WS_EX_TOOLWINDOW | WS_EX_TOPMOST), p.baseAddress, "Mopsy".wide, DWORD(WS_POPUP),
                                   0, 0, 1, 1, nil, nil, GetModuleHandleW(nil), nil)
            return hwnd != nil
        }
    }

    // MARK: Data

    /// Every 2 s while shown, and after each action: this machine every time, servers every third time.
    func refresh() {
        guard visible else { return }
        if !refreshing {
            refreshing = true
            host.refreshQueue.async { [weak self, host] in
                let s = host.panel.snapshot(scan: true)
                let c = self?.cpu.sample()
                host.onUI {
                    guard let self else { return }
                    self.refreshing = false
                    host.apply(s)
                    if let c { self.cpuValue = c }
                    self.update()
                }
            }
        }
        if ticks % 3 == 0 { loadServers() }
        ticks += 1
    }

    private func loadServers() {
        guard let hub = host.panel.hub, !loadingServers else { return }
        loadingServers = true
        let opened = state.openedServer
        host.serverQueue.async { [weak self, host] in
            let list = hub.hosts().map(FlyoutServer.init)
            let items = opened.map { Flyout.details(hub, $0) } ?? []
            host.onUI {
                guard let self else { return }
                self.loadingServers = false
                guard self.visible else { return }
                self.servers = list
                if self.state.openedServer == opened { self.serverItems = items }
                self.update()
            }
        }
    }

    static func details(_ hub: RemoteHub, _ name: String) -> [FlyoutServerItem] {
        guard let (status, state) = try? hub.call(name, "/api/state", body: nil, timeout: 30), status == 200 else { return [] }
        return FlyoutServerItem.items(state)
    }

    // MARK: Actions

    private func activate(_ b: FlyoutButton) {
        host.log("PRESS \(b.key)")
        let command = state.press(b)
        if let asking = state.confirming {
            if state.focusVisible { state.focus = "yes:" + asking }
            host.log("CONFIRM \(asking)")
        }
        update()
        guard let command else { return }
        let key = b.key, panel = host.panel
        switch command {
        case .act(let id, let action, let confirmed):
            host.actionQueue.async { [weak self, host] in
                let o = panel.perform(id, action, confirmed: confirmed)
                host.onUI { self?.finished(key, o.message) }
            }
        case .clean(let ids):
            host.actionQueue.async { [weak self, host] in
                let message = cleanMessage(ids.map { panel.perform($0, "end", confirmed: true) })
                host.onUI { self?.finished(key, message) }
            }
        case .answer(let id, let approve, let confirmed):
            host.actionQueue.async { [weak self, host] in
                let message = WindowsTray.describe(panel.answer(id, approve: approve, confirmed: confirmed))
                host.onUI { self?.finished(key, message) }
            }
        case .serverAct(let server, let id, let action):
            serverCall(key, server, "/api/act", ["id": id, "action": action, "confirmed": true])
        case .serverAnswer(let server, let id, let approve, let confirmed):
            serverCall(key, server, approve ? "/api/approve" : "/api/deny", ["id": id, "confirmed": confirmed])
        case .toggleServer:
            serverItems = []
            update()
            loadServers()
        case .openWeb:
            hide(reason: "web")
            host.openWeb()
        case .quit:
            host.quit()
        case .cancel:
            break
        }
    }

    private func serverCall(_ key: String, _ server: String, _ path: String, _ body: [String: Any]) {
        guard let hub = host.panel.hub else { return }
        host.serverQueue.async { [weak self, host] in
            let text: String
            do {
                let (_, r) = try hub.call(server, path, body: body)
                text = r["message"] as? String ?? r["error"] as? String ?? (r["status"] as? String ?? "")
            } catch { text = String(describing: error) }
            let items = Flyout.details(hub, server)
            host.onUI {
                guard let self else { return }
                if self.state.openedServer == server { self.serverItems = items }
                self.finished(key, tr("\(server)：\(text)", "\(server): \(text)"))
            }
        }
    }

    /// An action's outcome: on the status line, or as a balloon if the flyout was closed meanwhile.
    private func finished(_ key: String, _ message: String) {
        state.busy.remove(FlyoutState.origin(key))
        host.log("STATUS \(message)")
        if visible {
            state.status = message
            update()
            refresh()
        } else {
            host.balloon("Mopsy", message)
        }
    }

    // MARK: Layout and drawing

    private func measure(_ text: String, _ style: TextStyle) -> Double {
        let key = "\(style.rawValue)|" + text
        if let w = measured[key] { return w }
        guard let canvas else { return Double(text.count) * style.size * 0.6 }
        let units = Array(text.utf16)
        let w = Double(mopsy_canvas_measure(canvas, units, UInt32(units.count), Float(style.size), style.semibold ? 1 : 0))
        measured[key] = w
        return w
    }

    private func relayout() {
        guard let s = host.latest, let placement else { return }
        let content = FlyoutContent.make(s, cpu: cpuValue, servers: servers, serverItems: serverItems, state: state)
        let maxHeight = min(680, Double(placement.work.height) / scale - 24)
        let l = FlyoutLayout.make(content, maxHeight: maxHeight) { [unowned self] in measure($0, $1) }
        layout = l
        state.scroll = l.clamp(state.scroll)
        if let f = state.focus, !l.focusOrder.contains(f) { state.focus = nil }
    }

    /// Lays out again after a change; moves the window if its height changed.
    private func update() {
        guard visible else { return }
        let before = layout?.height
        relayout()
        if layout?.height != before { place(show: false) }
        render()
    }

    private func place(show: Bool) {
        guard let layout, let p = placement else { return }
        let w = Int32((layout.width * scale).rounded(.up)), h = Int32((layout.height * scale).rounded(.up))
        let r = FlyoutPlacement.place(width: w, height: h, anchor: p.anchor, work: p.work, edge: p.edge, gap: Int32((12 * scale).rounded()))
        SetWindowPos(hwnd, Win.topmost, r.left, r.top, r.width, r.height, UINT(SWP_NOACTIVATE) | (show ? UINT(SWP_SHOWWINDOW) : 0))
    }

    private func render() {
        guard visible, let canvas, let layout, let hwnd else { return }
        var rc = RECT()
        GetClientRect(hwnd, &rc)
        guard mopsy_canvas_begin(canvas, UInt32(max(1, rc.right)), UInt32(max(1, rc.bottom)), Float(dpi), palette.background.argb) != 0 else { return }
        draw(layout.header, dy: 0)
        mopsy_canvas_clip(canvas, 0, Float(layout.headerHeight), Float(layout.width), Float(layout.bodyHeight))
        draw(layout.body, dy: layout.headerHeight - state.scroll)
        mopsy_canvas_unclip(canvas)
        draw(layout.footer, dy: 0)
        if let bar = layout.scrollbar(scroll: state.scroll) {
            fill(bar.thumb, 1.5, palette[drag == nil ? .tertiary : .secondary])
        }
        if palette.highContrast {
            mopsy_canvas_stroke(canvas, 0.5, 0.5, Float(layout.width - 1), Float(layout.height - 1), 0, 1, palette[.text].argb)
        }
        guard mopsy_canvas_end(canvas) != 0 else {
            InvalidateRect(hwnd, nil, false)
            return
        }
        frames += 1
        if frames == 1 {
            let since = clickedAt.map { String(format: "%.1f", nowMs() - $0) } ?? "-"
            host.log("FRAME first click_to_frame_ms=\(since)")
            clickedAt = nil
        }
        if host.options.demo { logButtons(layout, window: hwnd) }
    }

    private func draw(_ elements: [FlyoutLayout.Element], dy: Double) {
        for e in elements {
            switch e {
            case .fill(let r, let radius, let ink): fill(r.offset(dy: dy), radius, palette[ink])
            case .text(let r, let t, let style, let ink, let align): text(r.offset(dy: dy), t, style, palette[ink], align)
            case .button(let b, let r): button(b, r.offset(dy: dy))
            }
        }
    }

    private func button(_ b: FlyoutButton, _ r: LayoutRect) {
        let hot = state.hover == b.key, down = hot && state.pressed == b.key
        var bg: RGBA?
        switch b.style {
        case .normal: bg = palette[down ? .buttonPressed : hot ? .buttonHover : .button]
        case .primary: bg = palette[.accent].alpha(down ? 0.78 : hot ? 0.9 : 1)
        case .danger: bg = palette[.danger].alpha(down ? 0.78 : hot ? 0.9 : 1)
        case .row: bg = hot ? palette[.rowHover] : nil
        }
        if !b.enabled { bg = bg?.alpha(0.4) }
        if let bg { fill(r, b.style == .row ? 6 : 4, bg) }
        if b.style == .normal && !palette.highContrast && Theme.appsLight, let canvas {
            mopsy_canvas_stroke(canvas, Float(r.x + 0.5), Float(r.y + 0.5), Float(r.w - 1), Float(r.h - 1), 4, 1, palette[.divider].argb)
        }
        if !b.label.isEmpty {
            text(r, b.label, .button, palette[palette.label(b.style, hot: hot)].alpha(b.enabled ? 1 : 0.5), .center)
        }
        if state.focusVisible && state.focus == b.key, let canvas {
            mopsy_canvas_stroke(canvas, Float(r.x - 2), Float(r.y - 2), Float(r.w + 4), Float(r.h + 4), 6, 2, palette[.focus].argb)
        }
    }

    private func fill(_ r: LayoutRect, _ radius: Double, _ c: RGBA) {
        guard let canvas else { return }
        mopsy_canvas_fill(canvas, Float(r.x), Float(r.y), Float(r.w), Float(r.h), Float(radius), c.argb)
    }

    private func text(_ r: LayoutRect, _ s: String, _ style: TextStyle, _ c: RGBA, _ align: TextAlign) {
        guard let canvas, !s.isEmpty else { return }
        let units = Array(s.utf16)
        mopsy_canvas_text(canvas, units, UInt32(units.count), Float(r.x), Float(r.y), Float(r.w), Float(r.h),
                          Float(style.size), style.semibold ? 1 : 0, Int32(align.rawValue), c.argb)
    }

    /// For the CI driver: each visible button's rectangle on screen, whenever they move.
    private func logButtons(_ layout: FlyoutLayout, window: HWND) {
        var wr = RECT()
        GetWindowRect(window, &wr)
        let lines = layout.buttons(scroll: state.scroll).compactMap { b, r -> String? in
            // Only buttons wholly on screen: a body button scrolled under the header or footer can't be clicked.
            let inBody = r.y >= layout.headerHeight - 1 && r.maxY <= layout.height - layout.footerHeight + 1
            let inFooter = r.y >= layout.height - layout.footerHeight && r.maxY <= layout.height
            guard inBody || inFooter else { return nil }
            func px(_ v: Double) -> Int { Int((v * scale).rounded()) }
            return "BUTTON \(b.key) \(Int(wr.left) + px(r.x)) \(Int(wr.top) + px(r.y)) \(Int(wr.left) + px(r.maxX)) \(Int(wr.top) + px(r.maxY))"
        }.joined(separator: "\n")
        guard lines != loggedButtons else { return }
        loggedButtons = lines
        host.log("BUTTONS\n" + lines + "\nEND")
    }

    // MARK: Input

    private func point(_ l: LPARAM) -> LayoutPoint {
        LayoutPoint(Double(signedLo(l)) / scale, Double(signedHi(l)) / scale)
    }

    private func setHover(_ key: String?) {
        guard key != state.hover else { return }
        state.hover = key
        render()
    }

    private func hoverUnderCursor() {
        var p = POINT()
        GetCursorPos(&p)
        ScreenToClient(hwnd, &p)
        state.hover = layout?.hit(LayoutPoint(Double(p.x) / scale, Double(p.y) / scale), scroll: state.scroll)?.key
    }

    private func scroll(by dy: Double) {
        guard let layout else { return }
        state.scroll = layout.clamp(state.scroll + dy)
        hoverUnderCursor()
        render()
    }

    private func handle(_ h: HWND?, _ msg: UINT, _ w: WPARAM, _ l: LPARAM) -> LRESULT {
        switch msg {
        case UINT(WM_ACTIVATE):
            if loWord(w) == UInt32(WA_INACTIVE) { hide(reason: "deactivated") }
            return 0
        case UINT(WM_PAINT):
            var ps = PAINTSTRUCT()
            BeginPaint(h, &ps)
            render()
            EndPaint(h, &ps)
            return 0
        case UINT(WM_ERASEBKGND):
            return 1
        case Win.dpiChanged:
            dpi = loWord(w)
            measured = [:]
            relayout()
            place(show: false)
            render()
            return 0
        case UINT(WM_MOUSEMOVE):
            let p = point(l)
            if !tracking {
                var t = TRACKMOUSEEVENT()
                t.cbSize = DWORD(MemoryLayout<TRACKMOUSEEVENT>.size)
                t.dwFlags = DWORD(TME_LEAVE)
                t.hwndTrack = h
                TrackMouseEvent(&t)
                tracking = true
            }
            if let d = drag, let layout {
                state.scroll = layout.scroll(draggingThumbBy: p.y - d.y, from: d.scroll)
                render()
            } else {
                setHover(layout?.hit(p, scroll: state.scroll)?.key)
            }
            return 0
        case Win.mouseLeave:
            tracking = false
            if drag == nil { state.pressed = nil; setHover(nil) }
            return 0
        case UINT(WM_LBUTTONDOWN):
            let p = point(l)
            SetCapture(h)
            state.focusVisible = false
            if let bar = layout?.scrollbar(scroll: state.scroll), LayoutRect(bar.thumb.x - 5, bar.thumb.y, bar.thumb.w + 10, bar.thumb.h).contains(p) {
                drag = (p.y, state.scroll)
            } else {
                state.pressed = layout?.hit(p, scroll: state.scroll)?.key
            }
            render()
            return 0
        case UINT(WM_LBUTTONUP):
            ReleaseCapture()
            if drag != nil { drag = nil; render(); return 0 }
            let pressed = state.pressed
            state.pressed = nil
            if let b = layout?.hit(point(l), scroll: state.scroll), b.key == pressed {
                state.focus = b.key
                activate(b)
            } else {
                render()
            }
            return 0
        case UINT(WM_MOUSEWHEEL):
            scroll(by: -Double(signedHi(w)) / 120 * 48)
            return 0
        case UINT(WM_KEYDOWN):
            key(Int32(truncatingIfNeeded: w))
            return 0
        default:
            return DefWindowProcW(h, msg, w, l)
        }
    }

    private func key(_ vk: Int32) {
        guard let layout else { return }
        switch vk {
        case VK_ESCAPE:
            if state.confirming != nil {
                state.confirming = nil
                update()
            } else {
                hide(reason: "escape")
            }
        case VK_TAB:
            state.focusVisible = true
            state.focus = layout.nextFocus(after: state.focus, forward: GetKeyState(VK_SHIFT) >= 0)
            if let f = state.focus { state.scroll = layout.scroll(toShow: f, from: state.scroll) }
            render()
        case VK_RETURN, VK_SPACE:
            // Enter in a confirm step means Yes, wherever the focus is.
            let key = state.confirming.map { "yes:" + $0 } ?? state.focus
            if let key, let (b, _) = layout.button(key, scroll: state.scroll) {
                state.focusVisible = true
                activate(b)
            }
        case VK_UP: scroll(by: -40)
        case VK_DOWN: scroll(by: 40)
        case VK_PRIOR: scroll(by: -layout.bodyHeight * 0.9)
        case VK_NEXT: scroll(by: layout.bodyHeight * 0.9)
        case VK_HOME: scroll(by: -layout.contentHeight)
        case VK_END: scroll(by: layout.contentHeight)
        default: break
        }
    }
}
#endif
