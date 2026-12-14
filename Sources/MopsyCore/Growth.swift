import Foundation

public struct GrowthAlert: Identifiable {
    public var id: String { identity.key }
    public let identity: ProcIdentity
    public let name: String
    public let app: String?
    public let from: UInt64
    public let to: UInt64
    public let over: TimeInterval
    public var grown: UInt64 { to > from ? to - from : 0 }
}

/// Watches each of our processes' memory over a sliding window and reports the ones that keep growing:
/// the "renderer that reached 5G after a week" case. It only reads; restarting is left to the user.
public final class GrowthTracker {
    private var history: [ProcIdentity: [(time: Date, bytes: UInt64)]] = [:]
    /// Size at which we last alerted, so a process is reported again only after growing by another threshold.
    private var alertedAt: [ProcIdentity: UInt64] = [:]
    public init() {}

    /// Feed one snapshot. Returns every process currently over the threshold, and the subset that is new.
    public func update(_ table: ProcTable, uid: uid_t, settings: Settings, now: Date) -> (all: [GrowthAlert], new: [GrowthAlert]) {
        let window = settings.growthWindowMinutes * 60
        let threshold = UInt64(settings.growthAlertMB * 1_048_576)
        var all: [GrowthAlert] = [], new: [GrowthAlert] = []
        var seen = Set<ProcIdentity>()
        for p in table.procs.values where p.uid == uid && p.readable {
            let id = p.identity
            seen.insert(id)
            var h = history[id, default: []]
            h.append((now, p.footprint))
            h.removeAll { now.timeIntervalSince($0.time) > window }
            history[id] = h
            guard settings.growthAlert, let first = h.first, now.timeIntervalSince(first.time) >= 60,
                  p.footprint > first.bytes, p.footprint - first.bytes >= threshold else { continue }
            let alert = GrowthAlert(identity: id, name: p.name, app: appName(fromPath: p.path), from: first.bytes,
                                    to: p.footprint, over: now.timeIntervalSince(first.time))
            all.append(alert)
            if p.footprint >= (alertedAt[id] ?? 0) + threshold {
                alertedAt[id] = p.footprint
                new.append(alert)
            }
        }
        history = history.filter { seen.contains($0.key) }
        alertedAt = alertedAt.filter { seen.contains($0.key) }
        return (all.sorted { $0.grown > $1.grown }, new)
    }
}
