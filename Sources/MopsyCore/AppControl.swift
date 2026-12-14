#if canImport(AppKit)
import AppKit
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// Result of asking one memory group to exit. A graceful exit never escalates to SIGKILL; the user can choose
/// 强制结束 separately after seeing that some processes did not leave.
public struct UsageTerminationReport: Codable {
    public let requested: [pid_t]
    public let exited: [pid_t]
    public let survivors: [pid_t]
    public let forced: Bool
    public let refused: String?

    public var succeeded: Bool { refused == nil && survivors.isEmpty }
}

/// Ends exactly the identities captured in an `AppUsage` row. It does not follow a recycled PID and it refuses
/// another user's processes. The normal path asks a GUI app to quit and sends SIGTERM to its helpers; the force
/// path sends SIGKILL only after the same identity check.
public func terminateAppUsage(_ app: AppUsage, force: Bool, grace: TimeInterval = 4) -> UsageTerminationReport {
    let ids = Array(Dictionary((app.members + app.responsibles).map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a }).values)
    guard !app.otherUser else {
        return UsageTerminationReport(requested: [], exited: [], survivors: [], forced: force, refused: tr("这是其他用户或系统服务的进程", "This belongs to another user or a system service"))
    }
    guard !ids.isEmpty else {
        return UsageTerminationReport(requested: [], exited: [], survivors: [], forced: force, refused: tr("没有可操作的进程", "No processes to act on"))
    }
    guard !ids.contains(where: { $0.pid == getpid() }) else {
        return UsageTerminationReport(requested: ids.map(\.pid), exited: [], survivors: ids.map(\.pid), forced: force,
                                      refused: tr("不能结束 Mopsy 自己", "Mopsy can't end itself"))
    }
    var live: [ProcIdentity] = []
    for id in ids {
        guard let current = startTime(of: id.pid) else { continue }
        guard abs(current.timeIntervalSince(id.startTime)) < 0.001 else {
            return UsageTerminationReport(requested: ids.map(\.pid), exited: [], survivors: ids.map(\.pid), forced: force,
                                          refused: tr("进程号 \(id.pid) 已被别的进程复用，未执行", "PID \(id.pid) now belongs to another process; nothing was done"))
        }
        live.append(id)
    }
    guard !live.isEmpty else {
        return UsageTerminationReport(requested: ids.map(\.pid), exited: ids.map(\.pid), survivors: [], forced: force,
                                      refused: tr("目标进程已经全部退出，未执行", "All target processes have already exited; nothing was done"))
    }

    let primary = app.responsibles.first(where: { live.contains($0) })
    if force {
        for id in live where isAlive(id) { kill(id.pid, SIGKILL) }
    } else {
        var askedApp = false
        #if canImport(AppKit)
        if let primary, isAlive(primary), let running = NSRunningApplication(processIdentifier: primary.pid) {
            askedApp = running.terminate()
        }
        #endif
        for id in live where isAlive(id) {
            // Let NSRunningApplication perform the GUI app's graceful shutdown. Its helpers and command-line
            // groups still need an ordinary TERM, and a failed terminate request falls back to TERM for the app.
            if askedApp, primary == id { continue }
            kill(id.pid, SIGTERM)
        }
    }

    let deadline = Date().addingTimeInterval(force ? 2 : grace)
    while Date() < deadline, live.contains(where: isAlive) { usleep(100_000) }
    let exited = ids.filter { !isAlive($0) }.map(\.pid).sorted()
    let survivors = live.filter(isAlive).map(\.pid).sorted()
    return UsageTerminationReport(requested: ids.map(\.pid).sorted(), exited: exited, survivors: survivors,
                                  forced: force, refused: nil)
}
