import Foundation
import MopsyCore
import MopsyKit

/// One machine the panel can show: this one, a server over SSH, or a made-up one in the demo.
public protocol HostConnection: AnyObject {
    func call(_ path: String, body: [String: Any]?, timeout: TimeInterval) throws -> (Int, [String: Any])
}

extension RemoteSession: HostConnection {}

/// The servers `mopsy remote` knows, for the panel: a summary of each (refreshed in the background, all machines
/// at once) and the panel API of any one of them, through an SSH session that stays open while the panel runs.
public final class RemoteHub {
    public struct Entry {
        public var status = "connecting"  // connecting, ok, error
        public var error: String?
        public var summary: [String: Any] = [:]
        public var updatedAt = Date.distantPast
        public var refreshing = false
    }

    let store: RemoteHostStore
    private let connect: (RemoteHost) throws -> HostConnection
    private let lock = NSLock()
    private var connections: [String: HostConnection] = [:]
    private var entries: [String: Entry] = [:]
    private let refreshEvery: TimeInterval

    public init(store: RemoteHostStore = RemoteHostStore(), refreshEvery: TimeInterval = 15,
                connect: @escaping (RemoteHost) throws -> HostConnection = { try RemoteSession($0) }) {
        self.store = store; self.connect = connect; self.refreshEvery = refreshEvery
    }

    // MARK: Summaries

    /// Every server with its latest summary; stale ones are refreshed in the background.
    public func hosts() -> [[String: Any]] {
        let all = store.all
        lock.lock()
        var due: [RemoteHost] = []
        for h in all {
            var e = entries[h.name] ?? Entry()
            if !e.refreshing && Date().timeIntervalSince(e.updatedAt) >= refreshEvery { e.refreshing = true; due.append(h) }
            entries[h.name] = e
        }
        entries = entries.filter { name, _ in all.contains { $0.name == name } }
        let snapshot = entries
        lock.unlock()
        for h in due { DispatchQueue.global(qos: .utility).async { self.refresh(h) } }
        return all.map { h in
            let e = snapshot[h.name] ?? Entry()
            var d: [String: Any] = ["name": h.name, "target": h.target, "status": e.status, "summary": e.summary]
            if let err = e.error { d["error"] = err }
            return d
        }
    }

    /// Waits until every server has an answer or failed; for tests and `mopsy remote`.
    public func refreshAll() {
        DispatchQueue.concurrentPerform(iterations: store.all.count) { i in refresh(store.all[i]) }
    }

    func refresh(_ h: RemoteHost) {
        var e = Entry()
        do {
            // A server that just started has no collection yet; wait a little for its first one.
            var (status, state) = try call(h, "/api/state", body: nil, timeout: 45)
            let deadline = Date().addingTimeInterval(30)
            while status == 200, state["scanning"] as? Bool == true, (state["groups"] as? [Any])?.isEmpty ?? true, Date() < deadline {
                Thread.sleep(forTimeInterval: 2)
                (status, state) = try call(h, "/api/state", body: nil, timeout: 45)
            }
            if status == 200 { e.status = "ok"; e.summary = Self.summary(state) }
            else { e.status = "error"; e.error = state["error"] as? String ?? "HTTP \(status)" }
        } catch {
            e.status = "error"; e.error = String(describing: error)
        }
        e.updatedAt = Date()
        lock.lock(); entries[h.name] = e; lock.unlock()
    }

    /// What the overview card shows, from a full panel state.
    public static func summary(_ state: [String: Any]) -> [String: Any] {
        let m = state["machine"] as? [String: Any] ?? [:]
        let groups = state["groups"] as? [[String: Any]] ?? []
        let leftovers = groups.first { $0["plugin"] as? String == "leftovers" }?["resources"] as? [[String: Any]] ?? []
        let tasks = groups.first { $0["plugin"] as? String == "jobs" }?["resources"] as? [[String: Any]] ?? []
        func n(_ v: Any?) -> UInt64 { (v as? NSNumber)?.uint64Value ?? 0 }
        return ["memory_used": n(m["memory_used"]), "memory_total": n(m["memory_total"]), "swap_used": n(m["swap_used"]),
                "swap_total": n(m["swap_total"]), "paging": n(m["paging"]), "risk": m["risk"] ?? "none",
                "headline": m["headline"] ?? "", "leftovers": leftovers.count,
                "leftover_bytes": leftovers.reduce(UInt64(0)) { $0 + n($1["memory"]) }, "tasks": tasks.count,
                "pending": (state["pending"] as? [Any])?.count ?? 0, "platform": state["platform"] ?? "",
                "version": state["version"] ?? "", "scanning": state["scanning"] as? Bool ?? false]
    }

