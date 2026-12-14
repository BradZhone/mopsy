import Foundation
import Testing
@testable import MopsyKit
@testable import MopsyCore
@testable import MopsyPlugins

/// The macOS and Linux cache layout (Library, Xcode, the Trash); Windows lists only caches with a clean command.
@Suite(.enabled(if: TestHost.hasPOSIXShell)) struct DiskTests {
    /// A throwaway home with an npm cache, Xcode DerivedData and two projects, one untouched for 60 days.
    private func home() throws -> String {
        let h = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-disk-\(UUID().uuidString)").path
        let fm = FileManager.default
        for d in ["/.npm/_cacache", "/Library/Developer/Xcode/DerivedData/App-abc", "/Projects/old/node_modules/x", "/Projects/new/node_modules/x"] {
            try fm.createDirectory(atPath: h + d, withIntermediateDirectories: true)
        }
        for f in ["/Projects/old/package.json", "/Projects/new/package.json"] { try Data("{}".utf8).write(to: URL(fileURLWithPath: h + f)) }
        let old = Date().addingTimeInterval(-60 * 86400)
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: h + "/Projects/old/package.json")
        return h
    }

    private func plugin(_ h: String) -> DiskPlugin {
        DiskPlugin(home: h, projectRoots: [h + "/Projects"], sizer: { _ in 200 << 20 },
                   trasher: { try FileManager.default.removeItem(at: $0) })
    }

    private func ctx() -> CollectContext { CollectContext(settings: Settings(), table: ProcTable(procs: []), before: nil) }

    @Test func findsCachesAndOnlyStaleProjectFolders() throws {
        let h = try home()
        defer { try? FileManager.default.removeItem(atPath: h) }
        let found = try plugin(h).collect(ctx())
        let ids = Set(found.map(\.localID))
        #expect(ids.contains("npm") && ids.contains("deriveddata"))
        #expect(ids.contains("stale:" + h + "/Projects/old/node_modules"))
        #expect(!ids.contains("stale:" + h + "/Projects/new/node_modules"))
        #expect(found.first { $0.localID == "npm" }?.action("clean") != nil)
        #expect(found.first { $0.localID == "deriveddata" }?.action("trash") != nil)
        #expect(found.allSatisfy { $0.actions.allSatisfy { !$0.automatable } })
    }

    @Test func movesOnlyItsOwnFindingsToTheTrash() throws {
        let h = try home()
        defer { try? FileManager.default.removeItem(atPath: h) }
        let p = plugin(h)
        let found = try p.collect(ctx())
        // A resource pointing somewhere else is refused: the plugin acts on what it found, not on what it is told.
        let forged = Resource(plugin: DiskPlugin.id, localID: "stale:/etc", kind: .diskItem, title: "x", actions: [DiskPlugin.trash],
                              details: ["path": "/etc"])
        #expect(p.perform("trash", on: forged, ActionContext(origin: .user, journal: nil)).status == .refused)
        let stale = try #require(found.first { $0.localID.hasPrefix("stale:") })
        let o = p.perform("trash", on: stale, ActionContext(origin: .user, journal: nil))
        #expect(o.status == .done)
        #expect(!FileManager.default.fileExists(atPath: h + "/Projects/old/node_modules"))
    }

    @Test func smallCachesAreNotWorthListing() throws {
        let h = try home()
        defer { try? FileManager.default.removeItem(atPath: h) }
        let tiny = DiskPlugin(home: h, projectRoots: [], sizer: { _ in 1 << 20 })
        #expect(try tiny.collect(ctx()).isEmpty)
    }
}
