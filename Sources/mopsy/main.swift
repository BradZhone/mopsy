import Foundation
import MopsyCore

#if os(Windows)
prepareConsole()
#endif
Paths.migrateFromProcSweep()
var args = Array(CommandLine.arguments.dropFirst())
// `--lang ja` (or `--lang=ja`) picks the language for this run only, over the setting and MOPSY_LANG.
// L10n reads MOPSY_LANG once, on the first `tr`, so this runs before anything that may call it (Settings.load).
var langFlag: Language?
if let i = args.firstIndex(where: { $0 == "--lang" || $0.hasPrefix("--lang=") }) {
    let inline = args[i].hasPrefix("--lang=")
    let value = inline ? String(args[i].dropFirst("--lang=".count)) : (i + 1 < args.count ? args[i + 1] : "")
    guard let lang = Language(code: value), lang != .system else {
        fputs("--lang: \(Language.codes)\n", stderr); exit(2)
    }
    args.removeSubrange(i...(inline ? i : i + 1))
    setenv("MOPSY_LANG", lang.rawValue, 1)
    langFlag = lang
}
L10n.language = langFlag ?? Settings.load().language
if args.contains("-h") || args.contains("--help") {
    print(tr("""
    mopsy：找出并清理残留进程。默认只读，不会结束任何进程。
      mopsy sweep                    预演：列出能清理的残留进程和能腾出的内存
      mopsy sweep --yes              真的清理，结束后打印一句总结（--json 给脚本用）
      mopsy history [条数]            最近的清理记录
      mopsy --version                版本
      mopsy                    列出发现（按 Mopsy 的设置过滤）
      mopsy --all              连"仅提示"里的孤儿命令行进程也展开理由
      mopsy --plan             同时打印每个可清理项的身份和处理步骤
      mopsy --json             输出 JSON，给脚本和 agent 用
      mopsy --defaults         忽略设置文件，用默认规则
      mopsy --min-age 秒       调整"刚启动不动"的门槛
      mopsy --lang 代码         这次运行用的语言：en、zh、zh-Hant、ja、ko、es、fr、de、pt-BR、ru（默认跟随设置）
      mopsy docker             看 Docker / OrbStack 容器：资源、是否闲置、是否在模拟运行
      mopsy docker stop 项目    停止一个 compose 项目的全部容器（保留容器和数据卷，记入清理记录）
      mopsy docker start 名字…  重新启动容器
      mopsy status             内存、swap、换页和占内存最多的程序
      mopsy disk               能清理的开发缓存（npm、pip、Homebrew、Xcode 等）；用 mopsy act 资源id clean|trash --yes 清理
      mopsy update [--check]   更新到最新版（Homebrew 安装的请用 brew upgrade）
      mopsy remove --yes       卸载 App 和命令行（保留设置和清理记录）
      mopsy ask "问题"          问内置助手（用你自己的模型：Mac 上在设置 → AI 里接入，其他系统用 mopsy config）；--steps 显示它调用了哪些工具；mopsy ask --set-key 从标准输入保存 Key
      mopsy config [键 [值]]     查看或修改设置（助手、每日 token 额度、agent 权限、语言）；不带参数列出全部
      mopsy tray               Linux 托盘图标：图标上显示内存占用；单击打开面板（需要 mopsy-desktop），右键菜单里直接批准请求、清理残留、暂停任务
                               Windows：通知区域图标，单击打开面板（--install 登录时启动）
      mopsy remote             通过 SSH 管理其他机器：mopsy remote add 名字 [ssh 地址]，然后 mopsy remote 一次看所有机器
      mopsy panel              在浏览器里打开面板，一页管理所有服务器（--install 加到 Linux 应用菜单，--stop 停止）
      mopsy mcp                MCP 服务（给 Claude Code、Codex、Cursor 等 agent 用）；mopsy mcp install 自动接入这台电脑上的 agent，mopsy mcp config 打印手动接入的命令，mopsy mcp prompt 打印可以直接发给 AI 的一句话
      mopsy steward            正在运行的 agent 会话和管家最近做了什么；mopsy steward tell 编号 "话" 给一个会话留言
      mopsy hook remove        从 Claude Code 和 Codex 里移除 Mopsy 的 hook（mopsy mcp install 会装上；--no-hooks 不装）
      mopsy plugins            列出插件、它们声明的权限和是否启用
      mopsy resources          列出所有插件报告的资源和可做的操作（--json、--plugin id、--others）
      mopsy act 资源id 操作      执行一个操作；比「可撤销」风险高的要加 --yes 确认
      mopsy id PID             打印进程身份（pid + 启动时间）
      mopsy reap PID 启动时间   结束一棵进程树。启动时间对不上就拒绝
    设置文件：\(Paths.settingsFile.path)
    """, """
    mopsy: find and clean up leftover processes. Read-only by default; it never ends a process unless asked.
      mopsy sweep                    Dry run: list leftover processes that can be cleaned and the memory they hold
      mopsy sweep --yes              Clean for real, then print a one-line summary (--json for scripts)
      mopsy history [count]          Recent cleanups
      mopsy --version                Version
      mopsy                          List findings (filtered by Mopsy's settings)
      mopsy --all                    Also show reasons for orphaned command-line processes under "Info only"
      mopsy --plan                   Also print each cleanable item's identity and cleanup steps
      mopsy --json                   Output JSON for scripts and agents
      mopsy --defaults               Ignore the settings file and use the default rules
      mopsy --min-age SECONDS        Leave processes younger than this alone
      mopsy --lang CODE              Language for this run: en, zh, zh-Hant, ja, ko, es, fr, de, pt-BR, ru (default: settings)
      mopsy docker                   Docker / OrbStack containers: resources, idle or not, emulated or not
      mopsy docker stop PROJECT      Stop all containers of a compose project (keeps containers and volumes; logged)
      mopsy docker start NAME...     Start containers again
      mopsy status                   Memory, swap, paging and the biggest users
      mopsy disk                     Developer caches Mopsy can clean (npm, pip, Homebrew, Xcode…); clean with mopsy act ID clean|trash --yes
      mopsy update [--check]         Update to the latest release (Homebrew installs: brew upgrade)
      mopsy remove --yes             Uninstall the app and CLI (keeps settings and history)
      mopsy ask "question"           Ask the built-in assistant (your own model: Settings → AI on a Mac, mopsy config elsewhere); --steps shows its tool calls; mopsy ask --set-key stores the key from stdin
      mopsy config [KEY [VALUE]]     Show or change settings (assistant, daily token limit, agent permissions, language); no arguments lists them
      mopsy tray                     Linux tray icon: memory use on the icon; click for the panel (with mopsy-desktop), right-click to approve requests, clean leftovers and pause tasks
                                     Windows: notification-area icon; click it for the panel (--install starts it at sign-in)
      mopsy remote                   Manage other machines over SSH: mopsy remote add NAME [TARGET], then mopsy remote shows them all
      mopsy panel                    Open the panel in a browser, with all your servers on one page (--install adds it to the Linux app menu, --stop stops it)
      mopsy mcp                      MCP server for AI agents (Claude Code, Codex, Cursor…); mopsy mcp install sets up the agents on this computer, mopsy mcp config prints the manual steps, mopsy mcp prompt prints a sentence to send your AI
      mopsy steward                  The agent sessions running here and what the steward did; mopsy steward tell N "text" leaves one a message
      mopsy hook remove              Take Mopsy's hooks out of Claude Code and Codex (mopsy mcp install adds them; --no-hooks skips them)
      mopsy plugins                  List plugins, the permissions they declare, and whether they are on
      mopsy resources                List resources from all plugins and their actions (--json, --plugin id, --others)
      mopsy act RESOURCE-ID ACTION   Run an action; anything riskier than "undoable" needs --yes
      mopsy id PID                   Print a process identity (pid + start time)
      mopsy reap PID START-TIME      End a process tree. Refuses if the start time does not match
    Settings file: \(Paths.settingsFile.path)
    """))
    exit(0)
}

