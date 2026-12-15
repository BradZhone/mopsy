import Foundation
import Testing
@testable import MopsyCore
@testable import MopsyKit
@testable import MopsyPanel
@testable import MopsyDBus
@testable import MopsyTray

@Suite struct TrayTests {
    static func demoPanel() -> Panel {
        let p = Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil, pending: PanelDemo.pending(),
                      tasks: PanelDemo.tasks(), machine: PanelDemo.machine(), token: "t0k")
        p.waitForCollection()
        return p
    }

    static func request(_ risk: RiskTier, _ title: String) -> PendingAction {
        PendingAction(resourceID: "x:1", action: "end", actionTitle: "End", resourceTitle: title, risk: risk, agent: "Codex", reason: "why not")
    }

    private func find(_ items: [TrayMenuItem], _ key: String) -> TrayMenuItem? {
        for i in items {
            if i.key == key { return i }
            if let c = find(i.children, key) { return c }
        }
        return nil
    }

    @Test func menuShowsWhatThePanelShows() throws {
        let s = Self.demoPanel().snapshot()
        let items = TrayMenu.items(s)
        #expect(items.first?.key == "header" && items.first?.enabled == false)
        #expect(items[0].label == TrayMenu.header(s) && TrayMenu.header(s).contains(formatBytes(Demo.stats.totalMemory)))
        #expect(items.map(\.key).suffix(3) == ["sep-bottom", "open", "quit"])
        #expect(find(items, "open")?.action == .showPanel && find(items, "quit")?.action == .quit)

        let pending = try #require(find(items, "pending"))
        #expect(pending.children.count == 1)
        let id = s.pending[0].id
        #expect(find(items, "approve:" + id)?.action == .approve(id) && find(items, "deny:" + id)?.action == .deny(id))

        // All three demo leftovers, cleaned together or one by one; the running tasks only pause.
        let leftovers = try #require(find(items, "leftovers"))
        let ids = ["leftovers:41210", "leftovers:52877", "leftovers:60112"]
        #expect(find(items, "clean-all")?.action == .clean(ids))
        #expect(leftovers.children.filter { if case .clean(let x)? = $0.action { return x.count == 1 }; return false }.count == 3)
        let jobs = try #require(find(items, "jobs"))
        #expect(jobs.children.map(\.action) == [.pause("jobs:70410"), .pause("jobs:70988")])
        // Nothing else the panel offers (agents, models, containers, caches) is in the menu.
        func actions(_ i: [TrayMenuItem]) -> [TrayAction] { i.flatMap { ($0.action.map { [$0] } ?? []) + actions($0.children) } }
        #expect(actions(items).allSatisfy {
            switch $0 {
            case .clean(let x): return x.allSatisfy { $0.hasPrefix("leftovers:") }
            case .pause(let x), .resume(let x): return x.hasPrefix("jobs:")
            default: return true
            }
        })
    }

    @Test func destructiveRequestsOnlyOpenThePanel() {
        var s = Self.demoPanel().snapshot()
        let bad = Self.request(.destructive, "rm -rf build"), ok = Self.request(.restartable, "next dev")
        s.pending = [bad, ok]
        let items = TrayMenu.items(s)
        let r = find(items, "request:" + bad.id)
        #expect(r?.children.compactMap(\.action) == [.showPanel])
        #expect(find(items, "approve:" + bad.id) == nil)
        #expect(find(items, "approve:" + ok.id)?.action == .approve(ok.id))
    }

    @Test func emptyAndScanningStates() {
        var s = Self.demoPanel().snapshot()
        s.pending = []
        s.resources = nil
        #expect(TrayMenu.items(s).contains { $0.key == "scanning" })
        s.resources = []
        let items = TrayMenu.items(s)
        #expect(items.contains { $0.key == "nothing" } && !items.contains { $0.key == "leftovers" || $0.key == "jobs" || $0.key == "pending" })
    }

    private func call(_ table: DBusObjectTable, _ path: String, _ iface: String, _ member: String, _ body: [DBusValue] = []) throws -> DBusMessage {
        var m = DBusMessage.methodCall(nil, path, iface, member, body)
        m.serial = 5
        let r = try #require(table.handle(m))
        return try DBusMessage.decode(r.encode(serial: 1))
    }

    /// (id, props, children) of a `(ia{sv}av)` layout node.
    private func node(_ v: DBusValue) -> (Int32, [String: DBusValue], [DBusValue]) {
        let f = v.fields ?? []
        guard f.count == 3, case .int32(let id) = f[0] else { return (-1, [:], []) }
        return (id, f[1].dictionary ?? [:], (f[2].elements ?? []).map { if case .variant(let x) = $0 { return x }; return $0 })
    }

    @Test func dbusmenuLayoutEventsAndUpdates() throws {
        let menu = DBusMenu()
        var signals: [(String, [DBusValue])] = []
        var clicks: [TrayAction] = []
        menu.emit = { signals.append(($0, $1)) }
        menu.onClick = { clicks.append($0) }
        let table = DBusObjectTable()
        table.export(DBusMenu.path, [menu.interface])
        var items = [TrayMenuItem("header", "Memory 14G / 16G", enabled: false),
                     TrayMenuItem("leftovers", "Leftovers", children: [TrayMenuItem("clean:a", "Clean my_server", action: .clean(["a"]))]),
                     TrayMenuItem.separator("sep"), TrayMenuItem("quit", "Quit", action: .quit)]
        #expect(menu.update(items) == .layout)

        let reply = try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetLayout", [.int32(0), .int32(-1), .strings([])])
        #expect(reply.signature == "u(ia{sv}av)")
        let (rootID, rootProps, top) = node(reply.body[1])
        #expect(rootID == 0 && rootProps["children-display"] == .string("submenu") && top.count == 4)
        let header = node(top[0]), sub = node(top[1]), sep = node(top[2]), quit = node(top[3])
        #expect(header.1["enabled"] == .bool(false) && header.1["label"] == .string("Memory 14G / 16G"))
        #expect(sub.1["children-display"] == .string("submenu") && sub.2.count == 1)
        #expect(node(sub.2[0]).1["label"] == .string("Clean my__server"))
        #expect(sep.1["type"] == .string("separator"))

        // Depth 0 is the node alone; a subtree starts where asked; property names filter.
        let shallow = try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetLayout", [.int32(0), .int32(0), .strings([])])
        #expect(node(shallow.body[1]).2.isEmpty)
        let part = try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetLayout", [.int32(sub.0), .int32(-1), .strings(["label"])])
        #expect(node(part.body[1]).0 == sub.0 && node(node(part.body[1]).2[0]).1.keys.sorted() == ["label"])
        #expect(try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetLayout", [.int32(999), .int32(-1), .strings([])]).kind == .error)

        let group = try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetGroupProperties", [.array(.int32, [.int32(quit.0), .int32(999)]), .strings([])])
        #expect(group.body[0].elements?.count == 1)
        #expect(try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetProperty", [.int32(quit.0), .string("label")]).body == [.variant(.string("Quit"))])

        // Clicks reach the handler; other events and disabled items do nothing; unknown ids are errors.
        let click: (Int32, String) throws -> DBusMessage = { id, kind in
            try self.call(table, DBusMenu.path, DBusMenu.interfaceName, "Event", [.int32(id), .string(kind), .variant(.int32(0)), .uint32(0)])
        }
        #expect(try click(quit.0, "clicked").kind == .methodReturn)
        #expect(try click(quit.0, "hovered").kind == .methodReturn)
        #expect(try click(header.0, "clicked").kind == .methodReturn)
        #expect(try click(999, "clicked").kind == .error)
        let grouped = try call(table, DBusMenu.path, DBusMenu.interfaceName, "EventGroup", [.array(.structure([.int32, .string, .variant, .uint32]), [
            .structure([.int32(node(sub.2[0]).0), .string("clicked"), .variant(.string("")), .uint32(0)]),
            .structure([.int32(777), .string("clicked"), .variant(.string("")), .uint32(0)]),
        ])])
        #expect(grouped.body == [.array(.int32, [.int32(777)])])
        #expect(clicks == [.quit, .clean(["a"])])
        #expect(try call(table, DBusMenu.path, DBusMenu.interfaceName, "AboutToShow", [.int32(0)]).body == [.bool(false)])

        let props = try call(table, DBusMenu.path, "org.freedesktop.DBus.Properties", "GetAll", [.string(DBusMenu.interfaceName)]).body[0].dictionary
        #expect(props?["Version"] == .uint32(3) && props?["Status"] == .string("normal") && props?["TextDirection"] == .string("ltr"))

        // The same menu again: no signal, same revision. A new label: properties only. A new item: the layout.
        signals = []
        let rev = menu.currentRevision
        #expect(menu.update(items) == .none && signals.isEmpty && menu.currentRevision == rev)
        items[0].label = "Memory 15G / 16G"
        #expect(menu.update(items) == .properties([header.0]) && menu.currentRevision == rev + 1)
        #expect(signals.map(\.0) == ["ItemsPropertiesUpdated"])
        #expect(try DBusMessage.decode(DBusMessage.signal("/x", "a.b", "C", signals[0].1).encode(serial: 1)).signature == "a(ia{sv})a(ias)")
        items[1].children.append(TrayMenuItem("clean:b", "Clean b", action: .clean(["b"])))
        #expect(menu.update(items) == .layout && signals.last?.0 == "LayoutUpdated" && signals.last?.1 == [.uint32(rev + 2), .int32(0)])
        // Items keep their ids while shown, so an id from an older layout never means another action.
        let again = node(try call(table, DBusMenu.path, DBusMenu.interfaceName, "GetLayout", [.int32(0), .int32(-1), .strings([])]).body[1]).2
        #expect(node(again[3]).0 == quit.0 && node(node(again[1]).2[0]).0 == node(sub.2[0]).0)
        items.removeLast()
        menu.update(items)
        #expect(try click(quit.0, "clicked").kind == .error)
    }

    @Test func statusNotifierItemProperties() throws {
        let item = StatusNotifierItem()
        var signals: [String] = []
        var activated: [[Int32]] = []
        item.emit = { name, _ in signals.append(name) }
        item.onActivate = { x, y in activated.append([x, y]) }
        let table = DBusObjectTable()
        table.export(StatusNotifierItem.path, [item.interface])
        let all = try call(table, StatusNotifierItem.path, "org.freedesktop.DBus.Properties", "GetAll", [.string(StatusNotifierItem.interfaceName)])
        let p = try #require(all.body[0].dictionary)
        #expect(p["Category"] == .string("SystemServices") && p["Id"] == .string("mopsy") && p["Title"] == .string("Mopsy"))
        #expect(p["Status"] == .string("Active") && p["IconName"] == .string("") && p["ItemIsMenu"] == .bool(true))
        #expect(p["Menu"] == .objectPath("/MenuBar"))
        #expect(p["ToolTip"]?.type == .structure([.string, StatusNotifierItem.pixmapType, .string, .string]))
        let pixmaps = try #require(p["IconPixmap"]?.elements)
        #expect(pixmaps.map { $0.fields?[0] } == [.int32(22), .int32(32), .int32(48)])
        let sizes: [Int?] = pixmaps.map { $0.fields?[2].elements?.count }
        let expected: [Int?] = [22 * 22 * 4, 32 * 32 * 4, 48 * 48 * 4]
        #expect(sizes == expected)

        item.update(.init(needsAttention: true, percent: 72, level: .critical, tooltip: "x"))
        #expect(Set(signals) == ["NewIcon", "NewAttentionIcon", "XAyatanaNewLabel", "NewStatus", "NewToolTip"])
        signals = []
        item.update(.init(needsAttention: true, percent: 72, level: .critical, tooltip: "x"))
        #expect(signals.isEmpty)
        // A new number redraws the icon and the label, nothing else.
        item.update(.init(needsAttention: true, percent: 73, level: .critical, tooltip: "x"))
        #expect(signals == ["NewIcon", "NewAttentionIcon", "XAyatanaNewLabel"])
        let get: (String) throws -> [DBusValue] = { name in
            try self.call(table, StatusNotifierItem.path, "org.freedesktop.DBus.Properties", "Get", [.string(StatusNotifierItem.interfaceName), .string(name)]).body
        }
        #expect(try get("Status") == [.variant(.string("NeedsAttention"))])
        #expect(try get("XAyatanaLabel") == [.variant(.string("73%"))] && get("XAyatanaLabelGuide") == [.variant(.string("100%"))])
        let drawn = try get("IconPixmap")
        #expect(drawn != [.variant(p["IconPixmap"]!)])
        #expect(try call(table, StatusNotifierItem.path, StatusNotifierItem.interfaceName, "Activate", [.int32(0), .int32(0)]).kind == .methodReturn)
        #expect(try call(table, StatusNotifierItem.path, StatusNotifierItem.interfaceName, "Scroll", [.int32(1), .string("vertical")]).kind == .methodReturn)
        // Where the click was reaches the handler, for placing the panel window by the icon.
        #expect(try call(table, StatusNotifierItem.path, StatusNotifierItem.interfaceName, "Activate", [.int32(1850), .int32(-12)]).kind == .methodReturn)
        #expect(activated == [[0, 0], [1850, -12]])
        item.itemIsMenu = false
        #expect(try get("ItemIsMenu") == [.variant(.bool(false))])
    }

    @Test func iconShowsThePercentInARGBNetworkOrder() {
        for size in TrayIcon.sizes {
            let px = TrayIcon.pixels(size: size, percent: 72, level: .normal)
            #expect(px.count == size * size * 4)
            // Outside the rounded tile: transparent. Inside: opaque.
            #expect(px[0] == 0 && px[(size / 2 * size + size / 2) * 4] == 255)
            #expect(px != TrayIcon.pixels(size: size, percent: 73, level: .normal))
        }
        #expect(TrayIcon.percent(0.724) == 72 && TrayIcon.percent(0.996) == 99 && TrayIcon.percent(-1) == 0 && TrayIcon.percent(0.004) == 0)
        // The first gauge cell at 48 px, in each pressure colour: alpha first, then red, green, blue.
        func firstCell(_ percent: Int, _ level: PressureLevel) -> [UInt8] {
            let i = (38 * 48 + 10) * 4
            return Array(TrayIcon.pixels(size: 48, percent: percent, level: level)[i..<i + 4])
        }
        let mint = firstCell(50, .normal), amber = firstCell(50, .warning), red = firstCell(50, .critical)
        #expect(mint[0] == 255 && mint[2] > 200 && mint[1] < 100)
        #expect(amber[0] == 255 && amber[1] == 255 && amber[3] < 100)
        #expect(red[0] == 255 && red[1] == 255 && red[2] < 100)
        // Nothing used: no cell lit.
        #expect(firstCell(0, .critical)[1] < 200)
    }

    @Test func lookFollowsPressureAndRequests() {
        var s = Self.demoPanel().snapshot()
        let busy = StatusNotifierItem.Look(s)
        #expect(busy.needsAttention && busy.level >= .warning && busy.tooltip.contains(s.risk.headline))
        s.pending = []
        s.stats = SystemStats(totalMemory: 16 << 30, appMemory: 4 << 30, wired: 1 << 30, compressed: 0, swapUsed: 0, swapTotal: 8 << 30,
                              pressure: .normal, loadAverage: (1, 1, 1))
        s.paging = 0
        s.risk = MemoryRisk.assess(s.stats, uptime: 3600)
        let calm = StatusNotifierItem.Look(s)
        #expect(!calm.needsAttention && calm.level == .normal && calm.percent == 31 && calm.label == "31%")
        #expect(calm.tooltip.contains("31%") && calm.tooltip.contains(formatBytes(8 << 30)))
    }
}
