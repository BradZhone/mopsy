import Foundation

/// Everything the user can change. Stored as JSON so the app, the CLI and the user's editor share one file.
/// Unknown or missing keys fall back to defaults, so old files keep working after upgrades.
public struct Settings: Codable, Equatable {
    public var ruleModes: [String: RuleMode] = Dictionary(uniqueKeysWithValues: ruleCatalog.map { ($0.id, $0.defaultMode) })

    // Thresholds used by the scanner.
    public var minAgeMinutes: Double = 10
    public var idleCPUPercent: Double = 2
    public var logQuietMinutes: Double = 15
    public var caffeinateMaxHours: Double = 2
    public var duplicateThreshold: Int = 3
    public var memoryHogGB: Double = 3
    /// Regexes matched against the full command line. Matching trees are never reported.
    public var protectPatterns: [String] = [
        #"\b(mysqld|postgres|redis-server|mongod|clickhouse)\b"#,
        #"\bopencode serve\b"#,
    ]
    #if os(Windows)
    /// The Windows folder: Explorer, svchost and the rest of the OS.
    public var protectedPathPrefixes: [String] = [windowsDirectory + "\\"]
    #else
    public var protectedPathPrefixes: [String] = [
        "/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/",
        "/usr/local/munki", "/usr/local/munkireport",
    ]
    #endif

    // Automation.
    /// While on, rules set to auto only log what they would have cleaned.
    public var shadowMode = true
    public var maxAutoCleansPerRulePerHour = 3
    public var maxAutoCleansPerHour = 10
    public var graceAfterLaunchMinutes: Double = 10
    public var graceAfterWakeMinutes: Double = 5
    /// A leftover started by an agent session that is still open must stay idle this long before automation acts:
    /// the agent may come back to the dev server it started.
    public var liveSessionIdleMinutes: Double = 30

    // App behaviour.
    public var scanIntervalSeconds: Double = 30
    public var notifyOnAsk = true
    /// Warn when one process grows by `growthAlertMB` within `growthWindowMinutes` (a likely leak).
    public var growthAlert = true
    public var growthAlertMB: Double = 500
    public var growthWindowMinutes: Double = 10
    /// Containers: show them in the panel, call a compose project idle after this many hours without a
    /// connection from the Mac, and warn when an image built for another CPU keeps a core busy.
    public var dockerEnabled = true
    public var dockerIdleHours: Double = 4
    public var dockerEmulationAlert = true
    public var pressureAlert = true
    public var pressureAlertSwapFreePercent: Double = 10
    public var pressureAlertSustainSeconds: Double = 60
    public var pressureAlertCooldownMinutes: Double = 30
    public var showMemoryInMenuBar = true
    /// Off by default: on a notched MacBook every extra point of width risks the icon being hidden.
    public var showSwapInMenuBar = false
    public var showCPUInMenuBar = false

    /// Process identities the user dismissed ("忽略这一次"). Pruned once the process is gone.
    public var ignoredIdentities: [String] = []

    /// Interface language: follow macOS, or force Chinese or English.
    public var language: Language = .system
    /// The built-in assistant (off until the user connects a model). The API key is not kept here: `KeyStore` keeps it
    /// encrypted in a file of its own.
    public var assistantEnabled = false
    public var assistantFormat = "openai"
    public var assistantBaseURL = "https://api.openai.com/v1"
    public var assistantModel = ""
    /// Tokens per day the assistant may use; it stops and says so when the budget is spent. 0 means no limit.
    /// One question with a few tool calls costs roughly 15–25k tokens, so the default allows about twenty-five.
    public var assistantDailyTokens = 500_000
    /// When memory runs critically low, let the assistant decide what to do (within agentAutonomy) and report back.
    public var assistantActsOnPressure = false
    /// The user's standing instructions to the assistant, in their own words.
    public var assistantNotes = ""

    /// Look for a newer release once a day (one request to the GitHub API; nothing about this Mac is sent).
    public var checkForUpdates = true

    /// The first-launch welcome has been shown. Settings files from before it existed count as shown.
    public var onboarded = false

