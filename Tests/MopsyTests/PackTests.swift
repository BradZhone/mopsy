import Foundation
import Testing
@testable import MopsyKit
@testable import MopsyCore
@testable import MopsyPlugins

@Suite struct PackTests {
    private func folder() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-packs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func jsonPacksMatchProcessesAndOfferOnlyDeclaredActions() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        try Data(#"{"id":"acme","name":"Acme","apiVersion":1,"processes":[{"title":"Acme worker","match":"acme/worker\\.js","stop":true},{"title":"Acme ui","match":"acme/ui"}]}"#.utf8)
            .write(to: d.appendingPathComponent("acme.json"))
        try Data("not json".utf8).write(to: d.appendingPathComponent("broken.json"))
        let loaded = PackPlugin.load(from: d)
        #expect(loaded.plugins.count == 1 && loaded.errors.keys.contains("broken.json"))
        let me = getuid()
        let worker = proc(10, uid: me, argv: ["node", "/srv/acme/worker.js"], footprint: 300 << 20)
        let child = proc(11, ppid: 10, uid: me, argv: ["node", "/srv/acme/worker.js", "--child"])
        let ui = proc(12, uid: me, argv: ["node", "/srv/acme/ui/server.js"])
        let other = proc(13, uid: me == 0 ? 501 : 0, argv: ["node", "/srv/acme/worker.js"])  // another user's: never listed
        let found = try loaded.plugins[0].collect(CollectContext(settings: Settings(), table: ProcTable(procs: [worker, child, ui, other]), before: nil))
        #expect(found.map(\.title).sorted() == ["Acme ui", "Acme worker"])  // the child is part of its parent's tree
        #expect(found.first { $0.title == "Acme worker" }?.action("stop")?.automatable == false)
        #expect(found.first { $0.title == "Acme ui" }?.actions.isEmpty == true)
        #expect(loaded.plugins[0].manifest.id == "pack.acme")
        #expect(!loaded.plugins[0].manifest.capabilities.contains(.runCommands))
    }

    // External plugins in these tests are /bin/sh scripts.
    #if !os(Windows)
    @Test func externalPluginsSpeakJSONRPCOverStdio() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let script = d.appendingPathComponent("demo.plugin")
        try Data("""
        #!/bin/sh
        read line
        case "$line" in
          *describe*) echo '{"jsonrpc":"2.0","id":1,"result":{"id":"demo","name":"Demo","summary":"A test plugin","apiVersion":1}}' ;;
          *collect*) echo '{"jsonrpc":"2.0","id":1,"result":{"resources":[{"id":"r1","title":"Thing","memory_bytes":1048576,"pid":\(getpid()),"actions":["stop"]},{"id":"r2","title":"Ghost","pid":999999,"actions":["stop"]}]}}' ;;
        esac
        """.utf8).write(to: script)
        chmod(script.path, 0o755)
        let plugin = try #require(PackPlugin.load(from: d).plugins.first)
        #expect(plugin.manifest.id == "ext.demo" && plugin.manifest.name == "Demo")
        let me = proc(getpid(), uid: getuid(), argv: ["xctest"])
        let found = try plugin.collect(CollectContext(settings: Settings(), table: ProcTable(procs: [me]), before: nil))
        #expect(found.map(\.title) == ["Thing", "Ghost"])
        // Stop is only offered for a process that exists and belongs to this user.
        #expect(found[0].action("stop") != nil && found[1].actions.isEmpty)
        #expect(found[0].cost.memory == 1 << 20)
    }

    @Test func aHangingPluginTimesOut() throws {
        let d = try folder()
        defer { try? FileManager.default.removeItem(at: d) }
        let script = d.appendingPathComponent("slow.plugin")
        try Data("#!/bin/sh\nsleep 30\n".utf8).write(to: script)
        chmod(script.path, 0o755)
        let plugin = ExternalPlugin(executable: script)
        let start = Date()
        #expect(plugin.call("collect", timeout: 1) == nil)
        #expect(Date().timeIntervalSince(start) < 5)
    }
    #endif
}
