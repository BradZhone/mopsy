import Foundation
#if canImport(Glibc)
import Glibc
#endif
import MopsyCore
import MopsyKit

/// The local web panel's API: what the menu bar panel shows, for systems without one (Linux, later Windows) and for
/// a Mac reached over SSH. It runs as the user, through the same `ActionBroker` as the app and CLI, so it can do
/// exactly what the user could do in the menu bar: actions above 可撤销 need a confirmation the page asks for, and
/// agents' requests wait here for approval.
///
/// Only the browser tab Mopsy opened can use it: every API call needs the token from the URL Mopsy printed (a new
/// one each start), the Host header must name the loopback address (so a web page can't reach it through DNS
/// rebinding), and cross-origin requests are refused.
public final class Panel {
    public let token: String
    public var port: UInt16 = 0
    let registry: PluginRegistry
    let broker: ActionBroker
    let settings: () -> Settings
    let pending: PendingActionStore
    let tasks: AgentTaskStore
    let machine: Machine
    let version: String
    /// One request at a time.
    private let work = DispatchQueue(label: "mopsy.panel")
    /// Collections run here, one at a time and off the request path: a full pass can take many seconds on a busy
    /// machine (disk sizes, two process snapshots for CPU), and the page shows the last result meanwhile.
    private let scan = DispatchQueue(label: "mopsy.panel.scan")
    private let lock = NSLock()
    private var cached: (at: Date, resources: [Resource], failures: [String: String])?
    private var scanning = false
    /// Servers managed over SSH (`mopsy remote`), shown next to this machine. Nil: this machine only.
    public var hub: RemoteHub?
    /// Where each full collection is also written, for another process to show at once (the tray writes it; the
    /// Linux desktop panel, started on a click, reads it while its own first pass runs). Owner-only.
    public var sharedCollection: URL?
    public static var sharedCollectionFile: URL { Paths.supportDir.appendingPathComponent("panel-collection.json") }

    struct Shared: Codable { let at: Date; let resources: [Resource]; let failures: [String: String] }

    /// Machine reads, swappable for the demo and tests.
    public struct Machine {
        public var stats: () -> SystemStats
        public var paging: () -> Double
        public var uptime: () -> TimeInterval
        public var collect: (PluginRegistry, Settings, Set<String>?) -> PluginRegistry.Collection

        public static func live() -> Machine {
            let sampler = PagingSampler()
            return Machine(stats: SystemStats.read, paging: { sampler.sample(SystemStats.read()) }, uptime: { systemUptime() },
                           collect: { registry, s, only in registry.collect(CollectContext(settings: s), only: only) })
        }
    }

    public init(registry: PluginRegistry, settings: @escaping () -> Settings = { Settings.load() }, journal: Journal? = Journal(),
                pending: PendingActionStore = PendingActionStore(), tasks: AgentTaskStore = AgentTaskStore(),
                machine: Machine = .live(), version: String = "dev", token: String = Panel.newToken()) {
        self.registry = registry
        self.settings = settings
        self.broker = ActionBroker(registry: registry, settings: settings, journal: journal)
        self.pending = pending; self.tasks = tasks; self.machine = machine; self.version = version; self.token = token
    }

