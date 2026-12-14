#if !os(Windows)
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif
import Foundation

/// A connection to a message bus over a Unix socket: SASL EXTERNAL, `Hello`, then messages both ways.
///
/// One thread reads the socket. Replies to `call` are handed straight to the caller waiting for them; method calls
/// to exported objects and signals run on `queue`, one at a time, so handlers may themselves `call` the bus.
/// Never `call` from the reading thread (no handler runs there).
public final class DBusConnection: @unchecked Sendable {
    public let objects = DBusObjectTable()
    public let queue = DispatchQueue(label: "mopsy.dbus")
    public private(set) var uniqueName = ""
    /// Runs once, on `queue`, when the bus goes away or sends something that isn't D-Bus.
    public var onClose: (() -> Void)?

    private let fd: Int32
    private let writeLock = NSLock()
    private let lock = NSLock()
    private var serial: UInt32 = 0
    private var waiting: [UInt32: Waiter] = [:]
    private var signalHandlers: [(DBusMessage) -> Void] = []
    private var closed = false

    private final class Waiter {
        let done = DispatchSemaphore(value: 0)
        var reply: DBusMessage?
    }

    /// Connects to the first endpoint that answers, authenticates and says `Hello`.
    public convenience init(endpoints: [DBusAddress.Endpoint]) throws {
        var last: Error = DBusError.failed("No D-Bus address (DBUS_SESSION_BUS_ADDRESS and XDG_RUNTIME_DIR are unset)")
        for e in endpoints {
            do { try self.init(fd: Self.connect(e)); return } catch { last = error }
        }
        throw last
    }

    public static func session() throws -> DBusConnection { try DBusConnection(endpoints: DBusAddress.session()) }

