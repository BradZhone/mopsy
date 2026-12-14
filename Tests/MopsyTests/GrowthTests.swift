import Foundation
import Testing
@testable import MopsyCore

@Suite struct GrowthTests {
    func table(_ bytes: UInt64, pid: pid_t = 100) -> ProcTable {
        ProcTable(procs: [proc(pid, path: "/Applications/Z.app/Contents/Frameworks/R.app/Contents/MacOS/R", footprint: bytes)])
    }

    @Test func alertsOnceThenAgainOnlyAfterGrowingAnotherThreshold() {
        let g = GrowthTracker()
        let s = Settings()
        let mb: UInt64 = 1 << 20
        var news: [Int] = []
        for (i, size) in [1000, 1200, 1400, 1600, 1700, 1800, 2200].enumerated() {
            let r = g.update(table(UInt64(size) * mb), uid: me, settings: s, now: t0 + Double(i) * 60)
            news.append(r.new.count)
        }
        // +600M after 3 min alerts; it then has to pass the alerted size plus 500M (2100M) before alerting again.
        #expect(news == [0, 0, 0, 1, 0, 0, 1])
        let last = g.update(table(2200 * mb), uid: me, settings: s, now: t0 + 420)
        #expect(last.all.first?.app == "Z")
    }

    @Test func oldSamplesLeaveTheWindowAndExitedProcessesAreForgotten() {
        let g = GrowthTracker()
        let s = Settings()
        let mb: UInt64 = 1 << 20
        _ = g.update(table(1000 * mb), uid: me, settings: s, now: t0)
        // 11 minutes later the 1000M sample is outside the 10-minute window, so +600M is not measured against it.
        _ = g.update(table(1500 * mb), uid: me, settings: s, now: t0 + 300)
        #expect(g.update(table(1600 * mb), uid: me, settings: s, now: t0 + 660).all.isEmpty)
        _ = g.update(ProcTable(procs: []), uid: me, settings: s, now: t0 + 700)
        #expect(g.update(table(9000 * mb), uid: me, settings: s, now: t0 + 720).all.isEmpty)
    }

    @Test func turnedOffMeansSilent() {
        var s = Settings()
        s.growthAlert = false
        let g = GrowthTracker()
        _ = g.update(table(100 << 20), uid: me, settings: s, now: t0)
        #expect(g.update(table(5 << 30), uid: me, settings: s, now: t0 + 120).all.isEmpty)
    }
}
