import Foundation
import Testing
@testable import MopsyKit
@testable import SweepCore
@testable import SweepPlugins

/// Recorded CLI output (trimmed) for each tool, as the parsers see it.
@Suite struct DevServicesTests {
    @Test func listsOnlyRunningMachinesWithTheirStopCommands() {
        let lima = #"{"name":"default","status":"Running","memory":4294967296}"# + "\n" + #"{"name":"old","status":"Stopped","memory":2147483648}"#
            + "\n" + #"{"name":"colima","status":"Running","memory":2147483648}"#
        #expect(VMsPlugin.lima(lima) == [.init(tool: "Lima", name: "default", allocatedBytes: 4 << 30, stop: ["limactl", "stop", "default"], suspend: nil)])
        #expect(VMsPlugin.colima(#"{"name":"default","status":"Running","memory":2147483648,"runtime":"docker"}"#).first?.stop == ["colima", "stop", "default"])
        let podman = #"[{"Name":"podman-machine-default*","Running":true,"Memory":"2147483648"},{"Name":"other","Running":false}]"#
        #expect(VMsPlugin.podman(podman) == [.init(tool: "Podman", name: "podman-machine-default", allocatedBytes: 2 << 30,
                                                   stop: ["podman", "machine", "stop", "podman-machine-default"], suspend: nil)])
        let minikube = #"{"invalid":[],"valid":[{"Name":"minikube","Status":"Running","Config":{"Memory":4000}}]}"#
        #expect(VMsPlugin.minikube(minikube).first?.suspend == ["minikube", "pause", "-p", "minikube"])
        #expect(VMsPlugin.k3d(#"[{"name":"dev","serversRunning":1},{"name":"off","serversRunning":0}]"#).map(\.name) == ["dev"])
        let utm = "UUID                                 Status   Name\n1A2B-3C started  Debian 12\n9F8E-7D stopped  Windows"
        #expect(VMsPlugin.utm(utm) == [.init(tool: "UTM", name: "Debian 12", allocatedBytes: nil, stop: ["utmctl", "stop", "1A2B-3C"], suspend: ["utmctl", "suspend", "1A2B-3C"])])
        #expect(VMsPlugin.tart(#"[{"Name":"sonoma","State":"running"},{"Name":"x","State":"stopped"}]"#).map(\.name) == ["sonoma"])
        #expect(VMsPlugin.parallels(#"[{"uuid":"{abc}","status":"running","name":"Windows 11"}]"#).first?.stop == ["prlctl", "stop", "{abc}"])
        #expect(VMsPlugin.bytes("4GiB") == 4 << 30 && VMsPlugin.bytes("512MiB") == 512 << 20)
    }

    @Test func vmActionsOnlyRunTheToolsOwnCommand() throws {
        let plugin = VMsPlugin(run: { tool, _ in tool == "limactl" ? #"{"name":"dev box","status":"Running"}"# : nil })
        let found = try plugin.collect(CollectContext(settings: Settings(), table: ProcTable(procs: []), before: nil))
        #expect(found.map(\.title) == ["dev box"])
        // A name with a space survives intact, and a tampered command is refused rather than run.
        #expect(found[0].details["stop"]?.components(separatedBy: VMsPlugin.sep) == ["limactl", "stop", "dev box"])
        var forged = found[0]
        forged.details["stop"] = ["rm", "-rf", "/tmp/x"].joined(separator: VMsPlugin.sep)
        #expect(plugin.perform("stop", on: forged, ActionContext(origin: .user, journal: nil)).status != .done)
    }

    @Test func findsRunningBrewServicesSimulatorsAndDaemons() throws {
        let brew = #"[{"name":"mysql@8.0","running":true,"pid":5289},{"name":"unbound","running":false,"pid":null}]"#
        #expect(DevServicesPlugin.brewServices(brew) == [.init(name: "mysql@8.0", pid: 5289)])
        let sims = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-2":[{"udid":"AB-12","name":"iPhone 16","state":"Booted"},{"udid":"CD","name":"iPad","state":"Shutdown"}]}}"#
        #expect(DevServicesPlugin.simulators(sims) == [.init(udid: "AB-12", name: "iPhone 16", runtime: "iOS 18.2")])

        let gradle = proc(40, uid: getuid(), path: "/usr/bin/java", argv: ["java", "-Xmx2g", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.10"])
        let emu = proc(41, uid: getuid(), path: "/sdk/emulator/qemu/darwin-aarch64/qemu-system-aarch64", argv: ["qemu-system-aarch64", "-avd", "Pixel_8"])
        let plugin = DevServicesPlugin(run: { tool, _ in tool == "brew" ? brew : nil })
        let found = try plugin.collect(CollectContext(settings: Settings(), table: ProcTable(procs: [gradle, emu]), before: nil))
        #expect(found.map(\.title).sorted() == ["Android 模拟器 Pixel_8", "Gradle 守护进程", "mysql@8.0"])
        #expect(found.allSatisfy { $0.action("stop")?.automatable == false })
    }

    @Test func orphanedLanguageServersAreLeftovers() throws {
        let lsp = proc(300, path: "/Users/me/.cargo/bin/rust-analyzer", argv: ["rust-analyzer"], cwd: "/Users/me/code/app")
        let f = try #require(scan(inputs([lsp])).first)
        #expect(f.rule == RuleID.languageServer && f.confidence == .high)
    }
}
