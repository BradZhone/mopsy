import Foundation

/// A made-up machine for screenshots: `MopsyApp --snapshot DIR --demo`. Nothing here comes from the real Mac,
/// so pictures in the README never show a user's apps, projects or paths.
public enum Demo {
    private static let gb: UInt64 = 1 << 30, mb: UInt64 = 1 << 20
    private static let now = Date()
    private static func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    public static let stats = SystemStats(
        totalMemory: 16 * gb, appMemory: 8 * gb + 300 * mb, wired: 2 * gb + 100 * mb, compressed: 3 * gb + 400 * mb,
        swapUsed: 5 * gb + 600 * mb, swapTotal: 8 * gb, pressure: .warning, loadAverage: (6.2, 5.8, 5.1))

    /// Made-up servers for the web panel's overview: a GPU box running out of memory and a quiet CI runner.
    public static let gpuServer = SystemStats(totalMemory: 64 * gb, appMemory: 52 * gb, wired: 4 * gb, compressed: 5 * gb,
                                              swapUsed: 14 * gb, swapTotal: 16 * gb, pressure: .critical, loadAverage: (18, 16, 12))
    public static let ciServer = SystemStats(totalMemory: 32 * gb, appMemory: 9 * gb, wired: 2 * gb, compressed: 1 * gb,
                                             swapUsed: 0, swapTotal: 8 * gb, pressure: .normal, loadAverage: (1.2, 1.1, 0.9))

    /// Bytes per second moved between RAM and swap.
    public static let paging: Double = 24 * Double(mb)
    public static let cpu: Double = 0.58

    /// Memory, swap and CPU over the last three minutes, rising into the current state.
    public static let history: [(memory: Double, swap: Double, cpu: Double)] = (0..<90).map { i in
        let t = Double(i) / 89
        return (0.70 + 0.12 * t + 0.01 * sin(Double(i) / 3), 0.55 + 0.15 * t, 0.35 + 0.25 * t + 0.08 * sin(Double(i) / 2))
    }

    private static func proc(_ pid: pid_t, ppid: pid_t = 1, name: String, argv: [String], cwd: String,
                             started: Date, bytes: UInt64) -> Proc {
        var p = Proc(pid: pid, ppid: ppid, uid: getuid(), pgid: pid, startTime: started, isZombie: false,
                     hasControllingTTY: false, comm: name)
        p.path = "/usr/local/bin/" + name
        p.argv = argv
        p.cwd = "/Users/demo/" + cwd
        p.footprint = bytes
        p.readable = true
        return p
    }

    public static var findings: [Finding] {
        func leftover(_ rule: String, _ p: Proc, tree: Int, port: Int?, reasons: [String], blockers: [String] = [],
                      confidence: Confidence = .high, cleanable: Bool = true) -> Finding {
            Finding(rule: rule, root: p, tree: Array(p.pid..<(p.pid + pid_t(tree))), confidence: confidence,
                    reasons: reasons, blockers: blockers, reclaimBytes: p.footprint,
                    listening: port.map { [ListenSocket(port: $0, wildcard: false)] } ?? [], cleanable: cleanable)
        }
        #if os(macOS)
        let orphan = tr("父进程已退出，现在挂在 launchd 下", "Parent exited; now running under launchd")
        #else
        let orphan = tr("父进程已退出", "Parent exited")
        #endif
        return [
            leftover(RuleID.devServer, proc(41210, name: "node", argv: ["next", "dev", "-p", "3000"], cwd: "code/storefront",
                                            started: ago(2 * 24 * 60), bytes: 1400 * mb),
                     tree: 6, port: 3000, reasons: [orphan, tr("监听 :3000 但没有外部连接", "Listening on :3000 with no outside connections"), "CPU 0.0%",
                                                       tr("日志 2 天没有更新", "Log not updated for 2 days")]),
            leftover(RuleID.mcp, proc(52877, name: "node", argv: ["playwright-mcp", "--headless"], cwd: "code/agent-sandbox",
                                      started: ago(26 * 60), bytes: 640 * mb),
                     tree: 4, port: nil, reasons: [orphan, tr("启动它的 Claude Code 会话已经结束", "The Claude Code session that started it has ended"), "CPU 0.0%"]),
            leftover(RuleID.testRunner, proc(60112, name: "node", argv: ["vitest", "--watch"], cwd: "code/billing-api",
                                             started: ago(5 * 60), bytes: 610 * mb),
                     tree: 4, port: nil, reasons: [orphan, tr("测试跑完 5 小时没有退出", "Tests finished 5 hours ago but it never exited"), "CPU 0.1%"]),
            leftover(RuleID.staticServer, proc(61874, name: "python3", argv: ["python3", "-m", "http.server", "8000"],
                                               cwd: "code/docs-site", started: ago(9 * 60), bytes: 38 * mb),
                     tree: 1, port: 8000, reasons: [orphan, tr("监听 :8000 但没有外部连接", "Listening on :8000 with no outside connections")], confidence: .medium),
            leftover(RuleID.memoryHog, proc(7310, ppid: 7300, name: "Electron Helper (Renderer)", argv: ["Electron Helper (Renderer)"],
                                            cwd: "", started: ago(3 * 24 * 60), bytes: 3 * gb + 200 * mb),
                     tree: 1, port: nil, reasons: [tr("占 3.2G，已运行 3 天", "Using 3.2G, running for 3 days"),
                                                   tr("重启它通常能把内存还回来", "Restarting it usually gives the memory back")],
                     blockers: [tr("可能正在使用", "May be in use")], confidence: .low, cleanable: false),
        ]
    }

