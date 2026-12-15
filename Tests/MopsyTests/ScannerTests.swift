import Foundation
import Testing
@testable import MopsyCore

@Suite struct ScannerTests {
    @Test func idleOrphanDevServerCanBeAutoCleaned() throws {
        let f = try #require(scan(inputs(devServerTree(), sockets: listening3000)).first)
        #expect(f.rule == RuleID.devServer)
        #expect(f.verdict == .autoClean)
        #expect(Set(f.tree) == [100, 101])
        #expect(f.targets == [f.root.identity])
        #expect(f.reclaimBytes == 950 << 20)
        #expect(f.reasons.contains { $0.contains("局域网") })
    }

    @Test func externalClientBlocksCleanup() throws {
        var sockets = listening3000
        sockets[101]!.established = [TCPEndpoint(localPort: 3000, remotePort: 55555)]
        sockets[900] = SocketInfo(established: [TCPEndpoint(localPort: 55555, remotePort: 3000)])
        let browser = proc(900, ppid: 50, path: "/Applications/Chrome.app/Contents/MacOS/Chrome", comm: "Chrome")
        let f = try #require(scan(inputs(devServerTree() + [browser], sockets: sockets)).first { $0.rule == RuleID.devServer })
        #expect(f.verdict == .observe)
        #expect(f.blockers.contains { $0.contains("外部连接") && $0.contains("Chrome") })
    }

    @Test func connectionsInsideTheTreeAreNotClients() throws {
        var sockets = listening3000
        sockets[101]!.established = [TCPEndpoint(localPort: 3000, remotePort: 55555)]
        sockets[100] = SocketInfo(established: [TCPEndpoint(localPort: 55555, remotePort: 3000)])
        let f = try #require(scan(inputs(devServerTree(), sockets: sockets)).first)
        #expect(f.blockers.isEmpty)
    }

    @Test func unseenPeerCountsAsExternal() throws {
        var sockets = listening3000
        sockets[101]!.established = [TCPEndpoint(localPort: 3000, remotePort: 41000)]
        #expect(try #require(scan(inputs(devServerTree(), sockets: sockets)).first).verdict == .observe)
    }

    @Test func connectingOutToALocalProcessLowersConfidence() throws {
        var sockets = listening3000
        sockets[100] = SocketInfo(established: [TCPEndpoint(localPort: 51000, remotePort: 9223)])
        sockets[900] = SocketInfo(listening: [ListenSocket(port: 9223, wildcard: false)],
                                  established: [TCPEndpoint(localPort: 9223, remotePort: 51000)])
        let electron = proc(900, ppid: 50, path: "/Users/me/app/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron", comm: "Electron")
        let f = try #require(scan(inputs(devServerTree() + [electron], sockets: sockets)).first { $0.rule == RuleID.devServer })
        #expect(f.verdict == .ask)
        #expect(f.reasons.contains { $0.contains("Electron :9223") })
        // Connections to ports nobody local listens on (the internet, other users) do not count.
        var remote = listening3000
        remote[100] = SocketInfo(established: [TCPEndpoint(localPort: 51000, remotePort: 443)])
        #expect(scan(inputs(devServerTree(), sockets: remote)).first?.verdict == .autoClean)
        // A dev server talking to its database (here through OrbStack's port forward) is not being "driven".
        var db = listening3000
        db[100] = SocketInfo(established: [TCPEndpoint(localPort: 51000, remotePort: 54322)])
        db[950] = SocketInfo(listening: [ListenSocket(port: 54322, wildcard: false)],
                             established: [TCPEndpoint(localPort: 54322, remotePort: 51000)])
        let orb = proc(950, path: "/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/OrbStack Helper", comm: "OrbStack Helper")
        #expect(scan(inputs(devServerTree() + [orb], sockets: db)).first { $0.rule == RuleID.devServer }?.verdict == .autoClean)
    }

    @Test func busyCPUFreshLogAndYoungAgeEachBlock() {
        var busy = devServerTree()
        busy[1].cpuNanos = 500_000_000
        #expect(scan(inputs(busy)).first?.blockers.first?.contains("CPU") == true)

        let now = t0.addingTimeInterval(3 * 3600)
        let logged = inputs(devServerTree(stdout: "/tmp/dev.log"), mtimes: ["/tmp/dev.log": now.addingTimeInterval(-60)], now: now)
        #expect(scan(logged).first?.blockers.first?.contains("日志") == true)
        let quiet = inputs(devServerTree(stdout: "/tmp/dev.log"), mtimes: ["/tmp/dev.log": now.addingTimeInterval(-7200)], now: now)
        #expect(scan(quiet).first?.verdict == .autoClean)

        #expect(scan(inputs(devServerTree(), now: t0.addingTimeInterval(60))).first?.blockers.first?.contains("刚启动") == true)
    }

