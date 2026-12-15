import Foundation
import Testing
@testable import MopsyCore

/// These spawn real processes as children of the test runner and signal only those. They need /bin/bash, so
/// Windows runs its own versions in WindowsTests.
@Suite(.serialized, .enabled(if: TestHost.hasPOSIXShell)) struct ReaperTests {
    func spawn(_ script: String) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", script]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        return p
    }

    func waitForChildren(of pid: pid_t, count: Int) {
        for _ in 0..<50 where ProcTable.snapshot(.minimal).tree(pid).count < count + 1 { usleep(50_000) }
    }

    @Test func killsATreeThatIgnoresTerm() throws {
        let p = try spawn("trap '' TERM; sleep 60 & sleep 60 & wait")
        waitForChildren(of: p.processIdentifier, count: 2)
        let tree = ProcTable.snapshot(.minimal).tree(p.processIdentifier)
        let id = ProcIdentity(pid: p.processIdentifier, startTime: try #require(startTime(of: p.processIdentifier)))
        let r = reap(id, grace: 0.5)
        p.waitUntilExit()
        #expect(r.refused == nil)
        #expect(r.survivors.isEmpty)
        #expect(Set(r.killed).isSuperset(of: Set(tree)))
        #expect(tree.allSatisfy { kill($0, 0) != 0 || startTime(of: $0) == nil })
    }

    /// macOS only: on Linux, processes started by Foundation's Process inherit the test runner's blocked signals,
    /// so SIGTERM never arrives; the CI smoke test checks reaping there with a shell-started process instead.
    @Test(.enabled(if: TestHost.isMacOS)) func politeProcessesExitOnTerm() throws {
        let p = try spawn("sleep 60 & wait")
        waitForChildren(of: p.processIdentifier, count: 1)
        let id = ProcIdentity(pid: p.processIdentifier, startTime: try #require(startTime(of: p.processIdentifier)))
        let r = reap(id, grace: 3)
        p.waitUntilExit()
        #expect(r.survivors.isEmpty)
        #expect(r.exitedOnTerm.contains(p.processIdentifier))
    }

    /// macOS only: on Linux, processes started by Foundation's Process inherit the test runner's blocked signals,
    /// so SIGTERM never arrives; the CI smoke test checks reaping there with a shell-started process instead.
    @Test(.enabled(if: TestHost.isMacOS)) func sparedSubtreesSurvive() throws {
        // bash → (sleep 60 that gets killed, a sub-bash with its own sleep that must survive)
        let p = try spawn("sleep 60 & bash -c 'sleep 60 & wait' & wait")
        waitForChildren(of: p.processIdentifier, count: 3)
        let table = ProcTable.snapshot(.full)
        let kids = table.children[p.processIdentifier]?.compactMap { table.procs[$0] } ?? []
        let sub = try #require(kids.first { $0.comm.hasSuffix("bash") })
        let subTree = table.tree(sub.pid)
        #expect(subTree.count == 2, "kids: \(kids.map { "\($0.pid) \($0.comm)" })")
        let r = reap(ProcIdentity(pid: p.processIdentifier, startTime: try #require(startTime(of: p.processIdentifier))),
                     sparing: [sub.identity], grace: 2)
        p.waitUntilExit()
        #expect(r.survivors.isEmpty)
        #expect(!r.killed.contains(sub.pid) && !r.exitedOnTerm.contains(sub.pid), "report: \(r)")
        #expect(subTree.allSatisfy { startTime(of: $0) != nil }, "alive: \(subTree.map { startTime(of: $0) != nil })")
        for pid in subTree.reversed() { kill(pid, SIGKILL) }
    }

    @Test func refusesAStaleIdentity() throws {
        let p = try spawn("sleep 30")
        defer { p.terminate(); p.waitUntilExit() }
        let real = try #require(startTime(of: p.processIdentifier))
        let r = reap(ProcIdentity(pid: p.processIdentifier, startTime: real.addingTimeInterval(-5)))
        #expect(r.refused != nil)
        #expect(startTime(of: p.processIdentifier) != nil)
    }

    @Test func catchesChildrenForkedDuringTheGracePeriod() throws {
        let p = try spawn("trap '' TERM; while true; do sleep 37 & sleep 0.05; done")
        waitForChildren(of: p.processIdentifier, count: 3)
        let id = ProcIdentity(pid: p.processIdentifier, startTime: try #require(startTime(of: p.processIdentifier)))
        let r = reap(id, grace: 1)
        p.waitUntilExit()
        usleep(200_000)
        #expect(r.survivors.isEmpty)
        #expect(r.lateMembers > 0)
        // `sleep 37` is this test's alone: other suites running alongside start (and end) their own `sleep 30`s.
        let leftovers = ProcTable.snapshot(.full).procs.values.filter { $0.ppid == 1 && $0.argv == ["sleep", "37"] && $0.age < 10 }
        #expect(leftovers.isEmpty)
    }
}

enum TestHost {
    #if os(macOS)
    static let isMacOS = true
    #else
    static let isMacOS = false
    #endif
    #if os(Windows)
    static let hasPOSIXShell = false
    #else
    static let hasPOSIXShell = true
    #endif
}
