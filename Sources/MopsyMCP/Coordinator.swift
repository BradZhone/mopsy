import Foundation
import MopsyCore
import MopsyKit
import MopsyPlugins

/// Commands that typically take a lot of memory for a while: builds, test runs, bundlers, containers, local models.
/// What an agent is about to run is checked against these before it starts (its hook), never anything else.
public enum HeavyCommand {
    /// Each matches at the start of one command of a command line (after `cd x &&`, `FOO=1`, `sudo`, `time`…),
    /// so a commit message or an echo that only mentions "make" or "jest" never counts.
    static let patterns: [NSRegularExpression] = [
        #"^(npm|pnpm|yarn|bun)\s+(run\s+)?(build|test|e2e|dev|start|typecheck|storybook)\b"#,
        #"^(npx|pnpx|bunx|pnpm\s+exec|yarn)\s+(tsc|vite|webpack|next|jest|vitest|playwright|nx|turbo)\b"#,
        #"^(tsc|webpack|jest|vitest|turbo|nx|xcodebuild|pytest|tox|gradle|mvn|bazel|make|ninja)\b"#,
        #"^(\./)?gradlew\b"#, #"^(vite|next|nuxt|astro|remix)\s+(build|dev)\b"#, #"^playwright\s+test\b"#,
        #"^cargo\s+(build|test|run|bench|clippy)\b"#, #"^go\s+(build|test)\b"#, #"^swift\s+(build|test)\b"#,
        #"^cmake\s+--build\b"#, #"^python3?\s+-m\s+pytest\b"#,
        #"^docker(-compose)?\s+(build|compose\s+up|up|run)\b"#, #"^podman\s+(build|run)\b"#,
        #"^ollama\s+(run|pull|serve)\b"#, #"^llama-(server|cli)\b"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static let separators = try! NSRegularExpression(pattern: #"&&|\|\||[;|\n(]|\$\("#)
    static let prefixes: Set<String> = ["sudo", "time", "nice", "exec", "command", "env", "caffeinate"]

    /// The heavy part of `command` ("npm run build"), or nil when it doesn't look heavy.
    public static func match(_ command: String) -> String? {
        let ns = command as NSString
        var segments: [String] = [], last = 0
        for m in separators.matches(in: command, range: NSRange(location: 0, length: ns.length)) {
            segments.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        segments.append(ns.substring(from: last))
        for segment in segments {
            var words = segment.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            // Leading FOO=bar assignments and wrappers like sudo or time.
            while let w = words.first, (w.contains("=") && !w.hasPrefix("-")) || prefixes.contains(w) { words.removeFirst() }
            let line = words.joined(separator: " ")
            let range = NSRange(line.startIndex..., in: line)
            for re in patterns {
                if let m = re.firstMatch(in: line, range: range), let r = Range(m.range, in: line) { return String(line[r]) }
            }
        }
        return nil
    }
}

/// What the steward says about a command an agent is about to run.
public enum GateDecision: Equatable {
    case allow
    /// Run it; `note` goes to the agent with its next hook or tool reply.
    case allowWithNote(String)
    /// Don't run it now, for `reason` (shown to the agent).
    case hold(String)
}

extension MCPServer {
    public static let stewardName = "Mopsy steward"

    /// The machine in a sentence the agent can act on.
    func pressureLine(_ s: SystemStats, paging: Double) -> String {
        var parts = ["memory \(formatBytes(s.memoryUsed)) of \(formatBytes(s.totalMemory)) in use"]
        if s.swapTotal > 0 { parts.append("swap \(formatBytes(s.swapUsed)) of \(formatBytes(s.swapTotal))") }
        if paging > 1_048_576 { parts.append("paging \(formatBytes(UInt64(paging)))/s") }
        return parts.joined(separator: ", ")
    }

    /// The heaviest things running, for "what is taking it".
    func biggest(_ resources: [Resource], limit: Int = 3) -> String {
        resources.filter { $0.plugin == JobsPlugin.id || $0.plugin == AppsPlugin.id }
            .sorted { $0.cost.memory > $1.cost.memory }.prefix(limit)
            .map { "\($0.title) \(formatBytes($0.cost.memory))" }.joined(separator: ", ")
    }

    /// Decides about `command` for `session` under `mode`. With `.free` it may act first, within what agents may
    /// do (pause low-priority registered tasks, unload idle local models, end leftovers Mopsy would clean anyway),
    /// through the broker like any agent. Every decision but a quiet allow is logged for the user.
    public func gate(_ command: String, session: AgentSessionRef?, mode: Settings.StewardMode,
                     log: StewardLog, messages: AgentMessageStore) -> GateDecision {
        guard let heavy = HeavyCommand.match(command) else { return .allow }
        let s = machine.stats(), paging = machine.paging()
        let risk = MemoryRisk.assess(s, uptime: machine.uptime(), paging: paging)
        guard risk.level != .none else { return .allow }
        let line = pressureLine(s, paging: paging)
        let who = session?.name ?? tr("一个 agent", "an agent")
        if risk.level == .high || mode == .remind {
            // Once in a while is enough: a reminder on every build would just be noise.
            let recent = log.recent(30).contains { $0.kind == .reminded && $0.session?.id == session?.id && Date().timeIntervalSince($0.at) < 600 }
            if recent { return .allow }
            let note = "Mopsy: memory is tight (\(line)). `\(heavy)` was let through; prefer one heavy task at a time, and register long work with register_task."
            log.add(StewardEvent(kind: .reminded, session: session, command: command, summary: tr("内存紧张，提醒后放行了 \(who) 的 \(heavy)", "Let \(who) run \(heavy) while memory is tight, with a reminder")))
            if let session { messages.post(note, to: session.id) }
            return .allowWithNote(note)
        }
        let collected = machine.collect(registry, [JobsPlugin.id, AppsPlugin.id, LeftoversPlugin.id, LocalModelsPlugin.id])
        if mode == .free {
            let freed = makeRoom(collected, sparing: session)
            if !freed.isEmpty {
                let what = freed.map { "\($0.0) (\(formatBytes($0.1)))" }.joined(separator: ", ")
                let note = "Mopsy made room before `\(heavy)`: \(what). Memory was nearly exhausted (\(line))."
                log.add(StewardEvent(kind: .freed, session: session, command: command, summary: tr("为 \(who) 的 \(heavy) 腾出了内存：\(what)", "Made room for \(who)'s \(heavy): \(what)")))
                if let session { messages.post(note, to: session.id) }
                return .allowWithNote(note)
            }
        }
        let big = biggest(collected)
        let reason = "Mopsy held this back: memory is nearly exhausted (\(line))" + (big.isEmpty ? "" : "; the biggest users are \(big)")
            + ". Starting `\(heavy)` now would slow everything down and may get processes killed. Wait for memory to free up "
            + "(Mopsy tells you when there is room again), run smaller steps, or ask the user to free memory in Mopsy's panel."
        log.add(StewardEvent(kind: .held, session: session, command: command, summary: tr("拦下了 \(who) 的 \(heavy)：内存快用完了", "Held back \(who)'s \(heavy): memory nearly exhausted")))
        return .hold(reason)
    }

    /// Reversible steps first, then leftovers; each through the broker as the steward, so `agentAutonomy` applies.
    func makeRoom(_ resources: [Resource], sparing session: AgentSessionRef?) -> [(String, UInt64)] {
        var done: [(String, UInt64)] = []
        func run(_ r: Resource, _ action: String) {
            let o = broker.perform(ActionRequest(resourceID: r.id, action: action, origin: .agent(Self.stewardName)))
            if o.succeeded { done.append(("\(r.action(action)?.title ?? action) \(r.title)", r.cost.memory)) }
        }
        // Low-priority work agents registered (not this session's own).
        let low = tasks.live().filter { $0.priority == .low }.compactMap(\.process)
        for r in resources where r.plugin == JobsPlugin.id && r.action("pause") != nil {
            // A task of the session that asked stays: it would only be making room for itself.
            let own = session.map { s in (r.details["cwd"] ?? "").hasPrefix(s.folder) && !s.folder.isEmpty } ?? false
            if low.contains(where: { r.localID == $0.key }), !own { run(r, "pause") }
        }
        for r in resources where r.plugin == LocalModelsPlugin.id && r.action("unload") != nil && r.state == .idle { run(r, "unload") }
        for r in resources where r.plugin == LeftoversPlugin.id && r.suggestion?.strength == .auto && r.action("end") != nil { run(r, "end") }
        return done
    }

    /// Sessions that were held back hear when memory has room again (the next time anything checks).
    public func announceRoom(log: StewardLog, messages: AgentMessageStore) {
        guard log.hasUnresolvedHolds else { return }
        let s = machine.stats(), paging = machine.paging()
        let risk = MemoryRisk.assess(s, uptime: machine.uptime(), paging: paging)
        guard risk.level != .critical else { return }
        for e in log.resolveHeld() {
            guard let session = e.session else { continue }
            messages.post("Mopsy: there is room again (\(pressureLine(s, paging: 0))). You can run `\(e.command.map { HeavyCommand.match($0) ?? $0 } ?? "it")` now.", to: session.id)
            log.add(StewardEvent(kind: .resumed, session: session, command: e.command, summary: tr("告诉 \(session.name) 现在有空间了", "Told \(session.name) there is room again")))
        }
    }
}
