import Foundation

/// A method an exported object answers. `handler` gets the call (body already checked against `input`) and
/// returns the reply body, which must match `output`.
public struct DBusMethod {
    public let name: String
    public let input: [(String, DBusType)]
    public let output: [(String, DBusType)]
    public let handler: (DBusMessage) throws -> [DBusValue]

    public init(_ name: String, in input: [(String, DBusType)] = [], out output: [(String, DBusType)] = [],
                _ handler: @escaping (DBusMessage) throws -> [DBusValue]) {
        self.name = name; self.input = input; self.output = output; self.handler = handler
    }
}

public struct DBusProperty {
    public let name: String
    public let type: DBusType
    public let get: () -> DBusValue
    public init(_ name: String, _ type: DBusType, _ get: @escaping () -> DBusValue) { self.name = name; self.type = type; self.get = get }
}

public struct DBusSignal {
    public let name: String
    public let args: [(String, DBusType)]
    public init(_ name: String, _ args: [(String, DBusType)] = []) { self.name = name; self.args = args }
}

public struct DBusInterface {
    public let name: String
    public var methods: [DBusMethod]
    public var properties: [DBusProperty]
    public var signals: [DBusSignal]
    public init(_ name: String, methods: [DBusMethod] = [], properties: [DBusProperty] = [], signals: [DBusSignal] = []) {
        self.name = name; self.methods = methods; self.properties = properties; self.signals = signals
    }
}

/// The objects a connection exports, and how a method call to them is answered. Adds the standard
/// Properties, Introspectable and Peer interfaces to every object. Separate from the socket, so it can be tested alone.
public final class DBusObjectTable {
    private let lock = NSLock()
    private var objects: [String: [DBusInterface]] = [:]

    public init() {}

    public func export(_ path: String, _ interfaces: [DBusInterface]) {
        lock.lock(); objects[path] = interfaces; lock.unlock()
    }

    static let properties = "org.freedesktop.DBus.Properties"
    static let introspectable = "org.freedesktop.DBus.Introspectable"
    static let peer = "org.freedesktop.DBus.Peer"

    /// The reply to a method call, or nil when the caller asked for none.
    public func handle(_ call: DBusMessage) -> DBusMessage? {
        let reply: DBusMessage
        do { reply = call.reply(try answer(call)) } catch let e as DBusError { reply = call.errorReply(e) } catch {
            reply = call.errorReply(.failed("\(error)"))
        }
        return call.wantsReply ? reply : nil
    }

    private func answer(_ call: DBusMessage) throws -> [DBusValue] {
        let path = call.path ?? "", member = call.member ?? ""
        lock.lock(); let found = objects[path]; let paths = Array(objects.keys); lock.unlock()
        if call.interface == Self.peer || (call.interface == nil && member == "Ping") {
            guard member == "Ping" else { throw DBusError("org.freedesktop.DBus.Error.UnknownMethod", "Only Ping is supported") }
            return []
        }
        if call.interface == Self.introspectable || (call.interface == nil && member == "Introspect") {
            guard member == "Introspect", call.signature == "" else { throw DBusError.invalidArgs("Introspect takes no arguments") }
            return [.string(Self.introspect(path: path, found ?? [], children: Self.children(of: path, in: paths)))]
        }
        guard let interfaces = found else { throw DBusError("org.freedesktop.DBus.Error.UnknownObject", "No object at \(path)") }
        if call.interface == Self.properties {
            return try property(call, interfaces)
        }
        let candidates = interfaces.filter { call.interface == nil || $0.name == call.interface }
        guard !candidates.isEmpty || call.interface == nil else {
            throw DBusError("org.freedesktop.DBus.Error.UnknownInterface", "No interface \(call.interface!) at \(path)")
        }
        guard let method = candidates.lazy.flatMap(\.methods).first(where: { $0.name == member }) else {
            throw DBusError("org.freedesktop.DBus.Error.UnknownMethod", "No method \(member)")
        }
        let expected = method.input.map(\.1.signature).joined()
        guard call.signature == expected else {
            throw DBusError.invalidArgs("\(member) takes (\(expected)), not (\(call.signature))")
        }
        return try method.handler(call)
    }

