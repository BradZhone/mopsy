import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel

/// The servers from `mopsy remote`, read from `RemoteHub` as the Mac panel's servers section does: a summary row
/// each, and for an opened one its agents' requests and leftovers with the actions the web panel offers.
public enum Servers {
    public struct Server: Identifiable, Equatable {
        public var name: String, target: String, status: String, error: String?
        public var memoryUsed: UInt64, memoryTotal: UInt64
        public var risk: String
        public var leftovers: Int, leftoverBytes: UInt64, pending: Int
        public var id: String { name }

        public var level: Sections.Level {
            if status == "error" { return .critical }
            return risk == "critical" ? .critical : risk == "high" ? .warning : .ok
        }

        /// The row's middle text.
        public var summary: String {
            switch status {
            case "ok":
                let free = formatBytes(leftoverBytes)
                switch (leftovers > 0, pending > 0) {
                case (true, true):
                    return tr("\(leftovers) 个残留 · 可腾出 \(free) · \(pending) 个等你批准",
                              "\(plural(leftovers, "leftover", "leftovers")) · \(free) to free · \(pending) waiting")
                case (true, false):
                    return tr("\(leftovers) 个残留 · 可腾出 \(free)", "\(plural(leftovers, "leftover", "leftovers")) · \(free) to free")
                case (false, true):
                    return tr("没有残留 · \(pending) 个等你批准", "No leftovers · \(pending) waiting")
                case (false, false):
                    return tr("没有残留", "No leftovers")
                }
            case "error": return error ?? tr("连不上", "Unreachable")
            default: return tr("连接中…", "Connecting…")
            }
        }
    }

    /// One thing to act on, on an opened server.
    public struct Item: Identifiable, Equatable {
        public enum Kind: Equatable { case request(agent: String), leftover(action: String, title: String) }
        /// A leftover's title, or a request's action ("End"); `resource` is what a request acts on.
        public var id: String, title: String, subtitle: String?, memory: UInt64
        public var resource = ""
        public var kind: Kind
        public var risk: Int

        /// The row's text: a request as one sentence, so it translates whole.
        public var text: String {
            if case .request(let agent) = kind { return tr("\(agent)：\(title)「\(resource)」", "\(agent): \(title) “\(resource)”") }
            return title
        }
    }

    public static func servers(_ hosts: [[String: Any]]) -> [Server] {
        hosts.map { h in
            let s = h["summary"] as? [String: Any] ?? [:]
            func n(_ k: String) -> UInt64 { (s[k] as? NSNumber)?.uint64Value ?? 0 }
            return Server(name: h["name"] as? String ?? "?", target: h["target"] as? String ?? "", status: h["status"] as? String ?? "connecting",
                          error: h["error"] as? String, memoryUsed: n("memory_used"), memoryTotal: n("memory_total"), risk: s["risk"] as? String ?? "none",
                          leftovers: Int(n("leftovers")), leftoverBytes: n("leftover_bytes"), pending: Int(n("pending")))
        }
    }

    /// From a server's full `/api/state`: its requests, then its first leftovers.
    public static func items(_ state: [String: Any], leftoverLimit: Int = 8) -> [Item] {
        let groups = state["groups"] as? [[String: Any]] ?? []
        let leftovers = groups.first { $0["plugin"] as? String == "leftovers" }?["resources"] as? [[String: Any]] ?? []
        var items: [Item] = (state["pending"] as? [[String: Any]] ?? []).compactMap { p in
            guard let id = p["id"] as? String else { return nil }
            return Item(id: id, title: p["action_title"] as? String ?? "", subtitle: p["reason"] as? String, memory: 0,
                        resource: p["resource_title"] as? String ?? "", kind: .request(agent: p["agent"] as? String ?? "agent"),
                        risk: (p["risk"] as? NSNumber)?.intValue ?? 2)
        }
        items += leftovers.prefix(leftoverLimit).compactMap { r in
            guard let id = r["id"] as? String, let a = (r["actions"] as? [[String: Any]])?.first, let aid = a["id"] as? String else { return nil }
            return Item(id: id, title: r["title"] as? String ?? id, subtitle: r["subtitle"] as? String,
                        memory: (r["memory"] as? NSNumber)?.uint64Value ?? 0,
                        kind: .leftover(action: aid, title: a["title"] as? String ?? aid), risk: (a["risk"] as? NSNumber)?.intValue ?? 2)
        }
        return items
    }

    /// The panel API call an item's button makes, with the body the web panel sends. `confirmed` is the user's own
    /// confirmation, which every leftover and every destructive request takes first.
    public static func request(for item: Item, approve: Bool = true) -> (path: String, body: [String: Any]) {
        switch item.kind {
        case .leftover(let action, _): return ("/api/act", ["id": item.id, "action": action, "confirmed": true])
        case .request: return (approve ? "/api/approve" : "/api/deny", ["id": item.id, "confirmed": approve && item.risk >= RiskTier.destructive.rawValue])
        }
    }

    public static func needsConfirmation(_ item: Item, approve: Bool) -> Bool {
        switch item.kind {
        case .leftover: return true
        case .request: return approve && item.risk >= RiskTier.destructive.rawValue
        }
    }

    public static func confirmation(_ item: Item, on server: String) -> Sections.Confirmation {
        switch item.kind {
        case .leftover(_, let title):
            return Sections.Confirmation(question: tr("在 \(server) 上\(title)「\(item.title)」？", "\(title) “\(item.title)” on \(server)?"),
                                         detail: item.memory > 0 ? tr("约占 \(formatBytes(item.memory))。之后需要的话可以重新启动它。", "Uses about \(formatBytes(item.memory)). You can start it again later if you need it.") : "",
                                         button: title, destructive: item.risk >= RiskTier.destructive.rawValue)
        case .request:
            return Sections.Confirmation(question: item.text, detail: tr("这是 agent 请求的操作，可能会丢失未保存的数据。", "An agent asked for this. It can lose unsaved data."),
                                         button: tr("批准", "Approve"), destructive: true)
        }
    }

    /// The reply's message, as the toast line shows it.
    public static func message(_ reply: [String: Any]) -> String {
        reply["message"] as? String ?? reply["error"] as? String ?? (reply["status"] as? String ?? "")
    }
}
