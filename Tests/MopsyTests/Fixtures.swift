import Foundation
@testable import MopsyCore

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
let me: uid_t = 501
let nodePath = "/Users/me/.nvm/versions/node/v24/bin/node"

func proc(_ pid: pid_t, ppid: pid_t = 1, uid: uid_t = me, start: Date = t0, path: String = nodePath,
          argv: [String] = [], env: [String: String] = [:], cwd: String = "/Users/me/proj",
          stdout: String = "", footprint: UInt64 = 100 << 20, cpu: UInt64 = 0,
          zombie: Bool = false, comm: String? = nil) -> Proc {
    var p = Proc(pid: pid, ppid: ppid, uid: uid, pgid: pid, startTime: start, isZombie: zombie, hasControllingTTY: false,
                 comm: comm ?? (path as NSString).lastPathComponent)
    p.path = path
    p.argv = argv
    p.env = env
    p.cwd = cwd
    p.stdoutPath = stdout
    p.footprint = footprint
    p.cpuNanos = cpu
    p.readable = !zombie
    return p
}

/// A synthetic machine. `before` defaults to the same processes with zero CPU time, one second earlier.
func inputs(_ procs: [Proc], before: [Proc]? = nil, sockets: [pid_t: SocketInfo] = [:], launchd: Set<String> = [],
            apps: Set<pid_t> = [], alive: Set<pid_t> = [], mtimes: [String: Date] = [:],
            now: Date = t0.addingTimeInterval(3 * 3600)) -> ScanInputs {
    let earlier = before ?? procs.map { var p = $0; p.cpuNanos = 0; return p }
    return ScanInputs(
        before: ProcTable(procs: earlier, takenAt: now.addingTimeInterval(-1)),
        after: ProcTable(procs: procs, takenAt: now),
        sockets: SocketMap(byPid: sockets),
        launchd: LaunchdPrograms(paths: launchd),
        uid: me, now: now,
        isRegisteredApp: { apps.contains($0.pid) },
        isAlive: { alive.contains($0) },
        fileModified: { mtimes[$0] })
}

/// `pnpm dev` (100) running `next-server` (101) on :3000.
func devServerTree(rootEnv: [String: String] = [:], stdout: String = "") -> [Proc] {
    [proc(100, argv: ["node", "/opt/homebrew/bin/pnpm", "dev"], env: rootEnv, stdout: stdout, footprint: 50 << 20),
     proc(101, ppid: 100, argv: ["next-server (v16.3.8)"], footprint: 900 << 20)]
}
let listening3000: [pid_t: SocketInfo] = [101: SocketInfo(listening: [ListenSocket(port: 3000, wildcard: true)])]

func scan(_ i: ScanInputs, _ settings: Settings = Settings()) -> [Finding] { Scanner(settings: settings).scan(i).findings }
