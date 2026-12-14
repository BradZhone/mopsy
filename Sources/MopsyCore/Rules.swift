import Foundation

public enum Confidence: Int, Comparable {
    case low = 1, medium, high
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum Verdict: String, Codable {
    case autoClean = "可自动清理"
    case ask = "建议清理"
    case observe = "仅提示"

    /// For display. The raw value is what settings, JSON output and tests compare, so it stays Chinese.
    public var label: String {
        switch self {
        case .autoClean: return tr("可自动清理", "Auto-clean")
        case .ask: return tr("建议清理", "Clean suggested")
        case .observe: return tr("仅提示", "Info only")
        }
    }
}

/// What a rule is allowed to do. Classification never depends on the mode; the mode only filters and acts.
public enum RuleMode: String, Codable, CaseIterable {
    case off, list, ask, auto
    public var label: String {
        switch self {
        case .off: return tr("关", "Off")
        case .list: return tr("只列出", "List only")
        case .ask: return tr("询问", "Ask")
        case .auto: return tr("自动", "Auto")
        }
    }
}

public enum RuleID {
    public static let appHelper = "orphan-app-helper"
    public static let headless = "orphan-headless-browser"
    public static let mcp = "orphan-mcp"
    public static let devServer = "orphan-dev-server"
    public static let staticServer = "orphan-static-server"
    public static let testRunner = "orphan-test-runner"
    public static let languageServer = "orphan-language-server"
    public static let caffeinate = "stale-caffeinate"
    public static let agentTask = "orphan-agent-task"
    public static let cli = "orphan-cli"
    public static let duplicates = "duplicate-instances"
    public static let zombie = "zombie"
    public static let memoryHog = "memory-hog"
}

public struct RuleInfo {
    public let id: String
    public let title: String
    public let detail: String
    public let defaultMode: RuleMode
    /// Rules whose findings can be cleaned at all. The others are information only.
    public let cleanable: Bool
}

/// Built once per language: `Finding.title` looks rules up on every scan.
public var ruleCatalog: [RuleInfo] { ruleCatalogCache.value }

private let ruleCatalogCache = Localized<[RuleInfo]> { [
    RuleInfo(id: RuleID.appHelper, title: tr("App 重启后残留的辅助进程", "Helpers left behind after an app restart"), detail: tr("App 已经退出或重启，但旧的辅助进程（含子进程）还在", "The app quit or restarted, but its old helper processes (and their children) are still running"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.headless, title: tr("孤儿无头浏览器", "Orphaned headless browsers"), detail: tr("没有驱动程序的 headless Chrome / Playwright 浏览器", "Headless Chrome / Playwright browsers with nothing driving them"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.mcp, title: tr("父进程已退出的 MCP 服务", "MCP servers whose parent has exited"), detail: tr("启动它的 agent 已经不在了", "The agent that started them is gone"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.devServer, title: tr("孤儿开发服务器", "Orphaned dev servers"), detail: tr("next dev、vite、pnpm dev 等，父进程已退出", "next dev, vite, pnpm dev and the like, whose parent has exited"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.staticServer, title: tr("孤儿静态文件服务", "Orphaned static file servers"), detail: tr("python -m http.server、http-server 等", "python -m http.server, http-server and the like"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.testRunner, title: tr("孤儿测试进程", "Orphaned test runs"), detail: tr("vitest、jest、node --test 等跑完没退出", "vitest, jest, node --test and the like that finished but never exited"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.languageServer, title: tr("编辑器留下的语言服务器", "Language servers an editor left behind"), detail: tr("编辑器崩溃或退出后还在跑的 rust-analyzer、gopls、tsserver、sourcekit-lsp 等", "rust-analyzer, gopls, tsserver, sourcekit-lsp and the like, still running after their editor crashed or quit"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.caffeinate, title: tr("一直阻止休眠的 caffeinate", "caffeinate keeping the Mac awake"), detail: tr("运行超过设定时长、也没有在等任何进程", "Running longer than the set limit and not waiting on any process"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.agentTask, title: tr("Agent 会话放到后台的任务", "Tasks an agent session left in the background"), detail: tr("由 Claude Code、Codex、ZCode 等 AI agent 启动、父进程已退出的脚本", "Scripts started by AI agents such as Claude Code, Codex or ZCode, whose parent has exited"), defaultMode: .ask, cleanable: true),
    RuleInfo(id: RuleID.cli, title: tr("其他孤儿命令行进程", "Other orphaned command-line processes"), detail: tr("父进程已退出的 node / python / shell 脚本", "node / python / shell scripts whose parent has exited"), defaultMode: .list, cleanable: true),
    RuleInfo(id: RuleID.duplicates, title: tr("同一个父进程下重复启动的实例", "Duplicate instances under one parent"), detail: tr("比如一个会话里有 7 份同样的 MCP", "For example, 7 copies of the same MCP in one session"), defaultMode: .list, cleanable: false),
    RuleInfo(id: RuleID.zombie, title: tr("没被父进程回收的僵尸进程", "Zombie processes their parent never reaped"), detail: tr("已经退出、不占内存；只能通过结束父进程处理", "Already exited and using no memory; only ending the parent clears them"), defaultMode: .list, cleanable: false),
    RuleInfo(id: RuleID.memoryHog, title: tr("占内存很多的进程", "Processes using a lot of memory"), detail: tr("超过设定阈值，重启它通常能把内存还回来", "Over the set threshold; restarting it usually gives the memory back"), defaultMode: .list, cleanable: false),
] }

public func ruleInfo(_ id: String) -> RuleInfo? { ruleCatalog.first { $0.id == id } }

/// When 自动 actually acts for a rule, for the settings screen. Everything else under 自动 still asks first.
public func autoCondition(_ id: String, _ s: Settings) -> String? {
    let agent = tr("；Agent 会话还开着时，先等它闲置\u{00A0}\(Int(s.liveSessionIdleMinutes))\u{00A0}分\u{2060}钟",
                   "; while the agent session is still open, it first waits for \(Int(s.liveSessionIdleMinutes)) min of idle time")
    switch id {
    case RuleID.cli: return tr("自动只处理同目录已重新启动过一份的旧副本；其余放在「仅提示」，需要时手动清理",
                               "Auto only handles old copies that were already restarted in the same folder; the rest stay under “Info only” for you to clean by hand")
    case RuleID.agentTask: return tr("只处理监听端口但没人连的（会话开着时先等闲置\u{00A0}\(Int(s.liveSessionIdleMinutes))\u{00A0}分\u{2060}钟），其余标「建议清理」",
                                     "Only handles ones listening on a port nobody is connected to (while the session is open, after \(Int(s.liveSessionIdleMinutes)) min of idle time); the rest are marked “Clean suggested”")
    case RuleID.appHelper: return tr("自动只处理 App 已经重启过、留下来的旧实例；App 没在运行的照样询问",
                                     "Auto only handles old instances left behind after the app restarted; if the app isn't running, it still asks")
    case RuleID.caffeinate: return tr("运行超过 \(Int(s.caffeinateMaxHours)) 小时、也没在等任何进程时自动结束（时长在下面「判断阈值」里改）",
                                      "Ends it automatically after \(plural(Int(s.caffeinateMaxHours), "hour", "hours")) if it isn't waiting on any process (change the limit under “Thresholds” below)")
    case RuleID.devServer, RuleID.staticServer, RuleID.testRunner, RuleID.mcp, RuleID.headless, RuleID.languageServer:
        return tr("没人用就自动清理", "Cleans up automatically when nobody is using it") + agent
    default: return nil
    }
}

/// One kind of leftover process tree. Kinds are tried in order; the first match wins.
struct Kind {
    let id: String
    let confidence: Confidence
    let matches: (Proc, [Proc]) -> Bool
}

/// `\b` with simple (PCRE-style) word boundaries: the default Unicode rules treat "fake-mcp.js" as one word.
/// A case-insensitive regex. NSRegularExpression (ICU) instead of Swift Regex: these run against every orphan's
/// command line on every scan, and Swift Regex there was most of the app's idle CPU. ICU's `\b` is the simple
/// kind, so "fake-mcp.js" splits at "-" and ".".
public struct Pattern {
    let re: NSRegularExpression
    public init?(_ source: String) {
        guard !source.isEmpty, let re = try? NSRegularExpression(pattern: source, options: [.caseInsensitive]) else { return nil }
        self.re = re
    }
    public func matches(_ s: String) -> Bool {
        re.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }
}

func rx(_ s: String) -> Pattern { Pattern(s)! }
private func any(_ procs: [Proc], _ r: Pattern) -> Bool { procs.contains { r.matches($0.commandLine) } }

let devServerRx = rx(#"\bnext(-server)?\b.*\bdev\b|next-server \(|\bvite\b|webpack(-dev-server| serve)|\bnodemon\b|\btsx watch\b|\b(pnpm|npm|yarn|bun)( run)? dev\b|\b(astro|nuxt|remix|wrangler|mastra|turbo)( run)? dev\b"#)
let staticServerRx = rx(#"http\.server|SimpleHTTPServer|\bhttp-server\b|\blive-server\b|\bserve -s\b"#)
/// Editors start these as children and talk to them over stdio; once the editor is gone nothing can reach them.
let languageServerRx = rx(#"\b(rust-analyzer|gopls|sourcekit-lsp|clangd|jdtls|lua-language-server|typescript-language-server|tsserver(\.js)?|pyright-langserver|basedpyright-langserver|vscode-[a-z-]+-language-server|eslint-language-server|tailwindcss-language-server|yaml-language-server|bash-language-server|zls|kotlin-language-server|metals|elixir-ls|solargraph|intelephense)\b"#)
let testRunnerRx = rx(#"\bvitest\b|\bjest\b|\bmocha\b|playwright test|node .*--test\b|--test-concurrency"#)
let mcpRx = rx(#"[\w.@/-]*-mcp(@|\b)|\bmcp-server\b|\bmcp\b.*--transport"#)
/// Commands that rebuild on file changes. Two of them on the same folder fight over the same output.
let watcherRx = rx(#"--watch\b|\bwatch\b|\bdev\b|\bnodemon\b|\bserve\b"#)
/// Terminal multiplexers hold the user's live sessions: everything under one is work in progress, never a leftover.
private let multiplexers: Set<String> = ["tmux", "screen", "zellij", "abduco", "dtach"]
func isMultiplexer(_ p: Proc) -> Bool { multiplexers.contains(p.name) || multiplexers.contains(p.comm) }

let headlessRx = rx(#"ms-playwright|Chrome for Testing|--headless"#)
/// Services a process uses rather than drives: container/VM backends and databases.
let backendRx = rx(#"OrbStack|com\.docker|Docker\.app|vpnkit|colima|/lima|qemu|\b(mysqld|postgres|redis-server|mongod|clickhouse)\b"#)
private let interpreterNames: Set<String> = ["node", "Python", "python", "ruby", "perl", "bash", "zsh", "sh", "bun", "deno", "java"]
/// Plain name lookup: this runs for every orphan on every scan, and Swift Regex here was most of the idle CPU.
func isInterpreter(_ path: String) -> Bool {
    #if os(Windows)
    guard path.contains(where: { $0 == "/" || $0 == "\\" }) else { return false }
    let name = Substring(executableName(path))
    #else
    guard let slash = path.lastIndex(of: "/") else { return false }
    let name = path[path.index(after: slash)...]
    #endif
    if interpreterNames.contains(String(name)) { return true }
    return name.hasPrefix("python") && name.dropFirst(6).allSatisfy { $0.isNumber || $0 == "." }
}

let kinds: [Kind] = [
    Kind(id: RuleID.appHelper, confidence: .high) { root, _ in
        root.path.contains(".app/Contents/Frameworks/") && !root.path.contains("/XPCServices/")
            && !root.path.contains("crashpad")
    },
    Kind(id: RuleID.headless, confidence: .high) { root, _ in
        headlessRx.matches(root.commandLine) && !root.path.contains("crashpad")
    },
    Kind(id: RuleID.mcp, confidence: .high) { _, tree in any(tree, mcpRx) },
    Kind(id: RuleID.devServer, confidence: .high) { _, tree in any(tree, devServerRx) },
    Kind(id: RuleID.staticServer, confidence: .high) { _, tree in any(tree, staticServerRx) },
    Kind(id: RuleID.testRunner, confidence: .high) { _, tree in any(tree, testRunnerRx) },
    Kind(id: RuleID.languageServer, confidence: .high) { _, tree in any(tree, languageServerRx) },
    Kind(id: RuleID.caffeinate, confidence: .high) { root, _ in root.comm == "caffeinate" },
    Kind(id: RuleID.agentTask, confidence: .medium) { root, tree in
        isInterpreter(root.path) && tree.contains { agentMark($0) != nil }
    },
    Kind(id: RuleID.cli, confidence: .low) { root, _ in isInterpreter(root.path) },
]
