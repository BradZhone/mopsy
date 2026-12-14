import Foundation
import Testing
@testable import MopsyCore

@Suite(.serialized) struct AppControlTests {
    func spawn(_ script: String) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", script]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        return p
    }

    /// Needs /bin/bash; WindowsTests ends a real process there.
    @Test(.enabled(if: TestHost.hasPOSIXShell)) func forceEndsOnlyCapturedIdentities() throws {
        let p = try spawn("trap '' TERM; sleep 30")
        defer { kill(p.processIdentifier, SIGKILL) }
        for _ in 0..<40 where startTime(of: p.processIdentifier) == nil { usleep(25_000) }
        let id = try #require(ProcIdentity(pid: p.processIdentifier, startTime: try #require(startTime(of: p.processIdentifier))))
        let app = AppUsage(name: "temporary-test", bytes: 1 << 20, processes: 1, ownerGone: false, members: [id])
        let report = terminateAppUsage(app, force: true, grace: 0.5)
        #expect(report.refused == nil)
        #expect(report.exited == [p.processIdentifier])
        #expect(report.survivors.isEmpty)
        p.waitUntilExit()
    }

    @Test func refusesARecycledOrOtherUserIdentity() {
        let wrong = ProcIdentity(pid: 999_999, startTime: Date(timeIntervalSince1970: 1))
        let app = AppUsage(name: "not-me", bytes: 0, processes: 1, ownerGone: false, members: [wrong])
        let report = terminateAppUsage(app, force: true)
        #expect(report.refused != nil)

        let system = AppUsage(name: "系统服务", bytes: 1, processes: 1, ownerGone: false, otherUser: true)
        #expect(terminateAppUsage(system, force: true).refused?.contains("其他用户") == true)
    }
}
