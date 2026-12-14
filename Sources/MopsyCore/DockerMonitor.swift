#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// Polls the Docker engine and keeps what one poll cannot know on its own: the previous CPU sample (for CPU %),
/// image architectures, and when each project was last used from the Mac. Not thread-safe: use from one queue.
public final class DockerMonitor {
    private var client: DockerClient?
    private var lastDiscovery = Date.distantPast
    private var prevCPU: [String: (container: UInt64, system: UInt64)] = [:]
    private var startedAt: [String: Date] = [:]
    private var archByImage: [String: String] = [:]
    private var lastActive: [String: Date]
    private var lastSaved = Date.distantPast
    private var lastDisk: (Date, DiskUsage)?
    private var hotEmulated: [String: Int] = [:]
    private var alerted = Set<String>()
    private let storeURL: URL?
    private let watchingSince: Date

    /// `storeURL` nil: read-only (the CLI and snapshots don't record activity).
    public init(storeURL: URL? = Paths.supportDir.appendingPathComponent("docker-activity.json"), now: Date = Date()) {
        self.storeURL = storeURL
        let url = storeURL ?? Paths.supportDir.appendingPathComponent("docker-activity.json")
        var saved: [String: Date] = [:]
        var since = now
        if let data = try? Data(contentsOf: url), let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (k, v) in obj["lastActive"] as? [String: Double] ?? [:] { saved[k] = Date(timeIntervalSince1970: v) }
            if let s = obj["watchingSince"] as? Double { since = min(now, Date(timeIntervalSince1970: s)) }
        }
        lastActive = saved
        watchingSince = since
    }

    /// nil when no Docker engine is running. `procs`: a recent full process table, for spotting emulated builds.
    public func poll(procs: ProcTable? = nil, withDisk: Bool = false, now: Date = Date()) -> DockerStatus? {
        if client == nil, now.timeIntervalSince(lastDiscovery) > 30 {
            lastDiscovery = now
            client = DockerClient.discover()
        }
        guard let c = client, let list = (try? c.json("/containers/json")) as? [[String: Any]] else {
            client = nil
            return nil
        }
        var containers: [DockerContainer] = []
        for item in list {
            guard let id = item["Id"] as? String else { continue }
            let name = ((item["Names"] as? [String])?.first ?? id).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let imageID = item["ImageID"] as? String ?? ""
            let ports = (item["Ports"] as? [[String: Any]] ?? []).compactMap { $0["PublicPort"] as? Int }
            if startedAt[id] == nil { startedAt[id] = Self.startedAt(c, id) ?? Date(timeIntervalSince1970: item["Created"] as? Double ?? 0) }
            var ct = DockerContainer(id: id, name: name, image: item["Image"] as? String ?? "", imageID: imageID,
                                     labels: item["Labels"] as? [String: String] ?? [:], hostPorts: Array(Set(ports)).sorted(),
                                     startedAt: startedAt[id]!)
            if archByImage[imageID] == nil, !imageID.isEmpty {
                archByImage[imageID] = ((try? c.json("/images/\(imageID)/json")) as? [String: Any])?["Architecture"] as? String
            }
            ct.arch = archByImage[imageID] ?? ""
            sample(c, &ct)
            containers.append(ct)
        }
        // A container seen for the first time has no previous CPU sample; take a second one shortly after
        // rather than showing "CPU …" until the next poll.
        let fresh = containers.indices.filter { containers[$0].cpu == nil }
        if !fresh.isEmpty {
            Thread.sleep(forTimeInterval: 1)
            for i in fresh { sample(c, &containers[i]) }
        }
        let live = Set(containers.map(\.id))
        prevCPU = prevCPU.filter { live.contains($0.key) }
        startedAt = startedAt.filter { live.contains($0.key) }

        let (connections, vm) = backendConnections()
        for ct in containers where ct.hostPorts.contains(where: { (connections[$0] ?? 0) > 0 }) { lastActive[ct.project] = now }
        saveIfNeeded(now)

        let groups = groupContainers(containers, connections: connections, lastActive: lastActive, watchingSince: watchingSince, now: now)
        let table = procs ?? ProcTable.snapshot(.full)
        var emulated = emulatedContainers(containers, hostProcs: table.procs.values.filter { $0.uid == getuid() })
        emulated += emulatedBuilds(table)
        if withDisk || lastDisk == nil || now.timeIntervalSince(lastDisk!.0) > 600 {
            if let d = Self.disk(c) { lastDisk = (now, d) }
        }
        return DockerStatus(engine: c.engine, groups: groups, emulated: emulated, disk: lastDisk?.1, vmFootprint: vm, takenAt: now)
    }

    /// Emulated containers that kept a core busy for two polls in a row, reported once each.
    public func newEmulationAlerts(_ s: DockerStatus) -> [EmulatedContainer] {
        var out: [EmulatedContainer] = []
        for e in s.emulated {
            let busy = (e.container.cpu ?? 0) >= 100 || e.container.id.hasPrefix("build:")
            hotEmulated[e.id] = busy ? (hotEmulated[e.id] ?? 0) + 1 : 0
            if hotEmulated[e.id]! >= 2 && alerted.insert(e.id).inserted { out.append(e) }
        }
        let ids = Set(s.emulated.map(\.id))
        hotEmulated = hotEmulated.filter { ids.contains($0.key) }
        return out
    }

    public func stop(_ group: ContainerGroup) -> [String: String] {
        guard let c = client ?? DockerClient.discover() else { return ["*": tr("连不上 Docker", "Can't reach Docker")] }
        var failures: [String: String] = [:]
        for ct in group.containers {
            do { try c.stop(ct.id) } catch { failures[ct.name] = "\(error)" }
        }
        lastActive[group.project] = Date()
        saveIfNeeded(Date(), force: true)
        return failures
    }

    public static func start(names: [String]) throws {
        guard let c = DockerClient.discover() else { throw DockerError.unavailable(tr("Docker（OrbStack / Docker Desktop）没有在运行", "Docker (OrbStack / Docker Desktop) isn't running")) }
        for n in names { try c.start(n) }
    }

    // MARK: Helpers

    private func sample(_ c: DockerClient, _ ct: inout DockerContainer) {
        guard let s = (try? c.json("/containers/\(ct.id)/stats?stream=false&one-shot=true")) as? [String: Any] else { return }
        let cpuStats = s["cpu_stats"] as? [String: Any] ?? [:]
        let total = ((cpuStats["cpu_usage"] as? [String: Any])?["total_usage"] as? NSNumber)?.uint64Value ?? 0
        let system = (cpuStats["system_cpu_usage"] as? NSNumber)?.uint64Value ?? 0
        ct.cpu = cpuPercent(prev: prevCPU[ct.id], now: (total, system), cpus: cpuStats["online_cpus"] as? Int ?? 1)
        prevCPU[ct.id] = (total, system)
        let mem = s["memory_stats"] as? [String: Any] ?? [:]
        let usage = (mem["usage"] as? NSNumber)?.uint64Value ?? 0
        let cache = ((mem["stats"] as? [String: Any])?["inactive_file"] as? NSNumber)?.uint64Value ?? 0
        ct.memory = usage > cache ? usage - cache : usage
    }

    /// Established connections into the engine's port forwarder, per published port, plus the VM's footprint.
    private func backendConnections() -> ([Int: Int], UInt64) {
        let table = ProcTable.snapshot(.usage)
        let backend = table.procs.values.filter { p in
            p.uid == getuid() && (p.path.contains("OrbStack Helper") || p.path.contains("com.docker.") || p.path.contains("/lima")
                || p.path.contains("Docker.app/Contents"))
        }
        let sockets = SocketMap.scan(backend.map(\.pid))
        var counts: [Int: Int] = [:]
        for info in sockets.byPid.values {
            let listening = Set(info.listening.map(\.port))
            for ep in info.established where listening.contains(ep.localPort) { counts[ep.localPort, default: 0] += 1 }
        }
        return (counts, backend.reduce(0) { $0 + $1.footprint })
    }

    private func emulatedBuilds(_ table: ProcTable) -> [EmulatedContainer] {
        table.procs.values.filter { p in
            p.uid == getuid() && p.name == "docker" && p.argv.dropFirst().first.map { ["build", "buildx"].contains($0) } == true
        }.compactMap { p in
            let found = emulatedContainers([DockerContainer(id: "build:\(p.identity.key)", name: "docker build", image: "", imageID: "",
                                                            labels: [:], hostPorts: [], startedAt: p.startTime, arch: "?")],
                                           hostProcs: [p])
            guard found.first?.command != nil else { return nil }
            return found.first
        }
    }

    private func saveIfNeeded(_ now: Date, force: Bool = false) {
        guard let storeURL, force || now.timeIntervalSince(lastSaved) > 60 else { return }
        lastSaved = now
        let obj: [String: Any] = ["watchingSince": watchingSince.timeIntervalSince1970,
                                  "lastActive": lastActive.mapValues(\.timeIntervalSince1970)]
        try? FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: obj).write(to: storeURL, options: .atomic)
    }

    private static func startedAt(_ c: DockerClient, _ id: String) -> Date? {
        guard let s = (((try? c.json("/containers/\(id)/json")) as? [String: Any])?["State"] as? [String: Any])?["StartedAt"] as? String
        else { return nil }
        return parseDockerDate(s)
    }

    private static func disk(_ c: DockerClient) -> DiskUsage? {
        guard let d = (try? c.json("/system/df", timeout: 15)) as? [String: Any] else { return nil }
        let imgs = d["Images"] as? [[String: Any]] ?? []
        func size(_ x: [String: Any]) -> UInt64 { (x["Size"] as? NSNumber)?.uint64Value ?? 0 }
        let vols = d["Volumes"] as? [[String: Any]] ?? []
        let unusedVol = vols.reduce(UInt64(0)) { acc, v in
            let u = v["UsageData"] as? [String: Any] ?? [:]
            return (u["RefCount"] as? Int ?? 1) == 0 ? acc + ((u["Size"] as? NSNumber)?.uint64Value ?? 0) : acc
        }
        return DiskUsage(imagesTotal: imgs.reduce(0) { $0 + size($1) },
                         imagesUnused: imgs.filter { ($0["Containers"] as? Int ?? 1) == 0 }.reduce(0) { $0 + size($1) },
                         stoppedContainers: (d["Containers"] as? [[String: Any]] ?? []).filter { ($0["State"] as? String) != "running" }.count,
                         volumesUnused: unusedVol)
    }
}

/// "2026-10-29T19:41:44.904284543Z": ISO 8601 with nanoseconds, which ISO8601DateFormatter can't read.
func parseDockerDate(_ s: String) -> Date? {
    var t = s
    if let dot = t.firstIndex(of: "."), let z = t[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
        t = String(t[..<t.index(dot, offsetBy: min(4, t.distance(from: dot, to: z)))]) + String(t[z...])
    }
    let f = ISO8601DateFormatter()
    f.formatOptions = t.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
    return f.date(from: t)
}
