#if !os(Windows)
import Foundation
import Testing
@testable import MopsyCore
@testable import MopsyDBus
@testable import MopsyPanel
@testable import MopsyTray

/// The tray on a real, private `dbus-daemon`, with a fake watcher standing in for the desktop. Runs where
/// dbus-daemon is installed (the Linux CI job); the demo panel only pretends to act.
@Suite(.serialized) struct TrayBusTests {
    static let daemon: String? = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        .map { "\($0)/dbus-daemon" }.first { FileManager.default.isExecutableFile(atPath: $0) }

    /// A session bus of our own at a socket we choose, stopped when the test ends. No pipes: a long-lived child must
    /// not hold the write end of anything another test waits to see closed.
    final class PrivateBus {
        let process = Process()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-bus-\(UUID().uuidString.prefix(8))")
        var address: String { "unix:path=" + dir.appendingPathComponent("bus").path }

        init() throws {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            process.executableURL = URL(fileURLWithPath: TrayBusTests.daemon!)
            process.arguments = ["--session", "--nofork", "--nopidfile", "--address=" + address]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let socket = dir.appendingPathComponent("bus").path
            for _ in 0..<100 where !FileManager.default.fileExists(atPath: socket) { Thread.sleep(forTimeInterval: 0.05) }
        }

        func connect() throws -> DBusConnection { try DBusConnection(endpoints: DBusAddress.parse(address)) }
        func stop() {
            process.terminate()
            for _ in 0..<100 where process.isRunning { Thread.sleep(forTimeInterval: 0.05) }
            try? FileManager.default.removeItem(at: dir)
        }
    }

    private func call(_ c: DBusConnection, _ dest: String, _ path: String, _ iface: String, _ member: String, _ body: [DBusValue] = []) throws -> DBusMessage {
        try c.call(.methodCall(dest, path, iface, member, body), timeout: 10)
    }

    @Test(.enabled(if: daemon != nil), .timeLimit(.minutes(1))) func registersAndAnswersOnARealBus() throws {
        let bus = try PrivateBus()
        defer { bus.stop() }

        let tray = Tray(panel: TrayTests.demoPanel())
        let opened = DispatchSemaphore(value: 0)
        tray.showPanel = { opened.signal() }
        let saidLock = NSLock()
        var said: [String] = []
        tray.log = { line in saidLock.lock(); said.append(line); saidLock.unlock() }
        let itemBus = try bus.connect()
        #expect(itemBus.uniqueName.hasPrefix(":"))
        tray.refresh()
        // No watcher yet: the tray says so once, and registers as soon as one starts.
        try tray.serve(on: itemBus)
        saidLock.lock()
        #expect(said.count == 1 && said[0].contains("StatusNotifierWatcher"))
        saidLock.unlock()
        let watcherBus = try bus.connect()
        let watcher = try FakeWatcher(on: watcherBus)
        #expect(watcher.waitForRegistration(timeout: 10))
        let reg = try #require(watcher.registrations.first)
        #expect(reg.service == tray.busName && reg.sender == itemBus.uniqueName)
        #expect(reg.properties["Id"] == .string("mopsy") && reg.properties["Menu"] == .objectPath("/MenuBar"))

        // Another client, as the panel host would be.
        let host = try bus.connect()
        let all = try call(host, tray.busName, StatusNotifierItem.path, "org.freedesktop.DBus.Properties", "GetAll", [.string(StatusNotifierItem.interfaceName)])
        let props = try #require(all.body.first?.dictionary)
        #expect(props["Title"] == .string("Mopsy") && props["ItemIsMenu"] == .bool(true) && props["Category"] == .string("SystemServices"))
        // The demo has an agent request waiting.
        #expect(props["Status"] == .string("NeedsAttention"))
        #expect(props["IconPixmap"]?.elements?.count == 3)
        #expect(props["XAyatanaLabel"]?.string?.hasSuffix("%") == true)

        let layout = try call(host, tray.busName, DBusMenu.path, DBusMenu.interfaceName, "GetLayout", [.int32(0), .int32(-1), .strings([])])
        #expect(layout.signature == "u(ia{sv}av)")
        let top = (layout.body[1].fields?[2].elements ?? []).compactMap { v -> (Int32, String)? in
            guard case .variant(let n) = v, let f = n.fields, case .int32(let id) = f[0] else { return nil }
            return (id, f[1].dictionary?["label"]?.string ?? "")
        }
        let open = try #require(top.first { $0.1 == tr("打开面板", "Open the panel") })
        #expect(top.contains { $0.1.hasPrefix(tr("等你批准", "Waiting for you")) })
        _ = try call(host, tray.busName, DBusMenu.path, DBusMenu.interfaceName, "Event", [.int32(open.0), .string("clicked"), .variant(.int32(0)), .uint32(0)])
        #expect(opened.wait(timeout: .now() + 5) == .success)

        let xml = try call(host, tray.busName, StatusNotifierItem.path, "org.freedesktop.DBus.Introspectable", "Introspect").body.first?.string ?? ""
        #expect(xml.contains("org.kde.StatusNotifierItem") && xml.contains("IconPixmap"))
        let missing = Result { try call(host, tray.busName, "/Nope", "org.kde.StatusNotifierItem", "Activate", [.int32(0), .int32(0)]) }
        #expect((try? missing.get()) == nil)

        // The watcher restarts: the tray registers again with the new one.
        watcherBus.close()
        Thread.sleep(forTimeInterval: 0.5)
        let again = try FakeWatcher(on: try bus.connect())
        #expect(again.waitForRegistration(timeout: 10))
        #expect(again.registrations.first?.service == tray.busName)
        itemBus.close()
    }
}
#endif
