import Foundation
import MopsyKit
import SweepCore

/// Background developer services that quietly hold memory: Homebrew services (databases, caches), booted iOS
/// simulators, Android emulators, and Gradle / Kotlin daemons. All are things you started on purpose at some point,
/// so stopping them is always manual.
public final class DevServicesPlugin: ResourcePlugin {
    public static let id = "dev-services"
    public var manifest: PluginManifest {
        PluginManifest(id: Self.id, name: tr("开发服务", "Dev services"),
                       summary: tr("brew services、模拟器、Android 模拟器、Gradle / Kotlin 守护进程", "brew services, simulators, Android emulators, Gradle / Kotlin daemons"),
                       kinds: [.service], audience: .developer, capabilities: [.readProcesses, .runCommands, .signalProcesses], platforms: [.macOS])
    }
    public static var stop: ActionDescriptor { ActionDescriptor(id: "stop", title: tr("停止", "Stop"), risk: .restartable, automatable: false) }

    public typealias Run = VMsPlugin.Run
    private let run: Run
    private let lock = NSLock()
    private var cached: (Date, brew: [BrewService], sims: [Simulator])?

    public init(run: @escaping Run = VMsPlugin.liveRun) { self.run = run }

    public func capability(for action: String) -> Capability? {
        guard action == Self.stop.id else { return nil }
        return .runCommands
    }

    public struct BrewService: Equatable { public let name: String; public let pid: pid_t? }
    public struct Simulator: Equatable { public let udid: String; public let name: String; public let runtime: String }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        lock.lock()
        let brew: [BrewService], sims: [Simulator]
        if let c = cached, ctx.now.timeIntervalSince(c.0) < 30 { brew = c.brew; sims = c.sims } else {
            brew = run("brew", ["services", "info", "--all", "--json"]).map(Self.brewServices) ?? []
            sims = run("xcrun", ["simctl", "list", "devices", "booted", "-j"]).map(Self.simulators) ?? []
            cached = (ctx.now, brew, sims)
        }
        lock.unlock()