    /// Plugin ids the user turned off. Everything else that is installed runs.
    public var disabledPlugins: [String] = []
    /// The highest action risk an AI agent may run without asking: 0 none, 1 reversible (pause, unload). Never above 2.
    public var agentAutonomy: Int = 1
    /// What Mopsy does when an agent (through its hooks) is about to start heavy work while memory is nearly gone.
    public var stewardMode: StewardMode = .hold

    public enum StewardMode: String, Codable, CaseIterable {
        /// Let it run; the agent hears that memory is tight.
        case remind
        /// Hold the command back with the reason, and tell the agent when there is room again.
        case hold
        /// Also make room first, within what agents may do (pause low-priority tasks, unload idle models…).
        case free
    }

    public init() {}

    /// Starting points offered on first launch. They only change which sections show and which rules act alone;
    /// everything stays adjustable in Settings.
    public enum Preset: String, CaseIterable {
        /// Memory, apps and leftovers; developer and AI sections off.
        case everyday
        /// Everything on; rules ask before cleaning.
        case developer
        /// Everything on; leftovers that agents and dev tools leave behind are cleaned automatically.
        case aiHeavy
    }

    public mutating func apply(_ preset: Preset) {
        let devAndAI = ["containers", "vms", "dev-services", "ai-agents", "local-models"]
        disabledPlugins.removeAll { devAndAI.contains($0) }
        let autoRules = [RuleID.mcp, RuleID.devServer, RuleID.staticServer, RuleID.testRunner, RuleID.headless,
                         RuleID.agentTask, RuleID.languageServer]
        switch preset {
        case .everyday:
            disabledPlugins += devAndAI
            dockerEnabled = false
        case .developer:
            dockerEnabled = true
        case .aiHeavy:
            dockerEnabled = true
            for r in autoRules { ruleModes[r] = .auto }
            // Automatic cleanup still waits for the long idle period and hourly limits; shadow mode would only log.
            shadowMode = false
            agentAutonomy = max(agentAutonomy, 1)
        }
        onboarded = true
    }

    public func mode(_ rule: String) -> RuleMode { ruleModes[rule] ?? ruleInfo(rule)?.defaultMode ?? .list }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ into: inout T) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { into = v }
        }
        if let modes = try? c.decodeIfPresent([String: String].self, forKey: .ruleModes) {
            for (k, v) in modes { if let m = RuleMode(rawValue: v) { ruleModes[k] = m } }
        }
        get(.minAgeMinutes, &minAgeMinutes); get(.idleCPUPercent, &idleCPUPercent)
        get(.logQuietMinutes, &logQuietMinutes); get(.caffeinateMaxHours, &caffeinateMaxHours)
        get(.duplicateThreshold, &duplicateThreshold); get(.memoryHogGB, &memoryHogGB)
        get(.protectPatterns, &protectPatterns); get(.protectedPathPrefixes, &protectedPathPrefixes)
        get(.shadowMode, &shadowMode)
        get(.maxAutoCleansPerRulePerHour, &maxAutoCleansPerRulePerHour); get(.maxAutoCleansPerHour, &maxAutoCleansPerHour)
        get(.graceAfterLaunchMinutes, &graceAfterLaunchMinutes); get(.graceAfterWakeMinutes, &graceAfterWakeMinutes)
        get(.liveSessionIdleMinutes, &liveSessionIdleMinutes)
        get(.scanIntervalSeconds, &scanIntervalSeconds); get(.notifyOnAsk, &notifyOnAsk)
        get(.growthAlert, &growthAlert); get(.growthAlertMB, &growthAlertMB); get(.growthWindowMinutes, &growthWindowMinutes)
        get(.dockerEnabled, &dockerEnabled); get(.dockerIdleHours, &dockerIdleHours); get(.dockerEmulationAlert, &dockerEmulationAlert)
        get(.pressureAlert, &pressureAlert); get(.pressureAlertSwapFreePercent, &pressureAlertSwapFreePercent)
        get(.pressureAlertSustainSeconds, &pressureAlertSustainSeconds); get(.pressureAlertCooldownMinutes, &pressureAlertCooldownMinutes)
        get(.showMemoryInMenuBar, &showMemoryInMenuBar); get(.showSwapInMenuBar, &showSwapInMenuBar); get(.showCPUInMenuBar, &showCPUInMenuBar)
        get(.ignoredIdentities, &ignoredIdentities)
        get(.disabledPlugins, &disabledPlugins); get(.agentAutonomy, &agentAutonomy); get(.language, &language)
        onboarded = (try? c.decodeIfPresent(Bool.self, forKey: .onboarded)) ?? true
        get(.assistantEnabled, &assistantEnabled); get(.assistantFormat, &assistantFormat); get(.assistantBaseURL, &assistantBaseURL)
        get(.assistantModel, &assistantModel); get(.assistantDailyTokens, &assistantDailyTokens)
        get(.assistantActsOnPressure, &assistantActsOnPressure); get(.assistantNotes, &assistantNotes)
        get(.checkForUpdates, &checkForUpdates)
        get(.stewardMode, &stewardMode)
    }

    /// Patterns that fail to compile are skipped rather than crashing the scanner.
    public var compiledProtectPatterns: [Pattern] { protectPatterns.compactMap(Pattern.init) }

    public static func isValidPattern(_ s: String) -> Bool { Pattern(s) != nil }

    /// A protect pattern that matches this command and its later reruns: the program name plus its first argument.
    public static func protectPattern(for proc: Proc) -> String {
        let words = proc.argv.isEmpty ? [proc.name] : proc.argv
        let parts = words.prefix(3).map { ($0 as NSString).lastPathComponent }.filter { !$0.hasPrefix("-") }
        return parts.prefix(2).map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: ".*")
    }
}

