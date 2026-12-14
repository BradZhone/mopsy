import Foundation
import Testing
@testable import MopsyCore

@Suite struct PolicyTests {
    let idle = scan(inputs(devServerTree(), sockets: listening3000))

    func settings(_ mode: RuleMode, shadow: Bool = false) -> Settings {
        var s = Settings()
        s.ruleModes[RuleID.devServer] = mode
        s.shadowMode = shadow
        return s
    }

    @Test func autoCleansOnlyAfterTwoScansInARow() {
        var state = PolicyState()
        let s = settings(.auto)
        do { let d_ = decide(idle, settings: s, state: &state, now: t0); #expect(d_.autoClean.isEmpty) }
        do { let d_ = decide(idle, settings: s, state: &state, now: t0 + 30); #expect(d_.autoClean.count == 1) }
        // Gone for one scan, back again: the count starts over.
        _ = decide([], settings: s, state: &state, now: t0 + 60)
        do { let d_ = decide(idle, settings: s, state: &state, now: t0 + 90); #expect(d_.autoClean.isEmpty) }
    }

    @Test func shadowModeRecordsOnceAndStillNotifies() {
        var state = PolicyState()
        let s = settings(.auto, shadow: true)
        _ = decide(idle, settings: s, state: &state, now: t0)
        let d = decide(idle, settings: s, state: &state, now: t0 + 30)
        #expect(d.autoClean.isEmpty)
        #expect(d.shadow.count == 1)
        #expect(d.notify.count == 1)
        let again = decide(idle, settings: s, state: &state, now: t0 + 60)
        #expect(again.shadow.isEmpty && again.notify.isEmpty)
    }

    @Test func throttlePauseAndGraceFallBackToNotify() {
        var s = settings(.auto)
        s.maxAutoCleansPerRulePerHour = 1
        var state = PolicyState()
        state.noteAutoClean(rule: RuleID.devServer, at: t0)
        _ = decide(idle, settings: s, state: &state, now: t0 + 10)
        var d = decide(idle, settings: s, state: &state, now: t0 + 40)
        #expect(d.autoClean.isEmpty && d.notify.count == 1)

        state = PolicyState()
        state.noteAutoClean(rule: RuleID.devServer, at: t0)
        _ = decide(idle, settings: s, state: &state, now: t0 + 3601)
        do { let d_ = decide(idle, settings: s, state: &state, now: t0 + 3631); #expect(d_.autoClean.count == 1) }

        state = PolicyState()
        state.pausedUntil = t0 + 600
        _ = decide(idle, settings: settings(.auto), state: &state, now: t0)
        d = decide(idle, settings: settings(.auto), state: &state, now: t0 + 30)
        #expect(d.autoClean.isEmpty && d.notify.count == 1)
        #expect(d.status[idle[0].id] == .held("自动清理已暂停"))
    }

    @Test func graceDelaysQuietlyThenCleans() {
        var state = PolicyState()
        state.graceUntil = t0 + 600
        _ = decide(idle, settings: settings(.auto), state: &state, now: t0)
        let during = decide(idle, settings: settings(.auto), state: &state, now: t0 + 30)
        #expect(during.autoClean.isEmpty && during.notify.isEmpty)
        #expect(during.status[idle[0].id] == .due(t0 + 600))
        #expect(decide(idle, settings: settings(.auto), state: &state, now: t0 + 601).autoClean.count == 1)
    }

    @Test func holdNeedsAnUnbrokenIdleStretch() {
        var held = idle
        held[0].autoHold = 1800
        var busy = held
        busy[0].blockers = ["还有 1 个外部连接"]
        var state = PolicyState()
        let s = settings(.auto)
        let first = decide(held, settings: s, state: &state, now: t0)
        #expect(first.autoClean.isEmpty && first.notify.isEmpty)
        #expect(first.status[held[0].id] == .due(t0 + 1800))
        #expect(decide(held, settings: s, state: &state, now: t0 + 1200).autoClean.isEmpty)
        // Used again: the clock starts over.
        _ = decide(busy, settings: s, state: &state, now: t0 + 1230)
        #expect(decide(held, settings: s, state: &state, now: t0 + 1800).autoClean.isEmpty)
        #expect(decide(held, settings: s, state: &state, now: t0 + 3599).autoClean.isEmpty)
        #expect(decide(held, settings: s, state: &state, now: t0 + 3600).autoClean.count == 1)
    }

    @Test func autoRuleExplainsWhyItStillAsks() {
        var weak = idle
        weak[0].confidence = .medium
        weak[0].needsConfirmReason = "它还连着本机的 node :5432"
        var state = PolicyState()
        _ = decide(weak, settings: settings(.auto), state: &state, now: t0)
        let d = decide(weak, settings: settings(.auto), state: &state, now: t0 + 30)
        #expect(d.autoClean.isEmpty && d.notify.count == 1)
        #expect(d.status[weak[0].id] == .needsConfirm("它还连着本机的 node :5432"))
    }

    @Test func askNotifiesOnceListAndOffStayQuiet() {
        var state = PolicyState()
        _ = decide(idle, settings: settings(.ask), state: &state, now: t0)
        let first = decide(idle, settings: settings(.ask), state: &state, now: t0 + 30)
        #expect(first.notify.count == 1)
        let second = decide(idle, settings: settings(.ask), state: &state, now: t0 + 60)
        #expect(second.notify.isEmpty)

        for mode in [RuleMode.list, .off] {
            var st = PolicyState()
            _ = decide(idle, settings: settings(mode), state: &st, now: t0)
            let d = decide(idle, settings: settings(mode), state: &st, now: t0 + 30)
            #expect(d.notify.isEmpty && d.autoClean.isEmpty)
        }
        #expect(visibleFindings(idle, settings: settings(.off)).isEmpty)
    }

    @Test func ignoredIdentitiesAreHidden() {
        var s = settings(.auto)
        s.ignoredIdentities = [idle[0].root.identity.key]
        var state = PolicyState()
        _ = decide(idle, settings: s, state: &state, now: t0)
        do { let d_ = decide(idle, settings: s, state: &state, now: t0 + 30); #expect(d_.autoClean.isEmpty) }
        #expect(visibleFindings(idle, settings: s).isEmpty)
    }

    @Test func blockedFindingsNeverAct() {
        var sockets = listening3000
        sockets[101]!.established = [TCPEndpoint(localPort: 3000, remotePort: 41000)]
        let busy = scan(inputs(devServerTree(), sockets: sockets))
        var state = PolicyState()
        _ = decide(busy, settings: settings(.auto), state: &state, now: t0)
        let d = decide(busy, settings: settings(.auto), state: &state, now: t0 + 30)
        #expect(d.autoClean.isEmpty && d.notify.isEmpty && d.shadow.isEmpty)
    }
}

@Suite struct MemoryRiskTests {
    func stats(_ p: PressureLevel, swapUsed: UInt64) -> SystemStats {
        SystemStats(totalMemory: 16 << 30, appMemory: 9 << 30, wired: 3 << 30, compressed: 4 << 30,
                    swapUsed: swapUsed, swapTotal: 8 << 30, pressure: p, loadAverage: (1, 1, 1))
    }

    @Test func levelsFollowSwapAndPressure() {
        #expect(MemoryRisk.assess(stats(.normal, swapUsed: 1 << 30), uptime: 86400).level == .none)
        #expect(MemoryRisk.assess(stats(.warning, swapUsed: 5 << 30), uptime: 86400).level == .high)
        #expect(MemoryRisk.assess(stats(.normal, swapUsed: 7_500 << 20), uptime: 86400).level == .critical)
        #expect(MemoryRisk.assess(stats(.critical, swapUsed: 0), uptime: 86400).level == .critical)
    }

    @Test func suggestsARestartOnlyAfterDaysWithSwapPiledUp() {
        #expect(MemoryRisk.assess(stats(.warning, swapUsed: 6 << 30), uptime: 51 * 86400).restartHint?.contains("51 天") == true)
        #expect(MemoryRisk.assess(stats(.warning, swapUsed: 6 << 30), uptime: 2 * 86400).restartHint == nil)
        #expect(MemoryRisk.assess(stats(.normal, swapUsed: 1 << 30), uptime: 51 * 86400).restartHint == nil)
    }

    /// macOS's `top` output and system folders.
    @Test(.enabled(if: TestHost.isMacOS)) func topOutputKeepsOtherUsersAppsOnly() {
        let text = """
        Processes: 600 total
        PID    UID       MEM
        57142  501       2280M+
        261    0         1550M
        164    88        698M
        4345   501       695M
        777    0         12M
        """
        let paths: [pid_t: String] = [261: "/Applications/ToDesk_Client_Slave.app/Contents/MacOS/ToDesk_Host_Service",
                                      164: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
                                      777: "/Library/Tiny/tiny"]
        let got = parseTopOtherUsers(text, me: 501, minBytes: 300 << 20, limit: 4) { paths[$0] }
        #expect(got.map(\.name) == ["ToDesk_Client_Slave（系统服务）"])
        #expect(got.first?.bytes == 1550 << 20 && got.first?.otherUser == true)
        #expect(parseTopSize("2280M+") == 2280 << 20 && parseTopSize("1G-") == 1 << 30 && parseTopSize("820K") == 820 * 1024)
    }
}

@Suite struct PressureWatchTests {
    func stats(_ p: PressureLevel, swapUsed: UInt64 = 0) -> SystemStats {
        SystemStats(totalMemory: 16 << 30, appMemory: 4 << 30, wired: 2 << 30, compressed: 2 << 30,
                    swapUsed: swapUsed, swapTotal: 10 << 30, pressure: p, loadAverage: (1, 1, 1))
    }

    @Test func alertsAfterSustainedPressureThenCoolsDown() {
        var w = PressureWatch()
        let s = Settings()
        let steps: [(PressureLevel, TimeInterval)] = [(.warning, 0), (.warning, 30), (.warning, 61), (.warning, 120),
                                                       (.normal, 130), (.critical, 1800), (.critical, 1921)]
        let fired = steps.map { w.update(stats($0.0), settings: s, now: t0 + $0.1) }
        #expect(fired == [false, false, true, false, false, false, true])
    }

    @Test func lowSwapAloneCounts() {
        var w = PressureWatch()
        _ = w.update(stats(.normal, swapUsed: 95 << 28), settings: Settings(), now: t0)
        let fired = w.update(stats(.normal, swapUsed: 95 << 28), settings: Settings(), now: t0 + 61)
        #expect(fired)
    }
}

@Suite struct SettingsTests {
    @Test func missingAndUnknownKeysFallBackToDefaults() throws {
        let json = #"{"shadowMode": false, "ruleModes": {"orphan-mcp": "auto", "orphan-cli": "bogus"}, "someFutureKey": 1}"#
        let s = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
        #expect(s.shadowMode == false)
        #expect(s.mode(RuleID.mcp) == .auto)
        #expect(s.mode(RuleID.cli) == .list)
        #expect(s.scanIntervalSeconds == 30)
    }

    @Test func roundTripsThroughAFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("psv-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var s = Settings()
        s.ruleModes[RuleID.devServer] = .auto
        s.protectPatterns.append("my-server")
        try s.save(to: url)
        #expect(Settings.load(from: url) == s)
        #expect(Settings.load(from: url.appendingPathExtension("missing")) == Settings())
    }

    @Test func badPatternsAreSkippedNotFatal() {
        var s = Settings()
        s.protectPatterns = ["(unclosed", "ok"]
        #expect(s.compiledProtectPatterns.count == 1)
        #expect(!Settings.isValidPattern("(unclosed"))
    }

    @Test func protectPatternForACommandMatchesItsReruns() throws {
        let p = proc(1, argv: ["node", "/srv/app/dist/server.js", "--port", "3000"])
        let pattern = Settings.protectPattern(for: p)
        let rx = try #require(Pattern(pattern))
        #expect(rx.matches("/usr/local/bin/node /srv/app/dist/server.js --port 4000"))
        #expect(!rx.matches("node other.js"))
    }
}

@Suite struct JournalTests {
    @Test func appendsNewestFirstOwnerOnly() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("psv-\(UUID())/journal.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let j = Journal(url: url)
        let f = scan(inputs(devServerTree(), sockets: listening3000))[0]
        j.append(JournalEntry(kind: .wouldClean, finding: f, time: t0))
        j.append(JournalEntry(kind: .cleaned, finding: f, report: ReapReport(exitedOnTerm: [100, 101]), time: t0 + 10))
        let entries = j.recent()
        #expect(entries.map(\.kind) == [.cleaned, .wouldClean])
        #expect(entries[0].report?.exitedOnTerm == [100, 101])
        #expect(entries[0].ports == [3000])
        #expect(entries[0].canRestart && !entries[1].canRestart)
        #if !os(Windows)
        // Windows has no mode bits; the file is the user's through the profile folder's ACL.
        let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(perms == 0o600)
        #endif
    }

    @Test func rotatesWhenLarge() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("psv-\(UUID())/journal.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let j = Journal(url: url, maxBytes: 2000)
        let f = scan(inputs(devServerTree(), sockets: listening3000))[0]
        for _ in 0..<10 { j.append(JournalEntry(kind: .wouldClean, finding: f)) }
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("1").path))
        #expect(j.recent().count < 10)
    }
}
