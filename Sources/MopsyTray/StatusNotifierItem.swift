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
        /// Memory used, in whole percent, as drawn in the icon (see `TrayIcon.percent`).
        public var percent: Int
        public var level: PressureLevel
        public var tooltip: String

        public init(needsAttention: Bool, percent: Int, level: PressureLevel, tooltip: String) {
            self.needsAttention = needsAttention; self.percent = percent; self.level = level; self.tooltip = tooltip
        }

        /// Text beside the icon on hosts that show one (GNOME's AppIndicator extension).
        public var label: String { "\(percent)%" }
    }

    private let lock = NSLock()
    private var look = Look(needsAttention: false, percent: 0, level: .normal, tooltip: "")
    private var pixmap: (key: [Int], value: DBusValue)?

    var emit: (String, [DBusValue]) -> Void = { _, _ in }
    /// A left click on the icon, when `itemIsMenu` is false; otherwise hosts show the menu and never send it. With
    /// where it was, in screen pixels: X11 hosts send the pointer's position, most Wayland hosts send 0, 0.
    var onActivate: (_ x: Int32, _ y: Int32) -> Void = { _, _ in }
    /// True: a click opens the menu. False: a left click calls `onActivate` and the menu is on the right button.
    var itemIsMenu = true

    public init() {}

    /// Signals only what changed, so the host redraws the icon only when its number or colour does.
    public func update(_ new: Look) {
        lock.lock()
        let old = look
        look = new
        lock.unlock()
        if new.level != old.level || new.percent != old.percent { emit("NewIcon", []); emit("NewAttentionIcon", []) }
        if new.label != old.label { emit("XAyatanaNewLabel", [.string(new.label), .string("100%")]) }
        if new.needsAttention != old.needsAttention { emit("NewStatus", [.string(Self.status(new))]) }
        if new.tooltip != old.tooltip { emit("NewToolTip", []) }
    }

    static func status(_ l: Look) -> String { l.needsAttention ? "NeedsAttention" : "Active" }

    static let pixmapType = DBusType.array(.structure([.int32, .int32, .array(.byte)]))

    /// `a(iiay)` for the current look, drawn again only when the number or colour changed.
    func currentPixmap() -> DBusValue {
        lock.lock(); defer { lock.unlock() }
        let key = [look.percent, look.level.rawValue]
        if let p = pixmap, p.key == key { return p.value }
        let p = DBusValue.array(.structure([.int32, .int32, .array(.byte)]), TrayIcon.pixmaps(percent: look.percent, level: look.level).map {
            .structure([.int32(Int32($0.size)), .int32(Int32($0.size)), .bytes($0.argb)])
        })
        pixmap = (key, p)
        return p
    }

    static func int32(_ body: [DBusValue], _ i: Int) -> Int32 {
        guard i < body.count, let v = body[i].int, let n = Int32(exactly: v) else { return 0 }
        return n
    }

    private var current: Look { lock.lock(); defer { lock.unlock() }; return look }

    public var interface: DBusInterface {
        let toolTipType = DBusType.structure([.string, Self.pixmapType, .string, .string])
        let noPixmap = DBusValue.array(.structure([.int32, .int32, .array(.byte)]), [])
        let xy: [(String, DBusType)] = [("x", .int32), ("y", .int32)]
        return DBusInterface(Self.interfaceName, methods: [
            DBusMethod("Activate", in: xy) { [self] m in onActivate(Self.int32(m.body, 0), Self.int32(m.body, 1)); return [] },
            DBusMethod("SecondaryActivate", in: xy) { [self] m in onActivate(Self.int32(m.body, 0), Self.int32(m.body, 1)); return [] },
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
            DBusProperty("IconPixmap", Self.pixmapType) { [self] in currentPixmap() },
            DBusProperty("OverlayIconName", .string) { .string("") },
            DBusProperty("OverlayIconPixmap", Self.pixmapType) { noPixmap },
            DBusProperty("AttentionIconName", .string) { .string("") },
            DBusProperty("AttentionIconPixmap", Self.pixmapType) { [self] in currentPixmap() },
            DBusProperty("AttentionMovieName", .string) { .string("") },
            DBusProperty("ToolTip", toolTipType) { [self] in .structure([.string(""), noPixmap, .string("Mopsy"), .string(current.tooltip)]) },
            DBusProperty("ItemIsMenu", .bool) { [self] in .bool(itemIsMenu) },
            DBusProperty("Menu", .objectPath) { .objectPath(DBusMenu.path) },
            // Ayatana's text label; the guide is the widest text, so the host can reserve a steady width.
            DBusProperty("XAyatanaLabel", .string) { [self] in .string(current.label) },
            DBusProperty("XAyatanaLabelGuide", .string) { .string("100%") },
        ], signals: [
            DBusSignal("NewTitle"), DBusSignal("NewIcon"), DBusSignal("NewAttentionIcon"), DBusSignal("NewOverlayIcon"),
            DBusSignal("NewToolTip"), DBusSignal("NewStatus", [("status", .string)]),
            DBusSignal("XAyatanaNewLabel", [("label", .string), ("guide", .string)]),
        ])
    }
}