    public static let jobs: [HeavyJob] = [
        HeavyJob(root: proc(70410, name: "node", argv: ["webpack", "--mode", "production"], cwd: "code/storefront",
                            started: ago(14), bytes: 4 * gb + 300 * mb),
                 members: [], bytes: 4 * gb + 300 * mb, cpu: 182, session: "build", name: "webpack --mode production"),
        HeavyJob(root: proc(70988, name: "python3", argv: ["pytest", "-n", "8"], cwd: "code/billing-api",
                            started: ago(6), bytes: 1600 * mb),
                 members: [], bytes: 1600 * mb, cpu: 96, session: nil, name: "pytest -n 8"),
    ]

    public static var apps: [AppUsage] { [
        AppUsage(name: "Google Chrome", bytes: 3 * gb + 100 * mb, processes: 31, ownerGone: false),
        AppUsage(name: "Cursor", bytes: 2 * gb + 400 * mb, processes: 22, ownerGone: false),
        AppUsage(name: tr("Docker Desktop（后台）", "Docker Desktop (background)"), bytes: 2 * gb, processes: 3, ownerGone: false),
        AppUsage(name: "Slack", bytes: 1200 * mb, processes: 9, ownerGone: false),
        AppUsage(name: "Figma", bytes: 880 * mb, processes: 6, ownerGone: false),
    ] }

    public static let docker: DockerStatus = {
        func container(_ name: String, _ project: String, memory: UInt64, cpu: Double, ports: [Int]) -> DockerContainer {
            var c = DockerContainer(id: name, name: name, image: name, imageID: name,
                                    labels: ["com.docker.compose.project": project], hostPorts: ports, startedAt: ago(9 * 60))
            c.arch = "arm64"; c.cpu = cpu; c.memory = memory
            return c
        }
        let shop = ["db", "cache", "search", "worker", "api"].map { container("storefront-\($0)", "storefront", memory: 190 * mb, cpu: 0.3, ports: $0 == "api" ? [8080] : []) }
        let metrics = ["grafana", "prometheus"].map { container("metrics-\($0)", "metrics", memory: 150 * mb, cpu: 1.2, ports: $0 == "grafana" ? [3001] : []) }
        let groups = [
            ContainerGroup(project: "storefront", workdir: "/Users/demo/code/storefront", containers: shop, isSupabase: false,
                           ports: [8080], connections: 0, idleFor: 6 * 3600, idleIsLowerBound: false),
            ContainerGroup(project: "metrics", workdir: nil, containers: metrics, isSupabase: false,
                           ports: [3001], connections: 2, idleFor: nil, idleIsLowerBound: false),
        ]
        return DockerStatus(engine: "Docker Desktop", groups: groups, emulated: [], disk: nil, vmFootprint: 2 * gb, takenAt: now)
    }()

    public static var journal: [JournalEntry] {
        findings.prefix(3).enumerated().map { i, f in
            JournalEntry(kind: i == 0 ? .autoCleaned : .cleaned, finding: f, time: ago(Double(i + 1) * 95))
        }
    }
}
