import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

public struct HTTPRequest: Equatable {
    public let method: String
    public let path: String
    /// Header names in lower case.
    public let headers: [String: String]
    public let body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method; self.path = path; self.headers = headers; self.body = body
    }
}

public struct HTTPResponse {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status; self.headers = headers; self.body = body
    }

    public static func json(_ object: Any, status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json; charset=utf-8"], body: data)
    }

    public static func error(_ status: Int, _ message: String) -> HTTPResponse { json(["error": message], status: status) }

    var serialized: Data {
        let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                      405: "Method Not Allowed", 409: "Conflict", 413: "Payload Too Large"][status] ?? "Status"
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        var h = headers
        h["Content-Length"] = String(body.count)
        h["Connection"] = "close"
        h["Cache-Control"] = h["Cache-Control"] ?? "no-store"
        h["X-Content-Type-Options"] = "nosniff"
        for (k, v) in h.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
}

/// A small HTTP/1.1 server for the local panel. It binds to 127.0.0.1 only, reads one request per connection and
/// closes it. Requests are parsed defensively (bounded header and body sizes, read timeouts) because any program on
/// the machine can connect; the panel itself checks the token and Host header.
public final class HTTPServer {
    public let port: UInt16
    static let maxHeader = 16 * 1024
    static let maxBody = 256 * 1024

    #if os(Windows)
    private let fd: SOCKET

    /// Port 0 lets the system choose a free one.
    public init(port: UInt16 = 0) throws {
        struct BindError: Error, CustomStringConvertible { let description: String }
        guard winsockReady else { throw BindError(description: "WSAStartup failed") }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd != invalidSocket else { throw BindError(description: "socket(): WSA error \(WSAGetLastError())") }
        // SO_REUSEADDR on Windows would let another program bind the same port; claim it exclusively instead.
        setOption(fd, ~SO_REUSEADDR, Int32(1))
        var addr = sockaddr_in()
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian  // 127.0.0.1
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, Int32(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            let why = WSAGetLastError()
            closesocket(fd)
            throw BindError(description: "127.0.0.1:\(port): WSA error \(why)")
        }
        var actual = sockaddr_in(), len = Int32(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        self.fd = fd
        self.port = UInt16(bigEndian: actual.sin_port)
    }

    deinit { closesocket(fd) }

    /// Accepts connections until the process ends. Each one is handled on its own thread.
    public func serve(_ handler: @escaping (HTTPRequest) -> HTTPResponse) -> Never {
        while true {
            let client = accept(fd, nil, nil)
            if client == invalidSocket { Sleep(100); continue }
            DispatchQueue.global(qos: .userInitiated).async { Self.handle(client, handler) }
        }
    }

    private static func handle(_ client: SOCKET, _ handler: (HTTPRequest) -> HTTPResponse) {
        defer { closesocket(client) }
        // Winsock timeouts are a DWORD of milliseconds, not a timeval.
        setOption(client, SO_RCVTIMEO, DWORD(5000))
        setOption(client, SO_SNDTIMEO, DWORD(5000))
        var data = Data(), buf = [UInt8](repeating: 0, count: 16384)
        var response: HTTPResponse
        while true {
            switch parse(data) {
            case .complete(let req): response = handler(req)
            case .invalid(let status): response = .error(status, "Bad request")
            case .incomplete:
                let n = buf.withUnsafeMutableBytes { recv(client, $0.baseAddress?.assumingMemoryBound(to: CChar.self), Int32($0.count), 0) }
                if n > 0 { data.append(buf, count: Int(n)); continue }
                return  // closed or timed out before a whole request arrived
            }
            break
        }
        let out = [UInt8](response.serialized)
        var sent = 0
        while sent < out.count {
            let n = out[sent...].withUnsafeBytes { send(client, $0.baseAddress?.assumingMemoryBound(to: CChar.self), Int32($0.count), 0) }
            if n <= 0 { return }
            sent += Int(n)
        }
    }
    #else
    private let fd: Int32

    /// Port 0 lets the system choose a free one.
    public init(port: UInt16 = 0) throws {
        struct BindError: Error, CustomStringConvertible { let description: String }
        #if os(Linux)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { throw BindError(description: "socket(): " + String(cString: strerror(errno))) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        #if os(macOS)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            let why = String(cString: strerror(errno))
            close(fd)
            throw BindError(description: "127.0.0.1:\(port): " + why)
        }
        var actual = sockaddr_in(), len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        self.fd = fd
        self.port = UInt16(bigEndian: actual.sin_port)
    }

    deinit { close(fd) }

    /// Accepts connections until the process ends. Each one is handled on its own thread.
    public func serve(_ handler: @escaping (HTTPRequest) -> HTTPResponse) -> Never {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 { if errno == EINTR { continue }; usleep(100_000); continue }
            DispatchQueue.global(qos: .userInitiated).async { Self.handle(client, handler) }
        }
    }

    private static func handle(_ client: Int32, _ handler: (HTTPRequest) -> HTTPResponse) {
        defer { close(client) }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        #if os(macOS)
        var one: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var data = Data(), buf = [UInt8](repeating: 0, count: 16384)
        var response: HTTPResponse
        while true {
            switch parse(data) {
            case .complete(let req): response = handler(req)
            case .invalid(let status): response = .error(status, "Bad request")
            case .incomplete:
                let n = recv(client, &buf, buf.count, 0)
                if n > 0 { data.append(buf, count: n); continue }
                if n < 0 && errno == EINTR { continue }
                return  // closed or timed out before a whole request arrived
            }
            break
        }
        let out = [UInt8](response.serialized)
        #if os(Linux)
        let flags = Int32(MSG_NOSIGNAL)
        #else
        let flags: Int32 = 0
        #endif
        var sent = 0
        while sent < out.count {
            let n = out[sent...].withUnsafeBytes { send(client, $0.baseAddress, $0.count, flags) }
            if n <= 0 { if n < 0 && errno == EINTR { continue }; return }
            sent += n
        }
    }
    #endif

    enum Parsed: Equatable {
        case incomplete
        case invalid(Int)
        case complete(HTTPRequest)
    }

    /// One request from the bytes read so far.
    static func parse(_ data: Data) -> Parsed {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > maxHeader ? .invalid(413) : .incomplete }
        guard sep.lowerBound - data.startIndex <= maxHeader else { return .invalid(413) }
        let head = String(decoding: data[data.startIndex..<sep.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ")
        guard start.count == 3, start[2].hasPrefix("HTTP/1."), start[1].hasPrefix("/") else { return .invalid(400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid(400) }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .invalid(400) }  // the panel never sends chunked bodies
        let length = headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard length >= 0 else { return .invalid(400) }
        guard length <= maxBody else { return .invalid(413) }
        let available = data.endIndex - sep.upperBound
        guard available >= length else { return .incomplete }
        let path = String(start[1].split(separator: "?", maxSplits: 1).first ?? "/")
        return .complete(HTTPRequest(method: String(start[0]), path: path, headers: headers,
                                     body: Data(data[sep.upperBound..<(sep.upperBound + length)])))
    }
}

#if os(Windows)
private let invalidSocket = ~SOCKET(0)

/// Winsock must be started once per process before any socket call.
private let winsockReady: Bool = {
    var data = WSADATA()
    return WSAStartup(0x0202, &data) == 0
}()

private func setOption<T>(_ s: SOCKET, _ name: Int32, _ value: T) {
    var v = value
    _ = withUnsafeBytes(of: &v) { setsockopt(s, SOL_SOCKET, name, $0.baseAddress?.assumingMemoryBound(to: CChar.self), Int32($0.count)) }
}
#endif
