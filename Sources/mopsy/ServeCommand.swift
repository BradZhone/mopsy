import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyPlugins

/// `mopsy serve --stdio`: the panel's API over stdin/stdout, one JSON object per line, for a Mopsy on another
/// machine that runs it through SSH (`ssh host mopsy serve --stdio`). SSH already authenticated the user and
/// encrypts the channel, so nothing listens on a port and there is no token to copy. Requests run as the SSH user,
/// through the same broker and confirmations as the local panel.
///
///   ← {"mopsy":"1.4.0","protocol":1,"host":"devbox","platform":"linux"}
///   → {"id":1,"path":"/api/state"}
///   ← {"id":1,"status":200,"body":{…}}
///   → {"id":2,"path":"/api/act","body":{"id":"leftovers:…","action":"end","confirmed":true}}
enum ServeCommand {
    static let protocolVersion = 1

    static func run(_ args: [String]) -> Int32? {
        guard args.first == "serve" else { return nil }
        guard args.contains("--stdio") else {
            print(tr("用法：mopsy serve --stdio（给另一台机器上的 Mopsy 通过 SSH 调用，平时不用手动运行）",
                     "Usage: mopsy serve --stdio (run by Mopsy on another machine over SSH; not meant to be run by hand)"))
            return 2
        }
        let demo = args.contains("--demo")
        let panel = demo
            ? Panel(registry: PanelDemo.registry(), settings: { var s = Settings.load(); s.disabledPlugins = []; return s }, journal: nil,
                    pending: PanelDemo.pending(), tasks: PanelDemo.tasks(), machine: PanelDemo.machine(), version: SweepCommands.version)
            : Panel(registry: PluginRegistry(Builtins.plugins()), version: SweepCommands.version)
        // The panel's HTTP checks (Host, token) protect a loopback port. Here the caller is whoever SSH let in,
        // so each line becomes a request that passes them.
        panel.port = 1
        let host = ProcessInfo.processInfo.hostName.split(separator: ".").first.map(String.init) ?? "host"
        emit(["mopsy": SweepCommands.version, "protocol": protocolVersion, "host": host, "platform": Platform.current.rawValue])
        while let line = readLine(strippingNewline: true) {
            guard line.utf8.count <= 256 * 1024 else { emit(["id": NSNull(), "status": 413, "body": ["error": "Line too long"]]); continue }
            guard let msg = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let path = msg["path"] as? String, path.hasPrefix("/api/") else {
                emit(["id": NSNull(), "status": 400, "body": ["error": "Expected {\"id\":…,\"path\":\"/api/…\"}"]]); continue
            }
            let body = msg["body"].flatMap { try? JSONSerialization.data(withJSONObject: $0) } ?? Data()
            var headers = ["host": "127.0.0.1:1", "x-mopsy-token": panel.token]
            if !body.isEmpty { headers["content-type"] = "application/json" }
            let reply = panel.handle(HTTPRequest(method: body.isEmpty ? "GET" : "POST", path: path, headers: headers, body: body))
            let json = (try? JSONSerialization.jsonObject(with: reply.body)) ?? [:]
            emit(["id": msg["id"] ?? NSNull(), "status": reply.status, "body": json])
        }
        return 0
    }

    private static func emit(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else { return }
        FileHandle.standardOutput.write(data + Data("\n".utf8))
    }
}
