#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

public struct ReapReport: Codable {
    public var exitedOnTerm: [pid_t] = []
    public var killed: [pid_t] = []
    public var survivors: [pid_t] = []
    public var refused: String? = nil
    public var frozen = 0
    /// Members found only by a re-walk: forked between our snapshot and SIGSTOP, or during the grace period.
    public var lateMembers = 0
    /// The process had already exited before we got to it.
    public var alreadyGone = false
    public var succeeded: Bool { refused == nil && survivors.isEmpty }
}

/// Stops a whole process tree: freeze it so nothing new forks, SIGTERM, resume, wait, then freeze again and
/// SIGKILL what is left. Every signal is preceded by a pid + start-time check, so a recycled pid is never hit.
///
/// TERM goes to every member at once rather than root first: a root that waits on a stopped child during its own
/// shutdown would otherwise hang until the grace period ends.
/// `sparing`: subtrees inside the target tree that are left running (never stopped or signalled).
public func reap(_ target: ProcIdentity, sparing: [ProcIdentity] = [], grace: TimeInterval = 5) -> ReapReport {
    let spared = Dictionary(sparing.map { ($0.pid, $0.startTime) }, uniquingKeysWith: { a, _ in a })
    var report = ReapReport()
    let first = ProcTable.snapshot(.minimal)
    guard let root = first.procs[target.pid], !root.isZombie else {
        report.alreadyGone = true
        report.refused = tr("进程 \(target.pid) 已经退出了", "Process \(target.pid) has already exited")
        return report
    }
    guard sameStart(root.startTime, target.startTime) else {
        report.refused = tr("进程号 \(target.pid) 已被别的进程复用，没有处理", "PID \(target.pid) now belongs to another process; left alone")
        return report
    }
    guard root.uid == getuid() else { report.refused = tr("不是当前用户的进程", "Not a process of the current user"); return report }

    var members: [pid_t: Date] = [root.pid: root.startTime]
    let rootPGID = root.pgid
    let rootIsGroupLeader = rootPGID == root.pid
    kill(root.pid, SIGSTOP)

    /// Walks down from the root, only through pids whose start time we recorded, and freezes newcomers.
    func freezeNewMembers() -> Int {
        let snap = ProcTable.snapshot(.minimal)
        var added = 0, stack = [root.pid]
        while let pid = stack.popLast() {
            guard let p = snap.procs[pid], !p.isZombie else { continue }
            if let st = spared[pid], sameStart(st, p.startTime) { continue }
            if let known = members[pid] {
                guard sameStart(known, p.startTime) else { continue }
            } else {
                guard p.uid == root.uid else { continue }
                members[pid] = p.startTime
                kill(pid, SIGSTOP)
                added += 1
            }
            stack.append(contentsOf: snap.children[pid] ?? [])
        }
        return added
    }
    func freezeUntilStable() -> Int {
        var total = 0
        for _ in 0..<5 { let n = freezeNewMembers(); total += n; if n == 0 { break } }
        return total
    }
    let seenAtStart = Set(first.tree(root.pid))
    _ = freezeUntilStable()
    report.lateMembers = members.keys.filter { !seenAtStart.contains($0) }.count

    #if os(macOS)
    // Wake as soon as a member exits instead of polling.
    let kq = kqueue()
    defer { close(kq) }
    for pid in members.keys {
        var ev = kevent(ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ONESHOT),
                        fflags: UInt32(NOTE_EXIT), data: 0, udata: nil)
        kevent(kq, &ev, 1, nil, 0, nil)
    }
    #endif
    let termed = members
    for (pid, st) in termed where isSame(pid, st) { kill(pid, SIGTERM) }
    // The root is woken last. If it exits while another member of its process group is still stopped, the group
    // becomes orphaned with a stopped member, and the kernel sends SIGHUP to every process in it: spared subtrees too.
    for (pid, st) in termed where pid != root.pid && isSame(pid, st) { kill(pid, SIGCONT) }
    if isSame(root.pid, root.startTime) { kill(root.pid, SIGCONT) }

    let deadline = Date().addingTimeInterval(grace)
    while Date() < deadline, termed.contains(where: { isSame($0.key, $0.value) }) {
        #if os(macOS)
        var out = kevent()
        var ts = timespec(tv_sec: 0, tv_nsec: 200_000_000)
        _ = kevent(kq, nil, 0, &out, 1, &ts)
        #else
        usleep(100_000)
        #endif
    }
    report.exitedOnTerm = termed.keys.filter { !isSame($0, termed[$0]!) }.sorted()

    let sparedPids = Set(sparing.map(\.pid))
    func isSpared(_ p: Proc) -> Bool {
        guard let st = spared[p.pid] else { return sparedPids.contains(p.ppid) }
        return sameStart(st, p.startTime) || sparedPids.contains(p.ppid)
    }

    /// If the root exits and launchd adopts a child, the child still carries the target's process group. Capture it
    /// before SIGKILL, with the same uid and identity checks used for the original tree walk.
    func freezeAdoptedMembers() -> Int {
        let snap = ProcTable.snapshot(.minimal)
        var added = 0
        for p in snap.procs.values where p.uid == root.uid && p.pgid == rootPGID && !p.isZombie {
            guard !isSpared(p) else { continue }
            if let known = members[p.pid] {
                guard sameStart(known, p.startTime) else { continue }
            } else {
                members[p.pid] = p.startTime
                kill(p.pid, SIGSTOP)
                added += 1
            }
        }
        return added
    }

    let remainingBeforeKill = rootIsGroupLeader ? freezeAdoptedMembers() : 0
    report.lateMembers += remainingBeforeKill
    let remainingRootAlive = isSame(root.pid, root.startTime)
    // Stop the root again before the kill, so it can't fork while its members are ended first (below).
    if remainingRootAlive { kill(root.pid, SIGSTOP); report.lateMembers += freezeUntilStable() }
    // If the root already exited, its surviving children were reparented to launchd. The process-group pass above
    // still finds them; anything that deliberately changed groups cannot safely be attributed and is left alone.

    let remaining = members.filter { isSame($0.key, $0.value) }
    // Members before the root, for the same reason: none may still be stopped when the root's exit orphans the group.
    for (pid, st) in remaining where pid != root.pid && isSame(pid, st) { kill(pid, SIGKILL) }
    let membersDeadline = Date().addingTimeInterval(1)
    while Date() < membersDeadline, remaining.contains(where: { $0.key != root.pid && isSame($0.key, $0.value) }) { usleep(20_000) }
    if let st = remaining[root.pid], isSame(root.pid, st) { kill(root.pid, SIGKILL) }
    let killDeadline = Date().addingTimeInterval(2)
    while Date() < killDeadline, remaining.contains(where: { isSame($0.key, $0.value) }) { usleep(50_000) }
    report.killed = remaining.keys.filter { !isSame($0, remaining[$0]!) }.sorted()
    report.survivors = remaining.keys.filter { isSame($0, remaining[$0]!) }.sorted()
    // A stopped process that outlives SIGKILL (stuck in the kernel) would otherwise stay frozen and look hung.
    for pid in report.survivors { kill(pid, SIGCONT) }
    report.frozen = members.count
    return report
}

#if os(macOS)
/// Start time of a live, non-zombie pid. Zombies and dead pids return nil.
public func startTime(of pid: pid_t) -> Date? {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    var kp = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    guard sysctl(&mib, 4, &kp, &size, nil, 0) == 0, size > 0, kp.kp_proc.p_stat != SZOMB else { return nil }
    let t = kp.kp_proc.p_un.__p_starttime
    return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1e6)
}
#endif

public func isAlive(_ id: ProcIdentity) -> Bool { isSame(id.pid, id.startTime) }

private func isSame(_ pid: pid_t, _ st: Date) -> Bool { startTime(of: pid).map { sameStart($0, st) } ?? false }
private func sameStart(_ a: Date, _ b: Date) -> Bool { abs(a.timeIntervalSince(b)) < 0.001 }
