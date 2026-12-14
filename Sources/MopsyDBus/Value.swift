import Foundation

/// A D-Bus type, as written in a signature.
public indirect enum DBusType: Equatable, Sendable {
    case byte, bool, int16, uint16, int32, uint32, int64, uint64, double
    case string, objectPath, signature, variant
    case array(DBusType)
    /// Only valid as the element of an array: `a{kv}`.
    case dictEntry(DBusType, DBusType)
    case structure([DBusType])

    public var signature: String {
        switch self {
        case .byte: return "y"
        case .bool: return "b"
        case .int16: return "n"
        case .uint16: return "q"
        case .int32: return "i"
        case .uint32: return "u"
        case .int64: return "x"
        case .uint64: return "t"
        case .double: return "d"
        case .string: return "s"
        case .objectPath: return "o"
        case .signature: return "g"
        case .variant: return "v"
        case .array(let e): return "a" + e.signature
        case .dictEntry(let k, let v): return "{" + k.signature + v.signature + "}"
        case .structure(let fields): return "(" + fields.map(\.signature).joined() + ")"
        }
    }

    /// The boundary a value of this type starts on.
    var alignment: Int {
        switch self {
        case .byte, .signature, .variant: return 1
        case .int16, .uint16: return 2
        case .bool, .int32, .uint32, .string, .objectPath, .array: return 4
        case .int64, .uint64, .double, .dictEntry, .structure: return 8
        }
    }

    var isBasic: Bool {
        switch self {
        case .variant, .array, .dictEntry, .structure: return false
        default: return true
        }
    }

    /// The single complete types in a signature, or nil if it isn't valid: unknown codes, unbalanced brackets,
    /// dict entries outside arrays or with a container key, empty structs, too deep, or over 255 bytes.
    public static func parse(_ signature: String) -> [DBusType]? {
        let codes = Array(signature.utf8)
        guard codes.count <= 255 else { return nil }
        var i = 0, out: [DBusType] = []
        while i < codes.count {
            guard let t = single(codes, &i, arrays: 0, structs: 0) else { return nil }
            out.append(t)
        }
        return out
    }

    /// One complete type. The spec allows 32 levels each of array and struct nesting.
    private static func single(_ c: [UInt8], _ i: inout Int, arrays: Int, structs: Int, inArray: Bool = false) -> DBusType? {
        guard i < c.count, arrays <= 32, structs <= 32 else { return nil }
        let code = c[i]
        i += 1
        switch code {
        case UInt8(ascii: "y"): return .byte
        case UInt8(ascii: "b"): return .bool
        case UInt8(ascii: "n"): return .int16
        case UInt8(ascii: "q"): return .uint16
        case UInt8(ascii: "i"): return .int32
        case UInt8(ascii: "u"): return .uint32
        case UInt8(ascii: "x"): return .int64
        case UInt8(ascii: "t"): return .uint64
        case UInt8(ascii: "d"): return .double
        case UInt8(ascii: "s"): return .string
        case UInt8(ascii: "o"): return .objectPath
        case UInt8(ascii: "g"): return .signature
        case UInt8(ascii: "v"): return .variant
        case UInt8(ascii: "a"):
            return single(c, &i, arrays: arrays + 1, structs: structs, inArray: true).map { .array($0) }
        case UInt8(ascii: "("):
            var fields: [DBusType] = []
            while i < c.count, c[i] != UInt8(ascii: ")") {
                guard let f = single(c, &i, arrays: arrays, structs: structs + 1) else { return nil }
                fields.append(f)
            }
            guard i < c.count, !fields.isEmpty else { return nil }
            i += 1
            return .structure(fields)
        case UInt8(ascii: "{"):
            guard inArray, let k = single(c, &i, arrays: arrays, structs: structs + 1), k.isBasic,
                  let v = single(c, &i, arrays: arrays, structs: structs + 1), i < c.count, c[i] == UInt8(ascii: "}") else { return nil }
            i += 1
            return .dictEntry(k, v)
        default: return nil
        }
    }
}

/// A D-Bus value. Arrays carry their element type, so an empty one still has a signature.
public indirect enum DBusValue: Equatable, Sendable {
    case byte(UInt8), bool(Bool), int16(Int16), uint16(UInt16), int32(Int32), uint32(UInt32), int64(Int64), uint64(UInt64)
    case double(Double)
    case string(String), objectPath(String), signature(String)
    case variant(DBusValue)
    case array(DBusType, [DBusValue])
    case dictEntry(DBusValue, DBusValue)
    case structure([DBusValue])

    public var type: DBusType {
        switch self {
        case .byte: return .byte
        case .bool: return .bool
        case .int16: return .int16
        case .uint16: return .uint16
        case .int32: return .int32
        case .uint32: return .uint32
        case .int64: return .int64
        case .uint64: return .uint64
        case .double: return .double
        case .string: return .string
        case .objectPath: return .objectPath
        case .signature: return .signature
        case .variant: return .variant
        case .array(let e, _): return .array(e)
        case .dictEntry(let k, let v): return .dictEntry(k.type, v.type)
        case .structure(let fields): return .structure(fields.map(\.type))
        }
    }

    // Conveniences for building and reading messages.

    /// `a{sv}`.
    public static func vardict(_ entries: [(String, DBusValue)]) -> DBusValue {
        .array(.dictEntry(.string, .variant), entries.map { .dictEntry(.string($0.0), .variant($0.1)) })
    }
    /// `as`.
    public static func strings(_ s: [String]) -> DBusValue { .array(.string, s.map(DBusValue.string)) }
    /// `ay`.
    public static func bytes(_ b: [UInt8]) -> DBusValue { .array(.byte, b.map(DBusValue.byte)) }

    public var string: String? {
        switch self {
        case .string(let s), .objectPath(let s), .signature(let s): return s
        case .variant(let v): return v.string
        default: return nil
        }
    }
    public var int: Int? {
        switch self {
        case .byte(let v): return Int(v)
        case .int16(let v): return Int(v)
        case .uint16(let v): return Int(v)
        case .int32(let v): return Int(v)
        case .uint32(let v): return Int(v)
        case .int64(let v): return Int(exactly: v)
        case .uint64(let v): return Int(exactly: v)
        case .variant(let v): return v.int
        default: return nil
        }
    }
    public var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .variant(let v): return v.bool
        default: return nil
        }
    }
    /// The elements of an array (and of an array inside a variant).
    public var elements: [DBusValue]? {
        switch self {
        case .array(_, let items): return items
        case .variant(let v): return v.elements
        default: return nil
        }
    }
    public var fields: [DBusValue]? {
        switch self {
        case .structure(let f): return f
        case .variant(let v): return v.fields
        default: return nil
        }
    }
    /// An `a{sv}` (or any string-keyed dict) as a dictionary; variants are unwrapped one level.
    public var dictionary: [String: DBusValue]? {
        guard let items = elements else { return nil }
        var out: [String: DBusValue] = [:]
        for case .dictEntry(let k, let v) in items {
            guard let key = k.string else { return nil }
            if case .variant(let inner) = v { out[key] = inner } else { out[key] = v }
        }
        return out
    }
}
