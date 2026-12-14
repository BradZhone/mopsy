import Foundation

/// What automation is doing about one finding, for the panel.
public enum AutoStatus: Equatable {
    /// Will be cleaned on its own at about this time if it stays unused.
    case due(Date)
    /// Would be cleaned now, but automation is held back (paused, hourly limit, shadow mode).
    case held(String)
    /// The rule is on 自动 but the evidence is not strong enough to act without asking.
    case needsConfirm(String)
}

/// What the app should do after a scan. Kept free of side effects so it can be tested with a fake clock.
public struct PolicyDecision {
    /// Rule in auto mode, cleanable for long enough, not throttled: clean now.
    public var autoClean: [Finding] = []
    /// Shadow mode: log that auto would have cleaned these.
    public var shadow: [Finding] = []
    /// Newly confirmed cleanable findings to tell the user about.
    public var notify: [Finding] = []
    /// Per finding id, for rules set to 自动.
    public var status: [String: AutoStatus] = [:]
}

public struct PolicyState {
    var lastSeen: Set<String> = []
    var notified: Set<String> = []
    var shadowed: Set<String> = []
    /// When each finding was first seen cleanable in an unbroken run of scans. Any scan where it is in use, or gone, resets it.
    var eligibleSince: [String: Date] = [:]
    var autoCleans: [(time: Date, rule: String)] = []
    public var pausedUntil: Date? = nil
    public var graceUntil: Date? = nil
    public init() {}

    public mutating func noteAutoClean(rule: String, at time: Date) { autoCleans.append((time, rule)) }
}

public extension Settings {
    /// The tier a finding is shown in. Rules set to 只列出 never prompt, so their findings sit with the information-only ones.
    func shownVerdict(_ f: Finding) -> Verdict { mode(f.rule) == .list ? .observe : f.verdict }
}

/// Findings the user should see: drops rules turned off and processes they dismissed.
public func visibleFindings(_ findings: [Finding], settings: Settings) -> [Finding] {
    let ignored = Set(settings.ignoredIdentities)
    return findings.filter { settings.mode($0.rule) != .off && !ignored.contains($0.root.identity.key) }
}

public func decide(_ findings: [Finding], settings: Settings, state: inout PolicyState, now: Date) -> PolicyDecision {
    var d = PolicyDecision()
    let visible = visibleFindings(findings, settings: settings)
    let ids = Set(visible.map(\.id))
    var eligible: [String: Date] = [:]
    defer {
        state.lastSeen = ids
        state.eligibleSince = eligible
        state.notified.formIntersection(ids)
        state.shadowed.formIntersection(ids)
    }

    state.autoCleans.removeAll { now.timeIntervalSince($0.time) > 3600 }
    let paused = state.pausedUntil.map { now < $0 } ?? false
    let grace = state.graceUntil.flatMap { now < $0 ? $0 : nil }
    var perRule = Dictionary(grouping: state.autoCleans, by: \.rule).mapValues(\.count)
    var total = state.autoCleans.count

    for f in visible where f.verdict != .observe {
        let mode = settings.mode(f.rule)
        var quiet = false
        if mode == .auto && f.verdict == .autoClean {
            let since = state.eligibleSince[f.id] ?? now
            eligible[f.id] = since
            // A finding first seen in this scan always waits one more interval; `autoHold` can ask for longer.
            let readyAt = since.addingTimeInterval(f.autoHold)
            let ready = state.eligibleSince[f.id] != nil && now >= readyAt
            if !ready || (grace.map { now < $0 } ?? false) {
                d.status[f.id] = .due(max(readyAt, grace ?? readyAt, now.addingTimeInterval(settings.scanIntervalSeconds)))
                quiet = true
            } else if settings.shadowMode {
                d.status[f.id] = .held(tr("影子模式：只记录，不动手", "Shadow mode: recording only, not acting"))
                if !state.shadowed.contains(f.id) { d.shadow.append(f); state.shadowed.insert(f.id) }
            } else if paused {
                d.status[f.id] = .held(tr("自动清理已暂停", "Auto-clean is paused"))
            } else if perRule[f.rule, default: 0] >= settings.maxAutoCleansPerRulePerHour || total >= settings.maxAutoCleansPerHour {
                d.status[f.id] = .held(tr("这一小时自动清理的次数到上限了", "Hit the auto-clean limit for this hour"))
            } else {
                d.autoClean.append(f)
                perRule[f.rule, default: 0] += 1
                total += 1
                continue
            }
        } else if mode == .auto {
            d.status[f.id] = .needsConfirm(f.needsConfirmReason ?? tr("证据不够确定", "The evidence isn't strong enough"))
        }
        // Something automation is about to handle on its own is not worth a notification.
        guard !quiet, state.lastSeen.contains(f.id) else { continue }
        if (mode == .ask || mode == .auto) && settings.notifyOnAsk && !state.notified.contains(f.id) {
            d.notify.append(f)
            state.notified.insert(f.id)
        }
    }
    return d
}

/// Sustained memory pressure or low swap → one reminder, then quiet for the cooldown.
public struct PressureWatch {
    private var since: Date? = nil
    private var lastAlert: Date? = nil
    public init() {}

    public mutating func update(_ s: SystemStats, settings: Settings, now: Date) -> Bool {
        guard settings.pressureAlert else { since = nil; return false }
        let bad = s.pressure >= .warning || (s.swapTotal > 0 && s.swapFreeFraction * 100 < settings.pressureAlertSwapFreePercent)
        guard bad else { since = nil; return false }
        if since == nil { since = now }
        guard now.timeIntervalSince(since!) >= settings.pressureAlertSustainSeconds else { return false }
        if let last = lastAlert, now.timeIntervalSince(last) < settings.pressureAlertCooldownMinutes * 60 { return false }
        lastAlert = now
        return true
    }
}