    /// 32 random bytes, hex.
    public static func newToken() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }

    public var url: String { "http://127.0.0.1:\(port)/#token=\(token)" }

    // MARK: Routing

    public func handle(_ req: HTTPRequest) -> HTTPResponse {
        let hosts = ["127.0.0.1:\(port)", "localhost:\(port)"]
        guard let host = req.headers["host"], hosts.contains(host.lowercased()) else { return .error(403, "Wrong Host header") }
        if let origin = req.headers["origin"], !hosts.map({ "http://" + $0 }).contains(origin.lowercased()) {
            return .error(403, "Cross-origin requests are not accepted")
        }
        if !req.path.hasPrefix("/api/") {
            guard req.method == "GET" else { return .error(405, "GET only") }
            return PanelAssets.response(for: req.path) ?? .error(404, "Not found")
        }
        guard Self.same(req.headers["x-mopsy-token"] ?? "", token) else { return .error(401, "Missing or wrong token; open the address mopsy panel printed") }
        if req.method == "POST" {
            guard (req.headers["content-type"] ?? "").lowercased().hasPrefix("application/json") else { return .error(400, "JSON body required") }
        }
        let body = (try? JSONSerialization.jsonObject(with: req.body.isEmpty ? Data("{}".utf8) : req.body)) as? [String: Any] ?? [:]
        if req.path.hasPrefix("/api/hosts") || req.path.hasPrefix("/api/h/") { return hostRoute(req, body) }
        return work.sync {
            switch (req.method, req.path) {
            case ("GET", "/api/state"): return .json(state())
            case ("POST", "/api/act"):
                guard let id = body["id"] as? String, let action = body["action"] as? String else { return .error(400, "id and action are required") }
                return .json(act(id, action, confirmed: body["confirmed"] as? Bool ?? false))
            case ("POST", "/api/approve"), ("POST", "/api/deny"):
                guard let id = body["id"] as? String else { return .error(400, "id is required") }
                return answerResponse(id, approve: req.path == "/api/approve", confirmed: body["confirmed"] as? Bool ?? false)
            default: return .error(404, "No such endpoint")
            }
        }
    }

    /// Servers: their list and summaries, and each one's panel API passed through its SSH session. Outside `work`,
    /// so a slow server never holds up this machine's panel.
    func hostRoute(_ req: HTTPRequest, _ body: [String: Any]) -> HTTPResponse {
        guard let hub else { return req.path == "/api/hosts" ? .json(["hosts": [Any](), "enabled": false]) : .error(404, "No servers here") }
        func reply(_ r: (Int, [String: Any])) -> HTTPResponse { .json(r.1, status: r.0) }
        let name = body["name"] as? String ?? ""
        switch (req.method, req.path) {
        case ("GET", "/api/hosts"): return .json(["hosts": hub.hosts(), "enabled": true])
        case ("POST", "/api/hosts/add"): return reply(hub.add(name: name, target: (body["target"] as? String ?? "").trimmingCharacters(in: .whitespaces)))
        case ("POST", "/api/hosts/remove"): return reply(hub.remove(name))
        case ("POST", "/api/hosts/install"): return reply(hub.install(name))
        default: break
        }
        // /api/h/<name>/<endpoint>
        let parts = req.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 4, parts[0] == "api", parts[1] == "h", ["state", "act", "approve", "deny"].contains(String(parts[3])),
              (req.method == "GET") == (parts[3] == "state") else { return .error(404, "No such endpoint") }
        do {
            return reply(try hub.call(String(parts[2]), "/api/" + parts[3], body: req.method == "POST" ? body : nil))
        } catch {
            return .error(502, String(describing: error))
        }
    }

    /// Constant-time comparison, so the token can't be guessed byte by byte from response times.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    // MARK: State

    /// The latest collection, starting a new one in the background when it is older than `maxAge`.
    /// Nil until the first pass finishes.
    func collection(maxAge: TimeInterval = 8) -> (resources: [Resource], failures: [String: String], scanning: Bool)? {
        lock.lock()
        let c = cached
        let start = !scanning && (c == nil || Date().timeIntervalSince(c!.at) >= maxAge)
        if start { scanning = true }
        lock.unlock()
        if start {
            scan.async { [self] in
                let fresh = machine.collect(registry, settings(), nil)
                let at = Date()
                lock.lock(); cached = (at, fresh.resources, fresh.failures); scanning = false; lock.unlock()
                if let url = sharedCollection { Self.write(Shared(at: at, resources: fresh.resources, failures: fresh.failures), to: url) }
            }
        }
        return c.map { ($0.resources, $0.failures, start || scanning) }
    }

    /// Waits for any pass in progress, then the first one if there was none. For tests and the demo.
    func waitForCollection() {
        _ = collection(maxAge: .infinity)
        scan.sync {}
    }

    func state() -> [String: Any] {
        let s = settings()
        let stats = machine.stats(), paging = machine.paging()
        let risk = MemoryRisk.assess(stats, uptime: machine.uptime(), paging: paging)
        var m: [String: Any] = [
            "memory_used": stats.memoryUsed, "memory_total": stats.totalMemory, "compressed": stats.compressed,
            "swap_used": stats.swapUsed, "swap_total": stats.swapTotal, "paging": Int(paging),
            "pressure": stats.pressure.label, "pressure_level": ["normal", "warning", "critical"][[PressureLevel.normal, .warning, .critical].firstIndex(of: stats.pressure) ?? 0],
            "risk": ["none", "high", "critical"][risk.level.rawValue],
        ]
        if risk.level != .none { m["headline"] = risk.headline; m["detail"] = risk.detail }
        let c = collection()
        let byPlugin = Dictionary(grouping: c?.resources ?? [], by: \.plugin)
        let groups: [[String: Any]] = registry.plugins.compactMap { p in
            guard let rows = byPlugin[p.manifest.id], !rows.isEmpty else { return nil }
            return ["plugin": p.manifest.id, "name": p.manifest.name,
                    "resources": rows.sorted { max($0.cost.memory, $0.cost.disk ?? 0) > max($1.cost.memory, $1.cost.disk ?? 0) }.map(Self.resource)]
        }
        return [
            "version": version, "lang": L10n.current.tag, "strings": PanelStrings.all(),
            "platform": Platform.current.rawValue, "autonomy": s.agentAutonomy,
            "machine": m, "groups": groups, "failures": c?.failures ?? [:], "scanning": c?.scanning ?? true,
            "pending": pending.waiting.map(Self.request), "tasks": tasks.live().map(Self.task),
        ]
    }

    static func resource(_ r: Resource) -> [String: Any] {
        var d: [String: Any] = ["id": r.id, "title": r.title, "memory": r.cost.memory, "state": r.state.rawValue, "owner": r.owner.rawValue,
                                "actions": r.actions.map { ["id": $0.id, "title": $0.title, "risk": $0.risk.rawValue, "risk_label": $0.risk.label] }]
        if let s = r.subtitle { d["subtitle"] = s }
        if let cpu = r.cost.cpu { d["cpu"] = (cpu * 10).rounded() / 10 }
        if let disk = r.cost.disk { d["disk"] = disk }
        if let s = r.suggestion { d["suggestion"] = ["strength": s.strength.rawValue, "reasons": s.reasons, "blockers": s.blockers] }
        return d
    }

    static func request(_ p: PendingAction) -> [String: Any] {
        var d: [String: Any] = ["id": p.id, "agent": p.agent, "action_title": p.actionTitle, "resource_title": p.resourceTitle,
                                "risk": p.risk.rawValue, "risk_label": p.risk.label, "created_at": ISO8601DateFormatter().string(from: p.createdAt)]
        if let r = p.reason { d["reason"] = r }
        return d
    }

    static func task(_ t: AgentTask) -> [String: Any] {
        var d: [String: Any] = ["id": t.id, "name": t.name, "agent": t.agent, "priority": t.priority.rawValue]
        if let b = t.expectedBytes { d["expected"] = b }
        if let n = t.note { d["note"] = n }
        return d
    }

    // MARK: Actions

    func act(_ id: String, _ action: String, confirmed: Bool) -> [String: Any] {
        let o = outcome(id, action, confirmed: confirmed)
        return ["status": o.status.rawValue, "message": o.message, "freed": o.freedBytes]
    }

    /// The user's own action. The resource's plugin is collected again first, so the identity checked is current.
    func outcome(_ id: String, _ action: String, confirmed: Bool) -> ActionOutcome {
        let o: ActionOutcome = scan.sync {
            if let plugin = id.split(separator: ":").first.map(String.init) { _ = machine.collect(registry, settings(), [plugin]) }
            return broker.perform(ActionRequest(resourceID: id, action: action, origin: .user, confirmed: confirmed))
        }
        // Show the result now rather than at the next pass: drop what ended, and rescan soon for the rest.
        lock.lock()
        if o.succeeded, action != "pause", action != "resume" { cached?.resources.removeAll { $0.id == id } }
        cached?.at = .distantPast
        lock.unlock()
        return o
    }

    func answerResponse(_ id: String, approve: Bool, confirmed: Bool) -> HTTPResponse {
        switch decide(id, approve: approve, confirmed: confirmed) {
        case .stale: return .error(409, tr("这个请求已经处理过或过期了", "This request was already answered or has expired"))
        case .needsConfirmation: return .error(400, "Confirmation required")
        case .denied: return .json(["status": "denied"])
        case .acted(let o): return .json(["status": o.status.rawValue, "message": o.message, "freed": o.freedBytes])
        }
    }

    /// What answering an agent's request did.
    public enum Answer {
        case stale, needsConfirmation, denied
        case acted(ActionOutcome)
    }

    func decide(_ id: String, approve: Bool, confirmed: Bool) -> Answer {
        guard let p = pending.get(id), p.status == .pending else { return .stale }
        guard approve else {
            pending.set(id, status: .denied, outcome: tr("用户拒绝了", "The user declined"))
            return .denied
        }
        // Destructive requests need the page's extra confirmation, as the menu bar asks with an alert.
        if p.risk == .destructive && !confirmed { return .needsConfirmation }
        pending.set(id, status: .approved)
        let o = outcome(p.resourceID, p.action, confirmed: true)
        pending.set(id, status: o.succeeded ? .done : .failed, outcome: o.message)
        return .acted(o)
    }

    // MARK: For the tray and the desktop panel

    /// What the tray menu and `mopsy-desktop` show, read the same way as the page's state.
    public struct Snapshot {
        public var stats: SystemStats
        public var paging: Double
        public var risk: MemoryRisk
        /// Nil until the first collection has finished.
        public var resources: [Resource]?
        public var pending: [PendingAction]
        /// Work agents registered through the MCP tool register_task. Empty when not scanning.
        public var tasks: [AgentTask] = []
        /// A collection is running; `resources` are from the one before (or nil, the first time).
        public var scanning = false
        /// Plugins whose last collection failed, with why.
        public var failures: [String: String] = [:]
        /// Every plugin's id and name, in panel order, for grouping `resources` (the desktop panel's sections).
        public var plugins: [(id: String, name: String)] = []
        public init(stats: SystemStats, paging: Double, risk: MemoryRisk, resources: [Resource]?, pending: [PendingAction]) {
            self.stats = stats; self.paging = paging; self.risk = risk; self.resources = resources; self.pending = pending
        }
    }

    /// `scan: false` reads the last collection without starting a new one: the Windows tray's icon timer, which
    /// should cost next to nothing while its flyout is closed.
    public func snapshot(scan: Bool = true) -> Snapshot {
        work.sync {
            let stats = machine.stats(), paging = machine.paging()
            let c: (resources: [Resource], failures: [String: String], scanning: Bool)?
            if scan { c = collection() } else { lock.lock(); c = cached.map { ($0.resources, $0.failures, scanning) }; lock.unlock() }
            var s = Snapshot(stats: stats, paging: paging, risk: MemoryRisk.assess(stats, uptime: machine.uptime(), paging: paging),
                             resources: c?.resources, pending: pending.waiting)
            if scan { s.tasks = tasks.live() }
            s.scanning = c?.scanning ?? true
            s.failures = c?.failures ?? [:]
            s.plugins = registry.plugins.map { ($0.manifest.id, $0.manifest.name) }
            return s
        }
    }

    /// A click in the tray menu: the user's own action, through the same broker as the page's buttons.
    /// `confirmed` is the click itself, for the few actions the menu offers above 可撤销.
    public func perform(_ id: String, _ action: String, confirmed: Bool) -> ActionOutcome {
        work.sync { outcome(id, action, confirmed: confirmed) }
    }

    /// Approves or denies an agent's request. The Linux menu never confirms a destructive one (those go to the
    /// panel); the Windows flyout and the Linux desktop panel pass `confirmed` after their own explicit confirmation.
    public func answer(_ id: String, approve: Bool, confirmed: Bool = false) -> Answer {
        work.sync { decide(id, approve: approve, confirmed: confirmed) }
    }

    /// Shows what another process collected less than `maxAge` ago until this one's own first pass is done. Its
    /// resources are only displayed: an action always collects its plugin again first, here.
    @discardableResult
    public func preload(from url: URL = Panel.sharedCollectionFile, maxAge: TimeInterval = 120, now: Date = Date()) -> Bool {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), data.count < 16 << 20,
              let s = try? dec.decode(Shared.self, from: data), now.timeIntervalSince(s.at) < maxAge, s.at <= now else { return false }
        lock.lock(); defer { lock.unlock() }
        if cached == nil { cached = (s.at, s.resources, s.failures) }
        return true
    }

    static func write(_ s: Shared, to url: URL) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(s) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(Windows)
        // The profile's folders are the user's alone already; the write retries while a scanner holds the new file.
        try? data.writeAtomically(to: url)
        #else
        // Created owner-only before anything is written: it lists the user's processes and their folders.
        let tmp = url.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: tmp)
        guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        // rename(2) replaces the old file in one step, so a reader never sees half of it.
        if rename(tmp.path, url.path) != 0 { try? FileManager.default.removeItem(at: tmp) }
        #endif
    }

    /// Starts a collection now if the last one is older than `maxAge`, without waiting for it.
    public func refreshSoon(maxAge: TimeInterval = 8) {
        work.async { [self] in _ = collection(maxAge: maxAge) }
    }
}
