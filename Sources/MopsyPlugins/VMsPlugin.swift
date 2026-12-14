import Foundation
import MopsyKit
import MopsyCore

/// Virtual machines and local Kubernetes clusters that hold memory while they run: Colima, Podman machines, Lima,
/// minikube, k3d, UTM, Tart and Parallels. Each is listed through its own CLI and stopped (or suspended) with it.
/// Only running ones are listed; stopping is always a person's choice.
public final class VMsPlugin: ResourcePlugin {
    public static let id = "vms"
    public var manifest: PluginManifest {
        PluginManifest(id: Self.id, name: tr("虚拟机与集群", "VMs and clusters"),
                       summary: tr("Colima、Podman、Lima、minikube、k3d、UTM、Tart、Parallels 里正在运行的虚拟机", "Running VMs in Colima, Podman, Lima, minikube, k3d, UTM, Tart and Parallels"),
                       kinds: [.vm], audience: .developer, capabilities: [.runCommands], platforms: [.macOS])
    }
    public static var stop: ActionDescriptor { ActionDescriptor(id: "stop", title: tr("停止", "Stop"), risk: .restartable, automatable: false) }
    /// Saves the VM's state to disk and frees its memory; resuming picks up where it was.
    public static var suspend: ActionDescriptor { ActionDescriptor(id: "suspend", title: tr("挂起", "Suspend"), risk: .reversible, automatable: false) }

    /// One running machine, and the commands that stop or suspend it.
    public struct Machine: Equatable {
        public let tool: String
        public let name: String
        public let allocatedBytes: UInt64?
        public let stop: [String]
        public let suspend: [String]?
    }

    /// CLI runner, injectable for tests: (tool name, arguments) → stdout, or nil when the tool is missing or fails.
    public typealias Run = (_ tool: String, _ args: [String]) -> String?
    private let run: Run
    private let lock = NSLock()
    private var cached: (Date, [Machine])?

    public init(run: @escaping Run = VMsPlugin.liveRun) { self.run = run }

    public static let liveRun: Run = { tool, args in
        guard let path = which(tool), let r = runCommand(path, args), r.status == 0 else { return nil }
        return r.out
    }

