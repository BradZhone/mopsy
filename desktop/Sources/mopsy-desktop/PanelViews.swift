import Foundation
import MopsyCore
import MopsyPanel
import PanelSections
import SwiftCrossUI

/// The window's size in GTK's units: the menu bar panel's width, and a height that fits a 768-pixel screen.
/// `MOPSY_FULL_LIST=1` makes it tall enough to show every section at once, for screenshots (as in the Mac app).
enum PanelSize {
    static let width = 440
    static let height = ProcessInfo.processInfo.environment["MOPSY_FULL_LIST"] == "1" ? 1500 : 640
}

private extension Sections.Level {
    var color: Color { self == .critical ? .red : self == .warning ? .orange : .green }
    var barColor: Color { self == .critical ? .red : self == .warning ? .orange : .blue }
}

struct PanelRoot: View {
    var model: PanelModel  // observed by the App's @State

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderView(header: model.header).padding(12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !model.requests.isEmpty { RequestsView(model: model) }
                    ForEach(model.sections) { s in SectionView(model: model, section: s) }
                    if !model.servers.isEmpty { ServersView(model: model) }
                    if model.sections.isEmpty && model.requests.isEmpty {
                        Text(model.scanning ? tr("正在扫描…第一次可能要几秒。", "Scanning… the first pass can take a few seconds.")
                                            : tr("没有发现需要处理的东西。", "Nothing needs attention."))
                            .foregroundColor(.gray)
                    }
                    ForEach(model.failures, id: \.self) { f in
                        Text(tr("出错：\(f)", "Failed: \(f)")).font(.caption).foregroundColor(.red).lineLimit(2)
                    }
                }
                .padding(12)
            }
            Divider()
            HStack {
                Text(model.message ?? tr("按 Esc 关闭", "Esc closes")).font(.caption).foregroundColor(.gray).lineLimit(2)
                Spacer()
                Text(model.demo ? tr("Mopsy \(desktopVersion) · 演示", "Mopsy \(desktopVersion) · demo") : "Mopsy \(desktopVersion)").font(.caption).foregroundColor(.gray)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: PanelSize.width, height: PanelSize.height)
    }
}

// MARK: Header

struct HeaderView: View {
    let header: Sections.Header?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Mopsy").font(.title3.weight(.semibold))
                Spacer()
                if let h = header { Text("\(h.percent)%").font(.headline.monospaced()).foregroundColor(h.level.color) }
            }
            if let h = header {
                BarView(bar: h.memory)
                BarView(bar: h.swap)
                BarView(bar: h.paging)
                Text(h.headline).font(.callout.weight(.semibold)).foregroundColor(h.level.color)
                if let d = h.detail { Text(d).font(.caption).foregroundColor(.gray).lineLimit(3) }
            } else {
                Text(tr("正在读取…", "Reading…")).foregroundColor(.gray)
            }
        }
    }
}

struct BarView: View {
    let bar: Sections.Bar
    static let width = 200.0

    var body: some View {
        let f = max(0, min(1, bar.fraction))
        HStack(spacing: 8) {
            Text(bar.label).font(.caption).frame(width: 52, alignment: .leading)
            HStack(spacing: 0) {
                bar.level.barColor.frame(width: max(1, Self.width * f), height: 6)
                Color.gray.opacity(0.3).frame(width: max(0, Self.width * (1 - f)), height: 6)
            }
            .cornerRadius(3)
            Text(bar.value).font(.caption.monospaced())
        }
    }
}

// MARK: Confirmation

/// The inline question before an action above 可撤销: the menu bar app asks with an alert, the web panel with confirm().
struct ConfirmView: View {
    var model: PanelModel
    let confirmation: Sections.Confirmation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(confirmation.question).font(.body.weight(.semibold)).foregroundColor(confirmation.destructive ? .red : .orange)
            if !confirmation.detail.isEmpty { Text(confirmation.detail).font(.caption).foregroundColor(.gray) }
            HStack {
                Button(confirmation.button) { model.confirm() }.fixedSize()
                Button(tr("取消", "Cancel")) { model.cancel() }.fixedSize()
            }
        }
        .padding(8)
        .background((confirmation.destructive ? Color.red : Color.orange).opacity(0.12))
        .cornerRadius(6)
    }
}

// MARK: Requests