    // MARK: Calls

    /// One panel API call on a server. A broken session is reopened once.
    public func call(_ name: String, _ path: String, body: [String: Any]?, timeout: TimeInterval = 60) throws -> (Int, [String: Any]) {
        guard let h = store.all.first(where: { $0.name == name }) else { return (404, ["error": tr("没有这台机器", "No such machine")]) }
        return try call(h, path, body: body, timeout: timeout)
    }

    func call(_ h: RemoteHost, _ path: String, body: [String: Any]?, timeout: TimeInterval) throws -> (Int, [String: Any]) {
        for attempt in 0..<2 {
            let c = try connection(h, fresh: attempt > 0)
            do { return try c.call(path, body: body, timeout: timeout) } catch {
                lock.lock(); connections[h.name] = nil; lock.unlock()
                if attempt == 1 { throw error }
            }
        }
        throw RemoteSession.Failure.timedOut
    }

    private func connection(_ h: RemoteHost, fresh: Bool) throws -> HostConnection {
        lock.lock()
        if !fresh, let c = connections[h.name], (c as? RemoteSession)?.isAlive ?? true { lock.unlock(); return c }
        lock.unlock()
        let c = try connect(h)
        lock.lock(); connections[h.name] = c; lock.unlock()
        return c
    }

    // MARK: Managing the list

    public func add(name: String, target: String) -> (Int, [String: Any]) {
        guard RemoteHost.isValidName(name) else { return (400, ["error": tr("名字只能用字母、数字和 - _ .", "Names may only use letters, digits and - _ .")]) }
        let t = target.isEmpty ? name : target
        guard RemoteHost.isValidTarget(t) else { return (400, ["error": tr("SSH 地址格式不对", "Not a valid SSH target")]) }
        let h = RemoteHost(name: name, target: t)
        store.save(h)
        lock.lock(); connections[name] = nil; entries[name] = nil; lock.unlock()
        refresh(h)
        lock.lock(); let e = entries[name] ?? Entry(); lock.unlock()
        var out: [String: Any] = ["name": name, "status": e.status]
        if let err = e.error { out["error"] = err }
        if let err = e.error, err == RemoteSession.Failure.notInstalled.description { out["not_installed"] = true }
        return (200, out)
    }

    public func remove(_ name: String) -> (Int, [String: Any]) {
        lock.lock(); (connections.removeValue(forKey: name) as? RemoteSession)?.close(); entries[name] = nil; lock.unlock()
        return store.remove(name) ? (200, ["removed": name]) : (404, ["error": tr("没有这台机器", "No such machine")])
    }

    /// Runs the official installer on the server. The page asks the user first.
    public func install(_ name: String) -> (Int, [String: Any]) {
        guard let h = store.all.first(where: { $0.name == name }), RemoteHost.isValidTarget(h.target) else {
            return (404, ["error": tr("没有这台机器", "No such machine")])
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: RemoteSession.sshPath)
        p.arguments = ["-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "--", h.target,
                       "curl -fsSL \(Self.installerURL) | bash -s -- --no-launch"]
        p.standardOutput = FileHandle.nullDevice
        let err = Pipe()
        p.standardError = err
        do { try p.run() } catch { return (500, ["error": String(describing: error)]) }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let why = String(decoding: err.fileHandleForReading.availableData.suffix(300), as: UTF8.self)
            return (500, ["error": tr("安装失败：", "Install failed: ") + why])
        }
        lock.lock(); connections[name] = nil; lock.unlock()
        refresh(h)
        return (200, ["installed": name])
    }

    public static let installerURL = "https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh"
}
