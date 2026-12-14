import Foundation
import Testing
@testable import MopsyKit
@testable import SweepCore
@testable import SweepPlugins

@Suite struct LocalModelsTests {
    /// A fake loopback: Ollama with one model loaded, LM Studio with one loaded instance; records requests.
    final class Fake {
        var requests: [String] = []
        lazy var http: LocalModelsPlugin.HTTP = { [unowned self] method, url, body in
            self.requests.append(method + " " + url + (body.map { " " + String(describing: $0["model"] ?? $0["instance_id"] ?? "") } ?? ""))
            switch (method, url) {
            case ("GET", "http://127.0.0.1:11434/api/ps"):
                return (200, ["models": [["name": "qwen3:14b", "size": NSNumber(value: 9_800_000_000)]]])
            case ("GET", "http://127.0.0.1:1234/api/v1/models"):
                return (200, ["models": [["display_name": "Gemma 4", "size_bytes": NSNumber(value: 17_000_000_000),
                                          "loaded_instances": [["id": "google/gemma-4"]]],
                                         ["display_name": "Idle", "size_bytes": NSNumber(value: 1), "loaded_instances": []]]])
            case ("POST", _): return (200, [:])
            default: return nil
            }
        }
    }

    private func ctx() -> CollectContext {
        let t = ProcTable(procs: [proc(10, uid: getuid(), path: "/opt/homebrew/bin/llama-server", argv: ["llama-server", "-m", "x.gguf"])])
        return CollectContext(settings: Settings(), table: t, before: nil)
    }

    @Test func listsLoadedModelsAndUnloadsThroughTheBroker() {
        let fake = Fake()
        let plugin = LocalModelsPlugin(http: fake.http)
        let registry = PluginRegistry([plugin])
        let found = registry.collect(ctx()).resources
        #expect(found.map(\.title).sorted() == ["Gemma 4", "llama.cpp 服务", "qwen3:14b"])
        #expect(found.first { $0.title == "qwen3:14b" }?.cost.memory == 9_800_000_000)

        // Unloading is reversible: an agent within the default autonomy may do it; ending a server is not.
        let broker = ActionBroker(registry: registry, settings: { Settings() }, journal: nil)
        let o = broker.perform(ActionRequest(resourceID: "local-models:ollama/qwen3:14b", action: "unload", origin: .agent("steward")))
        #expect(o.status == .done)
        #expect(fake.requests.contains("POST http://127.0.0.1:11434/api/generate qwen3:14b"))
        let stop = found.first { $0.title == "llama.cpp 服务" }!
        #expect(broker.perform(ActionRequest(resourceID: stop.id, action: "stop", origin: .agent("steward"))).status == .needsConfirmation)
        #expect(broker.perform(ActionRequest(resourceID: "local-models:lmstudio/google/gemma-4", action: "unload", origin: .user)).status == .done)
        #expect(fake.requests.contains("POST http://127.0.0.1:1234/api/v1/models/unload google/gemma-4"))
    }

    @Test func nothingRunningMeansNothingListed() throws {
        let plugin = LocalModelsPlugin(http: { _, _, _ in nil })
        #expect(try plugin.collect(CollectContext(settings: Settings(), table: ProcTable(procs: []), before: nil)).isEmpty)
    }

    @Test func loopbackRefusesOtherHosts() {
        #expect(LocalModelsPlugin.loopback("GET", "https://example.com/api/ps", nil) == nil)
    }
}
