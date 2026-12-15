#if !os(Windows)
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import Foundation
import MopsyCore
import MopsyDBus
import MopsyKit
import MopsyPanel

/// The tray: a StatusNotifierItem and its menu on the session bus, kept in step with the panel's state.
///
/// Nothing here blocks the bus queue on the panel: clicks run on `actions`, and refreshes on `refreshQueue`, so the
/// host's property reads are answered at once even while a clean-up takes seconds.
public final class Tray {
    public static let watcherName = "org.kde.StatusNotifierWatcher"
    public static let watcherPath = "/StatusNotifierWatcher"

    public let panel: Panel
    public let item = StatusNotifierItem()
    public let menu = DBusMenu()
    public let busName = "org.kde.StatusNotifierItem-\(getpid())-1"

    /// Shows the full panel: for a left click on the icon (`Activate`) and the menu's 打开面板. `mopsy tray` sets it to
    /// open the web panel. A native panel window can take over by setting this and `leftClickShowsPanel`.
    public var showPanel: () -> Void = {}
    /// False (the default, while the panel is a browser tab): any click opens the menu, which has every common action.
    /// True: a left click calls `showPanel` and the menu moves to the right button. Set it before `start`.
    public var leftClickShowsPanel: Bool {
        get { !item.itemIsMenu }
        set { item.itemIsMenu = !newValue }
    }
    /// A left click with its position (0, 0 when the host doesn't say), for a panel window placed by the icon. Nil:
    /// the click calls `showPanel`.
    public var showPanelAt: ((_ x: Int32, _ y: Int32) -> Void)?
    public var quit: () -> Void = {}
    /// A desktop notification with an action's outcome.
    public var notify: (String) -> Void = { _ in }
    /// Progress worth a line on stdout: registered, no host yet, bus lost.
    public var log: (String) -> Void = { _ in }

    private let actions = DispatchQueue(label: "mopsy.tray.actions")
    private let refreshQueue = DispatchQueue(label: "mopsy.tray.refresh")
    private let registerQueue = DispatchQueue(label: "mopsy.tray.register")
    private let lock = NSLock()
    private var connection: DBusConnection?
    private var registeredName: String?
    private var toldNoWatcher = false
    private var timer: DispatchSourceTimer?

    public init(panel: Panel) {
        self.panel = panel
        menu.onClick = { [weak self] a in self?.actions.async { self?.perform(a) } }
        menu.onAboutToShow = { [weak self] in self?.refreshSoon() }
        item.onActivate = { [weak self] x, y in
            self?.actions.async {
                guard let self else { return }
                if let at = self.showPanelAt { at(x, y) } else { self.showPanel() }
            }
        }
    }

    /// Connects (and reconnects, if the bus goes away) with `connect`, then refreshes every `interval` seconds.
    public func start(interval: TimeInterval = 5, connect: @escaping () throws -> DBusConnection = DBusConnection.session) {
        refresh()
        attach(connect)
        let t = DispatchSource.makeTimerSource(queue: refreshQueue)
        t.schedule(deadline: .now() + interval, repeating: interval)
        t.setEventHandler { [weak self] in self?.refresh() }
        t.resume()
        timer = t
    }

    private func attach(_ connect: @escaping () throws -> DBusConnection) {
        do {
            let c = try connect()
            try serve(on: c)
            c.onClose = { [weak self] in
                self?.log(tr("和会话总线的连接断了，10 秒后重连", "Lost the session bus; reconnecting in 10 s"))
                self?.registerQueue.asyncAfter(deadline: .now() + 10) { self?.attach(connect) }
            }
        } catch {
            log(tr("连不上 D-Bus 会话总线（\(error)），10 秒后重试；面板和通知照常工作", "Can't reach the D-Bus session bus (\(error)); retrying in 10 s. The panel and notifications still work"))
            registerQueue.asyncAfter(deadline: .now() + 10) { [weak self] in self?.attach(connect) }
        }
    }

