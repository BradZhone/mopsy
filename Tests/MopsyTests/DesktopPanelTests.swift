#if !os(Windows)
import Foundation
import Testing
@testable import MopsyCore
@testable import MopsyKit
@testable import MopsyPanel
@testable import MopsyDBus
@testable import MopsyTray

/// `mopsy-desktop`'s UI-free parts: finding it, its command line, the lock that toggles it, and where it goes.
@Suite struct DesktopPanelTests {
    typealias Options = DesktopPanel.Options
    typealias Point = DesktopPanel.Point
    typealias Rect = DesktopPanel.Rect
    typealias Lock = DesktopPanel.Lock

    // MARK: Finding it

    @Test func findsTheBinaryNextToMopsyThenOnPath() {
        let both: Set = ["/opt/mopsy/mopsy-desktop", "/usr/bin/mopsy-desktop"]
        let exists = { both.contains($0) }
        let env = ["PATH": "/usr/local/bin:/usr/bin"]
        #expect(DesktopPanel.executable(environment: env, besides: "/opt/mopsy/mopsy", isExecutable: exists) == "/opt/mopsy/mopsy-desktop")
        #expect(DesktopPanel.executable(environment: env, besides: "/home/u/.local/bin/mopsy", isExecutable: exists) == "/usr/bin/mopsy-desktop")
        #expect(DesktopPanel.executable(environment: ["PATH": "/bin"], besides: "/home/u/.local/bin/mopsy", isExecutable: exists) == nil)
        // MOPSY_DESKTOP: off keeps the menu and the web panel; a path picks that binary, if it is one.
        #expect(DesktopPanel.executable(environment: env.merging(["MOPSY_DESKTOP": "off"]) { $1 }, besides: "/opt/mopsy/mopsy", isExecutable: exists) == nil)
        #expect(DesktopPanel.executable(environment: ["MOPSY_DESKTOP": "/usr/bin/mopsy-desktop"], besides: nil, isExecutable: exists) == "/usr/bin/mopsy-desktop")
        #expect(DesktopPanel.executable(environment: ["MOPSY_DESKTOP": "/tmp/nope"], besides: nil, isExecutable: exists) == nil)
    }

    // MARK: The command line

    @Test func parsesTheCommandLineAndWritesItBack() throws {
        #expect(try Options.parse([]) == Options())
        let o = try Options.parse(["--popup", "--at", "1850,-12", "--demo"])
        #expect(o == Options(popup: true, at: Point(x: 1850, y: -12), demo: true))
        #expect(try Options.parse(o.arguments) == o)
        #expect(try Options.parse(["--at", " 3 , 4 "]).at == Point(x: 3, y: 4))
        #expect(try Options.parse(["--self-test", "/tmp/x"]).selfTest == "/tmp/x")
        #expect(try Options.parse(["--version"]).version && Options.parse(["-h"]).help)
        for bad in [["--at"], ["--at", "12"], ["--at", "a,b"], ["--at", "1,2,3"], ["--self-test"], ["--frobnicate"], ["popup"]] {
            #expect(throws: Options.BadArgument.self) { try Options.parse(bad) }
        }
        #expect(Options(popup: true, at: nil, demo: false).arguments == ["--popup"])
    }

    @Test func zeroZeroMeansTheHostDidNotSay() {
        #expect(DesktopPanel.anchor(x: 0, y: 0) == nil)
        #expect(DesktopPanel.anchor(x: 0, y: 5) == Point(x: 0, y: 5))
    }

    // MARK: Placement

