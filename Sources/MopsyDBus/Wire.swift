import Foundation

/// Why bytes couldn't be read or written. Incoming data is untrusted: every bound below is checked, never assumed.
public enum WireError: Error, Equatable {
    case truncated
    case invalid(String)
    case tooLarge
}

/// The spec's limits: arrays up to 64 MiB, and 64 levels of nesting in all (32 arrays, 32 structs, variants count too).
enum WireLimits {
    static let maxArray = 64 << 20
    static let maxDepth = 64
}

/// Marshals values in little-endian order. Alignment counts from the start of the message, so a body must begin on
/// an 8-byte boundary of it (the header always ends padded to 8).
public struct WireWriter {
    public private(set) var bytes: [UInt8] = []
    public init() {}

    mutating func pad(to n: Int) { while bytes.count % n != 0 { bytes.append(0) } }

    mutating func put<T: FixedWidthInteger>(_ v: T) {
        pad(to: MemoryLayout<T>.size)
        withUnsafeBytes(of: v.littleEndian) { bytes.append(contentsOf: $0) }
    }

    public mutating func write(_ values: [DBusValue]) throws { for v in values { try write(v) } }

    public mutating func write(_ v: DBusValue, depth: Int = 0) throws {
        guard depth <= WireLimits.maxDepth else { throw WireError.invalid("nested too deep") }
        switch v {
        case .byte(let x): bytes.append(x)
        case .bool(let x): put(UInt32(x ? 1 : 0))
        case .int16(let x): put(x)
        case .uint16(let x): put(x)
        case .int32(let x): put(x)
        case .uint32(let x): put(x)
        case .int64(let x): put(x)
        case .uint64(let x): put(x)
        case .double(let x): put(x.bitPattern)
        case .string(let s), .objectPath(let s):
            if case .objectPath = v, !Self.validPath(s) { throw WireError.invalid("bad object path") }
            let utf8 = Array(s.utf8)
            guard !utf8.contains(0) else { throw WireError.invalid("NUL in string") }
            put(UInt32(utf8.count))
            bytes.append(contentsOf: utf8)
            bytes.append(0)
        case .signature(let s):
            let utf8 = Array(s.utf8)
            guard DBusType.parse(s) != nil else { throw WireError.invalid("bad signature") }
            bytes.append(UInt8(utf8.count))
            bytes.append(contentsOf: utf8)
            bytes.append(0)
        case .variant(let inner):
            try write(.signature(inner.type.signature), depth: depth + 1)
            try write(inner, depth: depth + 1)
        case .array(let element, let items):
            put(UInt32(0))
            let lengthAt = bytes.count - 4
            pad(to: element.alignment)
            let start = bytes.count
            for item in items {
                guard item.type == element else { throw WireError.invalid("array element is \(item.type.signature), not \(element.signature)") }
                try write(item, depth: depth + 1)
            }
            let length = bytes.count - start
            guard length <= WireLimits.maxArray else { throw WireError.tooLarge }
            withUnsafeBytes(of: UInt32(length).littleEndian) { bytes.replaceSubrange(lengthAt..<lengthAt + 4, with: $0) }
        case .dictEntry(let k, let val):
            guard k.type.isBasic else { throw WireError.invalid("dict key must be a basic type") }
            pad(to: 8)
            try write(k, depth: depth + 1)
            try write(val, depth: depth + 1)
        case .structure(let fields):
            guard !fields.isEmpty else { throw WireError.invalid("empty struct") }
            pad(to: 8)
            for f in fields { try write(f, depth: depth + 1) }
        }
    }

    /// `/` or `/a/b_c/D9`: elements of [A-Za-z0-9_], no empty element, no trailing slash.
    static func validPath(_ s: String) -> Bool {
        if s == "/" { return true }
        guard s.hasPrefix("/"), !s.hasSuffix("/") else { return false }
        return s.dropFirst().split(separator: "/", omittingEmptySubsequences: false).allSatisfy { el in
            !el.isEmpty && el.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) || $0 == 0x5F }
        }
    }
}

