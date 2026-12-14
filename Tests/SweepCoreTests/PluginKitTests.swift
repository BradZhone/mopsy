import Foundation
import Testing
@testable import MopsyKit
@testable import SweepCore

/// A plugin that touches nothing: it reports what it was given and counts what it was asked to do.
private final class FakePlugin: ResourcePlugin {
    let manifest: PluginManifest
    var resources: [Resource]
    var performed: [String] = []
    var fail = false
    init(id: String = "fake", capabilities: Set<Capability> = [.signalProcesses], apiVersion: Int = pluginAPIVersion,
         platforms: Set<Platform> = Set(Platform.allCases), resources: [Resource] = []) {
        manifest = PluginManifest(id: id, name: "Fake", summary: "", apiVersion: apiVersion, kinds: [.processTree],
                                  audience: .everyone, capabilities: capabilities, platforms: platforms)
        self.resources = resources
    }
    func capability(for action: String) -> Capability? { .signalProcesses }
    func collect(_ ctx: CollectContext) throws -> [Resource] {
        struct Boom: Error {}
        if fail { throw Boom() }
        return resources
    }
    func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        performed.append(action + " " + r.id)
        return ActionOutcome(.done, "ok")
    }
}

private let pause = ActionDescriptor(id: "pause", title: "暂停", risk: .reversible)
private let end = ActionDescriptor(id: "end", title: "结束", risk: .restartable)
private let manualStop = ActionDescriptor(id: "stop", title: "停止", risk: .restartable, automatable: false)
private let forceQuit = ActionDescriptor(id: "force", title: "强制结束", risk: .destructive, automatable: false)

private func item(_ local: String, plugin: String = "fake", owner: Owner = .user, strength: Suggestion.Strength? = nil,
                  actions: [ActionDescriptor] = [pause, end, manualStop, forceQuit]) -> Resource {
    Resource(plugin: plugin, localID: local, kind: .processTree, title: local, owner: owner, actions: actions,
             suggestion: strength.map { Suggestion(rule: "r", strength: $0, reasons: []) })
}

/// A context that never reads the machine.
private func context(_ s: Settings = Settings()) -> CollectContext {
    let empty = ProcTable(procs: [])
    return CollectContext(settings: s, inputs: ScanInputs(
        before: empty, after: empty, sockets: SocketMap(byPid: [:]), launchd: LaunchdPrograms(paths: []), uid: getuid(), now: Date(),
        isRegisteredApp: { _ in false }, isAlive: { _ in false }, fileModified: { _ in nil }))
}

private func setup(_ resources: [Resource], settings: Settings = Settings(), capabilities: Set<Capability> = [.signalProcesses])
    -> (FakePlugin, ActionBroker) {
    let plugin = FakePlugin(capabilities: capabilities, resources: resources)
    let registry = PluginRegistry([plugin])
    _ = registry.collect(context(settings))
    return (plugin, ActionBroker(registry: registry, settings: { settings }, journal: nil))
}

@Suite struct PluginKitTests {
    @Test func registryRejectsDuplicateAndIncompatiblePlugins() {
        let r = PluginRegistry([FakePlugin(id: "a"), FakePlugin(id: "a"), FakePlugin(id: "b", apiVersion: 99), FakePlugin(id: "c:d"),
                                FakePlugin(id: "linux-only", platforms: [.linux])], platform: .macOS)
        #expect(r.plugins.map(\.manifest.id) == ["a"])
        #expect(r.rejected.count == 4)
        #expect(PluginRegistry([FakePlugin(id: "linux-only", platforms: [.linux])], platform: .linux).plugins.count == 1)
    }

    @Test func oneFailingPluginDoesNotHideTheOthers() {
        let bad = FakePlugin(id: "bad", resources: [item("x", plugin: "bad")])
        bad.fail = true
        let good = FakePlugin(id: "good", resources: [item("y", plugin: "good"), item("spoof", plugin: "bad")])
        let c = PluginRegistry([bad, good]).collect(context())
        #expect(c.resources.map(\.id) == ["good:y"])  // and a plugin can't report under another plugin's id
        #expect(c.failures.keys.sorted() == ["bad"])
    }

    @Test func disabledPluginsDoNotRunOrAct() {
        var s = Settings()
        s.disabledPlugins = ["fake"]
        let (plugin, broker) = setup([item("x")], settings: s)
        #expect(broker.registry.resource("fake:x") == nil)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "pause", origin: .user)).status == .refused)
        #expect(plugin.performed.isEmpty)
    }