    private func property(_ call: DBusMessage, _ interfaces: [DBusInterface]) throws -> [DBusValue] {
        func iface(_ name: String) throws -> DBusInterface {
            guard let i = interfaces.first(where: { $0.name == name }) else {
                throw DBusError("org.freedesktop.DBus.Error.UnknownInterface", "No interface \(name)")
            }
            return i
        }
        switch (call.member, call.signature) {
        case ("Get", "ss"):
            let name = call.body[1].string ?? ""
            let props = try (call.body[0].string ?? "").isEmpty ? interfaces.flatMap(\.properties) : iface(call.body[0].string!).properties
            guard let p = props.first(where: { $0.name == name }) else {
                throw DBusError("org.freedesktop.DBus.Error.UnknownProperty", "No property \(name)")
            }
            return [.variant(p.get())]
        case ("GetAll", "s"):
            let props = try (call.body[0].string ?? "").isEmpty ? interfaces.flatMap(\.properties) : iface(call.body[0].string!).properties
            return [.vardict(props.map { ($0.name, $0.get()) })]
        case ("Set", "ssv"):
            throw DBusError("org.freedesktop.DBus.Error.PropertyReadOnly", "Properties are read-only")
        default:
            throw DBusError("org.freedesktop.DBus.Error.UnknownMethod", "No method \(call.member ?? "") (\(call.signature))")
        }
    }

    /// The next path element of every exported object below `path`.
    static func children(of path: String, in paths: [String]) -> [String] {
        let prefix = path == "/" ? "/" : path + "/"
        return Set(paths.compactMap { p -> String? in
            guard p.hasPrefix(prefix), p.count > prefix.count else { return nil }
            return p.dropFirst(prefix.count).split(separator: "/").first.map(String.init)
        }).sorted()
    }

    static func introspect(path: String, _ interfaces: [DBusInterface], children: [String]) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func arg(_ a: (String, DBusType), _ dir: String?) -> String {
            "      <arg name=\"\(esc(a.0))\" type=\"\(esc(a.1.signature))\"" + (dir.map { " direction=\"\($0)\"" } ?? "") + "/>\n"
        }
        var x = "<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\"\n"
            + " \"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n<node>\n"
        var all = interfaces
        if !interfaces.isEmpty {
            all += [
                DBusInterface(Self.properties, methods: [
                    DBusMethod("Get", in: [("interface_name", .string), ("property_name", .string)], out: [("value", .variant)]) { _ in [] },
                    DBusMethod("GetAll", in: [("interface_name", .string)], out: [("properties", .array(.dictEntry(.string, .variant)))]) { _ in [] },
                    DBusMethod("Set", in: [("interface_name", .string), ("property_name", .string), ("value", .variant)]) { _ in [] },
                ], signals: [DBusSignal("PropertiesChanged", [("interface_name", .string), ("changed_properties", .array(.dictEntry(.string, .variant))),
                                                               ("invalidated_properties", .array(.string))])]),
                DBusInterface(Self.peer, methods: [DBusMethod("Ping") { _ in [] }]),
            ]
        }
        all.append(DBusInterface(Self.introspectable, methods: [DBusMethod("Introspect", out: [("xml_data", .string)]) { _ in [] }]))
        for i in all {
            x += "  <interface name=\"\(esc(i.name))\">\n"
            for m in i.methods {
                x += "    <method name=\"\(esc(m.name))\">\n" + m.input.map { arg($0, "in") }.joined() + m.output.map { arg($0, "out") }.joined() + "    </method>\n"
            }
            for s in i.signals {
                x += "    <signal name=\"\(esc(s.name))\">\n" + s.args.map { arg($0, nil) }.joined() + "    </signal>\n"
            }
            for p in i.properties {
                x += "    <property name=\"\(esc(p.name))\" type=\"\(esc(p.type.signature))\" access=\"read\"/>\n"
            }
            x += "  </interface>\n"
        }
        for c in children { x += "  <node name=\"\(esc(c))\"/>\n" }
        return x + "</node>\n"
    }
}
