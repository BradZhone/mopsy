import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import MopsyCore
@testable import MopsyKit
@testable import MopsyPanel

@Suite struct PanelTests {
    private func panel() -> Panel {
        let p = Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil, pending: PanelDemo.pending(),
                      tasks: PanelDemo.tasks(), machine: PanelDemo.machine(), token: "t0k")
        p.port = 4242
        p.waitForCollection()
        return p
    }

    private func get(_ path: String, host: String = "127.0.0.1:4242", token: String? = "t0k", origin: String? = nil) -> HTTPRequest {
        var h = ["host": host]
        if let token { h["x-mopsy-token"] = token }
        if let origin { h["origin"] = origin }
        return HTTPRequest(method: "GET", path: path, headers: h)
    }

    private func post(_ path: String, _ body: [String: Any], type: String = "application/json") -> HTTPRequest {
        HTTPRequest(method: "POST", path: path, headers: ["host": "127.0.0.1:4242", "x-mopsy-token": "t0k", "content-type": type],
                    body: try! JSONSerialization.data(withJSONObject: body))
    }

    private func json(_ r: HTTPResponse) -> [String: Any] { (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:] }

    @Test func parsesRequestsAndRejectsWhatItWontHandle() {
        let req = Data("POST /api/act?x=1 HTTP/1.1\r\nHost: 127.0.0.1:1\r\nContent-Length: 2\r\nX-Mopsy-Token: a\r\n\r\n{}".utf8)
        guard case .complete(let r) = HTTPServer.parse(req) else { Issue.record("not parsed"); return }
        #expect(r.method == "POST" && r.path == "/api/act" && r.headers["x-mopsy-token"] == "a" && r.body == Data("{}".utf8))
        #expect(HTTPServer.parse(Data("GET / HTTP/1.1\r\nHost: x\r\n".utf8)) == .incomplete)
        #expect(HTTPServer.parse(Data("POST / HTTP/1.1\r\nContent-Length: 10\r\n\r\n{}".utf8)) == .incomplete)
        #expect(HTTPServer.parse(Data("GET / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)) == .invalid(400))
        #expect(HTTPServer.parse(Data("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n".utf8)) == .invalid(413))
        #expect(HTTPServer.parse(Data(("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: 20_000)).utf8)) == .invalid(413))
        #expect(HTTPServer.parse(Data("garbage\r\n\r\n".utf8)) == .invalid(400))
    }

    @Test func onlyTheTabWithTheTokenOnLoopbackGetsIn() {
        let p = panel()
        #expect(p.handle(get("/api/state")).status == 200)
        #expect(p.handle(get("/api/state", token: nil)).status == 401)
        #expect(p.handle(get("/api/state", token: "t0K")).status == 401)
        // DNS rebinding: a page on another name that resolves to 127.0.0.1 sends its own Host.
        #expect(p.handle(get("/api/state", host: "evil.example:4242")).status == 403)
        #expect(p.handle(get("/", host: "evil.example:4242")).status == 403)
        #expect(p.handle(get("/api/state", origin: "http://evil.example")).status == 403)
        #expect(p.handle(get("/api/state", host: "localhost:4242", origin: "http://localhost:4242")).status == 200)
        // The page itself needs no token, and carries a strict content security policy.
        let page = p.handle(get("/", token: nil))
        #expect(page.status == 200 && page.headers["Content-Security-Policy"]?.contains("script-src 'self'") == true)
        // A form post (not JSON) can't trigger an action.
        #expect(p.handle(post("/api/act", ["id": "x", "action": "end"], type: "application/x-www-form-urlencoded")).status == 400)
    }

    @Test func actionsNeedTheSameConfirmationAsTheMenuBar() {
        let p = panel()
        #expect(json(p.handle(get("/api/state")))["groups"] != nil)
        let ask = json(p.handle(post("/api/act", ["id": "leftovers:41210", "action": "end"])))
        #expect(ask["status"] as? String == "needsConfirmation")
        let done = json(p.handle(post("/api/act", ["id": "leftovers:41210", "action": "end", "confirmed": true])))
        #expect(done["status"] as? String == "done")
        // Reversible actions run straight away.
        #expect(json(p.handle(post("/api/act", ["id": "jobs:70410", "action": "pause"])))["status"] as? String == "done")
    }

    @Test func agentRequestsAreAnsweredOnce() {
        let p = panel()
        let state = json(p.handle(get("/api/state")))
        let id = try! #require((state["pending"] as? [[String: Any]])?.first?["id"] as? String)
        #expect(json(p.handle(post("/api/approve", ["id": id])))["status"] as? String == "done")
        #expect(p.handle(post("/api/approve", ["id": id])).status == 409)
        #expect(p.pending.get(id)?.status == .done)
    }

    @Test func servesOverARealSocket() throws {
        let server = try HTTPServer()
        let p = panel()
        p.port = server.port
        Thread.detachNewThread { server.serve(p.handle) }
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)/api/state")!)
        req.setValue("t0k", forHTTPHeaderField: "X-Mopsy-Token")
        let done = DispatchSemaphore(value: 0)
        var status = 0, body = Data()
        URLSession(configuration: .ephemeral).dataTask(with: req) { d, r, _ in
            status = (r as? HTTPURLResponse)?.statusCode ?? 0; body = d ?? Data(); done.signal()
        }.resume()
        #expect(done.wait(timeout: .now() + 10) == .success)
        #expect(status == 200)
        #expect(((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["machine"] != nil)
    }

    @Test func serversArePassedThroughAndTheirPathsChecked() throws {
        let p = panel()
        p.hub = PanelDemo.hub()
        p.hub?.refreshAll()
        let hosts = try #require(json(p.handle(get("/api/hosts")))["hosts"] as? [[String: Any]])
        #expect(hosts.map { $0["name"] as? String } == ["gpu-box", "ci-runner", "staging"])
        #expect(hosts.map { $0["status"] as? String } == ["ok", "ok", "error"])
        #expect((hosts[0]["summary"] as? [String: Any])?["risk"] as? String == "critical")
        #expect(p.handle(get("/api/h/gpu-box/state")).status == 200)
        #expect(p.handle(get("/api/h/staging/state")).status == 502)
        #expect(p.handle(get("/api/h/nobody/state")).status == 404)
        for bad in ["/api/h/gpu-box/../state", "/api/h/gpu-box/state/x", "/api/h/gpu-box/hosts"] { #expect(p.handle(get(bad)).status == 404, "\(bad)") }
        // Acting through a server needs the same confirmation as here.
        #expect(json(p.handle(post("/api/h/gpu-box/act", ["id": "leftovers:41210", "action": "end"])))["status"] as? String == "needsConfirmation")
        #expect(p.handle(post("/api/hosts/add", ["name": "-x", "target": "y"])).status == 400)
        #expect(p.handle(post("/api/hosts/add", ["name": "x", "target": "-oProxyCommand=id"])).status == 400)
        // The token still guards all of it.
        #expect(p.handle(get("/api/hosts", token: nil)).status == 401)
    }
}

@Suite struct SharedCollectionTests {
    @Test func aFreshCollectionFromAnotherProcessShowsAtOnce() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-shared-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let r = Resource(plugin: "leftovers", localID: "1", kind: .processTree, title: "next dev")
        Panel.write(.init(at: Date().addingTimeInterval(-5), resources: [r], failures: [:]), to: url)
        #if !os(Windows)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        #endif
        let p = Panel(registry: PluginRegistry([]), settings: { Settings() }, journal: nil, pending: PendingActionStore(url: nil),
                      tasks: AgentTaskStore(url: nil), machine: PanelDemo.machine())
        #expect(p.preload(from: url))
        #expect(p.collection(maxAge: .infinity)?.resources.map(\.title) == ["next dev"])
        // Too old, or from the future: ignored.
        let q = Panel(registry: PluginRegistry([]), settings: { Settings() }, journal: nil, pending: PendingActionStore(url: nil),
                      tasks: AgentTaskStore(url: nil), machine: PanelDemo.machine())
        #expect(!q.preload(from: url, maxAge: 1))
        #expect(!q.preload(from: url, now: Date().addingTimeInterval(-60)))
    }
}
