import Foundation

/// An error a peer replied with, or one to reply with from a method handler.
public struct DBusError: Error, Equatable, CustomStringConvertible {
    public let name: String
    public let message: String
    public init(_ name: String, _ message: String = "") { self.name = name; self.message = message }
    public var description: String { message.isEmpty ? name : "\(name): \(message)" }

    public static func failed(_ m: String) -> DBusError { DBusError("org.freedesktop.DBus.Error.Failed", m) }
    public static func invalidArgs(_ m: String) -> DBusError { DBusError("org.freedesktop.DBus.Error.InvalidArgs", m) }
}

/// One D-Bus message: header fields and body.
public struct DBusMessage: Equatable {
    public enum Kind: UInt8 { case methodCall = 1, methodReturn, error, signal }
    public static let noReplyExpected: UInt8 = 0x1
    /// Bigger messages are refused. The spec allows 128 MiB; nothing Mopsy sends or expects comes near this.
    public static let maxSize = 16 << 20

    public var kind: Kind
    public var flags: UInt8 = 0
    public var serial: UInt32 = 0
    public var path: String?
    public var interface: String?
    public var member: String?
    public var errorName: String?
    public var replySerial: UInt32?
    public var destination: String?
    public var sender: String?
    public var body: [DBusValue] = []

    public init(kind: Kind, path: String? = nil, interface: String? = nil, member: String? = nil, destination: String? = nil,
                body: [DBusValue] = []) {
        self.kind = kind; self.path = path; self.interface = interface; self.member = member
        self.destination = destination; self.body = body
    }

    public static func methodCall(_ destination: String?, _ path: String, _ interface: String?, _ member: String, _ body: [DBusValue] = []) -> DBusMessage {
        DBusMessage(kind: .methodCall, path: path, interface: interface, member: member, destination: destination, body: body)
    }

    public static func signal(_ path: String, _ interface: String, _ member: String, _ body: [DBusValue] = []) -> DBusMessage {
        DBusMessage(kind: .signal, path: path, interface: interface, member: member, body: body)
    }

    public var signature: String { body.map(\.type.signature).joined() }
    public var wantsReply: Bool { kind == .methodCall && flags & Self.noReplyExpected == 0 }

    public func reply(_ body: [DBusValue] = []) -> DBusMessage {
        var m = DBusMessage(kind: .methodReturn, destination: sender, body: body)
        m.replySerial = serial
        return m
    }

    public func errorReply(_ e: DBusError) -> DBusMessage {
        var m = DBusMessage(kind: .error, destination: sender, body: e.message.isEmpty ? [] : [.string(e.message)])
        m.errorName = e.name
        m.replySerial = serial
        return m
    }

    // MARK: Encoding

    private enum Field: UInt8 { case path = 1, interface, member, errorName, replySerial, destination, sender, signature, unixFDs }

    public func encode(serial: UInt32) throws -> [UInt8] {
        var bodyWriter = WireWriter()
        try bodyWriter.write(body)
        let bodyBytes = bodyWriter.bytes
        var fields: [(Field, DBusValue)] = []
        if let path { fields.append((.path, .objectPath(path))) }
        if let interface { fields.append((.interface, .string(interface))) }
        if let member { fields.append((.member, .string(member))) }
        if let errorName { fields.append((.errorName, .string(errorName))) }
        if let replySerial { fields.append((.replySerial, .uint32(replySerial))) }
        if let destination { fields.append((.destination, .string(destination))) }
        if let sender { fields.append((.sender, .string(sender))) }
        if !body.isEmpty { fields.append((.signature, .signature(signature))) }
        var w = WireWriter()
        try w.write([.byte(UInt8(ascii: "l")), .byte(kind.rawValue), .byte(flags), .byte(1),
                     .uint32(UInt32(bodyBytes.count)), .uint32(serial),
                     .array(.structure([.byte, .variant]), fields.map { .structure([.byte($0.0.rawValue), .variant($0.1)]) })])
        w.pad(to: 8)
        let out = w.bytes + bodyBytes
        guard out.count <= Self.maxSize else { throw WireError.tooLarge }
        return out
    }

    // MARK: Decoding

