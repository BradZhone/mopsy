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

/// Runs everywhere: the bytes come from another process's memory, so anything may be in them.
@Suite struct WindowsEnvironmentBlockTests {
    func block(_ entries: [String], terminated: Bool = true) -> [UInt16] {
        entries.flatMap { Array($0.utf16) + [0] } + (terminated ? [0] : [])
    }

    @Test func readsNamesAndValuesAndSkipsDriveFolders() {
        let env = parseWindowsEnvironmentBlock(block(["=C:=C:\\work", "=ExitCode=00000000", "Path=C:\\bin;C:\\x", "CLAUDECODE=1",
                                                      "EQ=a=b", "EMPTY=", "名字=值"]))
        #expect(env == ["Path": "C:\\bin;C:\\x", "CLAUDECODE": "1", "EQ": "a=b", "EMPTY": "", "名字": "值"])
    }

    @Test func stopsAtTheEndMarkerOrTheBufferAndKeepsTheFirstOfACaseInsensitiveName() {
        #expect(parseWindowsEnvironmentBlock(block(["A=1"]) + Array("B=2".utf16) + [0, 0]) == ["A": "1"])
        #expect(parseWindowsEnvironmentBlock(block(["A=1", "B=2"], terminated: false).dropLast()) == ["A": "1", "B": "2"])
        #expect(parseWindowsEnvironmentBlock(block(["Path=x", "PATH=y"])) == ["Path": "x"])
        #expect(parseWindowsEnvironmentBlock([UInt16]()).isEmpty)
        #expect(parseWindowsEnvironmentBlock([0, 0]).isEmpty)
    }

    @Test func garbageNeverCrashesAndIsBounded() {
        #expect(parseWindowsEnvironmentBlock([0xD800, 0x41, 0x3D, 0xDFFF, 0]).count == 1)  // lone surrogates, decoded lossily
        #expect(parseWindowsEnvironmentBlock(block(["no-equals-sign", "="])).isEmpty)
        let many = block((0..<10_000).map { "V\($0)=x" })
        #expect(parseWindowsEnvironmentBlock(many, maxEntries: 100).count == 100)
        var random = SystemRandomNumberGenerator()
        for _ in 0..<50 {
            let noise = (0..<Int.random(in: 0..<4096, using: &random)).map { _ in UInt16.random(in: 0...UInt16.max, using: &random) }
            _ = parseWindowsEnvironmentBlock(noise)
        }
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

    /// ping.exe started with an extra variable and its own folder; System32's is 64-bit, SysWOW64's 32-bit.
    @Test(arguments: [#"\System32\PING.EXE"#, #"\SysWOW64\PING.EXE"#])
    func readsTheEnvironmentAndFolderOfOurOwnProcesses(_ exe: String) throws {
        let path = windowsDirectory + exe
        try #require(FileManager.default.fileExists(atPath: path))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-cwd-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-n", "30", "127.0.0.1"]
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["MOPSY_TEST_MARK"] = "value with spaces = and equals"
        env["ClaudeCode"] = "1"
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        defer { p.terminate(); p.waitUntilExit() }
        for _ in 0..<40 where startTime(of: p.processIdentifier) == nil { usleep(25_000) }

        let child = try #require(ProcTable.snapshot(.full).procs[p.processIdentifier])
        #expect(child.environment("MOPSY_TEST_MARK") == "value with spaces = and equals")
        #expect(child.environment("CLAUDECODE") == "1" && child.env["ClaudeCode"] == "1")
        #expect(agentMark(child)?.agent == "claude-code")
        #expect(child.cwd.lowercased().hasSuffix(#"\"# + dir.lastPathComponent.lowercased()), "cwd: \(child.cwd)")
        #expect(projectLabel(child.cwd) == dir.lastPathComponent)
        // Only the usage fields at the lighter detail levels.
        #expect(ProcTable.snapshot(.usage).procs[p.processIdentifier]?.env.isEmpty == true)
    }

    @Test func otherUsersProcessesKeepNoEnvironment() {
        let table = ProcTable.snapshot(.full)
        #expect(table.procs.values.filter { $0.uid != getuid() }.allSatisfy { $0.env.isEmpty && $0.cwd.isEmpty })
        // This process: the variables CI sets, and the package folder swift test runs in.
        let me = table.procs[getpid()]
        #expect(me?.environment("PATH") != nil)
        #expect(me?.cwd.isEmpty == false)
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
        func median(_ detail: ProcTable.Detail) -> Int {
            var times: [TimeInterval] = []
            for _ in 0..<5 {
                let t = Date()
                _ = ProcTable.snapshot(detail)
                times.append(Date().timeIntervalSince(t))
            }
            return Int(times.sorted()[2] * 1000)
        }
        let t = Date()
        let table = ProcTable.snapshot(.full)
        let first = Int(Date().timeIntervalSince(t) * 1000)
        let usage = median(.usage), full = median(.full)
        let mine = table.procs.values.filter { $0.uid == getuid() }
        print("snapshot: usage \(usage) ms, full \(full) ms (first full \(first) ms), medians of 5; \(table.procs.count) processes, "
              + "\(mine.count) the user's, \(mine.filter { !$0.env.isEmpty }.count) with an environment read")
        #expect(full < 5000)
    }

    @Test func pathsLiveUnderAppData() {
        #expect(Paths.supportDir.path.contains("Mopsy"))
        #expect(Paths.logsDir.path.hasSuffix("Logs"))
    }
}
#endif
