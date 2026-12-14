import Foundation
import MopsyCore
import MopsyDBus

/// The tray icon as an `org.kde.StatusNotifierItem`: the protocol of KDE Plasma, GNOME's AppIndicator extension,
/// XFCE, Cinnamon, Budgie, LXQt and waybar. The host draws the pixmaps and the dbusmenu at `menu`.
public final class StatusNotifierItem {
    public static let path = "/StatusNotifierItem"
    public static let interfaceName = "org.kde.StatusNotifierItem"

    /// What the host shows, from the panel's state.
    public struct Look: Equatable {
        public var needsAttention: Bool
        public var level: PressureLevel
        public var tooltip: String

        public init(needsAttention: Bool, level: PressureLevel, tooltip: String) {
            self.needsAttention = needsAttention; self.level = level; self.tooltip = tooltip
        }
    }

    private let lock = NSLock()
    private var look = Look(needsAttention: false, level: .normal, tooltip: "")
    private var pixmaps: [PressureLevel: DBusValue] = [:]

    var emit: (String, [DBusValue]) -> Void = { _, _ in }
    /// A left or middle click on the icon (most hosts show the menu instead, as `ItemIsMenu` asks).
    var onActivate: () -> Void = {}

    public init() {}

    public func update(_ new: Look) {
        lock.lock()
        let old = look
        look = new
        lock.unlock()
        if new.level != old.level { emit("NewIcon", []); emit("NewAttentionIcon", []) }
        if new.needsAttention != old.needsAttention { emit("NewStatus", [.string(Self.status(new))]) }
        if new.tooltip != old.tooltip { emit("NewToolTip", []) }
    }

    static func status(_ l: Look) -> String { l.needsAttention ? "NeedsAttention" : "Active" }

    static let pixmapType = DBusType.array(.structure([.int32, .int32, .array(.byte)]))

    /// `a(iiay)`, drawn once per pressure level.
    func pixmap(_ level: PressureLevel) -> DBusValue {
        lock.lock(); defer { lock.unlock() }
        if let p = pixmaps[level] { return p }
        let p = DBusValue.array(.structure([.int32, .int32, .array(.byte)]), TrayIcon.pixmaps(level: level).map {
            .structure([.int32(Int32($0.size)), .int32(Int32($0.size)), .bytes($0.argb)])
        })
        pixmaps[level] = p
        return p
    }

    private var current: Look { lock.lock(); defer { lock.unlock() }; return look }

    public var interface: DBusInterface {
        let toolTipType = DBusType.structure([.string, Self.pixmapType, .string, .string])
        let noPixmap = DBusValue.array(.structure([.int32, .int32, .array(.byte)]), [])
        let xy: [(String, DBusType)] = [("x", .int32), ("y", .int32)]
        return DBusInterface(Self.interfaceName, methods: [
            DBusMethod("Activate", in: xy) { [self] _ in onActivate(); return [] },
            DBusMethod("SecondaryActivate", in: xy) { [self] _ in onActivate(); return [] },
            // The menu is the dbusmenu at `Menu`; there's no separate context menu or scroll action.
            DBusMethod("ContextMenu", in: xy) { _ in [] },
            DBusMethod("Scroll", in: [("delta", .int32), ("orientation", .string)]) { _ in [] },
        ], properties: [
            DBusProperty("Category", .string) { .string("SystemServices") },
            DBusProperty("Id", .string) { .string("mopsy") },
            DBusProperty("Title", .string) { .string("Mopsy") },
            DBusProperty("Status", .string) { [self] in .string(Self.status(current)) },
            DBusProperty("WindowId", .int32) { .int32(0) },
            DBusProperty("IconThemePath", .string) { .string("") },
            DBusProperty("IconName", .string) { .string("") },
            DBusProperty("IconPixmap", Self.pixmapType) { [self] in pixmap(current.level) },
            DBusProperty("OverlayIconName", .string) { .string("") },
            DBusProperty("OverlayIconPixmap", Self.pixmapType) { noPixmap },
            DBusProperty("AttentionIconName", .string) { .string("") },
            DBusProperty("AttentionIconPixmap", Self.pixmapType) { [self] in pixmap(current.level) },
            DBusProperty("AttentionMovieName", .string) { .string("") },
            DBusProperty("ToolTip", toolTipType) { [self] in .structure([.string(""), noPixmap, .string("Mopsy"), .string(current.tooltip)]) },
            DBusProperty("ItemIsMenu", .bool) { .bool(true) },
            DBusProperty("Menu", .objectPath) { .objectPath(DBusMenu.path) },
        ], signals: [
            DBusSignal("NewTitle"), DBusSignal("NewIcon"), DBusSignal("NewAttentionIcon"), DBusSignal("NewOverlayIcon"),
            DBusSignal("NewToolTip"), DBusSignal("NewStatus", [("status", .string)]),
        ])
    }
}
