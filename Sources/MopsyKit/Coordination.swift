import Foundation
import MopsyCore

/// A small JSON array kept in a file under the support folder, shared between the menu bar app, the CLI and the MCP
/// server (each its own process). Writes are atomic, the file is owner-only, and a lock file serialises updates.
public final class SharedList<Item: Codable> {
    private let url: URL?
    private var memory: [Item] = []
    private let lock = NSLock()

    /// `url` nil: kept in memory only (tests, read-only snapshots).
    public init(url: URL?) { self.url = url }

    public var all: [Item] {
        lock.lock(); defer { lock.unlock() }
        return load()
    }

    /// Reads, changes and writes the list under a cross-process lock.
    @discardableResult
    public func update<T>(_ body: (inout [Item]) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        #if os(Windows)
        var unlock: (() -> Void)?
        if let url {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            unlock = lockFileExclusive(url.path + ".lock")
        }
        defer { unlock?() }
        #else
        var fd: Int32 = -1
        if let url {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fd = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
            if fd >= 0 { flock(fd, LOCK_EX) }
        }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        #endif
        var items = load()
        let result = body(&items)
        save(items)
        return result
    }

    private func load() -> [Item] {
        guard let url else { return memory }
        guard let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([Item].self, from: data)) ?? []
    }

    private func save(_ items: [Item]) {
        guard let url else { memory = items; return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(items) else { return }
        try? data.write(to: url, options: .atomic)
        #if !os(Windows)
        // Windows: files under %APPDATA% are already the user's alone.
        chmod(url.path, 0o600)
        #endif
    }
}

// MARK: - Tasks agents register

/// Work an AI agent told Mopsy about before starting it: what it is, how much memory it expects, how important it is.
/// Mopsy shows it by name, and the steward pauses low-priority work first when memory runs out.
public struct AgentTask: Codable, Identifiable, Equatable {
    public enum Priority: String, Codable, CaseIterable { case low, normal, high }
    public let id: String
    public var name: String
    public var agent: String
    /// The task's root process, once the agent knows it. Identity-checked: a recycled pid never matches.
    public var process: ProcIdentity?
    public var expectedBytes: UInt64?
    public var priority: Priority
    public var note: String?
    public let registeredAt: Date
    public var heartbeatAt: Date

    public init(name: String, agent: String, process: ProcIdentity? = nil, expectedBytes: UInt64? = nil,
                priority: Priority = .normal, note: String? = nil, now: Date = Date()) {
        id = "task-" + UUID().uuidString.prefix(8).lowercased()
        self.name = name; self.agent = agent; self.process = process; self.expectedBytes = expectedBytes
        self.priority = priority; self.note = note; registeredAt = now; heartbeatAt = now
    }
}

public final class AgentTaskStore {
    /// A registration without a heartbeat for this long, and without a live process, is forgotten.
    public static let staleAfter: TimeInterval = 30 * 60
    public let list: SharedList<AgentTask>
    public init(url: URL? = Paths.supportDir.appendingPathComponent("agent-tasks.json")) { list = SharedList(url: url) }

    /// Live registrations only: a task whose process exited, or that went quiet without a process, is dropped.
    public func live(now: Date = Date(), isAlive: (ProcIdentity) -> Bool = MopsyCore.isAlive) -> [AgentTask] {
        list.update { items in
            items.removeAll { t in
                if let p = t.process { return !isAlive(p) }
                return now.timeIntervalSince(t.heartbeatAt) > Self.staleAfter
            }
            return items
        }
    }

    public func register(_ t: AgentTask) -> AgentTask { list.update { $0.append(t) }; return t }

    @discardableResult
    public func heartbeat(_ id: String, process: ProcIdentity? = nil, now: Date = Date()) -> AgentTask? {
        list.update { items in
            guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
            items[i].heartbeatAt = now
            if let process { items[i].process = process }
            return items[i]
        }
    }

    @discardableResult
    public func release(_ id: String) -> Bool { list.update { items in
        let before = items.count
        items.removeAll { $0.id == id }
        return items.count != before
    } }
}

// MARK: - Actions waiting for the user

/// An action an agent asked for that needs a person: it waits in the menu bar until the user approves or denies it.
public struct PendingAction: Codable, Identifiable, Equatable {
    public enum Status: String, Codable { case pending, approved, denied, done, failed, expired }
    public let id: String
    public let resourceID: String
    public let action: String
    public let actionTitle: String
    public let resourceTitle: String
    public let risk: RiskTier
    public let agent: String
    /// Why the agent wants it, in its own words.
    public let reason: String?
    public let createdAt: Date
    public var status: Status
    public var outcome: String?
    public var decidedAt: Date?

    public init(resourceID: String, action: String, actionTitle: String, resourceTitle: String, risk: RiskTier,
                agent: String, reason: String?, now: Date = Date()) {
        id = "req-" + UUID().uuidString.prefix(8).lowercased()
        self.resourceID = resourceID; self.action = action; self.actionTitle = actionTitle
        self.resourceTitle = resourceTitle; self.risk = risk; self.agent = agent; self.reason = reason
        createdAt = now; status = .pending
    }
}

public final class PendingActionStore {
    /// Unanswered requests expire: the situation an agent asked about has usually changed by then.
    public static let expireAfter: TimeInterval = 30 * 60
    /// Answered requests are kept a while so the agent can read the result, then dropped.
    public static let keepAnsweredFor: TimeInterval = 24 * 3600
    public let list: SharedList<PendingAction>
    public init(url: URL? = Paths.supportDir.appendingPathComponent("pending-actions.json")) { list = SharedList(url: url) }

    public func all(now: Date = Date()) -> [PendingAction] {
        list.update { items in
            for i in items.indices where items[i].status == .pending && now.timeIntervalSince(items[i].createdAt) > Self.expireAfter {
                items[i].status = .expired
                items[i].decidedAt = now
            }
            items.removeAll { $0.status != .pending && now.timeIntervalSince($0.decidedAt ?? $0.createdAt) > Self.keepAnsweredFor }
            return items
        }
    }

    public var waiting: [PendingAction] { all().filter { $0.status == .pending } }

    /// A duplicate of a request still waiting returns the existing one instead of queueing it twice.
    public func add(_ p: PendingAction) -> PendingAction {
        list.update { items in
            if let same = items.first(where: { $0.status == .pending && $0.resourceID == p.resourceID && $0.action == p.action }) { return same }
            items.append(p)
            return p
        }
    }

    public func get(_ id: String) -> PendingAction? { all().first { $0.id == id } }

    @discardableResult
    public func set(_ id: String, status: PendingAction.Status, outcome: String? = nil, now: Date = Date()) -> PendingAction? {
        list.update { items in
            guard let i = items.firstIndex(where: { $0.id == id }) else { return nil }
            items[i].status = status
            items[i].outcome = outcome ?? items[i].outcome
            items[i].decidedAt = now
            return items[i]
        }
    }
}
