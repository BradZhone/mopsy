import Foundation
import Testing
@testable import MopsyCore
@testable import MopsyKit
@testable import MopsyPanel
@testable import MopsyTray
@testable import MopsyWin

/// The Windows tray's platform-neutral parts: flyout content, layout and hit testing, placement, the icon's pixels,
/// the menu's ids and the command line. The Win32 and Direct2D code only draws what these produce.
@Suite struct WindowsTrayTests {
    /// Roughly Segoe UI at these sizes, so layouts resemble the real ones.
    static let measure: FlyoutLayout.Measure = { text, style in Double(text.count) * style.size * 0.55 }

    static func content(_ s: Panel.Snapshot, _ state: FlyoutState = FlyoutState(), servers: [FlyoutServer] = [],
                        items: [FlyoutServerItem] = []) -> FlyoutContent {
        FlyoutContent.make(s, cpu: 0.31, servers: servers, serverItems: items, state: state)
    }

    static func layout(_ c: FlyoutContent, maxHeight: Double = 2000) -> FlyoutLayout {
        FlyoutLayout.make(c, maxHeight: maxHeight, measure: measure)
    }

    static func center(_ r: LayoutRect) -> LayoutPoint { LayoutPoint(r.x + r.w / 2, r.y + r.h / 2) }

    // MARK: Content

    @Test func flyoutShowsThePanelsSections() throws {
        let s = TrayTests.demoPanel().snapshot()
        let c = Self.content(s)
        #expect(c.sections.map(\.key) == ["pending", "leftovers", "jobs", "ai", "dev", "disk"])
        #expect(c.bars.map(\.label).contains("CPU") && c.bars.first?.value == "\(TrayIcon.percent(Demo.stats.memoryFraction))%")
        let leftovers = try #require(c.sections.first { $0.key == "leftovers" })
        #expect(leftovers.rows.count == 3 && leftovers.action?.command == .clean(ids: ["leftovers:41210", "leftovers:52877", "leftovers:60112"]))
        #expect(leftovers.rows[0].buttons.map(\.key) == ["act:leftovers:41210:end"])
        // Ending is "can be restarted": it asks first. Pausing a task is reversible: one click.
        #expect(leftovers.rows[0].buttons[0].confirm != nil)
        let jobs = try #require(c.sections.first { $0.key == "jobs" })
        #expect(jobs.rows[0].buttons.map(\.command) == [.act(id: "jobs:70410", action: "pause", confirmed: false)] && jobs.rows[0].buttons[0].confirm == nil)
        // Agent tasks are listed under AI tools.
        #expect(c.sections.first { $0.key == "ai" }?.rows.contains { $0.key.hasPrefix("task:") } == true)
        #expect(c.footer.map(\.command) == [.openWeb, .quit])
    }

    @Test func scanningAndNothingToClean() {
        var s = TrayTests.demoPanel().snapshot()
        s.resources = nil
        s.pending = []
        s.tasks = []
        let c = Self.content(s)
        #expect(c.sections.map(\.key) == ["leftovers"] && c.sections[0].empty == tr("正在扫描…", "Scanning…"))
        s.resources = []
        #expect(Self.content(s).sections[0].empty == tr("没有发现需要清理的残留进程", "No leftover processes to clean"))
    }

    @Test func confirmStepThenAction() throws {
        let s = TrayTests.demoPanel().snapshot()
        var state = FlyoutState()
        let end = try #require(Self.content(s).sections[1].rows[0].buttons.first)
        // The first press only asks.
        #expect(state.press(end) == nil && state.confirming == end.key)
        let row = Self.content(s, state).sections[1].rows[0]
        #expect(row.question == end.confirm && row.buttons.map(\.key) == ["yes:" + end.key, "cancel:" + end.key])
        // Cancel goes back; Yes runs it, confirmed, and the row shows it is busy.
        var cancelled = state
        #expect(cancelled.press(row.buttons[1]) == nil && cancelled.confirming == nil)
        #expect(state.press(row.buttons[0]) == .act(id: "leftovers:41210", action: "end", confirmed: true))
        #expect(state.confirming == nil && state.busy == [end.key])
        let busy = Self.content(s, state).sections[1].rows[0]
        #expect(busy.buttons.isEmpty && busy.question == tr("正在处理…", "Working…"))
    }