        let table = ctx.table
        func treeBytes(_ pid: pid_t) -> UInt64 { table.tree(pid).compactMap { table.procs[$0]?.footprint }.reduce(0, +) }
        var out: [Resource] = []
        for b in brew {
            out.append(Resource(plugin: Self.id, localID: "brew/" + b.name, kind: .service, title: b.name,
                                subtitle: tr("Homebrew 服务", "Homebrew service") + (b.pid.map { " · pid \($0)" } ?? ""),
                                cost: Cost(memory: b.pid.map(treeBytes) ?? 0), actions: [Self.stop],
                                details: ["kind": "brew", "name": b.name]))
        }
        for s in sims {
            out.append(Resource(plugin: Self.id, localID: "sim/" + s.udid, kind: .service, title: s.name,
                                subtitle: tr("iOS 模拟器", "Simulator") + " · " + s.runtime, actions: [Self.stop],
                                details: ["kind": "simulator", "udid": s.udid]))
        }
        let me = getuid()
        for p in table.procs.values where p.uid == me && !p.isZombie {
            guard let (kind, title) = Self.daemon(p) else { continue }
            out.append(Resource(plugin: Self.id, localID: kind + "/" + p.identity.key, kind: .service, title: title,
                                subtitle: (projectLabel(p.cwd).map { $0 + " · " } ?? "") + tr("运行 \(formatAge(ctx.now.timeIntervalSince(p.startTime)))", "running \(formatAge(ctx.now.timeIntervalSince(p.startTime)))"),
                                cost: Cost(memory: treeBytes(p.pid)), actions: [Self.stop],
                                details: ["kind": "process", "identity": p.identity.key]))
        }
        return out.sorted { $0.cost.memory > $1.cost.memory }
    }

    /// Long-lived build daemons and emulators, recognized by their command line.
    static func daemon(_ p: Proc) -> (String, String)? {
        let cmd = p.commandLine
        if cmd.contains("org.gradle.launcher.daemon.bootstrap.GradleDaemon") { return ("gradle", tr("Gradle 守护进程", "Gradle daemon")) }
        if cmd.contains("org.jetbrains.kotlin.daemon.KotlinCompileDaemon") { return ("kotlin", tr("Kotlin 编译守护进程", "Kotlin compile daemon")) }
        if p.name.hasPrefix("qemu-system") || p.name == "emulator", let i = p.argv.firstIndex(of: "-avd"), i + 1 < p.argv.count {
            return ("android", tr("Android 模拟器 \(p.argv[i + 1])", "Android emulator \(p.argv[i + 1])"))
        }
        return nil
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        guard action == Self.stop.id else { return ActionOutcome(.refused, tr("不支持这个操作", "Not supported")) }
        lock.lock(); cached = nil; lock.unlock()
        switch r.details["kind"] {
        case "brew"?:
            guard let name = r.details["name"], let brew = which("brew"),
                  let res = runCommand(brew, ["services", "stop", name], timeout: 60) else { return ActionOutcome(.failed, tr("brew 没有响应", "brew didn’t respond")) }
            return res.status == 0 ? ActionOutcome(.done, tr("已停止 \(name)（可以用 brew services start \(name) 重新启动）", "Stopped \(name) (brew services start \(name) brings it back)"), freedBytes: r.cost.memory)
                                   : ActionOutcome(.failed, tr("brew services stop 返回 \(res.status)", "brew services stop failed with \(res.status)"))
        case "simulator"?:
            guard let udid = r.details["udid"], let res = runCommand("/usr/bin/xcrun", ["simctl", "shutdown", udid], timeout: 60) else {
                return ActionOutcome(.failed, tr("simctl 没有响应", "simctl didn’t respond"))
            }
            return res.status == 0 ? ActionOutcome(.done, tr("已关闭模拟器 \(r.title)", "Shut down \(r.title)")) : ActionOutcome(.failed, tr("simctl 返回 \(res.status)", "simctl failed with \(res.status)"))
        case "process"?:
            guard let id = r.details["identity"].flatMap(ProcIdentity.init(key:)) else { break }
            let report = reap(id)
            if report.alreadyGone { return ActionOutcome(.gone, tr("\(r.title) 已经结束了", "\(r.title) has already exited")) }
            if let why = report.refused { return ActionOutcome(.refused, why) }
            return report.survivors.isEmpty ? ActionOutcome(.done, tr("已停止 \(r.title)", "Stopped \(r.title)"), freedBytes: r.cost.memory)
                                            : ActionOutcome(.failed, tr("还有 \(report.survivors.count) 个进程没结束", "\(plural(report.survivors.count, "process", "processes")) still running"))
        default: break
        }
        return ActionOutcome(.refused, tr("不支持这个操作", "Not supported"))
    }

    // MARK: Parsing

    /// Running services from `brew services info --all --json`.
    static func brewServices(_ s: String) -> [BrewService] {
        guard let a = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [[String: Any]] else { return [] }
        return a.compactMap { o in
            guard let name = o["name"] as? String, o["running"] as? Bool == true else { return nil }
            return BrewService(name: name, pid: (o["pid"] as? NSNumber).map { pid_t($0.int32Value) })
        }
    }

    /// Booted devices from `xcrun simctl list devices booted -j`.
    static func simulators(_ s: String) -> [Simulator] {
        guard let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any],
              let devices = o["devices"] as? [String: [[String: Any]]] else { return [] }
        return devices.flatMap { runtime, list in
            list.compactMap { d -> Simulator? in
                guard d["state"] as? String == "Booted", let udid = d["udid"] as? String else { return nil }
                // "com.apple.CoreSimulator.SimRuntime.iOS-18-2" → "iOS 18.2"
                let short = runtime.split(separator: ".").last.map { $0.replacingOccurrences(of: "-", with: " ") } ?? runtime
                let pretty = short.replacingOccurrences(of: #"(\d+) (\d+)"#, with: "$1.$2", options: .regularExpression)
                return Simulator(udid: udid, name: d["name"] as? String ?? udid, runtime: pretty)
            }
        }
    }
}
