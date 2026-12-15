import Foundation
import MopsyCore

/// Machines the user manages from this one, reached over SSH. Only the SSH target is stored: keys, passwords,
/// jump hosts and ports stay in the user's SSH config and agent, where they already are.
public struct RemoteHost: Codable, Equatable, Identifiable {
    /// Short name shown in the panel, e.g. "gpu-box".
    public let name: String
    /// What `ssh` is given: a Host alias from ~/.ssh/config, or user@host.
    public let target: String
    public var id: String { name }
    public init(name: String, target: String) { self.name = name; self.target = target }

    /// Names are used in resource ids and file names, so keep them simple.
    public static func isValidName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 40 && s.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) } && !s.hasPrefix("-")
    }

    /// A target must not look like an ssh option, so it can't smuggle flags such as -oProxyCommand into the command line.
    public static func isValidTarget(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 255 && !s.hasPrefix("-") && !s.contains(where: { $0.isWhitespace || $0.isNewline || "'\"`$;|&<>\\".contains($0) })
    }
}

public final class RemoteHostStore {
    public let list: SharedList<RemoteHost>
    public init(url: URL? = Paths.supportDir.appendingPathComponent("remotes.json")) { list = SharedList(url: url) }
    public var all: [RemoteHost] { list.all }

    /// Adds or replaces the host with this name.
    public func save(_ h: RemoteHost) { list.update { items in items.removeAll { $0.name == h.name }; items.append(h) } }

    @discardableResult
    public func remove(_ name: String) -> Bool {
        list.update { items in let n = items.count; items.removeAll { $0.name == name }; return items.count != n }
    }
}

/// A session with `mopsy serve --stdio` on a remote machine, through the system's `ssh`. One request at a time.
public final class RemoteSession {
    public enum Failure: Error, CustomStringConvertible {
        case ssh(String)
        case notInstalled
        case protocolMismatch(String)
        case timedOut
        public var description: String {
            switch self {
            case .ssh(let why): return tr("SSH 连接失败：", "SSH failed: ") + why
            case .notInstalled: return tr("那台机器上没有装 mopsy（或不在 ~/.local/bin 和 PATH 里）", "mopsy isn't installed there (or isn't in ~/.local/bin or PATH)")
            case .protocolMismatch(let v): return tr("那台机器上的 mopsy 版本不兼容（\(v)），请在那边运行 mopsy update", "The mopsy there is incompatible (\(v)); run mopsy update on it")
            case .timedOut: return tr("等待那台机器回应超时", "Timed out waiting for the machine to answer")
            }
        }
    }

    public let host: RemoteHost
    public private(set) var hello: [String: Any] = [:]
    private let process = Process()
    private let input = Pipe(), output = Pipe(), errors = Pipe()
    /// Filled by a reader thread; `readLine` waits on it. A plain read with a timeout would lose whatever arrived
    /// after the timeout to the abandoned read.
    private var buffer = Data()
    private var eof = false
    private let arrived = NSCondition()
    private var nextID = 1
    private let lock = NSLock()

    /// Starts `ssh` and waits for the remote side's hello line.
    public init(_ host: RemoteHost, ssh: String = RemoteSession.sshPath, timeout: TimeInterval = 20) throws {
        self.host = host
        guard RemoteHost.isValidTarget(host.target) else { throw Failure.ssh(tr("地址格式不对", "Invalid address")) }
        process.executableURL = URL(fileURLWithPath: ssh)
        // BatchMode: never stop to ask for a password, which nobody would see. Keys, the agent and ssh config apply.
        // The remote command finds mopsy in PATH or the installer's default place, because non-login shells often
        // lack ~/.local/bin in PATH.
        process.arguments = ["-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15",
                             "-o", "ServerAliveCountMax=3", "--", host.target,
                             #"m=$(command -v mopsy 2>/dev/null || echo "$HOME/.local/bin/mopsy"); [ -x "$m" ] || exit 127; exec "$m" serve --stdio"#]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { throw Failure.ssh(String(describing: error)) }
        let reader = output.fileHandleForReading
        Thread.detachNewThread { [weak self, arrived] in
            while true {
                let chunk = reader.availableData
                arrived.lock()
                guard let self else { arrived.unlock(); return }
                if chunk.isEmpty { self.eof = true } else { self.buffer.append(chunk) }
                arrived.broadcast()
                arrived.unlock()
                if chunk.isEmpty { return }
            }
        }
        guard let line = readLine(timeout: timeout) else {
            let code = finish()
            if code == 127 { throw Failure.notInstalled }
            let why = String(decoding: errors.fileHandleForReading.availableData.prefix(400), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure.ssh(why.isEmpty ? tr("ssh 退出（\(code)）", "ssh exited (\(code))") : why)
        }
        guard let h = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], h["mopsy"] != nil else {
            close(); throw Failure.protocolMismatch(String(decoding: line.prefix(80), as: UTF8.self))
        }
        guard (h["protocol"] as? Int) == 1 else { close(); throw Failure.protocolMismatch(h["mopsy"] as? String ?? "?") }
        hello = h
    }

    deinit { close() }

    /// The system's ssh, or `MOPSY_SSH` for one somewhere else.
    public static var sshPath: String {
        if let custom = ProcessInfo.processInfo.environment["MOPSY_SSH"], !custom.isEmpty { return custom }
        #if os(Windows)
        let candidates = [(ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows") + "\\System32\\OpenSSH\\ssh.exe"]
        #else
        let candidates = ["/usr/bin/ssh", "/usr/local/bin/ssh", "/opt/homebrew/bin/ssh"]
        #endif
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? candidates[0]
    }

    public var isAlive: Bool { process.isRunning }

    /// One request; returns (HTTP-like status, body).
    public func call(_ path: String, body: [String: Any]? = nil, timeout: TimeInterval = 60) throws -> (Int, [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        guard process.isRunning else { throw Failure.ssh(tr("连接已断开", "The connection closed")) }
        let id = nextID
        nextID += 1
        var msg: [String: Any] = ["id": id, "path": path]
        if let body { msg["body"] = body }
        let data = try JSONSerialization.data(withJSONObject: msg)
        input.fileHandleForWriting.write(data + Data("\n".utf8))
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            guard let line = readLine(timeout: deadline.timeIntervalSinceNow) else { throw Failure.timedOut }
            guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            if (o["id"] as? Int) == id { return (o["status"] as? Int ?? 0, o["body"] as? [String: Any] ?? [:]) }
        }
    }

    /// The state, waiting for the remote's first collection to finish.
    public func state(timeout: TimeInterval = 60) throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let (status, body) = try call("/api/state", timeout: max(1, deadline.timeIntervalSinceNow))
            guard status == 200 else { throw Failure.ssh((body["error"] as? String) ?? "HTTP \(status)") }
            if body["scanning"] as? Bool != true || Date() >= deadline { return body }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    public func close() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    @discardableResult
    private func finish() -> Int32 {
        try? input.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(3)
        while process.isRunning && Date() < deadline { usleep(50_000) }
        if process.isRunning { process.terminate(); return -1 }
        return process.terminationStatus
    }

    /// The next line from the remote side, or nil on EOF or timeout. Lines are capped at 8 MB.
    private func readLine(timeout: TimeInterval) -> Data? {
        let deadline = Date().addingTimeInterval(max(0, timeout))
        arrived.lock(); defer { arrived.unlock() }
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<nl])
                buffer.removeSubrange(buffer.startIndex...nl)
                return line
            }
            if eof || buffer.count > 8 << 20 { return nil }
            if !arrived.wait(until: deadline) { return nil }
        }
    }
}