    @Test func placesThePopupByTheClickAndInsideTheScreen() {
        let screen = Rect(x: 0, y: 0, width: 1920, height: 1080)
        // A top bar (GNOME, Ubuntu): below the click, centred on it.
        #expect(DesktopPanel.place(anchor: Point(x: 1500, y: 14), width: 440, height: 640, screen: screen) == Point(x: 1280, y: 20))
        // Near the right edge: kept 8 px inside.
        #expect(DesktopPanel.place(anchor: Point(x: 1910, y: 14), width: 440, height: 640, screen: screen) == Point(x: 1472, y: 20))
        // A bottom panel (KDE): above the click.
        #expect(DesktopPanel.place(anchor: Point(x: 1800, y: 1060), width: 440, height: 640, screen: screen) == Point(x: 1472, y: 414))
        // Taller than the space above the click: kept inside the top.
        #expect(DesktopPanel.place(anchor: Point(x: 100, y: 600), width: 440, height: 900, screen: screen) == Point(x: 8, y: 8))
        // A second monitor to the left of the first, with negative coordinates.
        let left = Rect(x: -1280, y: 0, width: 1280, height: 1024)
        #expect(DesktopPanel.place(anchor: Point(x: -40, y: 10), width: 440, height: 640, screen: left) == Point(x: -448, y: 16))
        // Larger than the screen: pinned to its top-left margin rather than off it.
        #expect(DesktopPanel.place(anchor: Point(x: 50, y: 50), width: 2000, height: 2000, screen: screen) == Point(x: 8, y: 8))
    }

    @Test func picksTheScreenUnderTheClick() {
        let a = Rect(x: 0, y: 0, width: 1920, height: 1080), b = Rect(x: 1920, y: 0, width: 2560, height: 1440)
        #expect(DesktopPanel.screen(containing: Point(x: 2000, y: 5), in: [a, b]) == b)
        #expect(DesktopPanel.screen(containing: Point(x: 5, y: 5), in: [a, b]) == a)
        #expect(DesktopPanel.screen(containing: Point(x: 9999, y: 5), in: [a, b]) == a)
        #expect(DesktopPanel.screen(containing: Point(x: 0, y: 0), in: []) == nil)
    }

    // MARK: The lock

