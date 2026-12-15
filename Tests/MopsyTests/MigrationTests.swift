import Foundation
import Testing
@testable import MopsyCore

@Suite struct MigrationTests {
    @Test func movesTheOldFoldersOnceAndNeverOverwrites() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-migrate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let old = home.appendingPathComponent("Library/Application Support/ProcSweep")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: old.appendingPathComponent("settings.json"))
        #expect(Paths.migrateFromProcSweep(home: home).count == 1)
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Application Support/Mopsy/settings.json").path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
        // A second old copy appearing later is left alone: the new folder is never replaced.
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        #expect(Paths.migrateFromProcSweep(home: home).isEmpty)
        #expect(FileManager.default.fileExists(atPath: old.path))
    }
}

@Suite struct VersionTests {
    /// The CLI's compiled-in version (used on Linux) must match the VERSION file releases are tagged from.
    @Test func builtVersionMatchesTheVersionFile() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        for path in ["Sources/mopsy/BuildInfo.swift", "desktop/Sources/mopsy-desktop/Version.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            #expect(source.contains("\"\(file)\""), "\(path) should say \(file)")
        }
    }
}
