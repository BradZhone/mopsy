import Foundation
import Testing
@testable import MopsyCore

@Suite(.serialized) struct HeavyJobTests {
    /// tmux (10) → pane script `zsh index.sh` (11) → `/usr/bin/time` (12) → node (13, 4G).
    /// tmux (10) → interactive pane `-zsh` (20) → `node server.js` (21, 700M).
    /// The ZCode app (30) → renderer (31, 5G): an app, shown elsewhere.
    func machine(cpu: UInt64 = 0) -> [Proc] {
        [proc(10, path: "/opt/homebrew/bin/tmux", argv: ["tmux", "new-session", "-d"], footprint: 5 << 20),
         proc(11, ppid: 10, path: "/bin/zsh", argv: ["zsh", "/Users/me/corpus/index.sh"], cwd: "/Users/me/corpus", footprint: 2 << 20),
         proc(12, ppid: 11, path: "/usr/bin/time", argv: ["/usr/bin/time", "-l", "codegraph"], footprint: 1 << 20),
         proc(13, ppid: 12, argv: ["node", "codegraph", "init"], footprint: 4 << 30, cpu: cpu),
         proc(20, ppid: 10, path: "/bin/zsh", argv: ["-zsh"], footprint: 3 << 20, comm: "-zsh"),
         proc(21, ppid: 20, argv: ["node", "server.js"], footprint: 700 << 20),
         proc(22, ppid: 20, argv: ["node", "tiny.js"], footprint: 50 << 20),
         proc(30, path: "/Applications/ZCode.app/Contents/MacOS/ZCode"),
         proc(31, ppid: 30, path: "/Applications/ZCode.app/Contents/Frameworks/R.app/Contents/MacOS/R", footprint: 5 << 30)]
    }

    @Test func groupsAPaneScriptWithEverythingItRuns() throws {
        let now = machine(cpu: 2_000_000_000)
        let before = ProcTable(procs: machine(), takenAt: t0)
        let after = ProcTable(procs: now, takenAt: t0 + 2)
        let jobs = heavyJobs(after, before: before, uid: me, panes: [11: "cg-index", 20: "gitwork"])
        #expect(jobs.map(\.root.pid) == [11, 21])
        let index = jobs[0]
        #expect(index.session == "cg-index")
        #expect(Set(index.members.map(\.pid)) == [11, 12, 13])
        #expect(abs((index.cpu ?? 0) - 100) < 0.1)
        #expect(heavyJobs(after, before: nil, uid: me).allSatisfy { $0.cpu == nil })
        // A command typed into an interactive pane is its own task, and inherits the pane's session.
        #expect(jobs[1].session == "gitwork" && jobs[1].members.map(\.pid) == [21])
    }

    @Test func namedAfterTheScriptAndProtectedServicesLeftOut() {
        #expect(jobName(proc(1, path: "/bin/zsh", argv: ["zsh", "/Users/me/corpus/index-cg.sh"])) == "index-cg.sh")
        #expect(jobName(proc(1, path: "/bin/bash", argv: ["bash", "-c", "make all"])) == "make")
        let agentShell = proc(50, path: "/bin/zsh", argv: ["/bin/zsh", "-c", ". '/x/snapshot.sh' && pnpm test"],
                              env: ["ZCODE_PROCESS_LABEL": "local-1"])
        let vitest = proc(51, ppid: 50, argv: ["node", "/x/node_modules/.bin/vitest", "run"], footprint: 600 << 20)
        #expect(heavyJobs(ProcTable(procs: [agentShell, vitest], takenAt: t0), before: nil, uid: me).first?.name == "ZCode 命令：vitest run")
        let db = [proc(40, path: "/bin/sh", argv: ["/bin/sh", "/opt/homebrew/opt/mysql/bin/mysqld_safe"]),
                  proc(41, ppid: 40, path: "/opt/homebrew/opt/mysql/bin/mysqld", argv: ["mysqld"], footprint: 1 << 30)]
        let protect = Settings().compiledProtectPatterns
        #expect(heavyJobs(ProcTable(procs: db, takenAt: t0), before: nil, uid: me).count == 1)
        #expect(heavyJobs(ProcTable(procs: db, takenAt: t0), before: nil, uid: me, protect: protect).isEmpty)
    }