/// Each subcommand returns nil when the arguments aren't its own; the first that answers wins.
var commands: [([String]) -> Int32?] = [
    LifecycleCommands.menuIfInteractive, HookCommand.run, MCPCommands.run, AskCommand.run, StewardCommand.run, ConfigCommand.run, RemoteCommand.run,
    ServeCommand.run, PanelCommand.run, TrayCommand.run, LifecycleCommands.run, SweepCommands.run, PluginCommands.run,
]
#if os(Windows)
// Before the menu: a double-clicked mopsy.exe installs itself (or opens the tray once installed).
commands.insert(WindowsSetupCommand.run, at: 0)
#endif
for command in commands { if let code = command(args) { exit(code) } }

if args.first == "id", args.count == 2, let pid = pid_t(args[1]) {
    guard let t = startTime(of: pid) else { print(tr("没有进程 \(pid)", "No process \(pid)")); exit(1) }
    print("\(pid) \(String(format: "%.6f", t.timeIntervalSince1970))")
    exit(0)
}

if args.first == "docker", args.count >= 3, args[1] == "stop" || args[1] == "start" {
    // mopsy docker stop PROJECT   /   mopsy docker start NAME...
    if args[1] == "start" {
        do { try DockerMonitor.start(names: Array(args.dropFirst(2))); print(tr("已启动 \(args.count - 2) 个容器", "Started \(countNoun(args.count - 2, "container"))")); exit(0) }
        catch { print(tr("启动失败：\(error)", "Could not start: \(error)")); exit(1) }
    }
    let m = DockerMonitor(storeURL: nil)
    guard let st = m.poll(), let g = st.groups.first(where: { $0.project == args[2] }) else { print(tr("没有正在运行的项目 \(args[2])", "No running project named \(args[2])")); exit(1) }
    let failures = m.stop(g)
    Journal().append(JournalEntry(stopped: g, failures: failures))
    let names = g.containers.map(\.name).joined(separator: " ")
    print(failures.isEmpty ? tr("已停止 \(g.project) 的 \(g.containers.count) 个容器：\(names)",
                                "Stopped \(countNoun(g.containers.count, "container")) of \(g.project): \(names)")
                           : tr("有 \(failures.count) 个停止失败：\(failures)", "\(failures.count) failed to stop: \(failures)"))
    exit(failures.isEmpty ? 0 : 1)
}

