import Foundation
import MopsyCore

/// What a plugin is allowed to touch. The broker refuses actions whose capability the manifest does not declare.
public enum Capability: String, Codable, CaseIterable {
    case readProcesses = "processes.read"
    /// Environment variables can hold secrets, so reading them is declared separately.
    case readEnvironment = "processes.environment"
    /// Signal the current user's processes. Root and other users' processes are never signalled.
    case signalProcesses = "processes.signal"
    /// Quit apps through the system's normal quit path.
    case quitApps = "apps.quit"
    /// Run commands the manifest declares.
    case runCommands = "commands.run"
    case readFiles = "files.read"
    /// Move files to the Trash. Plugins never delete outright.
    case trashFiles = "files.trash"
    /// Unix sockets and loopback services such as the Docker engine or a local model server.
    case localNetwork = "network.local"
    /// Remote services. Only LLM providers the user configured.
    case remoteNetwork = "network.remote"
}

/// Who a plugin is for. General users see sections for everyone; the others appear only when they have content.
public enum Audience: String, Codable {
    case everyone, developer, ai
}

/// Operating systems a plugin runs on. The registry skips plugins built for another system.
public enum Platform: String, Codable, CaseIterable {
    case macOS = "macos", linux, windows

    public static var current: Platform {
        #if os(macOS)
        return .macOS
        #elseif os(Linux)
        return .linux
        #else
        return .windows
        #endif
    }
}

public struct PluginManifest: Codable, Equatable {
    public let id: String
    public let name: String
    public let summary: String
    public let version: String
    public let apiVersion: Int
    public let kinds: [ResourceKind]
    public let audience: Audience
    public let capabilities: Set<Capability>
    public let platforms: Set<Platform>
    public init(id: String, name: String, summary: String, version: String = "1.0", apiVersion: Int = pluginAPIVersion,
                kinds: [ResourceKind], audience: Audience, capabilities: Set<Capability>, platforms: Set<Platform> = Set(Platform.allCases)) {
        self.id = id; self.name = name; self.summary = summary; self.version = version; self.apiVersion = apiVersion
        self.kinds = kinds; self.audience = audience; self.capabilities = capabilities; self.platforms = platforms
    }
}

/// Shared, lazily read machine state for one collection pass, so plugins don't each take their own snapshot.
public final class CollectContext {
    public let settings: Settings
    public let now: Date
    private let previous: ProcTable?
    private let wait: TimeInterval
    /// Off where it costs too much: reading other users' processes runs `top` (about 0.4 s of CPU).
    public let includeOtherUsers: Bool

    public init(settings: Settings, before: ProcTable? = nil, wait: TimeInterval = 1, includeOtherUsers: Bool = false,
                now: Date = Date(), inputs: ScanInputs? = nil) {
        self.settings = settings; self.previous = before; self.wait = wait
        self.includeOtherUsers = includeOtherUsers; self.now = now
        if let inputs { cachedInputs = inputs }
    }

    /// A pass over one usage snapshot the caller already took, for plugins that need no sockets or launchd jobs
    /// (jobs, apps). Plugins that do read `inputs` get an empty socket and launchd view.
    public convenience init(settings: Settings, table: ProcTable, before: ProcTable?, now: Date = Date()) {
        let uid = getuid()
        self.init(settings: settings, now: now, inputs: ScanInputs(
            before: before ?? table, after: table, sockets: SocketMap.scan([]), launchd: LaunchdPrograms(paths: []),
            uid: uid, now: now, isRegisteredApp: { _ in false }, isAlive: { kill($0, 0) == 0 || errno == EPERM },
            fileModified: { _ in nil }))
    }

    private let claimLock = NSLock()
    private var claimedPids = Set<pid_t>()
    /// Processes an earlier plugin in this pass already reported, so later ones don't count them twice
    /// (a big task under ZCode is shown as a task, not again inside ZCode's total).
    public var claimed: Set<pid_t> { claimLock.lock(); defer { claimLock.unlock() }; return claimedPids }
    public func claim<S: Sequence>(_ pids: S) where S.Element == pid_t {
        claimLock.lock(); claimedPids.formUnion(pids); claimLock.unlock()
    }

    private var cachedInputs: ScanInputs?
    /// Two snapshots a moment apart (for CPU %), plus sockets and launchd jobs.
    public var inputs: ScanInputs {
        if let i = cachedInputs { return i }
        let i = ScanInputs.live(before: previous, wait: wait)
        cachedInputs = i
        return i
    }
    public var table: ProcTable { inputs.after }
    public var before: ProcTable { inputs.before }
}

/// Where an action request came from. Automation gets less room than a person.
public enum ActionOrigin: Codable, Equatable {
    case user
    /// A rule the user set to 自动.
    case rule(String)
    /// An AI agent: the built-in steward or an MCP client, by name.
    case agent(String)

    public var label: String {
        switch self {
        case .user: return "user"
        case .rule(let r): return "rule:" + r
        case .agent(let a): return "agent:" + a
        }
    }
}

public struct ActionContext {
    public let origin: ActionOrigin
    /// Nil in read-only hosts (snapshots, tests that must not write history).
    public let journal: Journal?
    public init(origin: ActionOrigin, journal: Journal?) { self.origin = origin; self.journal = journal }
}

/// A source of resources and the actions on them.
///
/// `collect` runs off the main thread and must not change anything. `perform` is only called by the
/// `ActionBroker`, after its checks, with a resource from the plugin's latest `collect`.
public protocol ResourcePlugin: AnyObject {
    var manifest: PluginManifest { get }
    /// Which capability each action needs. Actions missing here are refused.
    func capability(for action: String) -> Capability?
    func collect(_ ctx: CollectContext) throws -> [Resource]
    func perform(_ action: String, on resource: Resource, _ ctx: ActionContext) -> ActionOutcome
}

public extension ResourcePlugin {
    /// Plugins that only report resources need not implement actions.
    func capability(for action: String) -> Capability? { nil }
    func perform(_ action: String, on resource: Resource, _ ctx: ActionContext) -> ActionOutcome {
        ActionOutcome(.refused, tr("这个插件不支持「\(action)」", "This plugin doesn't support “\(action)”"))
    }
}