    public func capability(for action: String) -> Capability? { [Self.stop.id, Self.suspend.id].contains(action) ? .runCommands : nil }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        lock.lock()
        // CLIs like minikube take a second or more; a listing half a minute old is fine for a panel.
        let machines: [Machine]
        if let (at, m) = cached, ctx.now.timeIntervalSince(at) < 30 { machines = m } else {
            machines = Self.list(run)
            cached = (ctx.now, machines)
        }
        lock.unlock()
        return machines.map { m in
            Resource(plugin: Self.id, localID: m.tool + "/" + m.name, kind: .vm, title: m.name,
                     subtitle: [m.tool, m.allocatedBytes.map { tr("分配 \(formatBytes($0)) 内存", "\(formatBytes($0)) allocated") }]
                        .compactMap { $0 }.joined(separator: " · "),
                     actions: m.suspend == nil ? [Self.stop] : [Self.suspend, Self.stop],
                     details: ["tool": m.tool, "name": m.name, "stop": m.stop.joined(separator: Self.sep),
                               "suspend": m.suspend?.joined(separator: Self.sep) ?? ""])
        }
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        guard let tool = r.details["tool"], let line = r.details[action], !line.isEmpty else {
            return ActionOutcome(.refused, tr("「\(r.title)」不支持这个操作", "“\(r.title)” doesn’t support that"))
        }
        let argv = line.components(separatedBy: Self.sep)
        guard argv.first == Self.cli(tool), let path = which(argv[0]) else {
            return ActionOutcome(.failed, tr("找不到 \(tool) 命令", "Can’t find the \(tool) command"))
        }
        lock.lock(); cached = nil; lock.unlock()
        guard let res = runCommand(path, Array(argv.dropFirst()), timeout: 120) else {
            return ActionOutcome(.failed, tr("\(tool) 没有在 2 分钟内完成", "\(tool) didn’t finish within 2 minutes"))
        }
        return res.status == 0
            ? ActionOutcome(.done, action == Self.suspend.id ? tr("已挂起 \(r.title)", "Suspended \(r.title)") : tr("已停止 \(r.title)", "Stopped \(r.title)"))
            : ActionOutcome(.failed, tr("\(tool) 返回错误 \(res.status)", "\(tool) failed with status \(res.status)"))
    }

    /// Separates stored arguments, so names with spaces survive the round trip through `details`.
    static let sep = "\u{1F}"

    /// The command each tool is driven by. `perform` only runs these, so a resource can't smuggle in another program.
    static func cli(_ tool: String) -> String {
        ["Colima": "colima", "Podman": "podman", "Lima": "limactl", "minikube": "minikube", "k3d": "k3d",
         "UTM": "utmctl", "Tart": "tart", "Parallels": "prlctl"][tool] ?? ""
    }

    // MARK: Listing (each parser is fed the tool's own output, so tests use recorded samples)

    static func list(_ run: Run) -> [Machine] {
        var out: [Machine] = []
        if let s = run("colima", ["list", "--json"]) { out += colima(s) }
        if let s = run("podman", ["machine", "list", "--format", "json"]) { out += podman(s) }
        if let s = run("limactl", ["list", "--json"]) { out += lima(s) }
        if let s = run("minikube", ["profile", "list", "-o", "json"]) { out += minikube(s) }
        if let s = run("k3d", ["cluster", "list", "-o", "json"]) { out += k3d(s) }
        if let s = run("utmctl", ["list"]) { out += utm(s) }
        if let s = run("tart", ["list", "--format", "json"]) { out += tart(s) }
        if let s = run("prlctl", ["list", "-a", "--json"]) { out += parallels(s) }
        return out
    }

    /// Objects one per line (Colima, Lima) or a JSON array.
    static func objects(_ s: String) -> [[String: Any]] {
        if let a = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [[String: Any]] { return a }
        return s.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    static func bytes(_ v: Any?) -> UInt64? {
        if let n = v as? NSNumber { return n.uint64Value }
        guard let s = (v as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let n = UInt64(s) { return n }
        // "2GiB", "4096MiB"
        let units: [(String, UInt64)] = [("GiB", 1 << 30), ("GB", 1 << 30), ("MiB", 1 << 20), ("MB", 1 << 20)]
        for (u, m) in units where s.hasSuffix(u) {
            if let n = Double(s.dropLast(u.count).trimmingCharacters(in: .whitespaces)) { return UInt64(n * Double(m)) }
        }
        return nil
    }

    static func colima(_ s: String) -> [Machine] {
        objects(s).compactMap { o in
            guard let name = o["name"] as? String, (o["status"] as? String)?.lowercased() == "running" else { return nil }
            return Machine(tool: "Colima", name: name, allocatedBytes: bytes(o["memory"]), stop: ["colima", "stop", name], suspend: nil)
        }
    }

    static func podman(_ s: String) -> [Machine] {
        objects(s).compactMap { o in
            guard var name = o["Name"] as? String, o["Running"] as? Bool == true else { return nil }
            if name.hasSuffix("*") { name.removeLast() }  // the default machine is starred
            return Machine(tool: "Podman", name: name, allocatedBytes: bytes(o["Memory"]), stop: ["podman", "machine", "stop", name], suspend: nil)
        }
    }

    static func lima(_ s: String) -> [Machine] {
        objects(s).compactMap { o in
            guard let name = o["name"] as? String, o["status"] as? String == "Running" else { return nil }
            // Colima runs on Lima; its machines are listed under Colima.
            if name.hasPrefix("colima") { return nil }
            return Machine(tool: "Lima", name: name, allocatedBytes: bytes(o["memory"]), stop: ["limactl", "stop", name], suspend: nil)
        }
    }

    static func minikube(_ s: String) -> [Machine] {
        guard let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return [] }
        return (o["valid"] as? [[String: Any]] ?? []).compactMap { p in
            guard let name = p["Name"] as? String, p["Status"] as? String == "Running" else { return nil }
            let mb = ((p["Config"] as? [String: Any])?["Memory"] as? NSNumber)?.uint64Value
            return Machine(tool: "minikube", name: name, allocatedBytes: mb.map { $0 << 20 },
                           stop: ["minikube", "stop", "-p", name], suspend: ["minikube", "pause", "-p", name])
        }
    }

    static func k3d(_ s: String) -> [Machine] {
        objects(s).compactMap { o in
            guard let name = o["name"] as? String, ((o["serversRunning"] as? NSNumber)?.intValue ?? 0) > 0 else { return nil }
            return Machine(tool: "k3d", name: name, allocatedBytes: nil, stop: ["k3d", "cluster", "stop", name], suspend: nil)
        }
    }

    /// `utmctl list` prints a table: UUID, status, name.
    static func utm(_ s: String) -> [Machine] {
        s.split(separator: "\n").dropFirst().compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
            guard parts.count == 3, parts[1] == "started" else { return nil }
            return Machine(tool: "UTM", name: parts[2].trimmingCharacters(in: .whitespaces), allocatedBytes: nil,
                           stop: ["utmctl", "stop", parts[0]], suspend: ["utmctl", "suspend", parts[0]])
        }
    }

    static func tart(_ s: String) -> [Machine] {
        objects(s).compactMap { o in
            guard let name = o["Name"] as? String, (o["State"] as? String)?.lowercased() == "running" else { return nil }
            return Machine(tool: "Tart", name: name, allocatedBytes: nil, stop: ["tart", "stop", name], suspend: ["tart", "suspend", name])
        }
    }

    static func parallels(_ s: String) -> [Machine] {
        objects(s).compactMap { o in
            guard let id = o["uuid"] as? String, o["status"] as? String == "running" else { return nil }
            return Machine(tool: "Parallels", name: o["name"] as? String ?? id, allocatedBytes: nil,
                           stop: ["prlctl", "stop", id], suspend: ["prlctl", "suspend", id])
        }
    }
}
