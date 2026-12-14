import Foundation
import Testing
@testable import MopsyCore

@Suite struct DockerTests {
    func ct(_ name: String, project: String? = nil, ports: [Int] = [], started: Date = t0, arch: String = "arm64",
            memory: UInt64 = 100 << 20, cpu: Double? = 1) -> DockerContainer {
        var labels: [String: String] = [:]
        if let project { labels["com.docker.compose.project"] = project; labels["com.supabase.cli.project"] = project
            labels["com.supabase.cli.workdir"] = "/Users/me/Projects/\(project)" }
        var c = DockerContainer(id: name, name: name, image: "img", imageID: "sha", labels: labels, hostPorts: ports, startedAt: started, arch: arch)
        c.memory = memory
        c.cpu = cpu
        return c
    }

    @Test func groupsByComposeProjectAndSumsResources() throws {
        let cs = [ct("db", project: "app", ports: [5432]), ct("kong", project: "app", ports: [8000], memory: 50 << 20), ct("mysql", ports: [3317])]
        let gs = groupContainers(cs, connections: [:], lastActive: [:], watchingSince: t0, now: t0 + 60)
        let app = try #require(gs.first { $0.project == "app" })
        #expect(app.containers.count == 2 && app.memory == 150 << 20 && app.ports == [5432, 8000])
        #expect(app.isSupabase && app.workdir == "/Users/me/Projects/app")
        #expect(gs.contains { $0.project == "mysql" && !$0.isSupabase })
    }

    @Test func idleTimeComesFromTheLastConnectionWeSaw() throws {
        let cs = [ct("db", project: "app", ports: [5432], started: t0 - 86400)]
        // Connected now: in use.
        var g = try #require(groupContainers(cs, connections: [5432: 2], lastActive: [:], watchingSince: t0, now: t0 + 10).first)
        #expect(g.idleFor == 0 && !g.isIdle(after: 1))
        // Last used 5 hours ago.
        g = try #require(groupContainers(cs, connections: [:], lastActive: ["app": t0], watchingSince: t0 - 3600, now: t0 + 5 * 3600).first)
        #expect(g.idleFor == 5 * 3600 && g.isIdle(after: 4) && !g.idleIsLowerBound)
        // Never seen used, only watching for 2 hours: idle "at least" 2 hours.
        g = try #require(groupContainers(cs, connections: [:], lastActive: [:], watchingSince: t0, now: t0 + 7200).first)
        #expect(g.idleFor == 7200 && g.idleIsLowerBound)
        // Started after we began watching: idle since it started, and that is exact.
        let fresh = [ct("db", project: "app", ports: [5432], started: t0 + 3600)]
        g = try #require(groupContainers(fresh, connections: [:], lastActive: [:], watchingSince: t0, now: t0 + 7200).first)
        #expect(g.idleFor == 3600 && !g.idleIsLowerBound)
    }

    @Test func noPublishedPortsMeansWeCannotTell() throws {
        let g = try #require(groupContainers([ct("worker")], connections: [:], lastActive: [:], watchingSince: t0, now: t0 + 86400).first)
        #expect(g.idleFor == nil && !g.isIdle(after: 1))
    }

    @Test func cpuPercentMatchesDockerStats() {
        // Real samples from an idle kong container: 0.09 ms of CPU while the host's 10 CPUs advanced 10.47 s.
        let idle = cpuPercent(prev: (930_783_313_000, 508_965_030_000_000), now: (930_783_403_000, 508_975_500_000_000), cpus: 10)
        #expect(idle != nil && abs(idle! - 0.0086) < 0.001)
        // One full core busy: container time grows by a tenth of the system time on a 10-CPU machine.
        let busy = cpuPercent(prev: (0, 0), now: (1_000_000_000, 10_000_000_000), cpus: 10)
        #expect(busy == 100)
        #expect(cpuPercent(prev: nil, now: (1, 1), cpus: 10) == nil)
    }

    /// Written for an Apple-silicon host: amd64 images are the emulated ones.
    @Test(.enabled(if: hostArch == "arm64")) func emulatedContainersAndTheBuildThatStartedThem() {
        let cs = [ct("native"), ct("x86", arch: "amd64", cpu: 250)]
        var build = proc(500, path: "/usr/local/bin/docker", argv: ["docker", "run", "--rm", "--platform", "linux/amd64", "node:22"], cwd: "/Users/me/Projects/app")
        let e = emulatedContainers(cs, hostProcs: [build])
        #expect(e.map(\.container.name) == ["x86"])
        #expect(e.first?.cwd == "/Users/me/Projects/app" && e.first?.command?.contains("--platform") == true)
        // A native --platform does not count as emulation.
        build.argv = ["docker", "build", "--platform", "linux/arm64", "."]
        #expect(emulatedContainers([ct("x86", arch: "amd64")], hostProcs: [build]).first?.command == nil)
    }

    @Test func httpParsing() throws {
        let plain = Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nOK".utf8)
        #expect(UnixHTTP.isComplete(plain))
        #expect(try UnixHTTP.parse(plain).body == Data("OK".utf8))
        #expect(!UnixHTTP.isComplete(Data("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nOK".utf8)))
        let chunked = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\n[1,2\r\n2\r\n,3\r\n1\r\n]\r\n0\r\n\r\n".utf8)
        #expect(UnixHTTP.isComplete(chunked))
        #expect(String(decoding: try UnixHTTP.parse(chunked).body, as: UTF8.self) == "[1,2,3]")
        #expect(UnixHTTP.isComplete(Data("HTTP/1.1 204 No Content\r\nApi-Version: 1.51\r\n\r\n".utf8)))
        #expect(try UnixHTTP.parse(Data("HTTP/1.1 304 Not Modified\r\n\r\n".utf8)).status == 304)
    }

    @Test func dockerDatesWithNanoseconds() throws {
        let d = try #require(parseDockerDate("2026-10-29T19:41:44.904284543Z"))
        #expect(abs(d.timeIntervalSince1970 - 1_793_302_904.904) < 0.01)
        #expect(parseDockerDate("2026-10-29T19:41:44Z") != nil)
        #expect(parseDockerDate("0001-01-01T00:00:00Z") != nil)
    }
}