    /// Exports the item and menu on `c`, takes the item's bus name, and registers with the watcher now or once it appears.
    public func serve(on c: DBusConnection) throws {
        let emitItem: (String, [DBusValue]) -> Void = { [weak c] member, body in c?.emit(StatusNotifierItem.path, StatusNotifierItem.interfaceName, member, body) }
        let emitMenu: (String, [DBusValue]) -> Void = { [weak c] member, body in c?.emit(DBusMenu.path, DBusMenu.interfaceName, member, body) }
        item.emit = emitItem
        menu.emit = emitMenu
        c.objects.export(StatusNotifierItem.path, [item.interface])
        c.objects.export(DBusMenu.path, [menu.interface])
        let code = try c.requestName(busName)
        lock.lock()
        connection = c
        registeredName = code == 1 || code == 4 ? busName : c.uniqueName
        lock.unlock()
        c.onSignal { [weak self] m in
            guard m.member == "NameOwnerChanged", m.interface == "org.freedesktop.DBus", m.body.count == 3,
                  m.body[0].string == Self.watcherName, let owner = m.body[2].string, !owner.isEmpty else { return }
            self?.registerQueue.async { self?.register() }
        }
        try c.addMatch("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='\(Self.watcherName)'")
        if try c.nameHasOwner(Self.watcherName) {
            register()
        } else if !toldNoWatcher {
            toldNoWatcher = true
            log(tr("""
                这个桌面没有托盘宿主（StatusNotifierWatcher），所以暂时看不到图标；面板和通知照常工作，宿主一出现就会自动显示。\
                GNOME 需要「AppIndicator and KStatusNotifierItem Support」扩展（Ubuntu 自带）。
                """, """
                This desktop has no tray host (StatusNotifierWatcher), so there is no icon yet; the panel and notifications still work, \
                and the icon appears as soon as a host starts. GNOME needs the "AppIndicator and KStatusNotifierItem Support" extension (Ubuntu ships it).
                """))
        }
    }

    /// Asks the watcher to show the item. Called off the bus queue: a watcher may read our properties before it replies.
    @discardableResult
    func register() -> Bool {
        lock.lock(); let c = connection, name = registeredName; lock.unlock()
        guard let c, let name else { return false }
        do {
            _ = try c.call(.methodCall(Self.watcherName, Self.watcherPath, Self.watcherName, "RegisterStatusNotifierItem", [.string(name)]), timeout: 10)
            log(tr("托盘图标已注册（\(name)）", "Tray icon registered (\(name))"))
            return true
        } catch {
            log(tr("托盘宿主拒绝了注册：\(error)", "The tray host refused the registration: \(error)"))
            return false
        }
    }

    // MARK: State

    public func refreshSoon() { refreshQueue.async { [weak self] in self?.refresh() } }

    /// Reads the panel's state and updates the icon and menu; the host is only signalled about what changed.
    public func refresh() {
        let s = panel.snapshot()
        menu.update(TrayMenu.items(s))
        item.update(StatusNotifierItem.Look(s))
    }

    // MARK: Actions

    /// Runs on `actions`, one at a time.
    func perform(_ a: TrayAction) {
        switch a {
        case .showPanel: showPanel(); return
        case .quit: quit(); return
        case .approve(let id), .deny(let id):
            let approve = { if case .approve = a { return true }; return false }()
            switch panel.answer(id, approve: approve) {
            case .stale: notify(tr("这个请求已经处理过或过期了", "This request was already answered or has expired"))
            case .needsConfirmation: showPanel()
            case .denied: notify(tr("已拒绝", "Denied"))
            case .acted(let o): notify(tr("已批准：", "Approved: ") + o.message)
            }
        case .clean(let ids):
            let outcomes = ids.map { panel.perform($0, "end", confirmed: true) }
            if outcomes.count == 1 { notify(outcomes[0].message) } else {
                let done = outcomes.filter(\.succeeded).count, freed = outcomes.reduce(UInt64(0)) { $0 + $1.freedBytes }
                var msg = tr("已清理 \(done) 项，约 \(formatBytes(freed))", "Cleaned up \(done) item(s), about \(formatBytes(freed))")
                if done < outcomes.count { msg += tr("；\(outcomes.count - done) 项失败", "; \(outcomes.count - done) failed") }
                notify(msg)
            }
        case .pause(let id): notify(panel.perform(id, "pause", confirmed: false).message)
        case .resume(let id): notify(panel.perform(id, "resume", confirmed: false).message)
        }
        refreshSoon()
    }
}
#endif