struct RequestsView: View {
    var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("等你批准", "Waiting for you")).font(.headline)
            ForEach(model.requests) { r in
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.title).font(.body.weight(.semibold))
                    Text(r.reason.map { why in tr("理由：\(why)", "Why: \(why)") } ?? r.riskLabel).font(.caption).foregroundColor(.gray).lineLimit(2)
                    if model.asking == .request(r) {
                        ConfirmView(model: model, confirmation: Sections.confirmation(r))
                    } else {
                        HStack {
                            Button(r.needsConfirmation ? tr("批准…", "Approve…") : tr("批准", "Approve")) { model.answer(r, approve: true) }.fixedSize()
                            Button(tr("拒绝", "Deny")) { model.answer(r, approve: false) }.fixedSize()
                        }
                        .disabled(model.busy.contains(r.id))
                    }
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(6)
            }
        }
    }
}

// MARK: Sections

struct SectionView: View {
    var model: PanelModel
    let section: Sections.Section

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(section.title).font(.headline)
                    if let n = section.note { Text(n).font(.caption).foregroundColor(.gray) }
                }
                Spacer()
                if section.cleanAll.count > 1 && model.asking != .cleanAll(section) {
                    Button(tr("全部清理…", "Clean up all…")) { model.cleanAll(section) }.fixedSize().disabled(model.busy.contains("clean:" + section.id))
                }
            }
            if model.asking == .cleanAll(section) { ConfirmView(model: model, confirmation: Sections.confirmation(cleanAll: section)) }
            ForEach(section.rows) { row in RowView(model: model, row: row) }
        }
    }
}

struct RowView: View {
    var model: PanelModel
    let row: Sections.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(([row.title] + row.badges.map { "· " + $0 }).joined(separator: " ")).lineLimit(1)
                    if let sub = row.subtitle { Text(sub).font(.caption).foregroundColor(.gray).lineLimit(1) }
                    if let why = row.why { Text((row.blocked ? "✗ " : "") + why).font(.caption).foregroundColor(row.blocked ? .red : .gray).lineLimit(1) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(row.cost).font(.caption.monospaced())
                    if let cpu = row.cpu { Text(cpu).font(.caption).foregroundColor(.gray) }
                }
                ForEach(row.actions, id: \.id) { a in
                    Button(a.title + (a.needsConfirmation ? "…" : "")) { model.tap(a, on: row) }
                        .fixedSize()
                        .disabled(model.busy.contains(row.id))
                }
            }
            if case .action(let r, let a) = model.asking, r.id == row.id {
                ConfirmView(model: model, confirmation: Sections.confirmation(a, on: r))
            }
        }
    }
}

// MARK: Servers

struct ServersView: View {
    var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("服务器", "Servers")).font(.headline)
                Text(tr("通过 SSH；mopsy remote add 添加", "over SSH; add with mopsy remote add")).font(.caption).foregroundColor(.gray)
            }
            ForEach(model.servers) { s in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(model.opened == s.name ? "▾" : "▸").foregroundColor(.gray)
                        Text("●").foregroundColor(s.status == "ok" || s.status == "error" ? s.level.color : .gray)
                        Text(s.name).font(.body.weight(.semibold))
                        Text(s.summary).font(.caption).foregroundColor(s.pending > 0 ? .orange : .gray).lineLimit(1)
                        Spacer()
                        if s.status == "ok" { Text("\(formatBytes(s.memoryUsed)) / \(formatBytes(s.memoryTotal))").font(.caption.monospaced()) }
                    }
                    .onTapGesture { model.toggle(server: s.name) }
                    if model.opened == s.name { ServerDetails(model: model, server: s).padding(.leading, 16) }
                }
            }
        }
    }
}

struct ServerDetails: View {
    var model: PanelModel
    let server: Servers.Server

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.details.isEmpty {
                Text(server.status == "ok" ? tr("没有需要处理的东西", "Nothing needs attention") : server.summary).font(.caption).foregroundColor(.gray)
            }
            ForEach(model.details) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.text).lineLimit(2)
                            if let sub = item.subtitle, !sub.isEmpty { Text(sub).font(.caption).foregroundColor(.gray).lineLimit(1) }
                        }
                        Spacer()
                        if item.memory > 0 { Text(formatBytes(item.memory)).font(.caption.monospaced()) }
                        switch item.kind {
                        case .request:
                            Button(tr("批准", "Approve")) { model.tap(item, on: server.name, approve: true) }.fixedSize()
                            Button(tr("拒绝", "Deny")) { model.tap(item, on: server.name, approve: false) }.fixedSize()
                        case .leftover(_, let title):
                            Button(title + "…") { model.tap(item, on: server.name) }.fixedSize()
                        }
                    }
                    .disabled(model.busy.contains(item.id))
                    if case .server(let i, let name) = model.asking, i.id == item.id, name == server.name {
                        ConfirmView(model: model, confirmation: Servers.confirmation(i, on: name))
                    }
                }
            }
        }
    }
}
