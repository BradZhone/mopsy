import AppKit
import MopsyCore
import MopsyKit
import MopsyPanel

/// The servers from `mopsy remote`, for the menu bar panel: a summary of each, and for an opened one its leftovers
/// and agents' requests with the actions the web panel offers. Everything goes through `RemoteHub`, over SSH.
final class ServersModel: ObservableObject {
    struct Server: Identifiable, Equatable {
        let name: String
        let target: String
        let status: String
        let error: String?
        let memoryUsed: UInt64, memoryTotal: UInt64
        let risk: String
        let leftovers: Int, leftoverBytes: UInt64, pending: Int
        let platform: String
        var id: String { name }
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let subtitle: String?
        let memory: UInt64
        /// The action this row offers: "end" for leftovers, or approve / deny for a request.
        let kind: Kind
        let risk: Int
        enum Kind: Equatable { case leftover(action: String, title: String), request(agent: String) }
    }

    @Published private(set) var servers: [Server] = []
    @Published var opened: String?
    @Published private(set) var details: [Item] = []
    @Published private(set) var busy: Set<String> = []
    @Published var message: String?

    let hub: RemoteHub
    private let work = DispatchQueue(label: "mopsy.servers", qos: .utility)

    init(hub: RemoteHub = RemoteHub()) { self.hub = hub }

    /// Called on the panel's timer while it is open. Summaries refresh in the hub's own background.
    func refresh() {
        work.async { [weak self] in
            guard let self else { return }
            let list = self.hub.hosts().map(Self.server)
            DispatchQueue.main.async { if self.servers != list { self.servers = list } }
            if let name = DispatchQueue.main.sync(execute: { self.opened }) { self.loadDetails(name) }
        }
    }

    /// Everything at once, on this thread, with one server opened: for snapshots of the demo.
    func loadNow(opening name: String?) {
        hub.refreshAll()
        servers = hub.hosts().map(Self.server)
        opened = name
        if let name { loadDetails(name, sync: true) }
    }

    func toggle(_ name: String) {
        opened = opened == name ? nil : name
        details = []
        if let opened { work.async { self.loadDetails(opened) } }
    }

    private func loadDetails(_ name: String, sync: Bool = false) {
        guard let (status, state) = try? hub.call(name, "/api/state", body: nil, timeout: 30), status == 200 else { return }
        let groups = state["groups"] as? [[String: Any]] ?? []
        let leftovers = groups.first { $0["plugin"] as? String == "leftovers" }?["resources"] as? [[String: Any]] ?? []
        var items: [Item] = (state["pending"] as? [[String: Any]] ?? []).compactMap { p in
            guard let id = p["id"] as? String else { return nil }
            return Item(id: id, title: "\(p["action_title"] ?? "")「\(p["resource_title"] ?? "")」", subtitle: p["reason"] as? String,
                        memory: 0, kind: .request(agent: p["agent"] as? String ?? "agent"), risk: p["risk"] as? Int ?? 2)
        }
        items += leftovers.prefix(8).compactMap { r in
            guard let id = r["id"] as? String, let a = (r["actions"] as? [[String: Any]])?.first, let aid = a["id"] as? String else { return nil }
            return Item(id: id, title: r["title"] as? String ?? id, subtitle: r["subtitle"] as? String,
                        memory: (r["memory"] as? NSNumber)?.uint64Value ?? 0,
                        kind: .leftover(action: aid, title: a["title"] as? String ?? aid), risk: a["risk"] as? Int ?? 2)
        }
        if sync { details = items; return }
        DispatchQueue.main.async { if self.opened == name { self.details = items } }
    }

    static func server(_ h: [String: Any]) -> Server {
        let s = h["summary"] as? [String: Any] ?? [:]
        func n(_ k: String) -> UInt64 { (s[k] as? NSNumber)?.uint64Value ?? 0 }
        return Server(name: h["name"] as? String ?? "?", target: h["target"] as? String ?? "", status: h["status"] as? String ?? "connecting",
                      error: h["error"] as? String, memoryUsed: n("memory_used"), memoryTotal: n("memory_total"),
                      risk: s["risk"] as? String ?? "none", leftovers: Int(n("leftovers")), leftoverBytes: n("leftover_bytes"),
                      pending: Int(n("pending")), platform: s["platform"] as? String ?? "")
    }

    // MARK: Actions, with the same confirmations as the rest of the panel

    func end(_ item: Item, on server: String) {
        guard case let .leftover(action, title) = item.kind else { return }
        guard confirm(tr("在 \(server) 上\(title)「\(item.title)」？", "\(title) “\(item.title)” on \(server)?"),
                      item.memory > 0 ? tr("约占 \(formatBytes(item.memory))。之后需要的话可以重新启动它。", "Uses about \(formatBytes(item.memory)). You can start it again later if you need it.") : "",
                      button: title, critical: item.risk >= 3) else { return }
        send(server, item.id, "/api/act", ["id": item.id, "action": action, "confirmed": true])
    }

