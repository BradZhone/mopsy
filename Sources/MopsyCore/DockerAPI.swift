#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

public enum DockerError: Error, CustomStringConvertible {
    case unavailable(String), timeout, badResponse, http(Int, String)
    public var description: String {
        switch self {
        case .unavailable(let why): return tr("连不上 Docker：\(why)", "Can't reach Docker: \(why)")
        case .timeout: return tr("Docker 没有响应", "Docker isn't responding")
        case .badResponse: return tr("Docker 返回了看不懂的内容", "Docker sent back a response Mopsy couldn't read")
        case .http(let code, let msg): return tr("Docker 返回 \(code)：\(msg)", "Docker returned \(code): \(msg)")
        }
    }
}

/// HTTP/1.0 over a unix socket, which is all the Docker Engine API needs. Talking to the socket directly avoids
/// starting a `docker` CLI process on every poll, and a stopped engine just refuses the connection.
struct UnixHTTP {
    let path: String

    struct Response { let status: Int; let body: Data }

    func request(_ method: String, _ target: String, timeout: TimeInterval = 3) throws -> Response {
        #if os(Windows)
        // Docker Desktop on Windows listens on the named pipe \\.\pipe\docker_engine, which this client doesn't speak yet.
        throw DockerError.unavailable("unix sockets")
        #else
        #if os(Linux)
        let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { throw DockerError.unavailable("socket()") }
        defer { close(fd) }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: .init((timeout - floor(timeout)) * 1e6))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        #if os(macOS)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif

        var addr = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw DockerError.unavailable("socket path too long") }
        addr.sun_family = sa_family_t(AF_UNIX)
        #if os(macOS)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
            raw[bytes.count] = 0
        }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard rc == 0 else { throw DockerError.unavailable(String(cString: strerror(errno))) }

        let req = Array("\(method) \(target) HTTP/1.0\r\nHost: docker\r\nContent-Length: 0\r\n\r\n".utf8)
        #if os(Linux)
        let flags = Int32(MSG_NOSIGNAL)  // a closed socket must not kill the process with SIGPIPE
        #else
        let flags: Int32 = 0
        #endif
        guard req.withUnsafeBytes({ send(fd, $0.baseAddress, $0.count, flags) }) == req.count else { throw DockerError.timeout }

        // The engine answers HTTP/1.1 and keeps the connection open even for an HTTP/1.0 request, so the end of
        // the response comes from Content-Length or the last chunk, not from EOF.
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        while !UnixHTTP.isComplete(data) {
            let n = recv(fd, &buf, buf.count, 0)
            if n > 0 { data.append(buf, count: n) }
            else if n == 0 { break }
            else if errno == EINTR { continue }
            else { throw DockerError.timeout }
        }
        return try UnixHTTP.parse(data)
        #endif
    }

    static func isComplete(_ data: Data) -> Bool {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let head = String(decoding: data[data.startIndex..<sep.lowerBound], as: UTF8.self).lowercased()
        let bodyLen = data.endIndex - sep.upperBound
        for line in head.split(separator: "\r\n") where line.hasPrefix("content-length:") {
            return bodyLen >= Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
        }
        if head.contains("transfer-encoding: chunked") { return data.suffix(5) == Data("0\r\n\r\n".utf8) }
        // 204 / 304 and other bodiless replies.
        return head.hasPrefix("http/1.1 204") || head.hasPrefix("http/1.1 304") || head.hasPrefix("http/1.0 204")
    }

    static func parse(_ data: Data) throws -> Response {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { throw DockerError.badResponse }
        let head = String(decoding: data[data.startIndex..<sep.lowerBound], as: UTF8.self)
        guard let status = head.split(separator: " ", maxSplits: 2).dropFirst().first.flatMap({ Int($0) }) else { throw DockerError.badResponse }
        var body = Data(data[sep.upperBound...])
        if head.lowercased().contains("transfer-encoding: chunked") { body = dechunk(body) }
        return Response(status: status, body: body)
    }

    static func dechunk(_ data: Data) -> Data {
        let d = [UInt8](data)
        var out = Data(), i = 0
        while i < d.count {
            var j = i
            while j + 1 < d.count && !(d[j] == 0x0D && d[j + 1] == 0x0A) { j += 1 }
            guard j + 1 < d.count else { break }
            let sizeText = String(decoding: d[i..<j], as: UTF8.self).split(separator: ";").first.map(String.init) ?? ""
            guard let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16), size > 0, j + 2 + size <= d.count else { break }
            out.append(contentsOf: d[(j + 2)..<(j + 2 + size)])
            i = j + 2 + size + 2
        }
        return out
    }
}

/// A Docker-compatible engine reachable on this Mac (OrbStack, Docker Desktop, Colima).
public final class DockerClient {
    public let engine: String
    let http: UnixHTTP

    init(engine: String, socket: String) { self.engine = engine; http = UnixHTTP(path: socket) }

    public static func discover() -> DockerClient? {
        #if os(Windows)
        return nil
        #else
        let home = NSHomeDirectory()
        var candidates: [(String, String)] = []
        if let h = ProcessInfo.processInfo.environment["DOCKER_HOST"], h.hasPrefix("unix://") {
            candidates.append(("Docker", String(h.dropFirst("unix://".count))))
        }
        candidates += [("OrbStack", home + "/.orbstack/run/docker.sock"),
                       ("Docker Desktop", home + "/.docker/run/docker.sock"),
                       ("Colima", home + "/.colima/default/docker.sock"),
                       ("Docker", "/var/run/docker.sock"),
                       ("Docker (rootless)", (ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] ?? "/run/user/\(getuid())") + "/docker.sock"),
                       ("Podman", (ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] ?? "/run/user/\(getuid())") + "/podman/podman.sock")]
        for (name, path) in candidates where FileManager.default.fileExists(atPath: path) {
            let c = DockerClient(engine: name, socket: path)
            if (try? c.http.request("GET", "/_ping", timeout: 1))?.status == 200 { return c }
        }
        return nil
        #endif
    }

    func json(_ target: String, timeout: TimeInterval = 3) throws -> Any {
        let r = try http.request("GET", target, timeout: timeout)
        guard r.status == 200 else { throw DockerError.http(r.status, String(decoding: r.body.prefix(200), as: UTF8.self)) }
        return try JSONSerialization.jsonObject(with: r.body)
    }

    /// Stopping keeps the container and its volumes; `start` brings it back.
    public func stop(_ id: String) throws { try post("/containers/\(id)/stop?t=10", timeout: 25) }
    public func start(_ id: String) throws { try post("/containers/\(id)/start", timeout: 25) }

    private func post(_ target: String, timeout: TimeInterval) throws {
        let r = try http.request("POST", target, timeout: timeout)
        // 304: already in the requested state.
        guard r.status == 204 || r.status == 304 else {
            let msg = (try? JSONSerialization.jsonObject(with: r.body) as? [String: Any])?["message"] as? String
            throw DockerError.http(r.status, msg ?? String(decoding: r.body.prefix(200), as: UTF8.self))
        }
    }
}
