import Foundation
import MopsyCore
import MopsyKit
import MopsySteward

/// `mopsy steward`: the AI agent sessions running here and what the steward recently did about them.
/// `mopsy steward tell N "text"`: leave session N a message; it reaches the agent with its next hook or tool reply.
enum StewardCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "steward" else { return nil }
        let sessions = agentSessions(ProcTable.snapshot(.full))
        if args.dropFirst().first == "tell" {
            let rest = Array(args.dropFirst(2))
            guard rest.count >= 2, let n = Int(rest[0]), n >= 1, n <= sessions.count else {
                print(tr("用法：mopsy steward tell 编号 \"要说的话\"（编号见 mopsy steward）", "Usage: mopsy steward tell N \"message\" (N from mopsy steward)"))
                return 2
            }
            let s = sessions[n - 1]
            let text = rest.dropFirst().joined(separator: " ")
            Steward.tell(session: s.id, name: name(s), text: text, from: "the user")
            print(tr("已留言给 \(name(s))：它下一次调用 Mopsy（hook 或工具）时会收到。", "Left \(name(s)) a message: it gets it with its next Mopsy hook or tool call."))
            return 0
        }
        let s = Settings.load()
        print(tr("内存快用完时对 agent 重活的处理：\(s.stewardMode.rawValue)（mopsy config steward.mode 修改）", "When memory is nearly gone and an agent starts heavy work: \(s.stewardMode.rawValue) (change with mopsy config steward.mode)"))
        print(tr("\n正在运行的 agent 会话：", "\nAgent sessions running:"))
        if sessions.isEmpty { print(tr("  没有", "  none")) }
        for (i, a) in sessions.enumerated() {
            print("  \(i + 1). \(name(a))  \(formatBytes(a.bytes))  pid \(a.root.pid)")
        }
        let events = StewardLog().recent(15)
        print(tr("\n最近的协调记录：", "\nRecent coordination:"))
        if events.isEmpty { print(tr("  还没有。装了 Mopsy 的 hook（mopsy mcp install）之后，内存紧张时拦下或放行的重活会记在这里。", "  None yet. With Mopsy's hooks (mopsy mcp install), heavy work held back or let through while memory is tight shows up here.")) }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        for e in events { print("  \(f.string(from: e.at))  \(e.summary)") }
        return 0
    }

    static func name(_ s: AgentSession) -> String {
        let folder = (s.root.cwd as NSString).lastPathComponent
        return [s.profile.name, s.label, folder.isEmpty || folder == "/" ? nil : folder].compactMap { $0 }.joined(separator: " · ")
    }
}
