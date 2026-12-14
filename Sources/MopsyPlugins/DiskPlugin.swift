import Foundation
import MopsyKit
import MopsyCore

/// Developer caches and build products that can be rebuilt: package-manager caches cleaned with each tool's own
/// command, Xcode and Gradle folders moved to the Trash, and `node_modules` / `target` / `.venv` in projects untouched
/// for a month. Never automatic; nothing is deleted outright. For whole-disk cleanup, Mole is the better tool.
public final class DiskPlugin: ResourcePlugin {
    public static let id = "disk"
    public var manifest: PluginManifest {
        PluginManifest(id: Self.id, name: tr("开发缓存（磁盘）", "Developer caches (disk)"),
                       summary: tr("npm、pnpm、pip、Homebrew、Xcode、Gradle 等可以重建的缓存，以及很久没动的 node_modules", "Rebuildable caches from npm, pnpm, pip, Homebrew, Xcode, Gradle and more, plus long-untouched node_modules"),
                       kinds: [.diskItem], audience: .developer, capabilities: [.readFiles, .runCommands, .trashFiles])
    }
    public static var clean: ActionDescriptor { ActionDescriptor(id: "clean", title: tr("清理", "Clean"), risk: .restartable, automatable: false) }
    public static var trash: ActionDescriptor { ActionDescriptor(id: "trash", title: tr("移到废纸篓", "Move to Trash"), risk: .restartable, automatable: false) }

    /// One thing that can be cleaned: a cache with its tool's clean command, or a folder that goes to the Trash.
    public struct Target: Equatable {
        public let id: String
        public let title: String
        public let path: String
        /// The tool's own clean command, or nil to move `path` to the Trash.
        public let command: [String]?
        public var bytes: UInt64 = 0
    }

    public typealias Sizer = (_ path: String) -> UInt64?
    public typealias Trasher = (_ url: URL) throws -> Void
    private let home: String
    private let sizer: Sizer
    private let trasher: Trasher
    private let projectRoots: [String]
    private let lock = NSLock()
    private var cached: (Date, [Target])?
    /// Folders under these may be moved to the Trash; anything else is refused, whatever a resource says.
    private var trashRoots: [String] { [home + "/Library/Developer", home + "/.gradle/caches"] + projectRoots }

    /// `trasher`: moves a folder to the Trash; tests pass one that doesn't touch the user's Trash.
    public init(home: String = NSHomeDirectory(), projectRoots: [String]? = nil, sizer: @escaping Sizer = DiskPlugin.du,
                trasher: @escaping Trasher = DiskPlugin.moveToTrash) {
        self.home = home
        self.sizer = sizer
        self.trasher = trasher
        self.projectRoots = projectRoots ?? ["Projects", "Code", "code", "Developer", "src", "dev", "work", "repos", "GitHub"]
            .map { home + "/" + $0 }.filter { FileManager.default.fileExists(atPath: $0) }
    }

    /// `du -sk`: fast, and counts what is actually allocated. Ten seconds at most per folder.
    public static let du: Sizer = { path in
        #if os(Windows)
        return walkSize(path, deadline: Date().addingTimeInterval(10))
        #else
        guard let r = runCommand("/usr/bin/du", ["-sk", "-x", path], timeout: 10), r.status == 0,
              let kb = r.out.split(whereSeparator: { $0 == "\t" || $0 == " " }).first.flatMap({ UInt64($0) }) else { return nil }
        return kb * 1024
        #endif
    }

