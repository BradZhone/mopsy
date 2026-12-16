import Foundation

/// Installing on Windows, the decisions only: where Mopsy goes and how the user's PATH changes. `mopsy setup` (and
/// double-clicking mopsy.exe) carries them out. Platform-neutral, so it is tested everywhere.
public enum WindowsSetup {
    /// %LOCALAPPDATA%\Programs\Mopsy: per user, no administrator rights, where per-user installers put programs.
    public static func installFolder(localAppData: String) -> String {
        trimmed(localAppData) + "\\Programs\\Mopsy"
    }

    /// The Start menu shortcut, under %APPDATA%.
    public static func shortcut(appData: String) -> String {
        trimmed(appData) + "\\Microsoft\\Windows\\Start Menu\\Programs\\Mopsy.lnk"
    }

    /// The same folder, ignoring case and trailing backslashes.
    public static func sameFolder(_ a: String, _ b: String) -> Bool {
        trimmed(a).lowercased() == trimmed(b).lowercased()
    }

    /// PATH with `folder` appended, or nil if it is already there.
    public static func adding(_ folder: String, to path: [String]) -> [String]? {
        path.contains { sameFolder($0, folder) } ? nil : path.filter { !$0.isEmpty } + [folder]
    }

    /// PATH without `folder`, or nil if it wasn't there.
    public static func removing(_ folder: String, from path: [String]) -> [String]? {
        path.contains { sameFolder($0, folder) } ? path.filter { !sameFolder($0, folder) } : nil
    }

    static func trimmed(_ s: String) -> String {
        var t = s
        while t.hasSuffix("\\") || t.hasSuffix("/") { t.removeLast() }
        return t
    }
}
