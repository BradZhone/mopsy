import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel

/// The panel's state and actions for a native window, read through `Panel.handle(_:)`: the same code path, checks
/// and JSON as the web panel's `/api/*` endpoints, called in-process with no socket. One source of truth for both
/// panels; the native window is just another client.
public final class PanelClient {
    let panel: Panel

    public init(panel: Panel) { self.panel = panel }

    /// `mopsy panel --demo`'s made-up machine. Actions only pretend.
    public static func demo() -> PanelClient {
        PanelClient(panel: Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil,
                                 pending: PanelDemo.pending(), tasks: PanelDemo.tasks(), machine: PanelDemo.machine(),
                                 version: "spike"))
    }

    func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> (status: Int, json: [String: Any]) {
        var headers = ["host": "127.0.0.1:\(panel.port)", "x-mopsy-token": panel.token]
        var data = Data()
        if let body {
            headers["content-type"] = "application/json"
            data = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
        }
        let r = panel.handle(HTTPRequest(method: method, path: path, headers: headers, body: data))
        return (r.status, (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:])
    }

    public func state() -> Snapshot { Snapshot(call("GET", "/api/state").json) }

    public func act(_ id: String, _ action: String, confirmed: Bool) -> Outcome {
        Outcome(call("POST", "/api/act", ["id": id, "action": action, "confirmed": confirmed]))
    }

    public func answer(_ id: String, approve: Bool, confirmed: Bool = false) -> Outcome {
        Outcome(call("POST", approve ? "/api/approve" : "/api/deny", ["id": id, "confirmed": confirmed]))
    }
}

public struct Outcome: Sendable {
    public let ok: Bool
    public let message: String

    init(_ r: (status: Int, json: [String: Any])) {
        let status = r.json["status"] as? String ?? ""
        ok = r.status == 200 && ["done", "gone", "denied"].contains(status)
        message = r.json["message"] as? String ?? r.json["error"] as? String ?? status
    }
}

public struct Action: Sendable, Hashable {
    public let id: String, title: String, risk: Int, riskLabel: String
}

public struct Row: Sendable, Hashable, Identifiable {
    public let id: String, title: String, subtitle: String, memory: UInt64, disk: UInt64?, cpu: Double?
    public let reasons: [String]
    public let actions: [Action]

    /// "1.4G" for memory, or the cache size.
    public var cost: String {
        if let disk { return formatBytes(disk) + tr(" 磁盘", " disk") }
        return formatBytes(memory)
    }
}

public struct Group: Sendable, Hashable, Identifiable {
    public let id: String, name: String
    public let rows: [Row]
}

public struct Request: Sendable, Hashable, Identifiable {
    public let id: String, agent: String, actionTitle: String, resourceTitle: String, reason: String?, risk: Int
}

public struct Snapshot: Sendable {
    public var memoryUsed: UInt64 = 0, memoryTotal: UInt64 = 1, swapUsed: UInt64 = 0, swapTotal: UInt64 = 0
    public var paging: Double = 0
    public var pressure = "", pressureLevel = "normal", risk = "none"
    public var headline: String?, detail: String?
    public var groups: [Group] = []
    public var pending: [Request] = []
    public var scanning = true

    public init() {}

    init(_ j: [String: Any]) {
        func u(_ v: Any?) -> UInt64 { (v as? NSNumber)?.uint64Value ?? 0 }
        let m = j["machine"] as? [String: Any] ?? [:]
        memoryUsed = u(m["memory_used"]); memoryTotal = max(1, u(m["memory_total"]))
        swapUsed = u(m["swap_used"]); swapTotal = u(m["swap_total"])
        paging = (m["paging"] as? NSNumber)?.doubleValue ?? 0
        pressure = m["pressure"] as? String ?? ""; pressureLevel = m["pressure_level"] as? String ?? "normal"
        risk = m["risk"] as? String ?? "none"
        headline = m["headline"] as? String; detail = m["detail"] as? String
        scanning = j["scanning"] as? Bool ?? true
        groups = (j["groups"] as? [[String: Any]] ?? []).map { g in
            Group(id: g["plugin"] as? String ?? "", name: g["name"] as? String ?? "",
                  rows: (g["resources"] as? [[String: Any]] ?? []).map { r in
                      Row(id: r["id"] as? String ?? "", title: r["title"] as? String ?? "", subtitle: r["subtitle"] as? String ?? "",
                          memory: u(r["memory"]), disk: (r["disk"] as? NSNumber)?.uint64Value, cpu: (r["cpu"] as? NSNumber)?.doubleValue,
                          reasons: (r["suggestion"] as? [String: Any])?["reasons"] as? [String] ?? [],
                          actions: (r["actions"] as? [[String: Any]] ?? []).map { a in
                              Action(id: a["id"] as? String ?? "", title: a["title"] as? String ?? "",
                                     risk: (a["risk"] as? NSNumber)?.intValue ?? 0, riskLabel: a["risk_label"] as? String ?? "")
                          })
                  })
        }
        pending = (j["pending"] as? [[String: Any]] ?? []).map { p in
            Request(id: p["id"] as? String ?? "", agent: p["agent"] as? String ?? "", actionTitle: p["action_title"] as? String ?? "",
                    resourceTitle: p["resource_title"] as? String ?? "", reason: p["reason"] as? String,
                    risk: (p["risk"] as? NSNumber)?.intValue ?? 0)
        }
    }

    public var memoryFraction: Double { Double(memoryUsed) / Double(memoryTotal) }
    public var swapFraction: Double { swapTotal == 0 ? 0 : Double(swapUsed) / Double(swapTotal) }
    /// Paging on a 0–1 scale where 40 MB/s is full: past 10–20 MB/s the machine lags noticeably.
    public var pagingFraction: Double { min(1, paging / Double(40 << 20)) }

    /// The status item's text, as the menu bar shows it: "M72%".
    public var trayText: String { "M\(Int((memoryFraction * 100).rounded()))%" }

    /// The one-line diagnosis under the bars.
    public var diagnosis: String {
        if let headline { return headline }
        return tr("内存压力 \(pressure)", "Memory pressure: \(pressure)")
    }

    public var memoryLabel: String { "\(formatBytes(memoryUsed)) / \(formatBytes(memoryTotal))" }
    public var swapLabel: String { swapTotal == 0 ? tr("未用", "none") : "\(formatBytes(swapUsed)) / \(formatBytes(swapTotal))" }
    public var pagingLabel: String { paging < 1_048_576 ? tr("很少", "low") : "\(formatBytes(UInt64(paging)))/s" }
}

/// Collection runs in the background; waits until the first pass is in (instant for the demo).
public extension PanelClient {
    func firstState(timeout: TimeInterval = 10) -> Snapshot {
        let end = Date().addingTimeInterval(timeout)
        var s = state()
        while s.scanning && Date() < end { Thread.sleep(forTimeInterval: 0.05); s = state() }
        return s
    }
}
