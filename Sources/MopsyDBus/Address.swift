import Foundation

/// Where a bus listens, from an address such as `unix:path=/run/user/1000/bus,guid=…;unix:abstract=/tmp/dbus-x`.
public enum DBusAddress {
    public enum Endpoint: Equatable {
        case path(String)
        /// Linux abstract socket namespace.
        case abstract(String)
    }

    /// The Unix endpoints in an address, in order. Other transports (tcp, launchd, autolaunch) are skipped.
    public static func parse(_ address: String, runtimeDir: String? = nil) -> [Endpoint] {
        address.split(separator: ";").compactMap { entry -> Endpoint? in
            guard let colon = entry.firstIndex(of: ":"), entry[..<colon] == "unix" else { return nil }
            var keys: [String: String] = [:]
            for pair in entry[entry.index(after: colon)...].split(separator: ",") {
                guard let eq = pair.firstIndex(of: "="), let value = unescape(pair[pair.index(after: eq)...]) else { continue }
                keys[String(pair[..<eq])] = value
            }
            if let p = keys["path"], !p.isEmpty { return .path(p) }
            if let a = keys["abstract"], !a.isEmpty { return .abstract(a) }
            if keys["runtime"] == "yes", let dir = runtimeDir, !dir.isEmpty { return .path(dir + "/bus") }
            return nil
        }
    }

    /// The session bus: `DBUS_SESSION_BUS_ADDRESS`, else `$XDG_RUNTIME_DIR/bus`.
    public static func session(_ env: [String: String] = ProcessInfo.processInfo.environment) -> [Endpoint] {
        let runtime = env["XDG_RUNTIME_DIR"]
        if let a = env["DBUS_SESSION_BUS_ADDRESS"], !a.isEmpty {
            let found = parse(a, runtimeDir: runtime)
            if !found.isEmpty { return found }
        }
        if let runtime, !runtime.isEmpty { return [.path(runtime + "/bus")] }
        return []
    }

    /// Values are percent-encoded; anything else unusual makes the entry unusable.
    static func unescape(_ s: Substring) -> String? {
        var out: [UInt8] = []
        var it = Array(s.utf8)[...]
        while let c = it.popFirst() {
            if c == UInt8(ascii: "%") {
                guard it.count >= 2, let v = UInt8(String(decoding: it.prefix(2), as: UTF8.self), radix: 16) else { return nil }
                it = it.dropFirst(2)
                out.append(v)
            } else {
                out.append(c)
            }
        }
        guard !out.contains(0) else { return nil }
        return String(bytes: out, encoding: .utf8)
    }
}
