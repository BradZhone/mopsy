#if !os(Windows)
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import Foundation
import MopsyCore

/// `mopsy-desktop`, the panel as a native window on Linux (built from `desktop/`, shipped as its own package because
/// it links GTK 4). `mopsy tray` opens it on a left click and closes it on the next one; the window closes itself
/// when it loses focus, so nothing of it stays in memory between clicks.
///
/// Everything here is UI-free, shared by `mopsy tray`, `mopsy-desktop` and the tests: finding the binary, the lock
/// that says which window is open, the command line, and where the window goes.
public enum DesktopPanel {
    public static let executableName = "mopsy-desktop"

    // MARK: Finding it

    /// `mopsy-desktop` next to the running binary (a tarball or `~/.local/bin` install), else on PATH (the .deb puts
    /// it in /usr/bin). `MOPSY_DESKTOP=off` keeps the tray on its menu and the web panel; a path picks that binary.
    public static func executable(environment: [String: String] = ProcessInfo.processInfo.environment,
                                  besides selfPath: String? = Bundle.main.executableURL?.resolvingSymlinksInPath().path,
                                  isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        if let choice = environment["MOPSY_DESKTOP"], !choice.isEmpty {
            if ["off", "0", "no", "false"].contains(choice.lowercased()) { return nil }
            return isExecutable(choice) ? choice : nil
        }
        var dirs: [String] = []
        if let selfPath { dirs.append((selfPath as NSString).deletingLastPathComponent) }
        dirs += (environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin").split(separator: ":").map(String.init)
        return dirs.lazy.map { ($0 as NSString).appendingPathComponent(executableName) }.first(where: isExecutable)
    }

    // MARK: The command line

    public struct Point: Equatable {
        public var x: Int, y: Int
        public init(x: Int, y: Int) { self.x = x; self.y = y }
    }

    /// `mopsy-desktop [--popup] [--at X,Y] [--demo] [--self-test DIR]`, `--version`, `--help`.
    public struct Options: Equatable {
        /// A popup by the tray icon: no title bar, above other windows, out of the taskbar, closed when it loses focus
        /// or on Esc. Without it: an ordinary window.
        public var popup = false
        /// Where the tray icon was clicked, in screen pixels (X11 only; Wayland decides placement itself).
        public var at: Point?
        /// Made-up machine and servers; nothing real is acted on.
        public var demo = false
        /// For CI: scripted steps, waiting for `DIR/ack-<step>` after each one.
        public var selfTest: String?
        public var version = false
        public var help = false

        public init(popup: Bool = false, at: Point? = nil, demo: Bool = false, selfTest: String? = nil) {
            self.popup = popup; self.at = at; self.demo = demo; self.selfTest = selfTest
        }

        public struct BadArgument: Error, CustomStringConvertible {
            public let description: String
        }

        public static func parse(_ args: [String]) throws -> Options {
            var o = Options(), i = 0
            func value(_ flag: String) throws -> String {
                i += 1
                guard i < args.count else { throw BadArgument(description: tr("\(flag) 后面要跟一个值", "\(flag) needs a value")) }
                return args[i]
            }
            while i < args.count {
                switch args[i] {
                case "--popup": o.popup = true
                case "--demo": o.demo = true
                case "--version": o.version = true
                case "-h", "--help": o.help = true
                case "--self-test": o.selfTest = try value("--self-test")
                case "--at":
                    let v = try value("--at")
                    guard let p = point(v) else { throw BadArgument(description: tr("--at 要写成 X,Y（整数），而不是「\(v)」", "--at takes X,Y (integers), not “\(v)”")) }
                    o.at = p
                default: throw BadArgument(description: tr("不认识的参数：\(args[i])", "Unknown argument: \(args[i])"))
                }
                i += 1
            }
            return o
        }

        static func point(_ s: String) -> Point? {
            let parts = s.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 2, let x = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                  let y = Int(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            return Point(x: x, y: y)
        }

        /// The command line that parses back to these options.
        public var arguments: [String] {
            var a: [String] = []
            if popup { a.append("--popup") }
            if let at { a += ["--at", "\(at.x),\(at.y)"] }
            if demo { a.append("--demo") }
            if let selfTest { a += ["--self-test", selfTest] }
            return a
        }

        public static var usage: String {
            tr("""
            用法：mopsy-desktop [--popup] [--at X,Y] [--demo]
              Mopsy 面板的原生窗口。通常由 mopsy tray 在你点托盘图标时打开。
              --popup     托盘弹出窗：没有标题栏，失去焦点或按 Esc 就关闭
              --at X,Y    点击的位置（屏幕像素，仅 X11；Wayland 由桌面决定窗口位置）
              --demo      演示数据，不会对这台电脑做任何事
            """, """
            Usage: mopsy-desktop [--popup] [--at X,Y] [--demo]
              Mopsy's panel as a native window. mopsy tray normally opens it when you click the tray icon.
              --popup     the tray popup: no title bar, closes when it loses focus or on Esc
              --at X,Y    where the click was, in screen pixels (X11 only; on Wayland the desktop places windows)
              --demo      made-up data; nothing on this computer is acted on
            """)
        }
    }

    /// The tray's click position as worth passing on: hosts that don't know it (most on Wayland) send 0, 0.
    public static func anchor(x: Int32, y: Int32) -> Point? {
        x == 0 && y == 0 ? nil : Point(x: Int(x), y: Int(y))
    }

    // MARK: Placement

    public struct Rect: Equatable {
        public var x: Int, y: Int, width: Int, height: Int
        public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; self.width = width; self.height = height }
        public func contains(_ p: Point) -> Bool { p.x >= x && p.x < x + width && p.y >= y && p.y < y + height }
    }

    /// Where a popup of `size` goes for a click at `anchor` on a screen `screen` (both in the same pixels): centred
    /// on the click, below it when the click is in the screen's top half (a top bar, as GNOME and Ubuntu have) and
    /// above it otherwise (a bottom panel, as KDE has), and always `margin` inside the screen.
    public static func place(anchor: Point, width: Int, height: Int, screen: Rect, gap: Int = 6, margin: Int = 8) -> Point {
        func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { hi < lo ? lo : max(lo, min(v, hi)) }
        let x = clamp(anchor.x - width / 2, screen.x + margin, screen.x + screen.width - width - margin)
        let below = anchor.y < screen.y + screen.height / 2
        let y = below ? anchor.y + gap : anchor.y - height - gap
        return Point(x: x, y: clamp(y, screen.y + margin, screen.y + screen.height - height - margin))
    }

    /// The screen a point is on, else the first one.
    public static func screen(containing p: Point, in screens: [Rect]) -> Rect? {
        screens.first { $0.contains(p) } ?? screens.first
    }

    // MARK: Which window is open

    /// The open panel window, in the support folder, owner-only: its pid and start time (so a recycled pid is never
    /// signalled), and when it closed itself.
    public struct Lock: Codable, Equatable {
        public var pid: Int32
        public var start: Date
        /// Set by the window as it closes because it lost focus: a click on the tray icon takes the focus first,
        /// and that same click must then not open it again.
        public var closedAt: Date?

        public init(pid: Int32, start: Date, closedAt: Date? = nil) { self.pid = pid; self.start = start; self.closedAt = closedAt }

        public static var file: URL { Paths.supportDir.appendingPathComponent("desktop-panel.json") }

        public var identity: ProcIdentity { ProcIdentity(pid: pid_t(pid), startTime: start) }

        public static func load(_ url: URL = file) -> Lock? {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .secondsSince1970
            return (try? Data(contentsOf: url)).flatMap { try? dec.decode(Lock.self, from: $0) }
        }

        public func save(_ url: URL = file) {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .secondsSince1970
            guard let data = try? enc.encode(self) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Write beside it and rename, so a reader never sees half a file.
            let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(getpid())")
            guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
            if rename(tmp.path, url.path) != 0 { try? FileManager.default.removeItem(at: tmp) }
        }

        /// This process, as the open window.
        public static func current() -> Lock {
            Lock(pid: Int32(getpid()), start: startTime(of: getpid()) ?? Date())
        }
    }

    /// What a click on the tray icon does.
    public enum Click: Equatable {
        case open
        case close(pid: Int32)
        /// The window closed itself a moment ago because this click took its focus: leave it closed.
        case ignore
    }

    public static func decide(_ lock: Lock?, alive: Bool, now: Date = Date(), debounce: TimeInterval = 0.5) -> Click {
        guard let lock else { return .open }
        if alive && lock.closedAt == nil { return .close(pid: lock.pid) }
        if let closed = lock.closedAt, now.timeIntervalSince(closed) < debounce, now >= closed { return .ignore }
        return .open
    }

    /// A click on the tray icon: closes the open window, or opens one with `launch`, which returns the new process's
    /// pid. The lock is written for the new window at once, so a quick second click finds it even before the window
    /// has started up.
    @discardableResult
    public static func toggle(lockFile: URL = Lock.file, isAlive: (ProcIdentity) -> Bool = { MopsyCore.isAlive($0) },
                              launch: () -> Int32?) -> Click {
        let lock = Lock.load(lockFile)
        let click = decide(lock, alive: lock.map { isAlive($0.identity) } ?? false)
        switch click {
        case .close(let pid):
            // Only the process the lock names, checked again just before the signal.
            if let lock, isAlive(lock.identity) { kill(pid_t(pid), SIGTERM) }
        case .open:
            if let pid = launch(), let start = startTime(of: pid_t(pid)) { Lock(pid: pid, start: start).save(lockFile) }
        case .ignore:
            break
        }
        return click
    }

    /// For the window as it starts: true if it should stay. False when another window is already open (it was
    /// started by hand, say): that one is closed instead, as a click on the tray icon would.
    public static func claim(lockFile: URL = Lock.file, isAlive: (ProcIdentity) -> Bool = { MopsyCore.isAlive($0) }) -> Bool {
        let me = Lock.current()
        if let other = Lock.load(lockFile), other.pid != me.pid, other.closedAt == nil, isAlive(other.identity) {
            kill(pid_t(other.pid), SIGTERM)
            return false
        }
        me.save(lockFile)
        return true
    }

    /// For the window as it closes: when, unless another window has taken the lock since.
    public static func release(lockFile: URL = Lock.file, now: Date = Date()) {
        guard var lock = Lock.load(lockFile), lock.pid == Int32(getpid()) else { return }
        lock.closedAt = now
        lock.save(lockFile)
    }
}
#endif