    @Test func interactiveShellsAreNotTasks() {
        #expect(isInteractiveShell(proc(1, path: "/bin/zsh", argv: ["-zsh"], comm: "-zsh")))
        #expect(isInteractiveShell(proc(1, path: "/bin/zsh", argv: ["zsh"])))
        #expect(!isInteractiveShell(proc(1, path: "/bin/zsh", argv: ["zsh", "build.sh"])))
        #expect(!isInteractiveShell(proc(1, path: "/bin/bash", argv: ["bash", "-c", "sleep 1"])))
    }

    @Test func pagingRateIsSmoothedBytesPerSecond() {
        func stats(_ ins: UInt64, _ outs: UInt64) -> SystemStats {
            var s = SystemStats(totalMemory: 16 << 30, appMemory: 0, wired: 0, compressed: 0, swapUsed: 0, swapTotal: 0,
                                pressure: .normal, loadAverage: (0, 0, 0))
            s.swapIns = ins; s.swapOuts = outs
            return s
        }
        let sampler = PagingSampler()
        #expect(sampler.sample(stats(0, 0), now: t0) == 0)
        let page = Double(pageSize)
        #expect(sampler.sample(stats(500, 500), now: t0 + 2) == 500 * page)
        #expect(sampler.sample(stats(500, 500), now: t0 + 4) == 300 * page)
    }

    @Test func heavyPagingIsCalledOutEvenWithSwapToSpare() {
        let s = SystemStats(totalMemory: 16 << 30, appMemory: 8 << 30, wired: 3 << 30, compressed: 4 << 30,
                            swapUsed: 1 << 30, swapTotal: 8 << 30, pressure: .warning, loadAverage: (1, 1, 1))
        #expect(MemoryRisk.assess(s, uptime: 0).level == .none)
        let risk = MemoryRisk.assess(s, uptime: 0, paging: 190 * 1_048_576)
        #expect(risk.level == .critical && risk.headline.contains("换页"))
        #expect(MemoryRisk.assess(s, uptime: 0, paging: 20 * 1_048_576).level == .high)
    }

    /// Needs /bin/bash and ps; WindowsTests pauses a real process there.
    @Test(.enabled(if: TestHost.hasPOSIXShell)) func pauseStopsTheWholeTreeAndResumeContinuesIt() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", "sleep 30 & wait"]
        try p.run()
        defer { p.terminate(); kill(p.processIdentifier, SIGCONT) }
        for _ in 0..<50 where ProcTable.snapshot(.minimal).tree(p.processIdentifier).count < 2 { usleep(50_000) }
        let table = ProcTable.snapshot(.usage)
        let root = try #require(table.procs[p.processIdentifier])
        let members = table.tree(root.pid).compactMap { table.procs[$0]?.identity }
        let job = HeavyJob(root: root, members: members, bytes: 0, cpu: 0, session: nil)

        func state(_ pid: pid_t) -> String {
            let ps = Process(), out = Pipe()
            ps.executableURL = URL(fileURLWithPath: "/bin/ps")
            ps.arguments = ["-o", "stat=", "-p", String(pid)]
            ps.standardOutput = out
            try? ps.run(); ps.waitUntilExit()
            return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }
        let paused = pauseJob(job)
        #expect(paused.members.count == 2)
        #expect(members.allSatisfy { state($0.pid).hasPrefix("T") })
        #expect(resumeJob(paused) == 2)
        #expect(members.allSatisfy { !state($0.pid).hasPrefix("T") })

        // The shared store: whoever paused it, resumeAll continues it and forgets it.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("psv-paused-\(getpid()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PausedJobStore(url: url)
        store.add(pauseJob(job))
        #expect(PausedJobStore(url: url).all.map(\.id) == [root.identity.key])  // another process sees it
        #expect(members.allSatisfy { state($0.pid).hasPrefix("T") })
        #expect(store.resumeAll() == 2)
        #expect(store.all.isEmpty && !FileManager.default.fileExists(atPath: url.path))
        #expect(members.allSatisfy { !state($0.pid).hasPrefix("T") })
    }

    @Test func storeForgetsTasksThatExited() {
        let store = PausedJobStore(url: nil)
        store.add(PausedJob(root: "999999@1.000000", name: "gone", session: nil, cwd: "/tmp", bytes: 0, at: Date(), members: []))
        #expect(store.all.count == 1)
        store.pruneFinished()
        #expect(store.all.isEmpty)
    }
}