    @Test func liveAgentSessionWaitsLongerInsteadOfAsking() throws {
        let host = proc(50, ppid: 40, path: "/Applications/ZCode.app/Contents/MacOS/zcode-cli", argv: ["zcode-host-local-1"])
        let live = try #require(scan(inputs(devServerTree(rootEnv: ["ZCODE_PROCESS_LABEL": "local-1"]) + [host])).first { $0.rule == RuleID.devServer })
        #expect(live.verdict == .autoClean)
        #expect(live.autoHold == Settings().liveSessionIdleMinutes * 60)
        let dead = try #require(scan(inputs(devServerTree(rootEnv: ["ZCODE_PROCESS_LABEL": "local-9"]) + [host])).first { $0.rule == RuleID.devServer })
        #expect(dead.verdict == .autoClean && dead.autoHold == 0)
        #expect(dead.reasons.contains { $0.contains("local-9") && $0.contains("不在") })
    }

    @Test func agentTaskServingAPortNobodyUsesIsAutoCleanable() throws {
        let env = ["ZCODE_PROCESS_LABEL": "local-9"]
        let server = proc(100, argv: ["node", "packages/server/src/app/graph-server-main.ts"], env: env)
        let found = try #require(scan(inputs([server], sockets: [100: SocketInfo(listening: [ListenSocket(port: 4185, wildcard: false)])])).first)
        #expect(found.rule == RuleID.agentTask && found.verdict == .autoClean)
        let batch = try #require(scan(inputs([proc(100, argv: ["node", "eval/run.ts"], env: env)])).first)
        #expect(batch.verdict == .ask)
        #expect(batch.needsConfirmReason?.contains("长任务") == true)
    }

    @Test func oldCopyOfARestartedCommandIsAutoCleanableEvenWhileWatching() throws {
        let watch = ["node", "./scripts/build-electron-main.mjs", "--watch"]
        let old = proc(100, start: t0, argv: watch, cwd: "/Users/me/app/desktop", cpu: 60_000_000)
        let dev = proc(200, start: t0 + 9000, argv: ["node", "./scripts/dev-electron.mjs"])
        let fresh = proc(201, ppid: 200, start: t0 + 9001, argv: watch, cwd: "/Users/me/app/desktop")
        let found = try #require(scan(inputs([old, dev, fresh])).first { $0.root.pid == 100 })
        #expect(found.rule == RuleID.cli && found.verdict == .autoClean && found.blockers.isEmpty)
        #expect(found.reasons.contains { $0.contains("重新启动过一份") })
        // Same command in another folder is not a restart of this one.
        let elsewhere = proc(201, ppid: 200, start: t0 + 9001, argv: watch, cwd: "/Users/me/other")
        #expect(scan(inputs([old, dev, elsewhere])).first { $0.root.pid == 100 }?.verdict == .observe)
    }

    @Test func aTmuxServerIsNeverALeftover() {
        let tmux = proc(100, path: "/opt/homebrew/bin/tmux", argv: ["/opt/homebrew/bin/tmux", "new-session", "-d", "-s", "work"])
        let pane = proc(101, ppid: 100, path: "/bin/zsh", argv: ["-zsh"], comm: "-zsh")
        let mcp = proc(102, ppid: 101, argv: ["node", "codegraph.js", "serve", "--mcp"])
        #expect(scan(inputs([tmux, pane, mcp])).isEmpty)
    }

    @Test func protectedTreesAreSkipped() {
        let db = proc(100, argv: ["/opt/homebrew/opt/postgresql/bin/postgres", "-D", "/data"])
        #expect(scan(inputs([db])).isEmpty)

        let devWithDB = [proc(100, argv: ["node", "/opt/homebrew/bin/pnpm", "dev"]),
                         proc(101, ppid: 100, path: "/opt/homebrew/bin/postgres", argv: ["postgres", "-D", "/d"])]
        #expect(scan(inputs(devWithDB)).isEmpty)

        let relay = proc(100, argv: ["node", "/Users/me/.local/share/relay/service.mjs"])
        #expect(scan(inputs([relay], launchd: ["/Users/me/.local/share/relay/service.mjs"])).isEmpty)
    }

    @Test func homebrewPythonIsNotMistakenForAnApp() throws {
        let py = "/opt/homebrew/Cellar/python@3.12/3.12.12/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python"
        let server = proc(100, path: py, argv: [py, "-m", "http.server", "8765"])
        #expect(try #require(scan(inputs([server])).first).rule == RuleID.staticServer)
        #expect(scan(inputs([server], apps: [100])).isEmpty)
    }

