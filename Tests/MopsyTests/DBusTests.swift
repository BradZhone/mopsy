import Foundation
import Testing
@testable import MopsyDBus

@Suite struct DBusTests {
    private func bytes(_ values: [DBusValue]) throws -> [UInt8] {
        var w = WireWriter()
        try w.write(values)
        return w.bytes
    }

    private func roundTrip(_ body: [DBusValue]) throws -> DBusMessage {
        var m = DBusMessage.methodCall("org.example.Dest", "/org/example/Obj", "org.example.Iface", "Do", body)
        m.sender = ":1.42"
        m.flags = DBusMessage.noReplyExpected
        let wire = try m.encode(serial: 7)
        #expect(try DBusMessage.frameLength(wire[...]) == wire.count)
        let back = try DBusMessage.decode(wire)
        #expect(back.serial == 7 && back.path == m.path && back.interface == m.interface && back.member == m.member)
        #expect(back.destination == m.destination && back.sender == ":1.42" && !back.wantsReply)
        return back
    }

    @Test func everyTypeRoundTrips() throws {
        let body: [DBusValue] = [
            .byte(0xFE), .bool(true), .int16(-2), .uint16(65000), .int32(-70000), .uint32(4_000_000_000),
            .int64(-1 << 40), .uint64(1 << 63), .double(-3.25), .string("内存 14G · ok"), .objectPath("/a/b_c/D9"), .signature("a{sv}(iiay)"),
            .variant(.variant(.int32(5))),
            .vardict([("label", .string("x")), ("enabled", .bool(false)), ("nested", .vardict([("deep", .array(.int64, [.int64(9)]))]))]),
            .structure([.byte(1), .structure([.uint64(2), .string("s")]), .array(.variant, [.variant(.byte(3)), .variant(.double(1.5))])]),
            .array(.structure([.int32, .int32, .array(.byte)]), [.structure([.int32(2), .int32(1), .bytes([1, 2, 3, 4, 5, 6, 7, 8])])]),
            .array(.int64, []), .array(.dictEntry(.uint32, .string), []),
        ]
        let back = try roundTrip(body)
        #expect(back.body == body)
        #expect(back.signature == "ybnqiuxtdsogva{sv}(y(ts)av)a(iiay)axa{us}")
    }

    @Test func alignsLikeTheSpec() throws {
        #expect(try bytes([.byte(1), .uint32(2)]) == [1, 0, 0, 0, 2, 0, 0, 0])
        #expect(try bytes([.byte(1), .int16(-1)]) == [1, 0, 0xFF, 0xFF])
        #expect(try bytes([.byte(1), .double(1)]).count == 16)
        #expect(try bytes([.string("ab")]) == [2, 0, 0, 0, 0x61, 0x62, 0])
        #expect(try bytes([.signature("s")]) == [1, 0x73, 0])
        // The variant's signature is unaligned; its value aligns on its own type.
        #expect(try bytes([.byte(1), .variant(.uint32(7))]) == [1, 1, 0x75, 0, 7, 0, 0, 0])
        // An empty array still pads to its element's alignment after the length, which doesn't count that padding.
        #expect(try bytes([.array(.int64, [])]) == [0, 0, 0, 0, 0, 0, 0, 0])
        #expect(try bytes([.array(.int64, [.int64(1)])]) == [8, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0])
        // A dict entry (like a struct) starts on 8.
        let d = try bytes([.array(.dictEntry(.byte, .byte), [.dictEntry(.byte(1), .byte(2)), .dictEntry(.byte(3), .byte(4))])])
        #expect(d == [10, 0, 0, 0, 0, 0, 0, 0, 1, 2, 0, 0, 0, 0, 0, 0, 3, 4])
        #expect(try bytes([.bool(true)]) == [1, 0, 0, 0])
    }

    @Test func refusesToWriteWhatTheWireCantCarry() {
        #expect(throws: WireError.self) { try bytes([.string("a\u{0}b")]) }
        #expect(throws: WireError.self) { try bytes([.objectPath("not/a/path")]) }
        #expect(throws: WireError.self) { try bytes([.objectPath("/trailing/")]) }
        #expect(throws: WireError.self) { try bytes([.array(.int32, [.string("x")])]) }
        #expect(throws: WireError.self) { try bytes([.structure([])]) }
    }

    @Test func parsesSignatures() {
        #expect(DBusType.parse("a{sv}(iiay)s") == [.array(.dictEntry(.string, .variant)), .structure([.int32, .int32, .array(.byte)]), .string])
        #expect(DBusType.parse("") == [])
        for bad in ["a", "(", "()", "{sv}", "a{vs}", "a{s}", "a{sss}", "(i", "z", "i)", String(repeating: "a", count: 33) + "i",
                    String(repeating: "(", count: 33) + "i" + String(repeating: ")", count: 33), String(repeating: "i", count: 256)] {
            #expect(DBusType.parse(bad) == nil, "\(bad)")
        }
    }