if args.first == "docker" {
    // Read-only: does not record activity, so idle times come from what the app has recorded so far.
    let settings = Settings.load()
    let m = DockerMonitor(storeURL: nil)
    _ = m.poll()
    // Container CPU comes in bursts; a shorter window swings between 5% and 50% for the same load.
    Thread.sleep(forTimeInterval: 3)
    guard let st = m.poll(withDisk: true) else { print(tr("没有找到正在运行的 Docker（OrbStack / Docker Desktop / Colima）", "No running Docker found (OrbStack / Docker Desktop / Colima)")); exit(1) }
    print(tr("\(st.engine)：\(st.running) 个容器在运行，虚拟机在本机占 \(formatBytes(st.vmFootprint))（含被压缩的部分）",
             "\(st.engine): \(countNoun(st.running, "container")) running, the VM uses \(formatBytes(st.vmFootprint)) on this Mac (compressed memory included)"))
    for e in st.emulated {
        let cpu = e.container.cpu.map { String(format: "%.0f%%", $0) } ?? "-"
        print(tr("  ⚠ 模拟运行：\(e.container.name)（\(e.container.arch)）CPU \(cpu)", "  ⚠ Emulated: \(e.container.name) (\(e.container.arch)) CPU \(cpu)")
              + (e.command.map { tr("，来自 \($0)", ", from \($0)") } ?? "") + (e.cwd.map { tr("，目录 \($0)", ", in \($0)") } ?? ""))
    }
    for g in st.groups {
        let idle: String
        if g.connections > 0 { idle = tr("正在被使用（\(g.connections) 个连接）", "In use (\(countNoun(g.connections, "connection")))") }
        else if let t = g.idleFor {
            idle = g.idleIsLowerBound ? tr("至少 \(formatAge(t)) 没有连接", "No connections for at least \(formatAge(t))")
                                      : tr("\(formatAge(t)) 没有连接", "No connections for \(formatAge(t))")
                + (g.isIdle(after: settings.dockerIdleHours) ? tr("  ← 闲置", "  ← idle") : "")
        }
        else { idle = tr("没有映射端口，判断不了是否在用", "No published ports, so Mopsy can't tell whether it's in use") }
        let cpu = g.cpu.map { String(format: "%.1f%%", $0) } ?? "-", ports = g.ports.map(String.init).joined(separator: ",")
        print(tr("\n[\(g.project)] \(g.containers.count) 个容器  CPU \(cpu)  内存 \(formatBytes(g.memory))  端口 \(ports)",
                 "\n[\(g.project)] \(countNoun(g.containers.count, "container"))  CPU \(cpu)  memory \(formatBytes(g.memory))  ports \(ports)"))
        if let w = g.workdir { print(tr("  目录 \(w)", "  dir \(w)")) }
        print("  \(idle)")
    }
    if let d = st.disk {
        print(tr("\n磁盘：镜像 \(formatBytes(d.imagesTotal))（没有容器在用的 \(formatBytes(d.imagesUnused))），已停止的容器 \(d.stoppedContainers) 个，没在用的数据卷 \(formatBytes(d.volumesUnused))",
                 "\nDisk: images \(formatBytes(d.imagesTotal)) (\(formatBytes(d.imagesUnused)) not used by any container), \(countNoun(d.stoppedContainers, "stopped container")), unused volumes \(formatBytes(d.volumesUnused))"))
    }
    exit(0)
}