    @Test func appHelperLeftBehindByARestart() throws {
        let helperPath = "/Applications/Z.app/Contents/Frameworks/Z Helper.app/Contents/MacOS/Z Helper"
        let helper = proc(200, path: helperPath, argv: ["zcode-host-local-7"])
        let mcp = proc(201, ppid: 200, argv: ["npm", "exec", "tavily-mcp@0.2.22"])
        let newMain = proc(300, start: t0.addingTimeInterval(3600), path: "/Applications/Z.app/Contents/MacOS/Z")
        let f = try #require(scan(inputs([helper, mcp, newMain], apps: [300])).first)
        #expect(f.rule == RuleID.appHelper)
        #expect(f.verdict == .autoClean)
        #expect(f.tree.count == 2)

        let appQuit = try #require(scan(inputs([helper, mcp])).first)
        #expect(appQuit.rule == RuleID.appHelper)
        #expect(appQuit.verdict == .observe)

        let oldMain = proc(300, start: t0.addingTimeInterval(-60), path: "/Applications/Z.app/Contents/MacOS/Z")
        #expect(scan(inputs([helper, oldMain], apps: [300])).isEmpty)
    }

    @Test func devServerInsideAStaleHostIsSpared() throws {
        // Old ZCode host → CLI session → (MCP server, pnpm dev → next-server :4173, nohup'd eval writing a log)
        let host = proc(200, path: "/Applications/Z.app/Contents/Frameworks/Z Helper.app/Contents/MacOS/Z Helper", argv: ["zcode-host-local-1"])
        let cli = proc(201, ppid: 200, path: "/Applications/Z.app/Contents/MacOS/zcode-cli", argv: ["zcode-cli"])
        let mcp = proc(202, ppid: 201, argv: ["npm", "exec", "tavily-mcp@0.2.22"])
        let dev = proc(203, ppid: 201, argv: ["node", "/opt/homebrew/bin/pnpm", "dev"], cwd: "/Users/me/work/my-app")
        let next = proc(204, ppid: 203, argv: ["next-server (v16)"], footprint: 900 << 20)
        let eval = proc(205, ppid: 201, argv: ["python3", "run_eval.py"], stdout: "/tmp/eval.log")
        let newMain = proc(300, start: t0.addingTimeInterval(3600), path: "/Applications/Z.app/Contents/MacOS/Z")
        var sockets = listening3000
        sockets[204] = SocketInfo(listening: [ListenSocket(port: 4173, wildcard: false)])
        let f = try #require(scan(inputs([host, cli, mcp, dev, next, eval, newMain], sockets: sockets, apps: [300]))
            .first { $0.rule == RuleID.appHelper })
        #expect(Set(f.keep.map(\.pid)) == [203, 205])
        #expect(Set(f.tree) == [200, 201, 202])
        #expect(f.reclaimBytes == 300 << 20)
        #expect(f.listening.isEmpty)
        #expect(f.reasons.contains { $0.contains("保留") })
    }

    @Test func protectPatternsAlsoMatchTheWorkingDirectory() {
        var s = Settings()
        s.protectPatterns = ["Work/my-app"]
        let tree = [proc(100, argv: ["node", "/opt/homebrew/bin/pnpm", "dev"], cwd: "/Users/me/Work/my-app"),
                    proc(101, ppid: 100, argv: ["next-server (v16)"], cwd: "/Users/me/Work/my-app/packages/web")]
        #expect(scan(inputs(tree), s).isEmpty)
    }

    @Test func repeatedOrphanCommandsAreRaisedToAsk() {
        let copies = (0..<3).map { proc(pid_t(100 + $0), argv: ["node", "/srv/app/dist/server.js"]) }
        let found = scan(inputs(copies))
        #expect(found.count == 3)
        #expect(found.allSatisfy { $0.rule == RuleID.cli && $0.verdict == .ask })
        #expect(scan(inputs(Array(copies.prefix(2)))).allSatisfy { $0.verdict == .observe })
    }

    @Test func caffeinateWaitsForAWatchedProcess() {
        let watching = proc(100, path: "/usr/bin/caffeinate", argv: ["caffeinate", "-w", "777"], comm: "caffeinate")
        #expect(scan(inputs([watching], alive: [777])).first?.blockers.first?.contains("777") == true)
        let stale = proc(100, path: "/usr/bin/caffeinate", argv: ["caffeinate", "-i"], comm: "caffeinate")
        #expect(scan(inputs([stale])).first?.verdict == .autoClean)
        #expect(scan(inputs([stale], now: t0.addingTimeInterval(3600))).first?.verdict == .observe)
    }

    @Test func zombiesDuplicatesAndMemoryHogsAreInformationOnly() throws {
        let app = proc(600, path: "/Applications/Z.app/Contents/MacOS/Z")
        let renderer = proc(601, ppid: 600, path: "/Applications/Z.app/Contents/Frameworks/R.app/Contents/MacOS/R", footprint: 4 << 30)
        let cli = proc(700, ppid: 600, path: "/Applications/Z.app/Contents/MacOS/zcode-cli")
        let mcps = (0..<3).map { proc(pid_t(710 + $0), ppid: 700, start: t0.addingTimeInterval(Double($0)), argv: ["npm", "exec", "tavily-mcp@0.2.22"], footprint: 80 << 20) }
        let shell = proc(800, path: "/bin/zsh", argv: ["-zsh"])
        let zombie = proc(801, ppid: 800, path: "", zombie: true, comm: "sleep")
        let found = scan(inputs([app, renderer, cli, shell, zombie] + mcps, apps: [600]))

        let hog = try #require(found.first { $0.rule == RuleID.memoryHog })
        #expect(hog.root.pid == 601 && !hog.cleanable && hog.verdict == .observe)
        let dup = try #require(found.first { $0.rule == RuleID.duplicates })
        #expect(dup.root.pid == 700 && dup.reclaimBytes == 160 << 20 && !dup.cleanable)
        #expect(Set(dup.targets.map(\.pid)) == [711, 712])
        let z = try #require(found.first { $0.rule == RuleID.zombie })
        #expect(z.root.pid == 800 && z.tree == [801] && z.reclaimBytes == 0)
    }

    @Test func mcpNamesWithDotsAndDashesAreRecognized() {
        for argv in [["node", "/tmp/fake-mcp.js", "--transport", "stdio"], ["npm", "exec", "tavily-mcp@0.2.22"],
                     ["node", "/x/brave-search-mcp-server", "--transport", "stdio"]] {
            #expect(scan(inputs([proc(100, argv: argv)])).first?.rule == RuleID.mcp, "\(argv)")
        }
    }

    @Test func otherUsersProcessesAreIgnored() {
        var tree = devServerTree()
        tree = tree.map { proc($0.pid, ppid: $0.ppid, uid: 0, argv: $0.argv) }
        #expect(scan(inputs(tree)).isEmpty)
    }
}

