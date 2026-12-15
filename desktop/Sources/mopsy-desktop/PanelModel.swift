import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyPlugins
import PanelSections
import SwiftCrossUI

/// The window's state, read from the same `Panel` the tray and the web panel use (the same broker, stores and
/// settings), so every action and confirmation is the one the menu bar app has. Panel calls block (an action
/// rescans its plugin first), so they run on `work`; results are published on the main thread.
final class PanelModel: SwiftCrossUI.ObservableObject {
    /// What waits for a second, explicit click.
    enum Asking: Equatable {
        case action(row: Sections.Row, action: Sections.Action)
        case cleanAll(Sections.Section)
        case request(Sections.Request)
        case server(item: Servers.Item, server: String)

        var key: String {
            switch self {
            case .action(let r, let a): return "action:\(r.id):\(a.id)"
            case .cleanAll(let s): return "clean:\(s.id)"
            case .request(let r): return "request:\(r.id)"
            case .server(let i, let s): return "server:\(s):\(i.id)"
            }
        }

        var confirmation: Sections.Confirmation {
            switch self {
            case .action(let r, let a): return Sections.confirmation(a, on: r)
            case .cleanAll(let s): return Sections.confirmation(cleanAll: s)
            case .request(let r): return Sections.confirmation(r)
            case .server(let i, let s): return Servers.confirmation(i, on: s)
            }
        }
    }

    @SwiftCrossUI.Published var header: Sections.Header?
    @SwiftCrossUI.Published var requests: [Sections.Request] = []
    @SwiftCrossUI.Published var sections: [Sections.Section] = []
    @SwiftCrossUI.Published var scanning = true
    @SwiftCrossUI.Published var failures: [String] = []
    @SwiftCrossUI.Published var servers: [Servers.Server] = []
    @SwiftCrossUI.Published var opened: String?
    @SwiftCrossUI.Published var details: [Servers.Item] = []
    @SwiftCrossUI.Published var asking: Asking?
    /// Keys of rows whose action is running.
    @SwiftCrossUI.Published var busy: Set<String> = []
    @SwiftCrossUI.Published var message: String?

    let panel: Panel
    let hub: RemoteHub?
    let demo: Bool
    private let work = DispatchQueue(label: "mopsy.desktop.panel", qos: .userInitiated)
    private let remote = DispatchQueue(label: "mopsy.desktop.servers", qos: .utility)
    private var started = false

    init(demo: Bool) {
        self.demo = demo
        if demo {
            panel = Panel(registry: DemoApps.registry(), settings: { var s = Settings.load(); s.disabledPlugins = []; return s }, journal: nil,
                          pending: PanelDemo.pending(), tasks: PanelDemo.tasks(), machine: PanelDemo.machine(), version: desktopVersion)
            hub = PanelDemo.hub()
        } else {
            panel = Panel(registry: PluginRegistry(Builtins.plugins()), version: desktopVersion)
            hub = RemoteHub()
        }
        // What the tray collected a moment ago shows at once; the window's own first pass replaces it.
        if !demo { panel.preload() }
        panel.refreshSoon()
    }

    /// Refreshes now and then every `interval` seconds while the window is open.
    @MainActor func start(interval: Double = 2) {
        guard !started else { return }
        started = true
        Task { @MainActor [weak self] in
            while let self {
                self.refresh()
                try? await Task.sleep(nanoseconds: UInt64(interval * 1e9))
            }
        }
    }

