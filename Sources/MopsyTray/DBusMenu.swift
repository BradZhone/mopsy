import Foundation
import MopsyDBus

/// The tray menu as a `com.canonical.dbusmenu` object (protocol version 3), which the panel host draws itself.
public final class DBusMenu {
    public static let path = "/MenuBar"
    public static let interfaceName = "com.canonical.dbusmenu"

    /// A flattened menu: id 0 is the root.
    struct Node: Equatable {
        var props: [String: DBusValue]
        var children: [Int32]
        var action: TrayAction?
    }

    private let lock = NSLock()
    private var nodes: [Int32: Node] = [0: Node(props: ["children-display": .string("submenu")], children: [], action: nil)]
    private var ids: [String: Int32] = [:]
    private var nextID: Int32 = 1
    private var revision: UInt32 = 1

    /// Sends a signal on the menu's object.
    var emit: (String, [DBusValue]) -> Void = { _, _ in }
    /// A click on an enabled item with an action. Called on the bus queue; hand long work elsewhere.
    var onClick: (TrayAction) -> Void = { _ in }
    /// The host is about to show the menu: a chance to refresh it first.
    var onAboutToShow: () -> Void = {}

    public init() {}

    public var currentRevision: UInt32 { lock.lock(); defer { lock.unlock() }; return revision }

    public enum Change: Equatable { case none, properties([Int32]), layout }

    /// Replaces the menu, bumps the revision if anything visible changed and signals the host.
    @discardableResult
    public func update(_ items: [TrayMenuItem]) -> Change {
        lock.lock()
        var fresh: [Int32: Node] = [:], used: [String: Int32] = [:]
        func add(_ item: TrayMenuItem) -> Int32 {
            var key = item.key, n = 1
            while used[key] != nil { n += 1; key = "\(item.key)#\(n)" }
            let id = ids[key] ?? { defer { nextID += 1 }; return nextID }()
            used[key] = id
            fresh[id] = Node(props: Self.props(item), children: item.children.map(add), action: item.action)
            return id
        }
        let top = items.map(add)
        fresh[0] = Node(props: ["children-display": .string("submenu")], children: top, action: nil)
        let old = nodes
        nodes = fresh
        ids = used
        let sameShape = old.count == fresh.count && fresh.allSatisfy { old[$0.key]?.children == $0.value.children }
        let changed = fresh.keys.filter { old[$0]?.props != fresh[$0]?.props }.sorted()
        let change: Change = !sameShape ? .layout : changed.isEmpty ? .none : .properties(changed)
        if change != .none { revision += 1 }
        let rev = revision
        lock.unlock()

        switch change {
        case .none: break
        case .layout: emit("LayoutUpdated", [.uint32(rev), .int32(0)])
        case .properties(let changedIDs):
            let updated = changedIDs.map { id in DBusValue.structure([.int32(id), .vardict(sorted(fresh[id]!.props))]) }
            let removed = changedIDs.compactMap { id -> DBusValue? in
                let gone = Set(old[id].map { Array($0.props.keys) } ?? []).subtracting(fresh[id]!.props.keys).sorted()
                return gone.isEmpty ? nil : .structure([.int32(id), .strings(gone)])
            }
            emit("ItemsPropertiesUpdated", [.array(Self.itemProps, updated), .array(.structure([.int32, .array(.string)]), removed)])
        }
        return change
    }

    static let itemProps = DBusType.structure([.int32, .array(.dictEntry(.string, .variant))])
    static let layoutType = DBusType.structure([.int32, .array(.dictEntry(.string, .variant)), .array(.variant)])

    /// Only what differs from the defaults (visible, enabled, a normal item) is sent.
    static func props(_ item: TrayMenuItem) -> [String: DBusValue] {
        if item.separator { return ["type": .string("separator")] }
        // Underscores mark mnemonics in dbusmenu labels; a literal one is doubled.
        var p: [String: DBusValue] = ["label": .string(item.label.replacingOccurrences(of: "_", with: "__"))]
        if !item.enabled { p["enabled"] = .bool(false) }
        if let icon = item.icon { p["icon-name"] = .string(icon) }
        if !item.children.isEmpty { p["children-display"] = .string("submenu") }
        return p
    }

    private func sorted(_ props: [String: DBusValue], only names: [String] = []) -> [(String, DBusValue)] {
        props.filter { names.isEmpty || names.contains($0.key) }.sorted { $0.key < $1.key }
    }

    /// `(ia{sv}av)`, `depth` levels down (-1: all). Under `lock`.
    private func layout(_ id: Int32, depth: Int, names: [String]) -> DBusValue {
        let node = nodes[id]!
        let children = depth == 0 ? [] : node.children.map { DBusValue.variant(layout($0, depth: depth - 1, names: names)) }
        return .structure([.int32(id), .vardict(sorted(node.props, only: names)), .array(.variant, children)])
    }