@Suite struct PresentTests {
    @Test func shortCommands() {
        #expect(shortCommand(proc(1, argv: ["node", "/opt/homebrew/bin/pnpm", "exec", "next", "dev", "-p", "3200"])) == "pnpm exec next dev")
        #expect(shortCommand(proc(1, argv: [nodePath, "--import", "tsx", "packages/server/src/app/graph-server-main.ts"])) == "graph-server-main.ts")
        #expect(shortCommand(proc(1, argv: ["python3", "-m", "http.server", "8765"])) == "http.server 8765")
        #expect(shortCommand(proc(1, argv: ["bash", "-c", "trap '' TERM; sleep 3600"])) == "bash -c trap '' TERM; sleep 3600")
        #expect(shortCommand(proc(1, path: "/usr/bin/caffeinate", argv: [])) == "caffeinate")
    }

    @Test func projectLabels() {
        #expect(projectLabel("/Users/me/Projects/shop-app-redesign/frontend") == "shop-app-redesign/frontend")
        #expect(projectLabel("/Users/me/work/api-eval") == "api-eval")
        #expect(projectLabel("/") == nil)
    }

    @Test func procArgsParsing() {
        var buf: [UInt8] = withUnsafeBytes(of: Int32(2)) { Array($0) }
        buf += Array("/bin/zsh".utf8) + [0, 0, 0]
        buf += Array("zsh".utf8) + [0] + Array("-c".utf8) + [0]
        buf += Array("HOME=/Users/me".utf8) + [0] + Array("A=b=c".utf8) + [0, 0]
        buf += Array("ptr_munge=".utf8) + [0]
        let (argv, env) = parseProcArgs(buf)
        #expect(argv == ["zsh", "-c"])
        #expect(env == ["HOME": "/Users/me", "A": "b=c"])
    }
}