    @Test func aPersonConfirmsAnythingAboveReversible() {
        let (plugin, broker) = setup([item("x")])
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "pause", origin: .user)).status == .done)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "end", origin: .user)).status == .needsConfirmation)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "end", origin: .user, confirmed: true)).status == .done)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "force", origin: .user, confirmed: true)).status == .done)
        #expect(plugin.performed == ["pause fake:x", "end fake:x", "force fake:x"])
    }

    @Test func rulesActOnlyOnAutoSuggestionsAndNeverOnManualOrDestructiveActions() {
        let (plugin, broker) = setup([item("sure", strength: .auto), item("unsure", strength: .ask)])
        #expect(broker.perform(ActionRequest(resourceID: "fake:sure", action: "end", origin: .rule("r"))).status == .done)
        #expect(broker.perform(ActionRequest(resourceID: "fake:unsure", action: "end", origin: .rule("r"))).status == .needsConfirmation)
        #expect(broker.perform(ActionRequest(resourceID: "fake:sure", action: "stop", origin: .rule("r"))).status == .refused)
        #expect(broker.perform(ActionRequest(resourceID: "fake:sure", action: "force", origin: .rule("r"), confirmed: true)).status == .refused)
        #expect(plugin.performed == ["end fake:sure"])
    }

    @Test func agentsStayWithinTheirAutonomyAndCannotConfirmForTheUser() {
        var s = Settings()
        s.agentAutonomy = 1
        let (plugin, broker) = setup([item("x", strength: .auto)], settings: s)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "pause", origin: .agent("steward"))).status == .done)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "end", origin: .agent("mcp"), confirmed: true)).status == .needsConfirmation)
        #expect(plugin.performed == ["pause fake:x"])

        // Even at the highest setting an agent never gets destructive or manual-only actions.
        s.agentAutonomy = 9
        let (plugin2, broker2) = setup([item("x")], settings: s)
        #expect(broker2.perform(ActionRequest(resourceID: "fake:x", action: "end", origin: .agent("mcp"))).status == .done)
        #expect(broker2.perform(ActionRequest(resourceID: "fake:x", action: "stop", origin: .agent("mcp"))).status == .needsConfirmation)
        #expect(broker2.perform(ActionRequest(resourceID: "fake:x", action: "force", origin: .agent("mcp"))).status == .needsConfirmation)
        #expect(plugin2.performed == ["end fake:x"])
    }

    @Test func otherUsersResourcesHaveNoActionsAndUndeclaredCapabilitiesAreRefused() {
        let (plugin, broker) = setup([item("root", owner: .system), item("x")], capabilities: [])
        #expect(broker.registry.resource("fake:root")?.actions.isEmpty == true)
        #expect(broker.perform(ActionRequest(resourceID: "fake:root", action: "pause", origin: .user)).status == .refused)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "pause", origin: .user)).status == .refused)
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "nope", origin: .user)).status == .refused)
        #expect(plugin.performed.isEmpty)
    }

    @Test func actionsOnlyReachResourcesFromTheLatestCollection() {
        let (plugin, broker) = setup([item("x")])
        plugin.resources = []
        _ = broker.registry.collect(context())
        #expect(broker.perform(ActionRequest(resourceID: "fake:x", action: "pause", origin: .user)).status == .refused)
        #expect(plugin.performed.isEmpty)
    }

    @Test func settingsKeepOlderFilesWorking() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"disabledPlugins":["containers"]}"#.utf8))
        #expect(s.disabledPlugins == ["containers"])
        #expect(s.agentAutonomy == 1)
    }
}

@Suite struct PresetTests {
    @Test func presetsChangeSectionsAndAutomationOnly() {
        var everyday = Settings()
        everyday.apply(.everyday)
        #expect(everyday.disabledPlugins.contains("ai-agents") && !everyday.dockerEnabled && everyday.onboarded)
        #expect(everyday.mode(RuleID.devServer) == .ask && everyday.shadowMode)

        var ai = everyday
        ai.apply(.aiHeavy)
        #expect(ai.disabledPlugins.isEmpty && ai.dockerEnabled)
        #expect(ai.mode(RuleID.agentTask) == .auto && ai.mode(RuleID.cli) == .list && !ai.shadowMode)
    }

    @Test func existingSettingsFilesCountAsOnboarded() throws {
        #expect(!Settings().onboarded)
        #expect(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)).onboarded)
        #expect(try !JSONDecoder().decode(Settings.self, from: Data(#"{"onboarded":false}"#.utf8)).onboarded)
    }
}