    #if os(Windows)
    /// Windows has no du: add up the file sizes, giving up (nil) at the deadline rather than stalling a scan.
    static func walkSize(_ path: String, deadline: Date) -> UInt64? {
        guard let files = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey]) else { return nil }
        var total: UInt64 = 0, n = 0
        for case let url as URL in files {
            total += UInt64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            n += 1
            if n % 512 == 0 && Date() > deadline { return nil }
        }
        return total
    }
    #endif

    /// The Finder's Trash on macOS; the freedesktop.org Trash (~/.local/share/Trash) on Linux.
    public static let moveToTrash: Trasher = { url in
        #if os(macOS)
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        #elseif os(Windows)
        // Not offered on Windows yet (no Recycle Bin support); collect lists only caches with a clean command.
        throw CocoaError(.featureUnsupported)
        #else
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let trash = (ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? home + "/.local/share") + "/Trash"
        try FileManager.default.createDirectory(atPath: trash + "/files", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: trash + "/info", withIntermediateDirectories: true)
        var name = url.lastPathComponent, n = 1
        while FileManager.default.fileExists(atPath: trash + "/files/" + name) { n += 1; name = url.lastPathComponent + ".\(n)" }
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(19)
        try "[Trash Info]\nPath=\(url.path)\nDeletionDate=\(stamp)\n".write(toFile: trash + "/info/" + name + ".trashinfo", atomically: true, encoding: .utf8)
        try FileManager.default.moveItem(atPath: url.path, toPath: trash + "/files/" + name)
        #endif
    }

    public func capability(for action: String) -> Capability? {
        switch action {
        case Self.clean.id: return .runCommands
        case Self.trash.id: return .trashFiles
        default: return nil
        }
    }

    /// The caches Mopsy knows, where each tool keeps it on macOS, and the tool's own clean command.
    func knownTargets() -> [Target] {
        #if os(Windows)
        // Where each tool keeps its cache on Windows. Only tools with their own clean command: nothing goes to the
        // Recycle Bin yet.
        let local = ProcessInfo.processInfo.environment["LOCALAPPDATA"] ?? home + "/AppData/Local"
        let t: [Target] = [
            Target(id: "npm", title: tr("npm 缓存", "npm cache"), path: local + "/npm-cache/_cacache", command: ["npm", "cache", "clean", "--force"]),
            Target(id: "pnpm", title: tr("pnpm 存储（未被项目引用的部分）", "pnpm store (unreferenced packages)"), path: local + "/pnpm/store", command: ["pnpm", "store", "prune"]),
            Target(id: "yarn", title: tr("Yarn 缓存", "Yarn cache"), path: local + "/Yarn/Cache", command: ["yarn", "cache", "clean"]),
            Target(id: "bun", title: tr("Bun 缓存", "Bun cache"), path: home + "/.bun/install/cache", command: ["bun", "pm", "cache", "rm"]),
            Target(id: "pip", title: tr("pip 缓存", "pip cache"), path: local + "/pip/Cache", command: ["python", "-m", "pip", "cache", "purge"]),
            Target(id: "uv", title: tr("uv 缓存", "uv cache"), path: local + "/uv/cache", command: ["uv", "cache", "clean"]),
            Target(id: "go", title: tr("Go 构建缓存", "Go build cache"), path: local + "/go-build", command: ["go", "clean", "-cache"]),
            Target(id: "nuget", title: tr("NuGet 包缓存", "NuGet package cache"), path: home + "/.nuget/packages", command: ["dotnet", "nuget", "locals", "all", "--clear"]),
        ]
        return t.filter { FileManager.default.fileExists(atPath: $0.path) }
        #else
        let lib = home + "/Library"
        var t: [Target] = [
            Target(id: "npm", title: tr("npm 缓存", "npm cache"), path: home + "/.npm/_cacache", command: ["npm", "cache", "clean", "--force"]),
            Target(id: "pnpm", title: tr("pnpm 存储（未被项目引用的部分）", "pnpm store (unreferenced packages)"), path: lib + "/pnpm/store", command: ["pnpm", "store", "prune"]),
            Target(id: "yarn", title: tr("Yarn 缓存", "Yarn cache"), path: lib + "/Caches/Yarn", command: ["yarn", "cache", "clean"]),
            Target(id: "bun", title: tr("Bun 缓存", "Bun cache"), path: home + "/.bun/install/cache", command: ["bun", "pm", "cache", "rm"]),
            Target(id: "pip", title: tr("pip 缓存", "pip cache"), path: lib + "/Caches/pip", command: ["python3", "-m", "pip", "cache", "purge"]),
            Target(id: "uv", title: tr("uv 缓存", "uv cache"), path: home + "/.cache/uv", command: ["uv", "cache", "clean"]),
            Target(id: "homebrew", title: tr("Homebrew 下载缓存和旧版本", "Homebrew downloads and old versions"), path: lib + "/Caches/Homebrew", command: ["brew", "cleanup", "--prune=all"]),
            Target(id: "go", title: tr("Go 构建缓存", "Go build cache"), path: lib + "/Caches/go-build", command: ["go", "clean", "-cache"]),
            Target(id: "swiftpm", title: tr("SwiftPM 缓存", "SwiftPM cache"), path: lib + "/Caches/org.swift.swiftpm", command: ["swift", "package", "purge-cache"]),
            Target(id: "cocoapods", title: tr("CocoaPods 缓存", "CocoaPods cache"), path: lib + "/Caches/CocoaPods", command: ["pod", "cache", "clean", "--all"]),
            Target(id: "deriveddata", title: tr("Xcode DerivedData", "Xcode DerivedData"), path: lib + "/Developer/Xcode/DerivedData", command: nil),
            Target(id: "devicesupport", title: tr("Xcode 设备支持文件", "Xcode device support files"), path: lib + "/Developer/Xcode/iOS DeviceSupport", command: nil),
            Target(id: "simcaches", title: tr("模拟器缓存", "Simulator caches"), path: lib + "/Developer/CoreSimulator/Caches", command: nil),
            Target(id: "gradle", title: tr("Gradle 缓存", "Gradle caches"), path: home + "/.gradle/caches", command: nil),
        ]
        t = t.filter { FileManager.default.fileExists(atPath: $0.path) }
        return t + staleProjectFolders()
        #endif
    }

    /// Build output and dependencies in projects nobody has touched for 30 days, two levels below each project root.
    func staleProjectFolders(now: Date = Date()) -> [Target] {
        let names: [String: String] = ["node_modules": "node_modules", "target": "Rust target", ".build": "Swift .build", ".venv": "Python .venv"]
        let fm = FileManager.default
        var out: [Target] = []
        for root in projectRoots {
            let level1 = (try? fm.contentsOfDirectory(atPath: root)) ?? []
            for a in level1 where !a.hasPrefix(".") {
                for project in [root + "/" + a] + ((try? fm.contentsOfDirectory(atPath: root + "/" + a)) ?? []).filter { !$0.hasPrefix(".") }.map({ root + "/" + a + "/" + $0 }) {
                    for (dir, label) in names {
                        let path = project + "/" + dir
                        var isDir: ObjCBool = false
                        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
                              (try? fm.destinationOfSymbolicLink(atPath: path)) == nil else { continue }
                        // The project's own files, not the dependency folder, say when it was last worked on.
                        let touched = ((try? fm.contentsOfDirectory(atPath: project)) ?? []).filter { $0 != dir }
                            .compactMap { (try? fm.attributesOfItem(atPath: project + "/" + $0))?[.modificationDate] as? Date }.max()
                        guard let touched, now.timeIntervalSince(touched) > 30 * 86400 else { continue }
                        out.append(Target(id: "stale:" + path, title: "\(label) · \((project as NSString).lastPathComponent)", path: path, command: nil))
                    }
                }
            }
        }
        return out
    }

    public func collect(_ ctx: CollectContext) throws -> [Resource] {
        lock.lock()
        // Sizing large folders takes seconds; a listing ten minutes old is fine for disk.
        var targets: [Target]
        if let (at, t) = cached, ctx.now.timeIntervalSince(at) < 600 { targets = t } else {
            targets = knownTargets()
            for i in targets.indices { targets[i].bytes = sizer(targets[i].path) ?? 0 }
            targets = targets.filter { $0.bytes >= 50 << 20 }.sorted { $0.bytes > $1.bytes }
            cached = (ctx.now, targets)
        }
        lock.unlock()
        return targets.map { t in
            let action = t.command == nil ? Self.trash : Self.clean
            return Resource(plugin: Self.id, localID: t.id, kind: .diskItem, title: t.title,
                            subtitle: t.path.replacingOccurrences(of: home, with: "~"), state: .idle,
                            cost: Cost(memory: 0, disk: t.bytes), actions: [action],
                            details: ["path": t.path, "command": t.command?.joined(separator: " ") ?? ""])
        }
    }

    public func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        lock.lock()
        let target = (cached?.1 ?? []).first { $0.id == r.localID }
        lock.unlock()
        // Work only from what this plugin found itself, never from what a resource claims.
        guard let t = target else { return ActionOutcome(.refused, tr("找不到这一项，请重新扫描", "Not found; scan again")) }
        defer { lock.lock(); cached = nil; lock.unlock() }
        switch action {
        case Self.clean.id:
            guard let cmd = t.command, let tool = which(cmd[0]) else {
                return ActionOutcome(.failed, tr("没找到 \(t.command?.first ?? "") 命令", "Can’t find the \(t.command?.first ?? "") command"))
            }
            guard let res = runCommand(tool, Array(cmd.dropFirst()), timeout: 300) else {
                return ActionOutcome(.failed, tr("\(cmd[0]) 没有在 5 分钟内完成", "\(cmd[0]) didn’t finish within 5 minutes"))
            }
            let after = sizer(t.path) ?? 0
            let freed = t.bytes > after ? t.bytes - after : 0
            return res.status == 0 ? ActionOutcome(.done, tr("已清理 \(t.title)，腾出 \(formatBytes(freed))", "Cleaned \(t.title), freed \(formatBytes(freed))"), freedBytes: freed)
                                   : ActionOutcome(.failed, tr("\(cmd.joined(separator: " ")) 返回 \(res.status)", "\(cmd.joined(separator: " ")) failed with \(res.status)"))
        case Self.trash.id:
            let url = URL(fileURLWithPath: t.path).standardizedFileURL
            let resolved = url.resolvingSymlinksInPath().path
            guard t.command == nil, resolved == url.path, trashRoots.contains(where: { url.path.hasPrefix($0 + "/") }) else {
                return ActionOutcome(.refused, tr("这个位置不在允许清理的范围内", "That location isn’t one Mopsy may clean"))
            }
            do {
                try trasher(url)
                return ActionOutcome(.done, tr("已把 \(t.title) 移到废纸篓（\(formatBytes(t.bytes))），清空废纸篓后才会真正腾出空间", "Moved \(t.title) to the Trash (\(formatBytes(t.bytes))); empty the Trash to get the space back"), freedBytes: t.bytes)
            } catch {
                return ActionOutcome(.failed, error.localizedDescription)
            }
        default:
            return ActionOutcome(.refused, tr("不支持这个操作", "Not supported"))
        }
    }
}
