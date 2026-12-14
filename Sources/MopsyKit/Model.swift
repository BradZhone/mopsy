import Foundation
import SweepCore

/// The plugin API's version. A plugin built for another major version is not loaded.
public let pluginAPIVersion = 1

/// The family a resource belongs to. Surfaces group and order sections by kind.
public enum ResourceKind: String, Codable, CaseIterable {
    case processTree, job, app, containerGroup, vm, service, model, agentSession, diskItem
}

/// Whose resource it is. Only the current user's resources can be acted on.
public enum Owner: String, Codable {
    case user, otherUser, system
}

public enum ResourceState: String, Codable {
    case running, idle, paused, stopped
}

/// What a resource costs the Mac right now. Unknown values are nil, not zero.
public struct Cost: Codable, Equatable {
    public var memory: UInt64
    public var cpu: Double?
    public var disk: UInt64?
    public init(memory: UInt64 = 0, cpu: Double? = nil, disk: UInt64? = nil) {
        self.memory = memory; self.cpu = cpu; self.disk = disk
    }
}

/// How hard an action is to take back. The broker decides who may run it without asking from this alone.
public enum RiskTier: Int, Codable, Comparable, CaseIterable {
    /// Read-only.
    case observe = 0
    /// Fully reversible: pause, unload a model, suspend a VM.
    case reversible
    /// Undone by starting it again: end a leftover, quit an app, stop a container, clear a regenerable cache.
    case restartable
    /// Can lose data: force quit, delete files. Always needs a person in the app.
    case destructive

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var label: String {
        switch self {
        case .observe: return tr("只读", "read-only")
        case .reversible: return tr("可撤销", "reversible")
        case .restartable: return tr("可重新启动", "can be restarted")
        case .destructive: return tr("可能丢数据", "may lose data")
        }
    }
}

/// Something a plugin lets the user (or a rule, or an agent) do to one resource.
public struct ActionDescriptor: Codable, Hashable {
    public let id: String
    public let title: String
    public let risk: RiskTier
    /// False for actions only a person may start, whatever the risk (stopping containers, for example).
    public let automatable: Bool
    public init(id: String, title: String, risk: RiskTier, automatable: Bool = true) {
        self.id = id; self.title = title; self.risk = risk; self.automatable = automatable
    }
}

/// A plugin's opinion about a resource: is it a leftover, how sure, and why.
public struct Suggestion: Codable, Equatable {
    public enum Strength: String, Codable { case auto, ask, info }
    public let rule: String
    public let strength: Strength
    public let reasons: [String]
    /// Signs it is still in use. A suggestion with blockers is information only.
    public let blockers: [String]
    /// The action the rule recommends, if any.
    public let action: String?
    public init(rule: String, strength: Strength, reasons: [String], blockers: [String] = [], action: String? = nil) {
        self.rule = rule; self.strength = strength; self.reasons = reasons; self.blockers = blockers; self.action = action
    }
}

/// One thing that costs memory, CPU or disk, as reported by a plugin.
public struct Resource: Codable, Identifiable, Equatable {
    /// `<plugin id>:<plugin-local id>`. Process-based ids embed `pid@start-time`, so they never match a recycled pid.
    public let id: String
    public let plugin: String
    public let kind: ResourceKind
    public let title: String
    public var subtitle: String?
    public var owner: Owner
    public var state: ResourceState
    public var cost: Cost
    public var actions: [ActionDescriptor]
    public var suggestion: Suggestion?
    /// Extra facts for detail views and agents, such as the command line, folder or ports.
    public var details: [String: String]

    public init(plugin: String, localID: String, kind: ResourceKind, title: String, subtitle: String? = nil,
                owner: Owner = .user, state: ResourceState = .running, cost: Cost = Cost(),
                actions: [ActionDescriptor] = [], suggestion: Suggestion? = nil, details: [String: String] = [:]) {
        self.id = plugin + ":" + localID
        self.plugin = plugin; self.kind = kind; self.title = title; self.subtitle = subtitle
        self.owner = owner; self.state = state; self.cost = cost
        // Other users' and system resources are display-only, whatever the plugin says.
        self.actions = owner == .user ? actions : []
        self.suggestion = suggestion; self.details = details
    }

    public var localID: String { String(id.dropFirst(plugin.count + 1)) }
    public func action(_ id: String) -> ActionDescriptor? { actions.first { $0.id == id } }
}

/// What happened when an action ran.
public struct ActionOutcome: Codable, Equatable {
    public enum Status: String, Codable {
        /// It ran and the resource is gone or in the requested state.
        case done
        /// The target had already gone away; nothing was signalled.
        case gone
        /// It ran but did not fully work (survivors, a command that failed).
        case failed
        /// A safety check stopped it before anything was signalled.
        case refused
        /// Allowed only after a person confirms in the app or with `--yes`.
        case needsConfirmation
    }
    public let status: Status
    public let message: String
    public var freedBytes: UInt64
    public init(_ status: Status, _ message: String, freedBytes: UInt64 = 0) {
        self.status = status; self.message = message; self.freedBytes = freedBytes
    }
    public var succeeded: Bool { status == .done || status == .gone }
}