/// Unmarshals values from a whole message, in either byte order. Positions are absolute, so alignment is right.
public struct WireReader {
    let bytes: [UInt8]
    public private(set) var pos: Int
    let end: Int
    let little: Bool

    public init(_ bytes: [UInt8], from pos: Int = 0, to end: Int? = nil, littleEndian: Bool = true) {
        self.bytes = bytes; self.pos = pos; self.end = min(end ?? bytes.count, bytes.count); little = littleEndian
    }

    public var atEnd: Bool { pos >= end }

    mutating func align(_ n: Int) throws {
        let next = (pos + n - 1) / n * n
        guard next <= end else { throw WireError.truncated }
        pos = next
    }

    mutating func take(_ n: Int) throws -> ArraySlice<UInt8> {
        guard n >= 0, n <= end - pos else { throw WireError.truncated }
        defer { pos += n }
        return bytes[pos..<pos + n]
    }

    mutating func get<T: FixedWidthInteger>(_: T.Type) throws -> T {
        try align(MemoryLayout<T>.size)
        var v: T = 0
        for (i, b) in try take(MemoryLayout<T>.size).enumerated() {
            let shift = little ? i * 8 : (MemoryLayout<T>.size - 1 - i) * 8
            v |= T(truncatingIfNeeded: b) << shift
        }
        return v
    }

    public mutating func read(_ types: [DBusType]) throws -> [DBusValue] { try types.map { try read($0) } }

    public mutating func read(_ t: DBusType, depth: Int = 0) throws -> DBusValue {
        guard depth <= WireLimits.maxDepth else { throw WireError.invalid("nested too deep") }
        switch t {
        case .byte: return .byte(try take(1).first!)
        case .bool:
            let v = try get(UInt32.self)
            guard v <= 1 else { throw WireError.invalid("bool is \(v)") }
            return .bool(v == 1)
        case .int16: return .int16(try get(Int16.self))
        case .uint16: return .uint16(try get(UInt16.self))
        case .int32: return .int32(try get(Int32.self))
        case .uint32: return .uint32(try get(UInt32.self))
        case .int64: return .int64(try get(Int64.self))
        case .uint64: return .uint64(try get(UInt64.self))
        case .double: return .double(Double(bitPattern: try get(UInt64.self)))
        case .string, .objectPath:
            let n = Int(try get(UInt32.self))
            let s = try text(n)
            if t == .objectPath {
                guard WireWriter.validPath(s) else { throw WireError.invalid("bad object path") }
                return .objectPath(s)
            }
            return .string(s)
        case .signature:
            let s = try text(Int(try take(1).first!))
            guard DBusType.parse(s) != nil else { throw WireError.invalid("bad signature") }
            return .signature(s)
        case .variant:
            guard case .signature(let sig) = try read(.signature, depth: depth + 1),
                  let types = DBusType.parse(sig), types.count == 1 else { throw WireError.invalid("variant must hold one type") }
            return .variant(try read(types[0], depth: depth + 1))
        case .array(let element):
            let n = Int(try get(UInt32.self))
            guard n <= WireLimits.maxArray else { throw WireError.tooLarge }
            try align(element.alignment)
            guard n <= end - pos else { throw WireError.truncated }
            let stop = pos + n
            var items: [DBusValue] = []
            while pos < stop {
                items.append(try read(element, depth: depth + 1))
            }
            guard pos == stop else { throw WireError.invalid("array element runs past the array") }
            return .array(element, items)
        case .dictEntry(let k, let v):
            try align(8)
            return .dictEntry(try read(k, depth: depth + 1), try read(v, depth: depth + 1))
        case .structure(let fields):
            try align(8)
            return .structure(try fields.map { try read($0, depth: depth + 1) })
        }
    }

    /// `n` bytes of UTF-8 and the NUL after them.
    private mutating func text(_ n: Int) throws -> String {
        let raw = try take(n)
        guard try take(1).first == 0 else { throw WireError.invalid("string not NUL-terminated") }
        guard !raw.contains(0), let s = String(bytes: raw, encoding: .utf8) else { throw WireError.invalid("string is not valid UTF-8") }
        return s
    }
}
