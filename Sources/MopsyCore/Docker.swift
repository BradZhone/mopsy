#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

public struct DockerContainer: Identifiable {
    public let id: String
    public let name: String
    public let image: String
    public let imageID: String
    public let labels: [String: String]
    /// Ports published on this Mac (the host side of `-p host:container`).
    public let hostPorts: [Int]
    public var startedAt: Date
    public var arch: String = ""
    public var cpu: Double? = nil
    public var memory: UInt64 = 0

    /// compose / Supabase project name, or the container's own name for a lone `docker run`.
    public var project: String {
        labels["com.docker.compose.project"] ?? labels["com.supabase.cli.project"] ?? name
    }
    public var workdir: String? {
        labels["com.docker.compose.project.working_dir"] ?? labels["com.supabase.cli.workdir"]
    }
}

public struct ContainerGroup: Identifiable {
    public var id: String { project }
    public let project: String
    public let workdir: String?
    public let containers: [DockerContainer]
    public let isSupabase: Bool
    public let ports: [Int]
    /// Connections from this Mac to the published ports right now.
    public let connections: Int
    /// Time since anything on this Mac last used a published port. nil when there are no published ports
    /// (nothing on the Mac can reach it, so we cannot tell).
    public let idleFor: TimeInterval?
    /// True when we have not watched for long enough to know it was idle before we started.
    public let idleIsLowerBound: Bool

    public var cpu: Double? { containers.contains { $0.cpu != nil } ? containers.compactMap(\.cpu).reduce(0, +) : nil }
    public var memory: UInt64 { containers.reduce(0) { $0 + $1.memory } }
    public func isIdle(after hours: Double) -> Bool { (idleFor ?? 0) >= hours * 3600 && connections == 0 }
}

public struct EmulatedContainer: Identifiable {
    public var id: String { container.id }
    public let container: DockerContainer
    /// The host command that started it, when one `docker build` / `docker run` with --platform is running.
    public let command: String?
    public let cwd: String?
}

public struct DiskUsage {
    public let imagesTotal: UInt64, imagesUnused: UInt64
    public let stoppedContainers: Int
    public let volumesUnused: UInt64
}

public struct DockerStatus {
    public let engine: String
    public let groups: [ContainerGroup]
    public let emulated: [EmulatedContainer]
    public let disk: DiskUsage?
    /// What the Linux VM behind the engine (OrbStack, Docker Desktop) takes on the Mac, including compressed pages.
    public let vmFootprint: UInt64
    public let takenAt: Date
    public var running: Int { groups.reduce(0) { $0 + $1.containers.count } }
}

public let hostArch: String = {
    #if os(Windows)
    #if arch(arm64)
    return "arm64"
    #else
    return "amd64"
    #endif
    #else
    var u = utsname()
    uname(&u)
    let m = withUnsafeBytes(of: u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    return normalizeArch(m)
    #endif
}()

func normalizeArch(_ a: String) -> String {
    switch a.lowercased() {
    case "x86_64", "amd64": return "amd64"
    case "aarch64", "arm64", "arm64e": return "arm64"
    default: return a.lowercased()
    }
}

/// Docker's CPU % for one container: its share of all CPUs between two samples, scaled to "100% = one core".
func cpuPercent(prev: (container: UInt64, system: UInt64)?, now: (container: UInt64, system: UInt64), cpus: Int) -> Double? {
    guard let prev, now.container >= prev.container, now.system > prev.system else { return nil }
    return Double(now.container - prev.container) / Double(now.system - prev.system) * Double(max(1, cpus)) * 100
}

/// Groups running containers by project and works out how long each group has gone without a connection from the Mac.
func groupContainers(_ containers: [DockerContainer], connections: [Int: Int], lastActive: [String: Date],
                     watchingSince: Date, now: Date) -> [ContainerGroup] {
    Dictionary(grouping: containers, by: \.project).map { project, cs in
        let ports = Array(Set(cs.flatMap(\.hostPorts))).sorted()
        let conns = ports.reduce(0) { $0 + (connections[$1] ?? 0) }
        let started = cs.map(\.startedAt).max() ?? now
        var idle: TimeInterval? = nil, lowerBound = false
        if !ports.isEmpty {
            if conns > 0 { idle = 0 } else {
                // Before we started watching we know nothing, so the idle time starts at whichever is later.
                let since = [lastActive[project], started, watchingSince].compactMap { $0 }.max()!
                idle = now.timeIntervalSince(since)
                lowerBound = lastActive[project] == nil && since == watchingSince && started < watchingSince
            }
        }
        return ContainerGroup(project: project, workdir: cs.lazy.compactMap(\.workdir).first, containers: cs.sorted { $0.name < $1.name },
                              isSupabase: cs.contains { $0.labels["com.supabase.cli.project"] != nil },
                              ports: ports, connections: conns, idleFor: idle, idleIsLowerBound: lowerBound)
    }.sorted { ($0.memory, $0.project) > ($1.memory, $1.project) }
}

/// Containers whose image is built for another CPU and therefore runs through Rosetta / QEMU translation.
func emulatedContainers(_ containers: [DockerContainer], hostProcs: [Proc]) -> [EmulatedContainer] {
    let foreign = containers.filter { !$0.arch.isEmpty && normalizeArch($0.arch) != hostArch }
    guard !foreign.isEmpty else { return [] }
    func foreignPlatform(_ p: Proc) -> Bool {
        var values = p.environment("DOCKER_DEFAULT_PLATFORM").map { [$0] } ?? []
        for (i, a) in p.argv.enumerated() {
            if a.hasPrefix("--platform=") { values.append(String(a.dropFirst("--platform=".count))) }
            else if a == "--platform", i + 1 < p.argv.count { values.append(p.argv[i + 1]) }
        }
        return values.contains { v in v.split(separator: ",").contains { normalizeArch(String($0.split(separator: "/").last ?? "")) != hostArch } }
    }
    let launchers = hostProcs.filter { $0.name == "docker" && foreignPlatform($0) }
    return foreign.map { c in
        let l = launchers.count == 1 ? launchers[0] : nil
        return EmulatedContainer(container: c, command: l.map { short($0.commandLine, 80) }, cwd: l?.cwd)
    }
}
