import Foundation

/// Launch at login through a LaunchAgent that runs `open -a`. SMAppService needs a stable code signature to be
/// reliable, and this build is ad-hoc signed; a plain LaunchAgent works regardless and shows up in
/// System Settings → General → Login Items like any other.
enum LoginItem {
    static let label = "io.github.bradzhone.mopsy"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    /// The login item ProcSweep (Mopsy's old name) installed: replaced by one that opens this app.
    static func migrateFromProcSweep() {
        let old = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/io.github.bradzhone.procsweep.plist")
        guard FileManager.default.fileExists(atPath: old.path) else { return }
        if (try? setEnabled(true)) != nil { try? FileManager.default.removeItem(at: old) }
    }

    static func setEnabled(_ on: Bool) throws {
        if !on {
            if isEnabled { try FileManager.default.removeItem(at: plistURL) }
            return
        }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/usr/bin/open", "-g", "-a", Bundle.main.bundlePath],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: plistURL, options: .atomic)
    }
}
