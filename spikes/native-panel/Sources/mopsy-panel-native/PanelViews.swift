import Foundation
import MopsyCore
import PanelState
import SwiftCrossUI

/// The window's state: the latest snapshot from `PanelClient`, plus what the buttons are doing. Calls run off the
/// main thread (a real collection takes seconds), results land back on it.
final class PanelModel: SwiftCrossUI.ObservableObject {
    @SwiftCrossUI.Published var snap = Snapshot()
    @SwiftCrossUI.Published var status = ""
    /// "row|action" waiting for a second click, as the web panel's confirm() dialog.
    @SwiftCrossUI.Published var confirming: String?
    @SwiftCrossUI.Published var busy: String?
    let client = PanelClient.demo()
    var onChange: [() -> Void] = []

    @MainActor func refresh() {
        let client = client
        Task.detached {
            let s = client.state()
            await MainActor.run { self.snap = s; self.onChange.forEach { $0() } }
        }
    }

    @MainActor func act(_ row: Row, _ a: Action) {
        let key = row.id + "|" + a.id
        if a.risk >= 2 && confirming != key { confirming = key; return }
        confirming = nil
        run(key) { $0.act(row.id, a.id, confirmed: a.risk >= 2) }
    }

    @MainActor func answer(_ r: Request, approve: Bool) {
        run(r.id) { $0.answer(r.id, approve: approve) }
    }

    @MainActor func run(_ key: String, _ call: @escaping @Sendable (PanelClient) -> Outcome) {
        busy = key
        let client = client
        Task.detached {
            let o = call(client)
            let s = client.state()
            await MainActor.run {
                self.busy = nil; self.status = o.message; self.snap = s
                SelfTest.log("ACTION ok=\(o.ok) message=\(o.message)")
                self.onChange.forEach { $0() }
            }
        }
    }
}

struct PanelRoot: View {
    var model: PanelModel  // observed by the App's @State

    var body: some View {
        let s = model.snap
        VStack(alignment: .leading, spacing: 10) {
            Header(snap: s)
            if !s.pending.isEmpty {
                Text(tr("等你处理", "Waiting for you")).font(.headline)
                ForEach(s.pending) { r in RequestCard(model: model, request: r) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(s.groups.filter { ["leftovers", "jobs", "ai-agents", "local-models", "containers", "disk"].contains($0.id) }) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(g.name).font(.headline)
                            ForEach(g.rows) { row in RowView(model: model, row: row) }
                        }
                    }
                }
                .padding(.trailing, 12)
            }
            Text(model.status.isEmpty ? " " : model.status).font(.caption).foregroundColor(.gray).lineLimit(2)
        }
        .padding(14)
        .frame(width: 400, height: 600)
    }
}

struct Header: View {
    let snap: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Mopsy").font(.title3.weight(.semibold))
                Spacer()
                Text(snap.trayText).font(.headline.monospaced())
            }
            Bar(label: tr("内存", "Memory"), value: snap.memoryLabel, fraction: snap.memoryFraction)
            Bar(label: "Swap", value: snap.swapLabel, fraction: snap.swapFraction)
            Bar(label: tr("换页", "Paging"), value: snap.pagingLabel, fraction: snap.pagingFraction)
            Text(snap.diagnosis).font(.callout.weight(.semibold))
                .foregroundColor(snap.risk == "none" ? .green : snap.risk == "high" ? .orange : .red)
            if let d = snap.detail { Text(d).font(.caption).foregroundColor(.gray).lineLimit(3) }
        }
    }
}

struct Bar: View {
    let label: String, value: String, fraction: Double

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).frame(width: 56, alignment: .leading)
            ProgressView(value: max(0, min(1, fraction))).frame(width: 190)
            Text(value).font(.caption.monospaced())
        }
    }
}

struct RequestCard: View {
    var model: PanelModel
    let request: Request

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(request.agent): \(request.actionTitle) “\(request.resourceTitle)”").font(.body.weight(.semibold))
            if let why = request.reason { Text(why).font(.caption).foregroundColor(.gray) }
            HStack {
                Button(tr("批准", "Approve")) { model.answer(request, approve: true) }
                Button(tr("拒绝", "Deny")) { model.answer(request, approve: false) }
            }.disabled(model.busy == request.id)
        }
        .padding(8)
        .background(Color.orange.opacity(0.15))
        .cornerRadius(6)
    }
}

struct RowView: View {
    var model: PanelModel
    let row: Row

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.body).lineLimit(1)
                Text(row.reasons.first ?? row.subtitle).font(.caption).foregroundColor(.gray).lineLimit(1)
            }
            Spacer()
            Text(row.cost).font(.caption.monospaced())
            ForEach(row.actions, id: \.id) { a in
                Button(model.confirming == row.id + "|" + a.id ? a.title + "?" : a.title) { model.act(row, a) }
                    .disabled(model.busy == row.id + "|" + a.id)
            }
        }
    }
}
