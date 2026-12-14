import Foundation
import Testing
@testable import MopsyCore
#if os(Windows)
@testable import MopsyPanel
#endif

/// Runs everywhere: the Windows kernel builds argv from a process's command line with this.
@Suite struct WindowsCommandLineTests {
    @Test func splitsLikeTheCRuntime() {
        #expect(windowsCommandLineArguments(#"node.exe server.js --port 3000"#) == ["node.exe", "server.js", "--port", "3000"])
        #expect(windowsCommandLineArguments(#""C:\Program Files\nodejs\node.exe"  "a b"  c"#)
                == [#"C:\Program Files\nodejs\node.exe"#, "a b", "c"])
        #expect(windowsCommandLineArguments(#"python -c "print(\"hi\")""#) == ["python", "-c", #"print("hi")"#])
        #expect(windowsCommandLineArguments(#"x C:\dir\ "C:\dir with space\\" """#) == ["x", #"C:\dir\"#, #"C:\dir with space\"#, ""])
        #expect(windowsCommandLineArguments("") == [])
    }
}

#if os(Windows)
/// The Windows kernel against the real process table. Child processes are ping.exe, which ships with Windows.
@Suite(.serialized) struct WindowsKernelTests {
    func ping(_ seconds: Int = 30) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: windowsDirectory + #"\System32\PING.EXE"#)
        p.arguments = ["-n", String(seconds), "127.0.0.1"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        for _ in 0..<40 where startTime(of: p.processIdentifier) == nil { usleep(25_000) }
        return p
    }

    @Test func snapshotHasThisProcessWithItsCommandLine() throws {
        let table = ProcTable.snapshot(.full)
        let me = try #require(table.procs[getpid()])
        #expect(me.uid == getuid())
        #expect(me.readable && me.footprint > 0)
        #expect(me.path.contains(#"\"#) && !me.comm.isEmpty)
        #expect(!me.argv.isEmpty)
        #expect(abs(me.startTime.timeIntervalSince(try #require(startTime(of: getpid())))) < 0.001)
        #expect(me.startTime < Date() && me.startTime > Date().addingTimeInterval(-6 * 3600))
        // System processes are never the current user's.
        #expect(table.procs.values.contains { $0.uid == 0 })
        #expect(SystemStats.read().totalMemory > 0 && systemUptime() > 0)
    }

    @Test func childrenStayUnderALiveParent() throws {
        let p = try ping()
        defer { p.terminate(); p.waitUntilExit() }
        let table = ProcTable.snapshot(.minimal)
        #expect(table.procs[p.processIdentifier]?.ppid == getpid())
        #expect(table.tree(getpid()).contains(p.processIdentifier))
    }

    @Test func suspendResumeAndEndThroughTheShim() throws {
        let p = try ping()
        defer { if p.isRunning { p.terminate() }; p.waitUntilExit() }
        let id = ProcIdentity(pid: p.processIdentifier, startTime: try #require(startTime(of: p.processIdentifier)))
        let table = ProcTable.snapshot(.usage)
        let root = try #require(table.procs[id.pid])
        let job = HeavyJob(root: root, members: table.tree(root.pid).compactMap { table.procs[$0]?.identity }, bytes: 0, cpu: 0, session: nil)
        // NtSuspendProcess and NtResumeProcess were found and accepted the handle.
        #expect(kill(id.pid, SIGSTOP) == 0 && kill(id.pid, SIGCONT) == 0)
        let paused = pauseJob(job)
        #expect(paused.members.contains(id.key))
        #expect(resumeJob(paused) == paused.members.count)
        #expect(kill(id.pid, 0) == 0)

        // A stale identity is refused and nothing is touched.
        #expect(reap(ProcIdentity(pid: id.pid, startTime: id.startTime.addingTimeInterval(-5))).refused != nil)
        #expect(isAlive(id))

        let r = reap(id, grace: 1)
        #expect(r.refused == nil && r.survivors.isEmpty)
        p.waitUntilExit()
        #expect(!isAlive(id))
        #expect(kill(id.pid, 0) != 0)
    }

    @Test func socketsAreFoundByOwningPid() throws {
        let server = try HTTPServer()
        let mine = SocketMap.scan([getpid()]).byPid[getpid()]
        #expect(mine?.listening.contains { $0.port == Int(server.port) && !$0.wildcard } == true)
    }

    @Test func tasksStopAtShellsAndTheOSIsNeverALeftover() {
        let explorer = proc(10, path: windowsDirectory + #"\explorer.exe"#, footprint: 50 << 20)
        let shell = proc(11, ppid: 10, path: #"C:\Program Files\PowerShell\7\pwsh.exe"#, argv: ["pwsh"], footprint: 80 << 20)
        let vite = proc(12, ppid: 11, path: #"C:\Program Files\nodejs\node.exe"#, argv: ["node", "node_modules/vite/bin/vite.js"], footprint: 1 << 30)
        #expect(heavyJobs(ProcTable(procs: [explorer, shell, vite]), before: nil, uid: me).map(\.root.pid) == [12])
        // Explorer outlived its parent (they always do), with a dev server somewhere below: not a leftover.
        #expect(scan(inputs([explorer, proc(13, ppid: 10, path: vite.path, argv: vite.argv)])).isEmpty)
        // The same dev server whose own parent exited is.
        let orphan = proc(14, path: vite.path, argv: vite.argv)
        #expect(scan(inputs([orphan])).map(\.rule) == [RuleID.devServer])
    }

    /// Logged so a slower kernel shows up in CI: the panel takes two of these per scan.
    @Test func fullSnapshotTiming() {
        var times: [TimeInterval] = []
        for _ in 0..<5 {
            let t = Date()
            _ = ProcTable.snapshot(.full)
            times.append(Date().timeIntervalSince(t))
        }
        let median = times.sorted()[2] * 1000
        print("full snapshot: \(Int(median)) ms (median of 5), \(ProcTable.snapshot(.minimal).procs.count) processes")
        #expect(median < 5000)
    }

    @Test func pathsLiveUnderAppData() {
        #expect(Paths.supportDir.path.contains("Mopsy"))
        #expect(Paths.logsDir.path.hasSuffix("Logs"))
    }
}
#endif