    private init(fd: Int32) throws {
        self.fd = fd
        do { try Self.authenticate(fd) } catch { _ = Glibc_close(fd); throw error }
        let t = Thread { [self] in readLoop() }
        t.name = "mopsy.dbus.read"
        t.start()
        let hello = try call(.methodCall("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "Hello"))
        uniqueName = hello.body.first?.string ?? ""
    }

    public func close() {
        lock.lock(); let was = closed; closed = true; lock.unlock()
        if !was { shutdown(fd, Int32(SHUT_RDWR)) }
    }

    // MARK: Sending

    /// Sends a message and returns its serial.
    @discardableResult
    public func send(_ m: DBusMessage) throws -> UInt32 {
        lock.lock()
        guard !closed else { lock.unlock(); throw DBusError.failed("The connection is closed") }
        let s = nextSerial()
        lock.unlock()
        try transmit(m, serial: s)
        return s
    }

    /// Sends a method call and waits for its reply. A D-Bus error reply is thrown as `DBusError`.
    public func call(_ m: DBusMessage, timeout: TimeInterval = 25) throws -> DBusMessage {
        let w = Waiter()
        // The waiter is registered before the call goes out, so the reply can't arrive first.
        lock.lock()
        guard !closed else { lock.unlock(); throw DBusError.failed("The connection is closed") }
        let s = nextSerial()
        waiting[s] = w
        lock.unlock()
        do { try transmit(m, serial: s) } catch { lock.lock(); waiting[s] = nil; lock.unlock(); throw error }
        if w.done.wait(timeout: .now() + timeout) == .timedOut {
            lock.lock(); waiting[s] = nil; lock.unlock()
            throw DBusError("org.freedesktop.DBus.Error.NoReply", "No reply to \(m.member ?? "") within \(Int(timeout)) s")
        }
        guard let r = w.reply else { throw DBusError.failed("The connection closed before \(m.member ?? "") was answered") }
        if r.kind == .error { throw DBusError(r.errorName ?? "org.freedesktop.DBus.Error.Failed", r.body.first?.string ?? "") }
        return r
    }

    /// Under `lock`.
    private func nextSerial() -> UInt32 {
        serial = serial == UInt32.max ? 1 : serial + 1
        return serial
    }

    private func transmit(_ m: DBusMessage, serial s: UInt32) throws {
        let bytes = try m.encode(serial: s)
        writeLock.lock(); defer { writeLock.unlock() }
        do { try Self.writeAll(fd, bytes) } catch { close(); throw error }
    }

    public func emit(_ path: String, _ interface: String, _ member: String, _ body: [DBusValue] = []) {
        _ = try? send(.signal(path, interface, member, body))
    }

    // MARK: Bus calls

    private func bus(_ member: String, _ body: [DBusValue]) throws -> DBusMessage {
        try call(.methodCall("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", member, body))
    }

    /// 1 when this connection now owns the name, 4 when it already did, 3 when another connection has it (never queues).
    public func requestName(_ name: String) throws -> UInt32 {
        let r = try bus("RequestName", [.string(name), .uint32(4)])
        guard case .uint32(let code)? = r.body.first else { throw DBusError.failed("RequestName returned \(r.signature)") }
        return code
    }

    public func nameHasOwner(_ name: String) throws -> Bool {
        try bus("NameHasOwner", [.string(name)]).body.first?.bool ?? false
    }

    public func addMatch(_ rule: String) throws { _ = try bus("AddMatch", [.string(rule)]) }

    /// Called on `queue` for every signal this connection receives.
    public func onSignal(_ handler: @escaping (DBusMessage) -> Void) {
        lock.lock(); signalHandlers.append(handler); lock.unlock()
    }

    // MARK: Receiving

    private func readLoop() {
        var buffer: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 65536)
        reading: while true {
            let n = chunk.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { break }
            buffer.append(contentsOf: chunk[0..<n])
            while true {
                let length: Int
                do {
                    guard let l = try DBusMessage.frameLength(buffer[...]) else { break }
                    length = l
                } catch { break reading }
                guard buffer.count >= length else { break }
                let frame = Array(buffer[0..<length])
                buffer.removeFirst(length)
                // The frame is intact, so a message that doesn't parse can be skipped without losing the stream.
                if let m = try? DBusMessage.decode(frame) { deliver(m) }
            }
        }
        lock.lock()
        closed = true
        let stuck = waiting.values
        waiting.removeAll()
        lock.unlock()
        for w in stuck { w.done.signal() }
        _ = Glibc_close(fd)
        queue.async { [self] in onClose?() }
    }

    private func deliver(_ m: DBusMessage) {
        switch m.kind {
        case .methodReturn, .error:
            lock.lock()
            guard let s = m.replySerial else { lock.unlock(); return }
            let w = waiting.removeValue(forKey: s)
            lock.unlock()
            w?.reply = m
            w?.done.signal()
        case .methodCall:
            queue.async { [self] in
                if let reply = objects.handle(m) { _ = try? send(reply) }
            }
        case .signal:
            lock.lock(); let handlers = signalHandlers; lock.unlock()
            queue.async { for h in handlers { h(m) } }
        }
    }

    // MARK: Socket

    private static func connect(_ e: DBusAddress.Endpoint) throws -> Int32 {
        #if os(Linux)
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
        #else
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { throw DBusError.failed("socket() failed (errno \(errno))") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        #if canImport(Darwin)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let name: [UInt8]
        switch e {
        case .path(let p): name = Array(p.utf8) + [0]
        case .abstract(let a):
            #if os(Linux)
            name = [0] + Array(a.utf8)
            #else
            _ = Glibc_close(fd)
            throw DBusError.failed("Abstract sockets are Linux-only")
            #endif
        }
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard name.count <= capacity else { _ = Glibc_close(fd); throw DBusError.failed("Socket path too long") }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: name) }
        let length = MemoryLayout<sockaddr_un>.offset(of: \.sun_path)! + name.count
        #if canImport(Darwin)
        addr.sun_len = UInt8(length)
        #endif
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Glibc_connect(fd, $0, socklen_t(length)) }
        }
        guard r == 0 else {
            let err = errno
            _ = Glibc_close(fd)
            throw DBusError.failed("Can't connect to the bus at \(e) (errno \(err))")
        }
        return fd
    }

    /// SASL EXTERNAL: the bus checks our uid from the socket's peer credentials against the one we name.
    private static func authenticate(_ fd: Int32) throws {
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let uid = String(getuid()).utf8.map { String(format: "%02x", $0) }.joined()
        try writeAll(fd, [0] + Array("AUTH EXTERNAL \(uid)\r\n".utf8))
        let line = try readLine(fd)
        guard line.hasPrefix("OK ") else { throw DBusError("org.freedesktop.DBus.Error.AuthFailed", "The bus refused EXTERNAL authentication: \(line)") }
        try writeAll(fd, Array("BEGIN\r\n".utf8))
        tv = timeval(tv_sec: 0, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    private static func writeAll(_ fd: Int32, _ bytes: [UInt8]) throws {
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { rawSend(fd, $0.baseAddress! + sent, bytes.count - sent) }
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { throw DBusError.failed("Write to the bus failed (errno \(errno))") }
            sent += n
        }
    }

    /// One CRLF-terminated line, read a byte at a time so nothing after it is consumed. Bounded: auth lines are short.
    private static func readLine(_ fd: Int32) throws -> String {
        var line: [UInt8] = []
        var b: UInt8 = 0
        while line.count < 512 {
            let n = recv(fd, &b, 1, 0)
            if n < 0 && errno == EINTR { continue }
            guard n == 1 else { throw DBusError("org.freedesktop.DBus.Error.AuthFailed", "The bus closed the connection during authentication") }
            if b == UInt8(ascii: "\n"), line.last == UInt8(ascii: "\r") { line.removeLast(); return String(decoding: line, as: UTF8.self) }
            line.append(b)
        }
        throw DBusError("org.freedesktop.DBus.Error.AuthFailed", "Authentication reply too long")
    }

    private static func rawSend(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> Int {
        #if os(Linux)
        return Glibc_send(fd, p, n, Int32(MSG_NOSIGNAL))
        #else
        return Glibc_send(fd, p, n, 0)
        #endif
    }
}

// The methods above shadow these C functions inside the class; these names reach the real ones.
private func Glibc_close(_ fd: Int32) -> Int32 { close(fd) }
private func Glibc_connect(_ fd: Int32, _ a: UnsafePointer<sockaddr>, _ l: socklen_t) -> Int32 { connect(fd, a, l) }
private func Glibc_send(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int, _ flags: Int32) -> Int { send(fd, p, n, flags) }
#endif