    @Test func cleanAllAsksWithTheTotal() throws {
        let s = TrayTests.demoPanel().snapshot()
        var state = FlyoutState()
        let all = try #require(Self.content(s).sections[1].action)
        #expect(state.press(all) == nil)
        let section = Self.content(s, state).sections[1]
        #expect(section.action == nil && section.question == all.confirm && section.questionButtons.count == 2)
        #expect(state.press(section.questionButtons[0]) == .clean(ids: ["leftovers:41210", "leftovers:52877", "leftovers:60112"]))
    }

    @Test func destructiveRequestsNeedTheirOwnConfirmation() throws {
        var s = TrayTests.demoPanel().snapshot()
        let bad = TrayTests.request(.destructive, "rm -rf build"), ok = TrayTests.request(.restartable, "next dev")
        s.pending = [bad, ok]
        var state = FlyoutState()
        let rows = Self.content(s).sections[0].rows
        let approveBad = try #require(rows[0].buttons.first), approveOK = try #require(rows[1].buttons.first)
        #expect(approveOK.confirm == nil && state.press(approveOK) == .answer(id: ok.id, approve: true, confirmed: false))
        #expect(approveBad.style == .danger && state.press(approveBad) == nil)
        let yes = try #require(Self.content(s, state).sections[0].rows[0].buttons.first)
        #expect(state.press(yes) == .answer(id: bad.id, approve: true, confirmed: true))
    }