    @MainActor func refresh() {
        let panel = panel
        work.async { [weak self] in
            let s = panel.snapshot()
            let header = Sections.header(s), requests = Sections.requests(s), sections = Sections.build(s)
            let failures = s.failures.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.header != header { self.header = header }
                if self.requests != requests { self.requests = requests }
                if self.sections != sections { self.sections = sections }
                if self.scanning != (s.resources == nil) { self.scanning = s.resources == nil }
                if self.failures != failures { self.failures = failures }
                // An asked-about row that is gone (ended elsewhere) is no longer asked about.
                if let a = self.asking, !self.stillShown(a) { self.asking = nil }
            }
        }
        guard let hub else { return }
        let opened = opened
        remote.async { [weak self] in
            let list = Servers.servers(hub.hosts())
            DispatchQueue.main.async { if let self, self.servers != list { self.servers = list } }
            if let opened { self?.loadDetails(opened) }
        }
    }

    private func stillShown(_ a: Asking) -> Bool {
        switch a {
        case .action(let r, _): return sections.contains { $0.rows.contains { $0.id == r.id } }
        case .cleanAll(let s): return sections.contains { $0.id == s.id && !$0.cleanAll.isEmpty }
        case .request(let r): return requests.contains { $0.id == r.id }
        case .server(let i, let s): return opened == s && details.contains { $0.id == i.id }
        }
    }

    // MARK: Actions

    /// A row's button: at once when the action is reversible, otherwise after the inline confirmation.
    @MainActor func tap(_ action: Sections.Action, on row: Sections.Row) {
        if action.needsConfirmation { asking = .action(row: row, action: action); return }
        perform(row, action, confirmed: false)
    }

    @MainActor func cleanAll(_ section: Sections.Section) { asking = .cleanAll(section) }

    @MainActor func answer(_ r: Sections.Request, approve: Bool) {
        if approve && r.needsConfirmation { asking = .request(r); return }
        decide(r, approve: approve, confirmed: false)
    }

    @MainActor func confirm() {
        guard let a = asking else { return }
        asking = nil
        switch a {
        case .action(let row, let action): perform(row, action, confirmed: true)
        case .request(let r): decide(r, approve: true, confirmed: true)
        case .server(let item, let server): send(item, on: server, approve: true)
        case .cleanAll(let s):
            let panel = panel, ids = s.cleanAll
            run("clean:" + s.id) { Sections.summary(ids.map { panel.perform($0, "end", confirmed: true) }) }
        }
    }

    @MainActor func cancel() { asking = nil }

    @MainActor private func perform(_ row: Sections.Row, _ action: Sections.Action, confirmed: Bool) {
        let panel = panel
        run(row.id) { panel.perform(row.id, action.id, confirmed: confirmed).message }
    }

    @MainActor private func decide(_ r: Sections.Request, approve: Bool, confirmed: Bool) {
        let panel = panel
        run(r.id) {
            switch panel.answer(r.id, approve: approve, confirmed: confirmed) {
            case .stale: return tr("这个请求已经处理过或过期了", "This request was already answered or has expired")
            case .needsConfirmation: return tr("需要先确认", "This needs your confirmation first")
            case .denied: return tr("已拒绝", "Denied")
            case .acted(let o): return tr("已批准：\(o.message)", "Approved: \(o.message)")
            }
        }
    }

    /// Runs `call` off the main thread with `key` marked busy, then shows its message and refreshes.
    @MainActor private func run(_ key: String, _ call: @escaping () -> String) {
        busy.insert(key)
        work.async { [weak self] in
            let text = call()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy.remove(key)
                self.message = text
                self.refresh()
                Log.line("ACTION \(key) \(text)")
            }
        }
    }

    // MARK: Servers

    @MainActor func toggle(server name: String) {
        opened = opened == name ? nil : name
        details = []
        if let opened { remote.async { [weak self] in self?.loadDetails(opened) } }
    }

    private func loadDetails(_ name: String) {
        guard let hub, let (status, state) = try? hub.call(name, "/api/state", body: nil, timeout: 30), status == 200 else { return }
        let items = Servers.items(state)
        DispatchQueue.main.async { [weak self] in
            if let self, self.opened == name, self.details != items { self.details = items }
        }
    }

    @MainActor func tap(_ item: Servers.Item, on server: String, approve: Bool = true) {
        if Servers.needsConfirmation(item, approve: approve) { asking = .server(item: item, server: server); return }
        send(item, on: server, approve: approve)
    }

    @MainActor private func send(_ item: Servers.Item, on server: String, approve: Bool) {
        guard let hub else { return }
        let (path, body) = Servers.request(for: item, approve: approve)
        busy.insert(item.id)
        remote.async { [weak self] in
            let text: String
            do { text = Servers.message(try hub.call(server, path, body: body).1) } catch { text = String(describing: error) }
            self?.loadDetails(server)
            DispatchQueue.main.async {
                self?.busy.remove(item.id)
                self?.message = "\(server): \(text)"
                Log.line("ACTION server:\(server):\(item.id) \(text)")
            }
        }
    }
}

/// Lines on stdout: `mopsy tray`'s log, and what the CI self-test reads.
enum Log {
    static func line(_ s: String) {
        print("[mopsy-desktop] " + s)
        fflush(stdout)
    }
}