if args.first == "reap" {
    guard args.count == 3, let pid = pid_t(args[1]), let epoch = Double(args[2]) else {
        print(tr("用法：mopsy reap PID 启动时间", "Usage: mopsy reap PID START-TIME")); exit(2)
    }
    let r = reap(ProcIdentity(pid: pid, startTime: Date(timeIntervalSince1970: epoch)))
    if let why = r.refused { print(tr("拒绝：\(why)", "Refused: \(why)")); exit(1) }
    print(tr("冻结 \(r.frozen) 个进程，其中 \(r.lateMembers) 个是快照之后才冒出来、靠补扫抓到的",
             "Froze \(countNoun(r.frozen, "process", "processes")); \(r.lateMembers) of them appeared after the snapshot and were caught by the rescan"))
    print(tr("宽限期内退出：\(r.exitedOnTerm)", "Exited within the grace period: \(r.exitedOnTerm)"))
    print(tr("SIGKILL 结束：\(r.killed)", "Ended with SIGKILL: \(r.killed)"))
    print(tr("仍然存活：\(r.survivors)", "Still alive: \(r.survivors)"))
    exit(r.survivors.isEmpty ? 0 : 1)
}

var settings = args.contains("--defaults") ? Settings() : Settings.load()
if let i = args.firstIndex(of: "--min-age"), i + 1 < args.count, let v = Double(args[i + 1]) { settings.minAgeMinutes = v / 60 }

let paging = PagingSampler()
_ = paging.sample(SystemStats.read())
let input = ScanInputs.live()
let result = Scanner(settings: settings).scan(input)
let findings = visibleFindings(result.findings, settings: settings)
let s = SystemStats.read()

if args.contains("--json") {
    struct Out: Encodable {
        struct F: Encodable {
            let rule, title, name, verdict, mode: String
            let pid: Int32, startTime: Double, bytes: UInt64, processes: Int
            let command, cwd: String, ports: [Int], reasons, blockers: [String]
        }
        let memoryUsed, memoryTotal, swapUsed, swapTotal: UInt64
        let pressure: String
        let findings: [F]
    }
    let out = Out(memoryUsed: s.memoryUsed, memoryTotal: s.totalMemory, swapUsed: s.swapUsed, swapTotal: s.swapTotal,
                  pressure: ["normal", "warning", "critical"][[PressureLevel.normal, .warning, .critical].firstIndex(of: s.pressure) ?? 0], findings: findings.map {
        .init(rule: $0.rule, title: $0.title, name: $0.displayName, verdict: $0.verdict.rawValue, mode: settings.mode($0.rule).rawValue,
              pid: $0.root.pid, startTime: $0.root.startTime.timeIntervalSince1970, bytes: $0.reclaimBytes, processes: $0.tree.count,
              command: $0.root.commandLine, cwd: $0.root.cwd, ports: $0.listening.map(\.port), reasons: $0.reasons, blockers: $0.blockers)
    })
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    do {
        print(String(data: try enc.encode(out), encoding: .utf8) ?? "{}")
    } catch {
        fputs(tr("无法编码 JSON：\(error)\n", "Could not encode JSON: \(error)\n"), stderr)
        exit(1)
    }
    exit(0)
}