    @Test func aClickClosesTheOpenWindowOrOpensOne() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let open = Lock(pid: 42, start: now.addingTimeInterval(-60))
        #expect(DesktopPanel.decide(nil, alive: false, now: now) == .open)
        #expect(DesktopPanel.decide(open, alive: true, now: now) == .close(pid: 42))
        // The pid is gone or reused by another process (the start time doesn't match): open a new one.
        #expect(DesktopPanel.decide(open, alive: false, now: now) == .open)
        // The window closed itself because this same click took its focus: leave it closed.
        var closed = open
        closed.closedAt = now.addingTimeInterval(-0.2)
        #expect(DesktopPanel.decide(closed, alive: true, now: now) == .ignore)
        #expect(DesktopPanel.decide(closed, alive: false, now: now) == .ignore)
        closed.closedAt = now.addingTimeInterval(-3)
        #expect(DesktopPanel.decide(closed, alive: false, now: now) == .open)
        // A clock that went backwards doesn't leave the panel unopenable.
        closed.closedAt = now.addingTimeInterval(30)
        #expect(DesktopPanel.decide(closed, alive: false, now: now) == .open)
    }

    @Test func toggleWritesTheLockAndOnlySignalsTheProcessItNames() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-desktop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("desktop-panel.json")

        // Nothing open: launch, and record the new process (this test process stands in for it).
        var launched = 0
        let me = Int32(getpid())
        #expect(DesktopPanel.toggle(lockFile: file, launch: { launched += 1; return me }) == .open)
        #expect(launched == 1)
        let lock = try #require(Lock.load(file))
        #expect(lock.pid == me && lock.closedAt == nil && MopsyCore.isAlive(lock.identity))
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        // A lock naming a process that no longer matches its start time: a recycled pid is never signalled.
        Lock(pid: me, start: Date(timeIntervalSince1970: 1)).save(file)
        #expect(DesktopPanel.toggle(lockFile: file, launch: { launched += 1; return nil }) == .open)
        #expect(launched == 2)

        // The window released the lock as it closed (focus lost), just now: the click that caused it does nothing.
        Lock.current().save(file)
        DesktopPanel.release(lockFile: file)
        #expect(Lock.load(file)?.closedAt != nil)
        #expect(DesktopPanel.toggle(lockFile: file, launch: { launched += 1; return nil }) == .ignore)
        #expect(launched == 2)
    }

    @Test func aWindowClaimsTheLockUnlessAnotherIsOpen() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-desktop-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("desktop-panel.json")
        #expect(DesktopPanel.claim(lockFile: file))
        #expect(Lock.load(file)?.pid == Int32(getpid()))
        // The lock the tray wrote for this very process: still ours.
        #expect(DesktopPanel.claim(lockFile: file))
        // Another window's lock, whose process is gone: taken over.
        Lock(pid: 999_999, start: Date(timeIntervalSince1970: 5)).save(file)
        #expect(DesktopPanel.claim(lockFile: file, isAlive: { _ in false }))
        #expect(Lock.load(file)?.pid == Int32(getpid()))
        // Another window really is open (a throwaway process stands in for it): it is closed, and this one leaves.
        // macOS only: on Linux, Foundation's Process children inherit the test runner's blocked signals.
        if TestHost.isMacOS { try anotherOpenWindowIsClosed(file) }
        // Releasing someone else's lock leaves it alone.
        Lock(pid: 999_999, start: Date(timeIntervalSince1970: 5)).save(file)
        DesktopPanel.release(lockFile: file)
        #expect(Lock.load(file)?.closedAt == nil)
    }

    private func anotherOpenWindowIsClosed(_ file: URL) throws {
        let other = Process()
        other.executableURL = URL(fileURLWithPath: "/bin/sleep")
        other.arguments = ["30"]
        try other.run()
        defer { if other.isRunning { other.terminate() } }
        let otherStart = try #require(startTime(of: other.processIdentifier))
        Lock(pid: other.processIdentifier, start: otherStart).save(file)
        #expect(!DesktopPanel.claim(lockFile: file))
        other.waitUntilExit()
        #expect(other.terminationReason == .uncaughtSignal && other.terminationStatus == SIGTERM)
    }

    // MARK: The tray's side

    @Test func trayHandsTheClickPositionToTheDesktopPanel() throws {
        let tray = Tray(panel: TrayTests.demoPanel())
        let got = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var at: [Int32] = [], plain = 0
        tray.showPanel = { lock.lock(); plain += 1; lock.unlock(); got.signal() }
        let table = DBusObjectTable()
        table.export(StatusNotifierItem.path, [tray.item.interface])
        func activate(_ x: Int32, _ y: Int32) throws {
            var m = DBusMessage.methodCall(nil, StatusNotifierItem.path, StatusNotifierItem.interfaceName, "Activate", [.int32(x), .int32(y)])
            m.serial = 3
            _ = try #require(table.handle(m))
        }
        // Without a desktop panel the click opens the (web) panel as before.
        try activate(5, 6)
        #expect(got.wait(timeout: .now() + 5) == .success)
        tray.showPanelAt = { x, y in lock.lock(); at = [x, y]; lock.unlock(); got.signal() }
        tray.leftClickShowsPanel = true
        try activate(1850, 14)
        #expect(got.wait(timeout: .now() + 5) == .success)
        lock.lock(); defer { lock.unlock() }
        #expect(plain == 1 && at == [1850, 14] && !tray.item.itemIsMenu)
    }

    // MARK: What the panel reads

    @Test func snapshotCarriesWhatTheDesktopPanelShows() {
        let s = TrayTests.demoPanel().snapshot()
        #expect(!s.scanning && s.failures.isEmpty)
        #expect(s.plugins.map(\.id).prefix(2) == ["leftovers", "jobs"])
        #expect(s.tasks.count == 1 && s.pending.count == 1)
    }

    @Test func destructiveRequestsNeedTheExplicitConfirmation() {
        let pending = PendingActionStore(url: nil)
        let p = pending.add(PendingAction(resourceID: "leftovers:41210", action: "end", actionTitle: "End", resourceTitle: "next dev",
                                          risk: .destructive, agent: "Codex", reason: nil))
        let panel = Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil, pending: pending,
                          tasks: AgentTaskStore(url: nil), machine: PanelDemo.machine())
        panel.waitForCollection()
        guard case .needsConfirmation = panel.answer(p.id, approve: true) else { Issue.record("approved without confirmation"); return }
        guard case .acted(let o) = panel.answer(p.id, approve: true, confirmed: true) else { Issue.record("not acted"); return }
        #expect(o.succeeded)
        guard case .stale = panel.answer(p.id, approve: true, confirmed: true) else { Issue.record("answered twice"); return }
    }
}
#endif
