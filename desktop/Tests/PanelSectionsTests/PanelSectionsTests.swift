import Foundation
import MopsyCore
import MopsyKit
import MopsyPanel
import PanelSections
import Testing

@Suite struct PanelSectionsTests {
    static func demo() -> Panel.Snapshot {
        let p = Panel(registry: PanelDemo.registry(), settings: { Settings() }, journal: nil, pending: PanelDemo.pending(),
                      tasks: PanelDemo.tasks(), machine: PanelDemo.machine())
        // The demo's plugins answer at once; wait for the first background pass.
        for _ in 0..<100 {
            let s = p.snapshot()
            if s.resources != nil && !s.scanning { return s }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return p.snapshot()
    }

    @Test func sectionsFollowTheMenuBarPanelsOrder() {
        let sections = Sections.build(Self.demo())
        #expect(sections.map(\.id) == ["leftovers", "jobs", "ai", "containers", "disk"])
        let leftovers = sections[0]
        #expect(leftovers.rows.count == 3 && leftovers.cleanAll.count == 3)
        #expect(leftovers.cleanAllBytes == leftovers.rows.reduce(0) { $0 + $1.memory })
        // Largest first, with the rule's reasons as the why line.
        #expect(leftovers.rows.map(\.memory) == leftovers.rows.map(\.memory).sorted(by: >))
        #expect(leftovers.rows[0].why?.isEmpty == false && !leftovers.rows[0].blocked)
        // Agent-registered tasks join the AI section, without actions.
        let ai = sections.first { $0.id == "ai" }!
        #expect(ai.rows.contains { $0.id.hasPrefix("task:") && $0.actions.isEmpty })
        // Caches show their disk size.
        #expect(sections.first { $0.id == "disk" }!.rows.allSatisfy { !$0.cost.isEmpty && $0.memory == 0 })
    }

    @Test func emptyUntilTheFirstCollection() {
        var s = Self.demo()
        s.resources = nil
        // Tasks agents registered don't wait for a collection.
        #expect(Sections.build(s).map(\.id) == ["ai"])
        s.tasks = []
        #expect(Sections.build(s).isEmpty)
        s.resources = []
        #expect(Sections.build(s).isEmpty)
    }

    @Test func infoOnlyLeftoversAreShownButNotCleanedUpAll() throws {
        var s = Self.demo()
        let i = try #require(s.resources?.firstIndex { $0.plugin == "leftovers" })
        s.resources![i].suggestion = Suggestion(rule: "x", strength: .info, reasons: ["hint"])
        let sec = try #require(Sections.build(s).first { $0.id == "leftovers" })
        #expect(sec.rows.count == 3 && sec.cleanAll.count == 2)
        #expect(!sec.cleanAll.contains(s.resources![i].id))
    }

    @Test func appsAreCutToTheLargest() {
        var s = Self.demo()
        s.resources = (0..<14).map { n in
            Resource(plugin: "apps", localID: "\(n)", kind: .app, title: "App \(n)", subtitle: nil, owner: .user, state: .running,
                     cost: Cost(memory: UInt64(n + 1) << 20), actions: [])
        }
        let apps = Sections.build(s).first { $0.id == "apps" }!
        #expect(apps.rows.count == Sections.appLimit && apps.more == 4 && apps.rows[0].title == "App 13")
        #expect(apps.note != nil)
    }

    @Test func headerShowsTheDiagnosis() {
        let h = Sections.header(Self.demo())
        #expect(h.memory.fraction > 0.8 && h.memory.level != .ok)
        #expect(h.swap.value.contains("/") && h.paging.fraction > 0)
        // The demo machine is swapping: the headline is the risk, not just the pressure.
        #expect(h.detail != nil && h.level >= .warning)
        #expect(h.percent == Int((Demo.stats.memoryFraction * 100).rounded()))
    }

    @Test func confirmationsMatchTheRiskTiers() {
        let s = Self.demo()
        let rows = Sections.build(s).flatMap(\.rows)
        let actions = rows.flatMap(\.actions)
        // Pause and unload are reversible: no question. End, stop and clean are restartable: asked first.
        #expect(actions.first { $0.id == "pause" }?.needsConfirmation == false)
        #expect(actions.first { $0.id == "unload" }?.needsConfirmation == false)
        let asked = actions.filter { ["end", "stop", "clean"].contains($0.id) }
        #expect(!asked.isEmpty && asked.allSatisfy { $0.needsConfirmation })
        let row = rows.first { $0.actions.contains { $0.id == "end" } }!
        let c = Sections.confirmation(row.actions.first { $0.id == "end" }!, on: row)
        #expect(c.question.contains(row.title) && !c.destructive)
        let force = Sections.Action(id: "force", title: "Force quit", risk: .destructive, riskLabel: RiskTier.destructive.label)
        #expect(Sections.confirmation(force, on: row).destructive)
    }

    @Test func onlyDestructiveRequestsAskBeforeApproving() {
        let r = Sections.requests(Self.demo())
        #expect(r.count == 1 && !r[0].needsConfirmation && r[0].title.contains("next dev"))
        var bad = r[0]
        bad.risk = .destructive
        #expect(bad.needsConfirmation && Sections.confirmation(bad).destructive)
    }

    @Test func summarizesSeveralCleanUps() {
        let ok = ActionOutcome(.done, "ok", freedBytes: 1 << 30), failed = ActionOutcome(.failed, "no")
        #expect(Sections.summary([ok]) == "ok")
        let text = Sections.summary([ok, ok, failed])
        #expect(text.contains("2") && text.contains("1"))
    }

    // MARK: Servers

    @Test func serversFromTheHub() {
        let hub = PanelDemo.hub()
        hub.refreshAll()
        let list = Servers.servers(hub.hosts())
        #expect(list.map(\.name).sorted() == ["ci-runner", "gpu-box", "staging"])
        let gpu = list.first { $0.name == "gpu-box" }!
        #expect(gpu.status == "ok" && gpu.leftovers > 0 && gpu.pending == 1 && gpu.memoryTotal > 0)
        #expect(gpu.summary.contains("\(gpu.leftovers)"))
        let staging = list.first { $0.name == "staging" }!
        #expect(staging.status == "error" && staging.level == .critical && staging.summary.contains("timed out"))
    }

    @Test func openedServerListsRequestsThenLeftovers() throws {
        let hub = PanelDemo.hub()
        let (status, state) = try hub.call("gpu-box", "/api/state", body: nil)
        #expect(status == 200)
        var items = Servers.items(state)
        for _ in 0..<50 where items.count < 2 {
            Thread.sleep(forTimeInterval: 0.05)
            items = Servers.items(try hub.call("gpu-box", "/api/state", body: nil).1)
        }
        guard case .request(let agent) = items.first?.kind else { Issue.record("no request first"); return }
        #expect(agent == "Claude Code")
        let leftover = try #require(items.first { if case .leftover = $0.kind { return true }; return false })
        // Ending a leftover on a server always asks; approving a restartable request doesn't.
        #expect(Servers.needsConfirmation(leftover, approve: true) && !Servers.needsConfirmation(items[0], approve: true))
        let (path, body) = Servers.request(for: leftover)
        #expect(path == "/api/act" && body["confirmed"] as? Bool == true && body["action"] as? String == "end")
        #expect(Servers.request(for: items[0], approve: false).path == "/api/deny")
        // The call the button makes, on the made-up server: it pretends, and says so.
        let reply = try hub.call("gpu-box", path, body: body).1
        #expect(Servers.message(reply).isEmpty == false)
    }
}