    func answer(_ item: Item, on server: String, approve: Bool) {
        if approve && item.risk >= 3 {
            guard confirm(item.title, tr("这是 agent 请求的操作，可能会丢失未保存的数据。", "An agent asked for this. It can lose unsaved data."),
                          button: tr("批准", "Approve"), critical: true) else { return }
        }
        send(server, item.id, approve ? "/api/approve" : "/api/deny", ["id": item.id, "confirmed": approve && item.risk >= 3])
    }

    private func send(_ server: String, _ id: String, _ path: String, _ body: [String: Any]) {
        busy.insert(id)
        work.async { [weak self] in
            guard let self else { return }
            let text: String
            do {
                let (_, r) = try self.hub.call(server, path, body: body)
                text = r["message"] as? String ?? r["error"] as? String ?? (r["status"] as? String ?? "")
            } catch { text = String(describing: error) }
            self.loadDetails(server)
            DispatchQueue.main.async { self.busy.remove(id); self.message = "\(server)：\(text)" }
        }
    }

    private func confirm(_ title: String, _ info: String, button: String, critical: Bool) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = critical ? .critical : .warning
        alert.messageText = title
        alert.informativeText = info
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

import SwiftUI

/// The servers section of the menu bar panel: one row each, opened in place to act on it.
struct ServersSection: View {
    @ObservedObject var model: ServersModel

    /// Nothing at all, divider included, until a server has been added.
    var body: some View {
        if !model.servers.isEmpty {
            Divider()
            list.padding(12)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("服务器", "Servers")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Text(tr("通过 SSH；mopsy remote add 添加", "over SSH; add with mopsy remote add")).foregroundStyle(.tertiary).lineLimit(1)
            }
            ForEach(model.servers) { s in
                VStack(alignment: .leading, spacing: 4) {
                    Button { model.toggle(s.name) } label: { row(s) }.buttonStyle(.plain)
                    if model.opened == s.name { details(s).padding(.leading, 16) }
                }
            }
            if let m = model.message { Text(m).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }
        }
    }

    private func color(_ s: ServersModel.Server) -> Color {
        if s.status == "error" { return .red }
        if s.status != "ok" { return .gray }
        return s.risk == "critical" ? .red : s.risk == "high" ? .orange : .green
    }

    private func row(_ s: ServersModel.Server) -> some View {
        HStack(spacing: 8) {
            Image(systemName: model.opened == s.name ? "chevron.down" : "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 10)
            Circle().fill(color(s)).frame(width: 7, height: 7)
            Text(s.name).fontWeight(.medium)
            if s.status == "ok" {
                Text(s.leftovers > 0 ? tr("\(s.leftovers) 个残留", "\(s.leftovers) leftovers") : tr("没有残留", "no leftovers")).foregroundStyle(.secondary)
                if s.pending > 0 { Text(tr("\(s.pending) 个等你批准", "\(s.pending) waiting")).foregroundStyle(.orange) }
                Spacer(minLength: 6)
                Text("\(formatBytes(s.memoryUsed)) / \(formatBytes(s.memoryTotal))").monospacedDigit()
            } else {
                Text(s.status == "error" ? (s.error ?? "") : tr("连接中…", "Connecting…")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private func details(_ s: ServersModel.Server) -> some View {
        if model.details.isEmpty {
            Text(s.status == "ok" ? tr("没有需要处理的东西", "Nothing needs attention") : (s.error ?? tr("连接中…", "Connecting…")))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(model.details) { item in
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    switch item.kind {
                    case .request(let agent):
                        Text(tr("\(agent) 想\(item.title)", "\(agent) wants to \(item.title)")).fontWeight(.medium).lineLimit(2)
                    case .leftover:
                        Text(item.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    }
                    if let sub = item.subtitle, !sub.isEmpty { Text(sub).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 6)
                if item.memory > 0 { Text(formatBytes(item.memory)).monospacedDigit() }
                switch item.kind {
                case .request:
                    Button(tr("拒绝", "Deny")) { model.answer(item, on: s.name, approve: false) }.controlSize(.small)
                    Button(tr("批准", "Approve")) { model.answer(item, on: s.name, approve: true) }.controlSize(.small)
                case .leftover(_, let title):
                    Button(title + "…") { model.end(item, on: s.name) }.controlSize(.small)
                }
            }
            .disabled(model.busy.contains(item.id))
        }
    }
}
