import Foundation

/// Programs started by launchd jobs (LaunchAgents/LaunchDaemons plists, incl. `brew services`).
/// There is no public non-root API mapping a pid to its launchd label, so match on paths instead.
public struct LaunchdPrograms {
    public let paths: Set<String>
    public init(paths: Set<String>) { self.paths = paths }

    private static let cacheLock = NSLock()
    private static var cached: (stamp: [Date], value: LaunchdPrograms)?

    /// Re-reads the plists only when one of the folders changed: parsing them every scan was a noticeable cost.
    public static func load() -> LaunchdPrograms {
        #if os(Windows)
        return LaunchdPrograms(paths: [])
        #else
        let dirs = [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
        let stamp = dirs.map { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date ?? .distantPast }
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let c = cached, c.stamp == stamp { return c.value }
        let value = read(dirs)
        cached = (stamp, value)
        return value
        #endif
    }

    private static func read(_ dirs: [String]) -> LaunchdPrograms {
        var paths = Set<String>()
        for dir in dirs {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where file.hasSuffix(".plist") {
                guard let data = FileManager.default.contents(atPath: dir + "/" + file),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                else { continue }
                var args = (plist["ProgramArguments"] as? [String]) ?? []
                if let program = plist["Program"] as? String { args.insert(program, at: 0) }
                for a in args where a.hasPrefix("/") && !isGenericInterpreter(a) { paths.insert(a) }
            }
        }
        return LaunchdPrograms(paths: paths)
    }

    func manages(_ p: Proc) -> Bool {
        paths.contains(p.path) || p.argv.prefix(3).contains { paths.contains($0) }
    }
}

private func isGenericInterpreter(_ path: String) -> Bool {
    let name = (path as NSString).lastPathComponent
    return ["sh", "bash", "zsh", "env", "node", "python", "python3", "ruby", "perl", "osascript", "open"].contains(name)
        || name.hasPrefix("python3.")
}