    @Test func readsBigEndianMessages() throws {
        // A Ping from a big-endian peer, written out by hand: path "/" and member "Ping", no body.
        var b: [UInt8] = [0x42, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 29]
        b += [1, 1, 0x6F, 0, 0, 0, 0, 1, 0x2F, 0, 0, 0, 0, 0, 0, 0]
        b += [3, 1, 0x73, 0, 0, 0, 0, 4] + Array("Ping".utf8) + [0, 0, 0, 0]
        let m = try DBusMessage.decode(b)
        #expect(m.kind == .methodCall && m.path == "/" && m.member == "Ping" && m.serial == 1 && m.body.isEmpty)
    }

    @Test func survivesTruncatedAndGarbageInput() throws {
        let good = try DBusMessage.methodCall("a.b", "/x", "a.b", "M", [.vardict([("k", .variant(.strings(["v", "w"])))]), .uint64(9)]).encode(serial: 3)
        for n in 0..<good.count {
            #expect(throws: WireError.self) { try DBusMessage.decode(Array(good.prefix(n))) }
        }
        #expect(throws: WireError.self) { try DBusMessage.decode(good + [0]) }
        // Flipping any byte either still parses or is refused; it never crashes.
        for i in 0..<good.count {
            var bad = good
            bad[i] ^= 0xFF
            _ = try? DBusMessage.decode(bad)
        }
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            let junk = (0..<Int.random(in: 0...96, using: &rng)).map { _ in UInt8.random(in: 0...255, using: &rng) }
            _ = try? DBusMessage.frameLength(junk[...])
            _ = try? DBusMessage.decode(junk)
            var r = WireReader(junk)
            _ = try? r.read(.array(.dictEntry(.string, .variant)))
        }
        // Lengths beyond the limits are refused before anything is allocated for them.
        let huge: [UInt8] = [0x6C, 1, 0, 1, 0xFF, 0xFF, 0xFF, 0x7F, 1, 0, 0, 0, 0, 0, 0, 0]
        #expect(throws: WireError.tooLarge) { try DBusMessage.frameLength(huge[...]) }
        #expect(throws: WireError.self) { try DBusMessage.frameLength([0x58] + huge.dropFirst()) }
        var arr = WireReader([0xFF, 0xFF, 0xFF, 0x0F])
        #expect(throws: WireError.tooLarge) { try arr.read(.array(.byte)) }
        var truncatedArray = WireReader([8, 0, 0, 0, 1, 2])
        #expect(throws: WireError.truncated) { try truncatedArray.read(.array(.byte)) }
        var badBool = WireReader([2, 0, 0, 0])
        #expect(throws: WireError.self) { try badBool.read(.bool) }
        var badUTF8 = WireReader([2, 0, 0, 0, 0xC3, 0x28, 0])
        #expect(throws: WireError.self) { try badUTF8.read(.string) }
        var noNul = WireReader([1, 0, 0, 0, 0x61, 0x62])
        #expect(throws: WireError.self) { try noNul.read(.string) }
        // Variants nested past the limit are refused, not followed down the stack.
        var deep = WireReader(Array(repeating: [1, 0x76, 0] as [UInt8], count: 200).flatMap { $0 } + [1, 0x79, 0, 5])
        #expect(throws: WireError.self) { try deep.read(.variant) }
        // An element that runs past its array's length.
        var overrun = WireReader([1, 0, 0, 0, 1, 0, 0, 0, 0x61, 0])
        #expect(throws: WireError.self) { try overrun.read(.array(.string)) }
    }

    @Test func requiresTheHeaderFieldsEachKindNeeds() throws {
        var signal = DBusMessage(kind: .signal, path: "/x", member: "Changed")
        #expect(throws: WireError.self) { try DBusMessage.decode(signal.encode(serial: 1)) }
        signal.interface = "a.b"
        #expect(try DBusMessage.decode(signal.encode(serial: 1)).kind == .signal)
        let reply = DBusMessage(kind: .methodReturn)
        #expect(throws: WireError.self) { try DBusMessage.decode(reply.encode(serial: 1)) }
        #expect(throws: WireError.self) { try DBusMessage.decode(DBusMessage.methodCall(nil, "/x", nil, "M").encode(serial: 0)) }
    }

    @Test func parsesBusAddresses() {
        #expect(DBusAddress.parse("unix:path=/run/user/1000/bus,guid=0123abcd;unix:abstract=/tmp/dbus-XYZ") == [.path("/run/user/1000/bus"), .abstract("/tmp/dbus-XYZ")])
        #expect(DBusAddress.parse("unix:path=/tmp/a%20b%2c") == [.path("/tmp/a b,")])
        #expect(DBusAddress.parse("tcp:host=localhost,port=1;unix:runtime=yes", runtimeDir: "/run/user/5") == [.path("/run/user/5/bus")])
        #expect(DBusAddress.parse("unix:path=%zz;garbage;unix:path=%00x;:;unix:") == [])
        #expect(DBusAddress.session(["XDG_RUNTIME_DIR": "/run/user/7"]) == [.path("/run/user/7/bus")])
        #expect(DBusAddress.session(["DBUS_SESSION_BUS_ADDRESS": "unix:path=/s", "XDG_RUNTIME_DIR": "/r"]) == [.path("/s")])
        #expect(DBusAddress.session(["DBUS_SESSION_BUS_ADDRESS": "launchd:env=X", "XDG_RUNTIME_DIR": "/r"]) == [.path("/r/bus")])
        #expect(DBusAddress.session([:]) == [])
    }

    @Test func answersPropertiesIntrospectionAndErrors() throws {
        let table = DBusObjectTable()
        var hits = 0
        table.export("/org/example/Obj", [DBusInterface("org.example.Iface", methods: [
            DBusMethod("Add", in: [("a", .int32), ("b", .int32)], out: [("sum", .int32)]) { m in
                hits += 1
                return [.int32(Int32(m.body[0].int! + m.body[1].int!))]
            },
        ], properties: [DBusProperty("Name", .string) { .string("mopsy") }, DBusProperty("Size", .uint32) { .uint32(3) }],
           signals: [DBusSignal("Changed", [("what", .string)])])])

        func call(_ path: String, _ iface: String?, _ member: String, _ body: [DBusValue] = []) throws -> DBusMessage {
            var m = DBusMessage.methodCall(nil, path, iface, member, body)
            m.serial = 11
            m.sender = ":1.9"
            let r = try #require(table.handle(m))
            #expect(r.replySerial == 11 && r.destination == ":1.9")
            // Whatever is answered must survive the wire.
            return try DBusMessage.decode(r.encode(serial: 1))
        }
        #expect(try call("/org/example/Obj", "org.example.Iface", "Add", [.int32(2), .int32(40)]).body == [.int32(42)])
        #expect(try call("/org/example/Obj", nil, "Add", [.int32(1), .int32(1)]).body == [.int32(2)])
        #expect(try call("/org/example/Obj", "org.example.Iface", "Add", [.string("x")]).errorName == "org.freedesktop.DBus.Error.InvalidArgs")
        #expect(try call("/org/example/Obj", "org.example.Iface", "Nope").errorName == "org.freedesktop.DBus.Error.UnknownMethod")
        #expect(try call("/org/example/Obj", "org.example.Other", "Add", [.int32(1), .int32(1)]).errorName == "org.freedesktop.DBus.Error.UnknownInterface")
        #expect(try call("/nothing", "org.example.Iface", "Add", [.int32(1), .int32(1)]).errorName == "org.freedesktop.DBus.Error.UnknownObject")
        #expect(hits == 2)

        let props = "org.freedesktop.DBus.Properties"
        let all = try call("/org/example/Obj", props, "GetAll", [.string("org.example.Iface")])
        #expect(all.signature == "a{sv}" && all.body[0].dictionary == ["Name": .string("mopsy"), "Size": .uint32(3)])
        #expect(try call("/org/example/Obj", props, "Get", [.string("org.example.Iface"), .string("Name")]).body == [.variant(.string("mopsy"))])
        #expect(try call("/org/example/Obj", props, "Get", [.string(""), .string("Size")]).body == [.variant(.uint32(3))])
        #expect(try call("/org/example/Obj", props, "Get", [.string("org.example.Iface"), .string("Gone")]).errorName == "org.freedesktop.DBus.Error.UnknownProperty")
        #expect(try call("/org/example/Obj", props, "Set", [.string("org.example.Iface"), .string("Name"), .variant(.string("x"))]).errorName == "org.freedesktop.DBus.Error.PropertyReadOnly")
        #expect(try call("/org/example/Obj", "org.freedesktop.DBus.Peer", "Ping").kind == .methodReturn)

        let xml = try call("/org/example/Obj", "org.freedesktop.DBus.Introspectable", "Introspect").body[0].string ?? ""
        #expect(xml.contains("<interface name=\"org.example.Iface\">") && xml.contains("<arg name=\"sum\" type=\"i\" direction=\"out\"/>"))
        #expect(xml.contains("<property name=\"Name\" type=\"s\" access=\"read\"/>") && xml.contains("<signal name=\"Changed\">"))
        #expect(xml.contains("org.freedesktop.DBus.Properties"))
        let root = try call("/", "org.freedesktop.DBus.Introspectable", "Introspect").body[0].string ?? ""
        #expect(root.contains("<node name=\"org\"/>") && !root.contains("org.example.Iface"))
        let mid = try call("/org/example", nil, "Introspect").body[0].string ?? ""
        #expect(mid.contains("<node name=\"Obj\"/>"))

        var quiet = DBusMessage.methodCall(nil, "/org/example/Obj", "org.example.Iface", "Add", [.int32(1), .int32(2)])
        quiet.flags = DBusMessage.noReplyExpected
        #expect(table.handle(quiet) == nil && hits == 3)
    }
}