    @Test func panelAnswersADestructiveRequestOnlyWhenConfirmed() {
        let pending = PendingActionStore(url: nil)
        let p = Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil, pending: pending,
                      tasks: AgentTaskStore(url: nil), machine: PanelDemo.machine(), token: "t")
        p.waitForCollection()
        let r = pending.add(PendingAction(resourceID: "leftovers:41210", action: "end", actionTitle: "End", resourceTitle: "next dev",
                                          risk: .destructive, agent: "Codex", reason: nil))
        guard case .needsConfirmation = p.answer(r.id, approve: true) else { Issue.record("answered without confirmation"); return }
        guard case .acted(let o) = p.answer(r.id, approve: true, confirmed: true) else { Issue.record("not acted"); return }
        #expect(o.succeeded)
    }

    @Test func closedFlyoutReadsNoCollection() {
        var collected = 0
        let machine = Panel.Machine(stats: { Demo.stats }, paging: { 0 }, uptime: { 1 }, collect: { registry, s, only in
            collected += 1
            return registry.collect(CollectContext(settings: s), only: only)
        })
        let p = Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil, pending: PendingActionStore(url: nil),
                      tasks: AgentTaskStore(url: nil), machine: machine, token: "t")
        #expect(p.snapshot(scan: false).resources == nil)
        Thread.sleep(forTimeInterval: 0.1)
        #expect(collected == 0)
        p.waitForCollection()
        #expect(p.snapshot(scan: false).resources?.isEmpty == false && collected == 1)
    }

    @Test func serversOpenInPlace() throws {
        let hosts: [[String: Any]] = [
            ["name": "gpu-box", "target": "me@gpu-box", "status": "ok",
             "summary": ["memory_used": 60 << 30, "memory_total": 64 << 30, "risk": "critical", "leftovers": 2, "pending": 1]],
            ["name": "staging", "target": "deploy@staging", "status": "error", "error": "ssh: timed out", "summary": [String: Any]()],
        ]
        let servers = hosts.map(FlyoutServer.init)
        #expect(servers[0].leftovers == 2 && servers[0].memoryTotal == 64 << 30 && servers[1].error == "ssh: timed out")
        let state: [String: Any] = [
            "pending": [["id": "req-1", "agent": "Codex", "action_title": "End", "resource_title": "train.py", "risk": 3]],
            "groups": [["plugin": "leftovers", "resources": [["id": "leftovers:9", "title": "vite", "memory": 1 << 30,
                                                              "actions": [["id": "end", "title": "End", "risk": 2]]]]]],
        ]
        let items = FlyoutServerItem.items(state)
        #expect(items.map(\.id) == ["req-1", "leftovers:9"] && items[0].risk == 3)

        var flyout = FlyoutState()
        var s = TrayTests.demoPanel().snapshot()
        s.pending = []
        let closed = try #require(Self.content(s, servers: servers).sections.last)
        #expect(closed.key == "servers" && closed.rows.count == 2 && closed.rows[0].dot == .critical && closed.rows[1].dot == .critical)
        #expect(flyout.press(try #require(closed.rows[0].whole)) == .toggleServer("gpu-box") && flyout.openedServer == "gpu-box")
        let opened = try #require(Self.content(s, flyout, servers: servers, items: items).sections.last)
        #expect(opened.rows.map(\.key) == ["server:gpu-box", "sitem:gpu-box:req-1", "sitem:gpu-box:leftovers:9", "server:staging"])
        // A destructive request on a server asks too, and ending a leftover there always does.
        #expect(opened.rows[1].buttons[0].confirm != nil && opened.rows[2].buttons[0].confirm != nil)
        #expect(FlyoutContent.Builder.confirmed(opened.rows[1].buttons[0].command) == .serverAnswer(server: "gpu-box", id: "req-1", approve: true, confirmed: true))
    }

    // MARK: Layout and hit testing

    @Test func buttonsAreFoundWhereTheyAreDrawn() throws {
        let l = Self.layout(Self.content(TrayTests.demoPanel().snapshot()))
        #expect(l.maxScroll == 0 && l.height == l.headerHeight + l.contentHeight + l.footerHeight)
        for (b, r) in l.buttons(scroll: 0) where b.style != .row {
            #expect(l.hit(Self.center(r), scroll: 0)?.key == b.key)
        }
        // The header has no buttons; just outside a button is nothing.
        #expect(l.hit(LayoutPoint(20, 20), scroll: 0) == nil)
        let (_, end) = try #require(l.button("act:leftovers:41210:end", scroll: 0))
        #expect(l.hit(LayoutPoint(end.x - 3, end.y + end.h / 2), scroll: 0) == nil)
        // Everything is inside the flyout, and nothing overlaps the next row.
        for (_, r) in l.buttons(scroll: 0) { #expect(r.x >= 0 && r.maxX <= l.width && r.y >= 0 && r.maxY <= l.height) }
    }

    @Test func bodyScrollsBetweenFixedHeaderAndFooter() throws {
        let snapshot = TrayTests.demoPanel().snapshot()
        let c = Self.content(snapshot)
        let l = Self.layout(c, maxHeight: 420)
        #expect(l.height <= 420 && l.maxScroll > 0)
        let (bar, _) = try #require(l.scrollbar(scroll: 0).map { ($0.track, $0.thumb) })
        #expect(bar.y >= l.headerHeight && bar.maxY <= l.height - l.footerHeight)

        // The last body button is below the fold until scrolled to; the footer's stay put.
        let last = try #require(l.body.compactMap { e -> String? in if case .button(let b, _) = e { return b.key }; return nil }.last)
        let (_, below) = try #require(l.button(last, scroll: 0))
        #expect(below.y > l.height - l.footerHeight && l.hit(Self.center(below), scroll: 0)?.key != last)
        let scroll = l.scroll(toShow: last, from: 0)
        let (_, shown) = try #require(l.button(last, scroll: scroll))
        #expect(scroll > 0 && scroll <= l.maxScroll && l.hit(Self.center(shown), scroll: scroll)?.key == last)
        let (_, quit) = try #require(l.button("quit", scroll: scroll))
        #expect(quit == (try #require(l.button("quit", scroll: 0))).1 && l.hit(Self.center(quit), scroll: scroll)?.key == "quit")

        // A body button scrolled up under the header can't be clicked through it.
        let (_, first) = try #require(l.button("approve:" + snapshot.pending[0].id, scroll: 0))
        let up = first.y - l.headerHeight + 4
        #expect(l.hit(LayoutPoint(first.x + 4, l.headerHeight - 2), scroll: up) == nil)
        #expect(l.hit(LayoutPoint(first.x + 4, l.headerHeight + 2), scroll: up) != nil)
        #expect(l.clamp(-5) == 0 && l.clamp(1e6) == l.maxScroll)
        #expect(l.scroll(draggingThumbBy: 1e6, from: 0) == l.maxScroll)
    }

    @Test func tabWalksBodyThenFooter() {
        let l = Self.layout(Self.content(TrayTests.demoPanel().snapshot()))
        let order = l.focusOrder
        #expect(order.first?.hasPrefix("approve:") == true && order.suffix(2) == ["open-web", "quit"])
        #expect(l.nextFocus(after: nil, forward: true) == order.first && l.nextFocus(after: nil, forward: false) == "quit")
        #expect(l.nextFocus(after: "quit", forward: true) == order.first && l.nextFocus(after: order.first, forward: false) == "quit")
    }

    @Test func longTitlesStayInsideTheirRow() throws {
        var s = TrayTests.demoPanel().snapshot()
        s.pending = [TrayTests.request(.restartable, String(repeating: "very-long-command-name ", count: 12))]
        let l = Self.layout(Self.content(s))
        let title = try #require(l.body.compactMap { e -> LayoutRect? in
            if case .text(let r, let t, _, _, _) = e, t.contains("very-long") { return r }; return nil
        }.first)
        let (_, approve) = try #require(l.button("approve:" + s.pending[0].id, scroll: 0))
        #expect(title.maxX < approve.x)
    }

    // MARK: Placement

    @Test func placementForEveryTaskbarEdge() {
        let monitor = ScreenRect(left: 0, top: 0, right: 1920, bottom: 1080)
        let w: Int32 = 400, h: Int32 = 600, gap: Int32 = 12
        func work(_ edge: TaskbarEdge) -> ScreenRect {
            switch edge {
            case .bottom: return ScreenRect(left: 0, top: 0, right: 1920, bottom: 1032)
            case .top: return ScreenRect(left: 0, top: 48, right: 1920, bottom: 1080)
            case .left: return ScreenRect(left: 62, top: 0, right: 1920, bottom: 1080)
            case .right: return ScreenRect(left: 0, top: 0, right: 1858, bottom: 1080)
            }
        }
        let icons: [TaskbarEdge: ScreenRect] = [
            .bottom: ScreenRect(left: 1780, top: 1040, right: 1804, bottom: 1072), .top: ScreenRect(left: 1780, top: 8, right: 1804, bottom: 40),
            .left: ScreenRect(left: 18, top: 1000, right: 42, bottom: 1024), .right: ScreenRect(left: 1878, top: 1000, right: 1902, bottom: 1024),
        ]
        for (edge, icon) in icons {
            let wa = work(edge)
            #expect(FlyoutPlacement.edge(monitor: monitor, work: wa, fallback: nil) == edge)
            let r = FlyoutPlacement.place(width: w, height: h, anchor: icon, work: wa, edge: edge, gap: gap)
            #expect(r.width == w && r.height == h)
            #expect(r.left >= wa.left + gap && r.right <= wa.right - gap && r.top >= wa.top + gap && r.bottom <= wa.bottom - gap)
            switch edge {
            case .bottom: #expect(r.bottom == wa.bottom - gap && r.right == wa.right - gap)
            case .top: #expect(r.top == wa.top + gap && r.right == wa.right - gap)
            case .left: #expect(r.left == wa.left + gap && r.bottom == wa.bottom - gap)
            case .right: #expect(r.right == wa.right - gap && r.bottom == wa.bottom - gap)
            }
        }
        // An icon mid-taskbar: centred on it.
        let mid = FlyoutPlacement.place(width: w, height: h, anchor: ScreenRect(left: 950, top: 1040, right: 970, bottom: 1072),
                                        work: work(.bottom), edge: .bottom, gap: gap)
        #expect(mid.left == 960 - w / 2)
        // Auto-hide: the work area is the whole monitor; the shell's answer decides.
        #expect(FlyoutPlacement.edge(monitor: monitor, work: monitor, fallback: .top) == .top)
        #expect(FlyoutPlacement.edge(monitor: monitor, work: monitor, fallback: nil) == .bottom)
    }

    @Test func placementWhenTheIconIsInTheOverflow() {
        let monitor = ScreenRect(left: 0, top: 0, right: 1024, bottom: 768), work = ScreenRect(left: 0, top: 0, right: 1024, bottom: 720)
        // Windows 11 hands back the icon inside the open overflow flyout, above the taskbar: still against the taskbar.
        let inOverflow = ScreenRect(left: 746, top: 663, right: 786, bottom: 703)
        let r = FlyoutPlacement.place(width: 414, height: 614, anchor: inOverflow, work: work, edge: .bottom, gap: 12)
        #expect(r.bottom == 708 && r.left == 766 - 207 && r.top == 94)
        // No rectangle at all (Windows 10's overflow): the cursor, if it is on this monitor, else the taskbar's corner.
        let cursor = FlyoutPlacement.anchor(icon: nil, cursor: (900, 740), monitor: monitor, edge: .bottom)
        #expect(cursor == ScreenRect(left: 900, top: 740, right: 901, bottom: 741))
        let corner = FlyoutPlacement.anchor(icon: nil, cursor: (3000, 10), monitor: monitor, edge: .bottom)
        #expect(corner.right == 1024 && corner.bottom == 768)
        let placed = FlyoutPlacement.place(width: 414, height: 614, anchor: corner, work: work, edge: .bottom, gap: 12)
        #expect(placed.right == 1012 && placed.bottom == 708)
        #expect(FlyoutPlacement.anchor(icon: ScreenRect(left: 5, top: 5, right: 5, bottom: 5), cursor: nil, monitor: monitor, edge: .left).left == 0)
        // A work area too small for the flyout: it shrinks to fit.
        let tiny = FlyoutPlacement.place(width: 400, height: 900, anchor: inOverflow, work: work, edge: .bottom, gap: 12)
        #expect(tiny.top == 12 && tiny.bottom == 708)
    }

    // MARK: Icon

    @Test func iconPixelsAsADIBWantsThem() {
        #expect([96, 120, 144, 192].map { IconBitmap.size(dpi: $0) } == [16, 20, 24, 32])
        #expect([Language.zh, .zhHant, .ja, .ptBR, .system].map(IconBitmap.localeName) == ["zh-cn", "zh-tw", "ja", "pt-br", "en-us"])
        for size in [16, 20, 24, 32] {
            let argb = TrayIcon.pixels(size: size, percent: 72, level: .warning)
            let bgra = IconBitmap.bgra(percent: 72, level: .warning, size: size, light: false)
            #expect(bgra.count == size * size * 4)
            for i in stride(from: 0, to: argb.count, by: 4) {
                if bgra[i] != argb[i + 3] || bgra[i + 1] != argb[i + 2] || bgra[i + 2] != argb[i + 1] || bgra[i + 3] != argb[i] {
                    Issue.record("pixel \(i / 4) of \(size)"); break
                }
            }
            // Transparent corners, an opaque tile, and a light tile for a light taskbar.
            #expect(bgra[3] == 0 && bgra[(size / 2 * size + size / 2) * 4 + 3] == 255)
            #expect(IconBitmap.bgra(percent: 72, level: .warning, size: size, light: true) != bgra)
        }
        func green(_ light: Bool) -> Int {
            let px = TrayIcon.pixels(size: 32, percent: 72, level: .normal, light: light)
            return stride(from: 0, to: px.count, by: 4).filter { px[$0] == 255 && px[$0 + 2] > 200 }.count
        }
        #expect(green(true) > green(false) * 2)
    }

    @Test func tooltipFitsTheShellsLimit() {
        var s = TrayTests.demoPanel().snapshot()
        let look = TrayLook(s)
        #expect(look.percent == TrayIcon.percent(Demo.stats.memoryFraction) && look.tooltip.hasPrefix("Mopsy"))
        #expect(look.tooltip.contains(formatBytes(Demo.stats.totalMemory)) && look.tooltip.split(separator: "\n").count == 3)
        s.pending = (0..<40).map { _ in TrayTests.request(.restartable, "x") }
        #expect(TrayLook(s).tooltip.count <= 127)
    }

    // MARK: Menu and command line

    @Test func menuIdsMapToTheLinuxMenusActions() throws {
        let s = TrayTests.demoPanel().snapshot()
        let (entries, actions) = WinMenu.build(TrayMenu.items(s))
        func ids(_ e: [WinMenu.Entry]) -> [UInt32] {
            e.flatMap { x -> [UInt32] in
                switch x {
                case .item(let id, _, _): return [id]
                case .submenu(_, let c): return ids(c)
                case .separator: return []
                }
            }
        }
        let all = ids(entries)
        #expect(Set(all).count == all.count && all.allSatisfy { $0 >= WinMenu.firstID })
        let values = Array(actions.values)
        #expect(values.contains(.tray(.showPanel)) && values.contains(.openWeb) && values.contains(.tray(.quit)))
        #expect(values.contains(.tray(.clean(["leftovers:41210", "leftovers:52877", "leftovers:60112"]))))
        #expect(values.contains(.tray(.approve(s.pending[0].id))) && values.contains(.tray(.pause("jobs:70410"))))
        // The header is shown greyed; "Open in browser" follows "Open the panel".
        guard case .item(let headerID, _, let enabled) = entries[0] else { Issue.record("no header"); return }
        #expect(!enabled && actions[headerID] == nil)
        let open = try #require(actions.first { $0.value == .tray(.showPanel) }?.key)
        #expect(actions[open + 1] == .openWeb)
        #expect(WinMenu.escape("Tom & Jerry") == "Tom && Jerry")
    }

    @Test func trayCommandLine() {
        let plain = TrayOptions(["tray"])
        #expect(plain.command == .run && plain.open && !plain.demo && !plain.foreground && plain.signal == .show)
        #expect(TrayOptions(["tray", "--no-open"]).open == false)
        #expect(TrayOptions(["tray", "--stop"]).signal == .quit && TrayOptions(["tray", "--install"]).signal == nil)
        #expect(TrayOptions(["tray", "--uninstall"]).command == .uninstall)
        let demo = TrayOptions(["tray", "--demo"])
        #expect(demo.foreground && demo.mutexName != plain.mutexName && demo.windowClass != plain.windowClass)
        #expect(plain.mutexName.hasPrefix(#"Local\"#))
        #expect(TrayOptions.autostartCommand(exe: #"C:\Program Files\Mopsy\mopsy.exe"#) == #""C:\Program Files\Mopsy\mopsy.exe" tray --no-open"#)
    }

    @Test func accentTextContrasts() {
        #expect(Palette.standard(dark: false, accent: RGBA(hex: 0x0067C0))[.onAccent] == RGBA(1, 1, 1))
        #expect(Palette.standard(dark: true, accent: RGBA(hex: 0x0067C0))[.onAccent] == RGBA(0, 0, 0))
        #expect(RGBA(hex: 0x336699).argb == 0xFF33_6699 && RGBA(colorref: 0x00996633) == RGBA(hex: 0x336699))
    }
}