    /// The length of the message that starts `bytes`, from its first 16 bytes; nil until they have arrived.
    /// Throws when the stream can't be a D-Bus message stream at all, which leaves no way to find the next one.
    public static func frameLength(_ bytes: ArraySlice<UInt8>) throws -> Int? {
        guard bytes.count >= 16 else { return nil }
        let b = Array(bytes.prefix(16))
        guard b[0] == UInt8(ascii: "l") || b[0] == UInt8(ascii: "B") else { throw WireError.invalid("unknown byte order \(b[0])") }
        guard b[3] == 1 else { throw WireError.invalid("protocol version \(b[3])") }
        var r = WireReader(b, littleEndian: b[0] == UInt8(ascii: "l"))
        _ = try r.get(UInt32.self)
        let bodyLength = Int(try r.get(UInt32.self))
        _ = try r.get(UInt32.self)
        let fieldsLength = Int(try r.get(UInt32.self))
        guard bodyLength <= maxSize, fieldsLength <= WireLimits.maxArray else { throw WireError.tooLarge }
        let total = (16 + fieldsLength + 7) / 8 * 8 + bodyLength
        guard total <= maxSize else { throw WireError.tooLarge }
        return total
    }

    /// Parses one whole message. Refuses anything malformed rather than guessing.
    public static func decode(_ bytes: [UInt8]) throws -> DBusMessage {
        guard let total = try frameLength(bytes[...]) else { throw WireError.truncated }
        guard bytes.count >= total else { throw WireError.truncated }
        guard bytes.count == total else { throw WireError.invalid("trailing bytes") }
        let little = bytes[0] == UInt8(ascii: "l")
        guard let kind = Kind(rawValue: bytes[1]) else { throw WireError.invalid("unknown message type \(bytes[1])") }
        var r = WireReader(bytes, littleEndian: little)
        let head = try r.read([.byte, .byte, .byte, .byte, .uint32, .uint32, .array(.structure([.byte, .variant]))])
        guard case .uint32(let bodyLength) = head[4], case .uint32(let serial) = head[5], serial != 0,
              case .array(_, let fields) = head[6] else { throw WireError.invalid("bad header") }
        var m = DBusMessage(kind: kind)
        if case .byte(let f) = head[2] { m.flags = f }
        m.serial = serial
        var signature = ""
        for field in fields {
            guard case .structure(let pair) = field, pair.count == 2, case .byte(let code) = pair[0], case .variant(let v) = pair[1] else {
                throw WireError.invalid("bad header field")
            }
            // Unknown fields must be ignored; known ones must have their type.
            switch (Field(rawValue: code), v) {
            case (.path, .objectPath(let s)): m.path = s
            case (.interface, .string(let s)): m.interface = s
            case (.member, .string(let s)): m.member = s
            case (.errorName, .string(let s)): m.errorName = s
            case (.replySerial, .uint32(let u)): m.replySerial = u
            case (.destination, .string(let s)): m.destination = s
            case (.sender, .string(let s)): m.sender = s
            case (.signature, .signature(let s)): signature = s
            case (.unixFDs, .uint32(let n)): if n > 0 { throw WireError.invalid("file descriptors were not negotiated") }
            case (nil, _): continue
            default: throw WireError.invalid("header field \(code) has the wrong type")
            }
        }
        switch kind {
        case .methodCall: guard m.path != nil, m.member != nil else { throw WireError.invalid("method call without path or member") }
        case .signal: guard m.path != nil, m.interface != nil, m.member != nil else { throw WireError.invalid("signal without path, interface or member") }
        case .error: guard m.errorName != nil, m.replySerial != nil else { throw WireError.invalid("error without name or reply serial") }
        case .methodReturn: guard m.replySerial != nil else { throw WireError.invalid("reply without reply serial") }
        }
        try r.align(8)
        guard let types = DBusType.parse(signature), total - r.pos == Int(bodyLength) else { throw WireError.invalid("bad body") }
        var body = WireReader(bytes, from: r.pos, to: total, littleEndian: little)
        m.body = try body.read(types)
        guard body.atEnd else { throw WireError.invalid("body longer than its signature") }
        return m
    }
}
