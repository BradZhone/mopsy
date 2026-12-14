import Foundation
import SweepCore

public struct ActionRequest: Codable, Equatable {
    public let resourceID: String
    public let action: String
    public let origin: ActionOrigin
    /// A person confirmed it (a dialog in the app, or `--yes` on the command line). Ignored for agents:
    /// an agent cannot confirm on the user's behalf.
    public let confirmed: Bool
    public init(resourceID: String, action: String, origin: ActionOrigin, confirmed: Bool = false) {
        self.resourceID = resourceID; self.action = action; self.origin = origin; self.confirmed = confirmed
    }
}

/// The only way an action reaches a plugin. Every surface (the panel, the CLI, MCP, the steward) goes through it,
/// so the same checks apply to all of them:
///
/// - the resource must come from the latest collection, belong to the current user, and offer the action;
/// - the plugin must be enabled and have declared the capability the action needs;
/// - who may run it without asking depends only on the action's risk tier and where the request came from.
public final class ActionBroker {
    public let registry: PluginRegistry
    private let settings: () -> Settings
    private let journal: Journal?

    public init(registry: PluginRegistry, settings: @escaping () -> Settings, journal: Journal?) {
        self.registry = registry; self.settings = settings; self.journal = journal
    }

    /// Nil when the request may run now; otherwise the outcome to return instead (refused or needs confirmation).
    public func check(_ req: ActionRequest) -> ActionOutcome? {
        let s = settings()
        guard let r = registry.resource(req.resourceID) else {
            return ActionOutcome(.refused, tr("找不到这一项，可能已经结束了；请重新扫描后再试", "Can't find this item; it may have ended already. Scan again and retry"))
        }
        guard let plugin = registry.plugin(r.plugin), registry.isEnabled(r.plugin, s) else {
            return ActionOutcome(.refused, tr("插件「\(r.plugin)」没有启用", "The “\(r.plugin)” plugin is turned off"))
        }
        guard r.owner == .user else { return ActionOutcome(.refused, tr("这是系统或其他用户的进程，只能查看", "This belongs to the system or another user, so it can only be viewed")) }
        guard let a = r.action(req.action) else { return ActionOutcome(.refused, tr("「\(r.title)」不支持「\(req.action)」", "“\(r.title)” doesn't support “\(req.action)”")) }
        guard let cap = plugin.capability(for: a.id), plugin.manifest.capabilities.contains(cap) else {
            return ActionOutcome(.refused, tr("插件「\(plugin.manifest.name)」没有声明执行「\(a.title)」所需的权限",
                                        "The “\(plugin.manifest.name)” plugin didn't declare the permission “\(a.title)” needs"))
        }
        let ask = ActionOutcome(.needsConfirmation, tr("「\(a.title)」\(r.title) 需要你确认（\(a.risk.label)）",
                                                   "“\(a.title)” \(r.title) needs your confirmation (\(a.risk.label))"))
        switch req.origin {
        case .user:
            return a.risk >= .restartable && !req.confirmed ? ask : nil
        case .rule:
            guard a.automatable, a.risk < .destructive else { return ActionOutcome(.refused, tr("「\(a.title)」只能手动执行", "“\(a.title)” can only be run by hand")) }
            return r.suggestion?.strength == .auto ? nil : ask
        case .agent:
            // Agents never get past restartable, never act on manual-only actions, and can't confirm for the user.
            let ceiling = RiskTier(rawValue: min(max(s.agentAutonomy, 0), RiskTier.restartable.rawValue)) ?? .observe
            return a.automatable && a.risk <= ceiling ? nil : ask
        }
    }

    public func perform(_ req: ActionRequest) -> ActionOutcome {
        if let stop = check(req) { return stop }
        // `check` just found both.
        let r = registry.resource(req.resourceID)!
        let plugin = registry.plugin(r.plugin)!
        return plugin.perform(req.action, on: r, ActionContext(origin: req.origin, journal: journal))
    }
}