@Suite struct InterpreterTests {
    @Test func namesNotPatterns() {
        for p in ["/usr/bin/node", "/opt/homebrew/bin/python3", "/usr/bin/python3.12", "/bin/zsh", "/x/Python.app/Contents/MacOS/Python"] { #expect(isInterpreter(p), "\(p)") }
        for p in ["/usr/bin/caffeinate", "/opt/x/node_exporter", "/usr/bin/python-config", "node", "/usr/bin/pythonista"] { #expect(!isInterpreter(p), "\(p)") }
    }
}

@Suite struct AgentRecognitionTests {
    @Test func recognizesAgentsByTheirMarkersAndProcesses() {
        #expect(agentMark(proc(1, env: ["CLAUDECODE": "1"]))?.name == "Claude Code")
        #expect(agentMark(proc(1, env: ["CODEX_THREAD_ID": "t-1"])) == AgentMark(agent: "codex", name: "Codex", session: "t-1"))
        #expect(agentMark(proc(1, env: ["PATH": "/bin"])) == nil)
        #expect(agentProfile(running: proc(1, path: nodePath, argv: ["node", "/opt/homebrew/bin/claude", "--resume"]))?.id == "claude-code")
        #expect(agentProfile(running: proc(1, path: "/usr/local/bin/codex", argv: ["codex"]))?.id == "codex")
        #expect(agentProfile(running: proc(1, path: nodePath, argv: ["node", "server.js"])) == nil)
    }

    @Test func sessionsCountTheOuterAgentOnceWithItsMCPServers() {
        let claude = proc(10, ppid: 5, path: nodePath, argv: ["node", "/opt/homebrew/bin/claude"], footprint: 300 << 20)
        let mcp = proc(11, ppid: 10, path: nodePath, argv: ["node", "/x/playwright-mcp/cli.js"], footprint: 100 << 20)
        let inner = proc(12, ppid: 10, path: "/usr/local/bin/codex", argv: ["codex", "exec"], footprint: 50 << 20)
        let npx = proc(13, ppid: 10, path: nodePath, argv: ["npm", "exec", "brave-search-mcp"])
        let server = proc(14, ppid: 13, path: nodePath, argv: ["node", "/x/brave-search-mcp/dist/index.js"])
        let s = agentSessions(ProcTable(procs: [claude, mcp, inner, npx, server]), uid: me)
        #expect(s.count == 1)
        #expect(s.first?.profile.id == "claude-code" && s.first?.members.count == 5 && s.first?.mcpServers == 2)
    }

    @Test func leftoverFromAnAgentThatIsStillRunningWaitsLonger() throws {
        let claude = proc(50, ppid: 40, path: nodePath, argv: ["node", "/opt/homebrew/bin/claude"])
        let running = try #require(scan(inputs(devServerTree(rootEnv: ["CLAUDECODE": "1"]) + [claude])).first { $0.rule == RuleID.devServer })
        #expect(running.autoHold > 0 && running.reasons.contains { $0.contains("仍在运行的 Claude Code") })
        let gone = try #require(scan(inputs(devServerTree(rootEnv: ["CLAUDECODE": "1"]))).first { $0.rule == RuleID.devServer })
        #expect(gone.autoHold == 0 && gone.reasons.contains { $0.contains("Claude Code 会话已经不在了") })
    }
}

@Suite struct SubreaperTests {
    @Test func userManagerIsANormalUsersSystemdUnderPid1() {
        #expect(Subreaper.isUserManager(comm: "systemd", uid: 1000, ppid: 1))
        #expect(!Subreaper.isUserManager(comm: "systemd", uid: 0, ppid: 0))      // pid 1 itself
        #expect(!Subreaper.isUserManager(comm: "systemd", uid: 1000, ppid: 4242))
        #expect(!Subreaper.isUserManager(comm: "bash", uid: 1000, ppid: 1))
    }

    @Test func aSystemdServiceIsNeverALeftover() {
        var tree = devServerTree()
        tree[0].systemdService = true
        #expect(scan(inputs(tree, sockets: listening3000)).isEmpty)
        #expect(!scan(inputs(devServerTree(), sockets: listening3000)).isEmpty)
    }

    @Test func servicesOfTheManagerAreNotOrphans() {
        #expect(Subreaper.isService(cgroup: "0::/user.slice/user-1000.slice/user@1000.service/session.slice/pipewire.service\n"))
        #expect(!Subreaper.isService(cgroup: "0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-org.gnome.Terminal.slice/vte-spawn-1a2b.scope\n"))
        #expect(!Subreaper.isService(cgroup: "0::/\n"))
        #expect(!Subreaper.isService(cgroup: ""))
        // cgroup v1 (hybrid): the name=systemd hierarchy decides.
        #expect(Subreaper.isService(cgroup: "12:pids:/user.slice\n1:name=systemd:/user.slice/user-1000.slice/user@1000.service/app.slice/xdg-desktop-portal.service\n0::/"))
    }
}
