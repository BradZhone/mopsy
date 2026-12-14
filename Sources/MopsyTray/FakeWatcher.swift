#if !os(Windows)
import Foundation
import MopsyDBus

/// A minimal `org.kde.StatusNotifierWatcher` for tests and CI, where no desktop shell runs. Like a real host it reads
/// the item's properties before it answers the registration, and it records what it saw.
public final class FakeWatcher {
    public struct Registration {
        public let service: String
        public let sender: String
        public let properties: [String: DBusValue]
    }

    private let connection: DBusConnection
    private let lock = NSLock()
    private var items: [Registration] = []
    private let registered = DispatchSemaphore(value: 0)
    public var onRegister: (Registration) -> Void = { _ in }

    public init(on c: DBusConnection) throws {
        connection = c
        c.objects.export(Tray.watcherPath, [DBusInterface(Tray.watcherName, methods: [
            DBusMethod("RegisterStatusNotifierItem", in: [("service", .string)]) { [weak self] m in
                guard let self else { return [] }
                let service = m.body[0].string ?? "", sender = m.sender ?? ""
                // A path means "this object on the sender's connection"; otherwise it's a bus name.
                let (dest, path) = service.hasPrefix("/") ? (sender, service) : (service, StatusNotifierItem.path)
                let all = try c.call(.methodCall(dest, path, "org.freedesktop.DBus.Properties", "GetAll", [.string(StatusNotifierItem.interfaceName)]))
                let r = Registration(service: service, sender: sender, properties: all.body.first?.dictionary ?? [:])
                lock.lock(); items.append(r); lock.unlock()
                c.emit(Tray.watcherPath, Tray.watcherName, "StatusNotifierItemRegistered", [.string(service)])
                onRegister(r)
                registered.signal()
                return []
            },
            DBusMethod("RegisterStatusNotifierHost", in: [("service", .string)]) { _ in [] },
        ], properties: [
            DBusProperty("RegisteredStatusNotifierItems", .array(.string)) { [weak self] in .strings(self?.registrations.map(\.service) ?? []) },
            DBusProperty("IsStatusNotifierHostRegistered", .bool) { .bool(true) },
            DBusProperty("ProtocolVersion", .int32) { .int32(0) },
        ], signals: [
            DBusSignal("StatusNotifierItemRegistered", [("service", .string)]),
            DBusSignal("StatusNotifierItemUnregistered", [("service", .string)]),
            DBusSignal("StatusNotifierHostRegistered"),
        ])])
        guard try c.requestName(Tray.watcherName) == 1 else { throw DBusError.failed("Another StatusNotifierWatcher is running") }
    }

    public var registrations: [Registration] { lock.lock(); defer { lock.unlock() }; return items }

    /// Waits for the next registration.
    public func waitForRegistration(timeout: TimeInterval) -> Bool { registered.wait(timeout: .now() + timeout) == .success }
}
#endif