@Suite struct WindowsSetupTests {
    @Test func installsPerUserWithoutAdministratorRights() {
        #expect(WindowsSetup.installFolder(localAppData: #"C:\Users\demo\AppData\Local\"#) == #"C:\Users\demo\AppData\Local\Programs\Mopsy"#)
        #expect(WindowsSetup.shortcut(appData: #"C:\Users\demo\AppData\Roaming"#) == #"C:\Users\demo\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Mopsy.lnk"#)
    }

    @Test func pathGainsTheFolderOnceAndLosesItCleanly() {
        let dest = #"C:\Users\demo\AppData\Local\Programs\Mopsy"#
        let path = [#"%USERPROFILE%\.cargo\bin"#, "", #"C:\Tools"#]
        let added = WindowsSetup.adding(dest, to: path)
        #expect(added == [#"%USERPROFILE%\.cargo\bin"#, #"C:\Tools"#, dest])
        #expect(WindowsSetup.adding(#"c:\users\demo\appdata\local\programs\mopsy\"#, to: added!) == nil)
        #expect(WindowsSetup.removing(dest.uppercased() + "\\", from: added!) == [#"%USERPROFILE%\.cargo\bin"#, #"C:\Tools"#])
        #expect(WindowsSetup.removing(dest, from: path) == nil)
    }
}
