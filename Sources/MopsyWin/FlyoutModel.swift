import Foundation
import MopsyCore
import MopsyKit

/// What a flyout button does. The flyout's owner runs it through `Panel` (or `RemoteHub` for a server), the same
/// broker, confirmations and stores as the web panel.
public enum FlyoutCommand: Equatable {
    /// A resource's action. `confirmed` only after the flyout's own confirm step.
    case act(id: String, action: String, confirmed: Bool)
    /// "Clean all": the leftovers shown, each ended with the confirmation the user just gave.
    case clean(ids: [String])
    case answer(id: String, approve: Bool, confirmed: Bool)
    case toggleServer(String)
    case serverAct(server: String, id: String, action: String)
    case serverAnswer(server: String, id: String, approve: Bool, confirmed: Bool)
    /// Leaves a confirm step.
    case cancel
    case openWeb, quit
}

public struct FlyoutButton: Equatable {
    public enum Style: Equatable { case normal, primary, danger, row }
    /// Stable while the button is shown: hover, focus and the confirm step are keyed by it.
    public var key: String
    public var label: String
    public var command: FlyoutCommand
    public var style: Style = .normal
    /// Set when the button first asks: pressing it shows this question with Yes and Cancel instead of acting.
    public var confirm: String?
    public var enabled = true

    public init(_ key: String, _ label: String, _ command: FlyoutCommand, style: Style = .normal, confirm: String? = nil, enabled: Bool = true) {
        self.key = key; self.label = label; self.command = command; self.style = style; self.confirm = confirm; self.enabled = enabled
    }
}

/// What the user is doing in the flyout, kept between refreshes.
public struct FlyoutState: Equatable {
    /// The button whose confirm step is showing.
    public var confirming: String?
    /// Rows with an action in flight, by the key of the button that started it.
    public var busy: Set<String> = []
    /// The latest action's outcome.
    public var status: String?
    public var openedServer: String?
    public var hover: String?
    public var pressed: String?
    public var focus: String?
    /// True once the keyboard was used, so the focus ring shows (not for mouse clicks).
    public var focusVisible = false
    public var scroll: Double = 0

    public init() {}

    /// A click (or Enter) on `b`. Returns the command to run, or nil when the press only changed the flyout itself:
    /// it opened a confirm step, or cancelled one.
    public mutating func press(_ b: FlyoutButton) -> FlyoutCommand? {
        guard b.enabled else { return nil }
        if b.confirm != nil {
            confirming = b.key
            return nil
        }
        confirming = nil
        switch b.command {
        case .cancel: return nil
        case .toggleServer(let name):
            openedServer = openedServer == name ? nil : name
            return b.command
        case .openWeb, .quit: return b.command
        case .act, .clean, .answer, .serverAct, .serverAnswer:
            busy.insert(Self.origin(b.key))
            return b.command
        }
    }

    /// The button an action started from: a confirm step's Yes stands for the button that asked.
    public static func origin(_ key: String) -> String { key.hasPrefix("yes:") ? String(key.dropFirst(4)) : key }
}

/// A server from `mopsy remote`, from `RemoteHub.hosts()`; the same fields the Mac panel's servers section reads.
public struct FlyoutServer: Equatable {
    public var name, target, status: String
    public var error: String?
    public var memoryUsed: UInt64 = 0, memoryTotal: UInt64 = 0
    public var risk = "none"
    public var leftovers = 0, pending = 0

    public init(_ h: [String: Any]) {
        let s = h["summary"] as? [String: Any] ?? [:]
        func n(_ k: String) -> UInt64 { (s[k] as? NSNumber)?.uint64Value ?? 0 }
        name = h["name"] as? String ?? "?"; target = h["target"] as? String ?? ""; status = h["status"] as? String ?? "connecting"
        error = h["error"] as? String
        memoryUsed = n("memory_used"); memoryTotal = n("memory_total"); risk = s["risk"] as? String ?? "none"
        leftovers = Int(n("leftovers")); pending = Int(n("pending"))
    }
}

/// One thing to act on in an opened server: an agent's request or a leftover.
public struct FlyoutServerItem: Equatable {
    public enum Kind: Equatable { case request(agent: String), leftover(action: String, title: String) }
    public var id, title: String
    public var subtitle: String?
    public var memory: UInt64
    public var kind: Kind
    public var risk: Int

    /// From a server's `/api/state`: its requests, then up to eight leftovers.
    public static func items(_ state: [String: Any]) -> [FlyoutServerItem] {
        let groups = state["groups"] as? [[String: Any]] ?? []
        let leftovers = groups.first { $0["plugin"] as? String == "leftovers" }?["resources"] as? [[String: Any]] ?? []
        var out: [FlyoutServerItem] = (state["pending"] as? [[String: Any]] ?? []).compactMap { p in
            guard let id = p["id"] as? String else { return nil }
            let action = p["action_title"] as? String ?? "", resource = p["resource_title"] as? String ?? ""
            return FlyoutServerItem(id: id, title: tr("\(action)「\(resource)」", "\(action) “\(resource)”"), subtitle: p["reason"] as? String,
                                    memory: 0, kind: .request(agent: p["agent"] as? String ?? "agent"), risk: (p["risk"] as? NSNumber)?.intValue ?? 2)
        }
        out += leftovers.prefix(8).compactMap { r in
            guard let id = r["id"] as? String, let a = (r["actions"] as? [[String: Any]])?.first, let aid = a["id"] as? String else { return nil }
            return FlyoutServerItem(id: id, title: r["title"] as? String ?? id, subtitle: r["subtitle"] as? String,
                                    memory: (r["memory"] as? NSNumber)?.uint64Value ?? 0,
                                    kind: .leftover(action: aid, title: a["title"] as? String ?? aid), risk: (a["risk"] as? NSNumber)?.intValue ?? 2)
        }
        return out
    }
}

/// The outcome line for several leftovers ended at once, as the Linux tray words it.
public func cleanMessage(_ outcomes: [ActionOutcome]) -> String {
    if outcomes.count == 1 { return outcomes[0].message }
    let done = outcomes.filter(\.succeeded).count, freed = outcomes.reduce(UInt64(0)) { $0 + $1.freedBytes }
    let failed = outcomes.count - done
    if failed == 0 { return tr("已清理 \(done) 项，约 \(formatBytes(freed))", "Cleaned up \(plural(done, "item", "items")), about \(formatBytes(freed))") }
    return tr("已清理 \(done) 项，约 \(formatBytes(freed))；\(failed) 项失败",
              "Cleaned up \(plural(done, "item", "items")), about \(formatBytes(freed)); \(failed) failed")
}