let showPlan = args.contains("--plan")
let showAll = args.contains("--all")
let load = String(format: "%.1f %.1f %.1f", s.loadAverage.0, s.loadAverage.1, s.loadAverage.2)
print(tr("""
内存 \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory))（App \(formatBytes(s.appMemory))，压缩 \(formatBytes(s.compressed))）  \
swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))  内存压力 \(s.pressure.label)  \
负载 \(load)
""", """
Memory \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory)) (apps \(formatBytes(s.appMemory)), compressed \(formatBytes(s.compressed)))  \
swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))  pressure \(s.pressure.label)  \
load \(load)
"""))
#if os(macOS)
print(tr("检查了 \(result.rootsExamined) 个父进程为 launchd 的用户进程", "Checked \(countNoun(result.rootsExamined, "user process", "user processes")) whose parent is launchd"))
#else
print(tr("检查了 \(result.rootsExamined) 个父进程已退出的用户进程", "Checked \(countNoun(result.rootsExamined, "user process", "user processes")) whose parent has exited"))
#endif
let risk = MemoryRisk.assess(s, uptime: systemUptime(), paging: paging.sample(s))
if risk.level != .none {
    print("\n⚠ \(risk.headline)\n  \(risk.detail)")
    if let h = risk.restartHint { print("  \(h)") }
    let tmux = input.after.procs.values.first { $0.name == "tmux" && $0.path.hasPrefix("/") }?.path
    let jobs = heavyJobs(input.after, before: input.before, panes: tmux.map(tmuxPanes) ?? [:],
                         protect: settings.compiledProtectPatterns)
    if !jobs.isEmpty {
        print(tr("  正在跑的大任务（不是残留，不会被自动清理；可以在面板里暂停）：", "  Big jobs running (not leftovers, never cleaned automatically; you can pause them in the panel):"))
        for j in jobs {
            print("    \(j.name)  \(formatBytes(j.bytes))  CPU \(j.cpu.map { "\(Int($0))%" } ?? "?")  " + tr("进程 \(j.root.pid)", "pid \(j.root.pid)") + (j.session.map { "  tmux \($0)" } ?? "")
                  + (projectLabel(j.root.cwd).map { "  \($0)" } ?? ""))
        }
    }
    let others = otherUsersBigProcesses()
    if !others.isEmpty { print(tr("  其他用户的大进程：", "  Big processes of other users: ") + others.map { "\($0.name) \(formatBytes($0.bytes))" }.joined(separator: tr("，", ", "))) }
}

for verdict in [Verdict.autoClean, .ask, .observe] {
    let group = findings.filter { settings.shownVerdict($0) == verdict }
    guard !group.isEmpty else { continue }
    let total = group.reduce(UInt64(0)) { $0 + $1.reclaimBytes }
    print(tr("\n## \(verdict.label)：\(group.count) 项，约 \(formatBytes(total))",
             "\n## \(verdict.label): \(countNoun(group.count, "item")), about \(formatBytes(total))"))
    for f in group {
        print(tr("\n[\(f.rule)] \(f.displayName)  进程 \(f.root.pid)，共 \(f.tree.count) 个，\(formatBytes(f.reclaimBytes))，运行 \(formatAge(f.root.age))",
                 "\n[\(f.rule)] \(f.displayName)  pid \(f.root.pid), \(countNoun(f.tree.count, "process", "processes")), \(formatBytes(f.reclaimBytes)), up \(formatAge(f.root.age))"))
        print(tr("  命令  ", "  cmd   ") + short(f.root.commandLine, 110))
        if !f.root.cwd.isEmpty { print(tr("  目录  ", "  dir   ") + f.root.cwd) }
        guard verdict != .observe || showAll || f.rule != RuleID.cli else { continue }
        for r in f.reasons { print("  ✓ \(r)") }
        for b in f.blockers { print("  ✗ \(b)") }
        if settings.mode(f.rule) == .auto && verdict != .observe {
            if f.verdict == .autoClean {
                print(f.autoHold > 0 ? tr("  自动  连续闲置 \(formatAge(f.autoHold)) 后由 App 自动清理", "  auto  The app cleans it after \(formatAge(f.autoHold)) idle in a row")
                                     : tr("  自动  App 连续两次扫描看到它就会自动清理", "  auto  The app cleans it once two scans in a row find it"))
            } else if let why = f.needsConfirmReason { print(tr("  自动  要你确认：\(why)", "  auto  Needs your OK: \(why)")) }
        }
        if showPlan && verdict != .observe {
            print(tr("  身份  ", "  id    ") + "\(f.root.pid) \(String(format: "%.6f", f.root.startTime.timeIntervalSince1970))")
            print(tr("  计划  冻结整棵树(SIGSTOP) → 核对 pid+启动时间 → SIGTERM → SIGCONT → 等 5 秒 → 再冻结补扫 → SIGKILL",
                     "  plan  freeze the whole tree (SIGSTOP) → check pid + start time → SIGTERM → SIGCONT → wait 5 s → freeze again and rescan → SIGKILL"))
        }
    }
}
