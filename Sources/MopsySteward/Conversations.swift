import Foundation
import MopsyCore
import MopsyKit

/// The assistant's conversations, kept so a follow-up has its context and the user can read back what was said and
/// done. One owner-only JSON file shared by the app and `mopsy ask`; the oldest go first past the limits.
public struct Conversation: Codable, Identifiable, Equatable {
    public let id: String
    public var title: String
    public let created: Date
    public var updated: Date
    public var turns: [Turn]

    public init(title: String, at: Date = Date()) {
        id = "conv-" + UUID().uuidString.prefix(8).lowercased()
        self.title = title; created = at; updated = at; turns = []
    }

    /// What the model sees of earlier turns: the questions and answers, not the tool output (stale by now anyway).
    public var history: [ChatMessage] {
        turns.suffix(Self.contextTurns).compactMap { t in
            guard !t.text.isEmpty, t.error == nil else { return nil }
            return ChatMessage(role: t.role == .user ? .user : .assistant, text: t.text)
        }
    }

    public static let contextTurns = 12
}

public struct Turn: Codable, Identifiable, Equatable {
    public enum Role: String, Codable { case user, assistant }
    public let id: String
    public let role: Role
    public var text: String
    public let at: Date
    /// The tools it used, in order, for the "looked at …" line.
    public var steps: [Step]
    /// Actions it recommends, shown as buttons; the user decides.
    public var suggestions: [SuggestedAction]
    public var tokens: Int
    public var error: String?

    public init(role: Role, text: String, at: Date = Date(), steps: [Step] = [], suggestions: [SuggestedAction] = [], tokens: Int = 0, error: String? = nil) {
        id = "turn-" + UUID().uuidString.prefix(8).lowercased()
        self.role = role; self.text = text; self.at = at; self.steps = steps; self.suggestions = suggestions; self.tokens = tokens; self.error = error
    }
}

/// One tool call, as the user sees it.
public struct Step: Codable, Equatable {
    public let tool: String
    /// The arguments, short ("plugin: leftovers").
    public let detail: String
    public init(tool: String, detail: String) { self.tool = tool; self.detail = detail }

    /// "Checked memory", "Listed what can be cleaned"…
    public var label: String {
        switch tool {
        case "briefing": return tr("看了一眼这台电脑", "Took a look at this computer")
        case "status": return tr("看了内存和换页", "Checked memory and paging")
        case "list_resources": return detail.isEmpty ? tr("列出了所有资源", "Listed everything running") : tr("列出了 \(detail)", "Listed \(detail)")
        case "explain": return tr("查看了一项的详情", "Looked at one item in detail")
        case "can_start": return tr("估算了能不能再跑一个任务", "Checked room for another task")
        case "list_tasks": return tr("看了 agent 登记的任务", "Checked tasks agents registered")
        case "request_action": return tr("动手处理了一项", "Took an action")
        case "get_request": return tr("查了请求的状态", "Checked a request")
        case "suggest_action": return tr("给出了一个建议", "Suggested an action")
        case "remember": return tr("记住了一件事", "Remembered something")
        case "forget": return tr("删掉了一条记忆", "Forgot something")
        case "message_agent": return tr("给一个 agent 留了话", "Left a message for an agent")
        default: return tool
        }
    }
}

/// An action the assistant recommends: a button the user can press, going through the same broker and confirmation
/// as everywhere else.
public struct SuggestedAction: Codable, Equatable, Identifiable {
    public var id: String { resourceID + "/" + action }
    public let resourceID: String
    public let action: String
    public let title: String
    public let actionTitle: String
    public let reason: String
    public let risk: Int
    public let memory: UInt64

    public init(resourceID: String, action: String, title: String, actionTitle: String, reason: String, risk: Int, memory: UInt64) {
        self.resourceID = resourceID; self.action = action; self.title = title; self.actionTitle = actionTitle
        self.reason = reason; self.risk = risk; self.memory = memory
    }
}

public final class ConversationStore {
    let list: SharedList<Conversation>
    public static let maxConversations = 50, maxTurns = 60

    public init(url: URL? = Paths.supportDir.appendingPathComponent("assistant-conversations.json")) {
        list = SharedList(url: url)
    }

    /// Newest first.
    public var all: [Conversation] { list.all.sorted { $0.updated > $1.updated } }
    public func get(_ id: String) -> Conversation? { list.all.first { $0.id == id } }

    /// Creates a conversation titled after its first question.
    @discardableResult
    public func start(_ question: String) -> Conversation {
        var title = question.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        if title.count > 40 { title = String(title.prefix(39)) + "…" }
        let c = Conversation(title: title.isEmpty ? tr("新对话", "New chat") : title)
        list.update { items in
            items.append(c)
            if items.count > Self.maxConversations {
                items.sort { $0.updated > $1.updated }
                items.removeLast(items.count - Self.maxConversations)
            }
        }
        return c
    }

    public func append(_ turn: Turn, to id: String) {
        list.update { items in
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            items[i].turns.append(turn)
            if items[i].turns.count > Self.maxTurns { items[i].turns.removeFirst(items[i].turns.count - Self.maxTurns) }
            items[i].updated = turn.at
        }
    }

    public func delete(_ id: String) { list.update { $0.removeAll { $0.id == id } } }
    public func deleteAll() { list.update { $0.removeAll() } }
}