    /// What a dbusmenu client sees: the interface below plus the standard ones the connection adds.
    public var interface: DBusInterface {
        func ints(_ v: DBusValue) -> [Int32] { (v.elements ?? []).compactMap { if case .int32(let i) = $0 { return i }; return nil } }
        func strings(_ v: DBusValue) -> [String] { (v.elements ?? []).compactMap(\.string) }
        func int(_ v: DBusValue) -> Int32 { if case .int32(let i) = v { return i }; return -1 }
        return DBusInterface(Self.interfaceName, methods: [
            DBusMethod("GetLayout", in: [("parentId", .int32), ("recursionDepth", .int32), ("propertyNames", .array(.string))],
                       out: [("revision", .uint32), ("layout", Self.layoutType)]) { [self] m in
                lock.lock(); defer { lock.unlock() }
                let parent = int(m.body[0])
                guard nodes[parent] != nil else { throw DBusError.invalidArgs("No menu item \(parent)") }
                return [.uint32(revision), layout(parent, depth: Int(int(m.body[1])), names: strings(m.body[2]))]
            },
            DBusMethod("GetGroupProperties", in: [("ids", .array(.int32)), ("propertyNames", .array(.string))],
                       out: [("properties", .array(Self.itemProps))]) { [self] m in
                lock.lock(); defer { lock.unlock() }
                let names = strings(m.body[1])
                let wanted = ints(m.body[0])
                let list = wanted.isEmpty ? nodes.keys.sorted() : wanted
                return [.array(Self.itemProps, list.compactMap { id in
                    nodes[id].map { .structure([.int32(id), .vardict(sorted($0.props, only: names))]) }
                })]
            },
            DBusMethod("GetProperty", in: [("id", .int32), ("name", .string)], out: [("value", .variant)]) { [self] m in
                lock.lock(); defer { lock.unlock() }
                let id = int(m.body[0]), name = m.body[1].string ?? ""
                guard let node = nodes[id] else { throw DBusError.invalidArgs("No menu item \(id)") }
                guard let v = node.props[name] else { throw DBusError.invalidArgs("Item \(id) has no property \(name)") }
                return [.variant(v)]
            },
            DBusMethod("Event", in: [("id", .int32), ("eventId", .string), ("data", .variant), ("timestamp", .uint32)]) { [self] m in
                guard event(int(m.body[0]), m.body[1].string ?? "") else { throw DBusError.invalidArgs("No menu item \(int(m.body[0]))") }
                return []
            },
            DBusMethod("EventGroup", in: [("events", .array(.structure([.int32, .string, .variant, .uint32])))], out: [("idErrors", .array(.int32))]) { [self] m in
                let errors = (m.body[0].elements ?? []).compactMap { e -> Int32? in
                    guard let f = e.fields, f.count == 4 else { return nil }
                    return event(int(f[0]), f[1].string ?? "") ? nil : int(f[0])
                }
                return [.array(.int32, errors.map(DBusValue.int32))]
            },
            DBusMethod("AboutToShow", in: [("id", .int32)], out: [("needUpdate", .bool)]) { [self] _ in
                [.bool(refreshBeforeShowing())]
            },
            DBusMethod("AboutToShowGroup", in: [("ids", .array(.int32))], out: [("updatesNeeded", .array(.int32)), ("idErrors", .array(.int32))]) { [self] m in
                let asked = ints(m.body[0])
                let changed = refreshBeforeShowing()
                lock.lock(); defer { lock.unlock() }
                let known = asked.filter { nodes[$0] != nil }
                return [.array(.int32, changed ? known.map(DBusValue.int32) : []),
                        .array(.int32, asked.filter { nodes[$0] == nil }.map(DBusValue.int32))]
            },
        ], properties: [
            DBusProperty("Version", .uint32) { .uint32(3) },
            DBusProperty("TextDirection", .string) { .string("ltr") },
            DBusProperty("Status", .string) { .string("normal") },
            DBusProperty("IconThemePath", .array(.string)) { .strings([]) },
        ], signals: [
            DBusSignal("ItemsPropertiesUpdated", [("updatedProps", .array(Self.itemProps)), ("removedProps", .array(.structure([.int32, .array(.string)])))]),
            DBusSignal("LayoutUpdated", [("revision", .uint32), ("parent", .int32)]),
            DBusSignal("ItemActivationRequested", [("id", .int32), ("timestamp", .uint32)]),
        ])
    }

    /// False when the id isn't in the current menu. Only "clicked" on an enabled item with an action does anything.
    func event(_ id: Int32, _ kind: String) -> Bool {
        lock.lock()
        let node = nodes[id]
        lock.unlock()
        guard let node else { return false }
        if kind == "clicked", node.props["enabled"] != .bool(false), let a = node.action { onClick(a) }
        return true
    }

    private func refreshBeforeShowing() -> Bool {
        let before = currentRevision
        onAboutToShow()
        return currentRevision != before
    }
}