public enum Paths {
    /// `MOPSY_HOME` puts settings and logs in one folder of its own: for trying things out, scripts and tests,
    /// without touching the real settings (on macOS, changing HOME doesn't move Application Support).
    static var override: URL? {
        ProcessInfo.processInfo.environment["MOPSY_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    }
    /// Whether `MOPSY_HOME` is in effect, so nothing outside it should be touched either.
    public static var isOverridden: Bool { override != nil }

    public static var supportDir: URL {
        if let o = override { return o }
        #if os(Linux)
        // XDG: ~/.local/share/mopsy unless XDG_DATA_HOME says otherwise.
        let base = ProcessInfo.processInfo.environment["XDG_DATA_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share")
        return base.appendingPathComponent("mopsy")
        #elseif os(Windows)
        return windowsFolder("APPDATA", fallback: "AppData/Roaming").appendingPathComponent("Mopsy")
        #else
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Mopsy")
        #endif
    }
    public static var settingsFile: URL { supportDir.appendingPathComponent("settings.json") }
    public static var logsDir: URL {
        if let o = override { return o.appendingPathComponent("Logs") }
        #if os(Linux)
        let base = ProcessInfo.processInfo.environment["XDG_STATE_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state")
        return base.appendingPathComponent("mopsy")
        #elseif os(Windows)
        return windowsFolder("LOCALAPPDATA", fallback: "AppData/Local").appendingPathComponent("Mopsy/Logs")
        #else
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Mopsy")
        #endif
    }

    #if os(Windows)
    /// %APPDATA% or %LOCALAPPDATA%, or where they normally are under the profile.
    private static func windowsFolder(_ variable: String, fallback: String) -> URL {
        ProcessInfo.processInfo.environment[variable].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(fallback)
    }
    #endif
    public static var journalFile: URL { logsDir.appendingPathComponent("journal.jsonl") }
    public static var restartLogsDir: URL { logsDir.appendingPathComponent("restarted") }

    /// Mopsy was called ProcSweep before 0.9. Moves the old settings and history folders to the new names, once,
    /// and only when nothing is at the new place yet. Returns what was moved, for the log.
    @discardableResult
    public static func migrateFromProcSweep(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        let fm = FileManager.default
        var moved: [String] = []
        for (old, new) in [("Library/Application Support/ProcSweep", "Library/Application Support/Mopsy"),
                           ("Library/Logs/ProcSweep", "Library/Logs/Mopsy")] {
            let from = home.appendingPathComponent(old), to = home.appendingPathComponent(new)
            guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { continue }
            if (try? fm.moveItem(at: from, to: to)) != nil { moved.append(old + " → " + new) }
        }
        return moved
    }
}

public extension Settings {
    static func load(from url: URL = Paths.settingsFile) -> Settings {
        guard let data = try? Data(contentsOf: url) else { return Settings() }
        return (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    func save(to url: URL = Paths.settingsFile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(self).writeAtomically(to: url)
    }
}
