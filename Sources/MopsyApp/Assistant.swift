import AppKit
import MopsyKit
import MopsySteward
import SwiftUI
import MopsyCore

/// The assistant's window: conversations kept across launches, each answer with what it looked at and the actions
/// it suggests as buttons. Questions typed in the panel continue here.
final class AssistantModel: ObservableObject {
    let app: AppModel
    let store: ConversationStore
    @Published private(set) var conversations: [Conversation] = []
    @Published var selected: String?
    @Published private(set) var busy = false
    /// What it is doing right now, for the live "looking at …" lines.
    @Published private(set) var liveSteps: [Step] = []
    /// The answer as it streams in.
    @Published private(set) var liveText = ""
    /// Suggestions already acted on, by id, with the outcome.
    @Published private(set) var done: [String: String] = [:]
    /// The coordination log: agents held back, told or given room.
    @Published private(set) var events: [StewardEvent] = []
    private var cancelled = false
    let log: StewardLog
    /// The sidebar row for the coordination log.
    static let logID = "steward-log"

    init(app: AppModel, store: ConversationStore = ConversationStore(), log: StewardLog = StewardLog()) {
        self.app = app
        self.store = store
        self.log = log
        reload()
        selected = conversations.first?.id
    }

    func reloadLog() { events = log.recent(150) }

    /// A message from the user to one agent session.
    func tell(_ r: Resource, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Steward.tell(session: r.localID, name: r.title, text: t, from: "the user", log: log)
        reloadLog()
    }

    var current: Conversation? { selected.flatMap { id in conversations.first { $0.id == id } } }

    func reload() { conversations = store.all }

    func newChat() { selected = nil; liveSteps = [] }

    func delete(_ id: String) {
        store.delete(id)
        if selected == id { selected = nil }
        reload()
    }

    func ask(_ question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        let conv = current ?? store.start(q)
        let history = conv.history
        store.append(Turn(role: .user, text: q), to: conv.id)
        selected = conv.id
        reload()
        busy = true
        cancelled = false
        liveSteps = []
        liveText = ""
        let steward = app.steward
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let turn: Turn
            do {
                let a = try steward.ask(q, history: history, onStep: { step in
                    DispatchQueue.main.async { self?.liveSteps.append(step) }
                }, onText: { text in
                    DispatchQueue.main.async { self?.liveText = text }
                }, isCancelled: { self?.cancelled ?? true })
                turn = Turn(role: .assistant, text: a.text, steps: a.trail, suggestions: a.suggestions, tokens: a.tokens)
            } catch {
                turn = Turn(role: .assistant, text: "", error: "\(error)")
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.store.append(turn, to: conv.id)
                self.busy = false
                self.liveSteps = []
                self.liveText = ""
                self.reload()
                self.app.pollAgentRequestsSoon()  // show any request it just made
            }
        }
    }

    func stop() { cancelled = true }

    func perform(_ s: SuggestedAction) {
        app.act(suggested: s) { [weak self] o in self?.done[s.id] = o.message }
    }
}

struct AssistantView: View {
    @ObservedObject var model: AssistantModel
    @ObservedObject var app: AppModel
    let openSettings: () -> Void
    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    /// "5 min ago", in Mopsy's language rather than the system's.
    static func when(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: L10n.current.tag)
        f.unitsStyle = .short
        return Date().timeIntervalSince(d) < 60 ? tr("刚刚", "just now") : f.localizedString(for: d, relativeTo: Date())
    }

    private var examples: [String] {
        [tr("为什么卡？", "Why is it slow?"), tr("能腾出多少内存？怎么腾？", "How much memory can I free, and how?"),
         tr("哪些可以放心清理？", "What is safe to clean up?"), tr("我的 AI agent 们在跑什么、占多少？", "What are my AI agents running, and what does it cost?")]
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selected) {
                Label(tr("Agent 协调", "Agent coordination"), systemImage: "person.2.wave.2").tag(AssistantModel.logID)
                ForEach(model.conversations) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title).lineLimit(1)
                        Text(Self.when(c.updated)).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(c.id)
                    .contextMenu { Button(tr("删除", "Delete"), role: .destructive) { model.delete(c.id) } }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            .toolbar {
                Button { model.newChat(); inputFocused = true } label: { Label(tr("新对话", "New chat"), systemImage: "square.and.pencil") }
                    .help(tr("新对话", "New chat"))
            }
        } detail: {
            VStack(spacing: 0) {
                if model.selected == AssistantModel.logID {
                    CoordinationView(model: model, app: app, openSettings: openSettings)
                } else if !app.settings.assistantEnabled {
                    setup
                } else {
                    transcript
                    Divider()
                    input
                }
            }
            .frame(minWidth: 440)
        }
        .frame(minWidth: 680, minHeight: 460)
    }

    private var setup: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: 32)).foregroundStyle(.tint)
            Text(tr("助手还没开启", "The assistant is off")).font(.title3.weight(.semibold))
            Text(tr("接入你自己的模型（OpenAI 或 Anthropic 格式，或本地的 Ollama / LM Studio）后，就能在这里问它这台 Mac 为什么卡、该清理什么，它给的建议可以直接点按钮执行。",
                    "Connect your own model (OpenAI or Anthropic format, or a local Ollama / LM Studio) and ask here why this Mac is slow or what to clean; its suggestions come as buttons you can press."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
            Button(tr("去设置 → AI", "Open Settings → AI"), action: openSettings).controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let c = model.current {
                        ForEach(c.turns) { t in TurnView(turn: t, model: model).id(t.id) }
                    } else if !model.busy {
                        emptyState
                    }
                    let mine = app.agentRequests.filter { $0.agent == Steward.agentName }
                    if !mine.isEmpty {
                        AgentRequestsSection(requests: mine, approve: { app.approve($0) }, deny: { app.deny($0) })
                    }
                    if model.busy {
                        VStack(alignment: .leading, spacing: 8) {
                            if !model.liveText.isEmpty { Markdown(text: model.liveText) }
                            LiveSteps(steps: model.liveSteps, stop: model.stop)
                        }.id("live")
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: model.current?.turns.count) { _ in
                if let last = model.current?.turns.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            .onChange(of: model.liveSteps.count) { _ in withAnimation { proxy.scrollTo("live", anchor: .bottom) } }
            .onChange(of: model.liveText.count / 200) { _ in proxy.scrollTo("live", anchor: .bottom) }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("问问 Mopsy", "Ask Mopsy")).font(.title3.weight(.semibold))
            Text(tr("它会先看一眼这台 Mac 现在的状况再回答；建议的操作会变成按钮，点了才会执行，并且和面板里一样先确认。",
                    "It looks at this Mac as it is right now before answering. Suggested actions become buttons; nothing runs until you press one, with the same confirmation as in the panel."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(examples, id: \.self) { e in
                Button { model.ask(e) } label: { Label(e, systemImage: "text.bubble") }.buttonStyle(.link)
            }
        }
    }

    private var input: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(tr("问点什么…（⌘↩ 发送）", "Ask something… (⌘↩ to send)"), text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused($inputFocused)
                .onSubmit(send)
            if model.busy {
                Button(tr("停止", "Stop"), action: model.stop)
            } else {
                Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 20)) }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help(tr("发送", "Send"))
            }
        }
        .padding(12)
        .onAppear { inputFocused = true }
    }

    private func send() {
        let q = draft
        draft = ""
        model.ask(q)
    }
}

/// The agents running here, a way to leave each a message, and what the steward did.
private struct CoordinationView: View {
    @ObservedObject var model: AssistantModel
    @ObservedObject var app: AppModel
    let openSettings: () -> Void
    @State private var writingTo: String?
    @State private var draft = ""

    private var sessions: [Resource] { app.aiResources.filter { $0.plugin == "ai-agents" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Agent 协调", "Agent coordination")).font(.title3.weight(.semibold))
                    Text(tr("装了 Mopsy hook 的 Claude Code 和 Codex，在内存快用完时跑重活会先经过这里：按你的设置提醒、拦下或先腾内存，有空间了再通知它们。你也可以给某个会话留话，它下一次调用 Mopsy 时会收到。",
                            "Claude Code and Codex with Mopsy's hooks check here before heavy work when memory is nearly gone: told, held back or given room as you set, and told when there is room again. You can also leave a session a message; it gets it the next time it calls Mopsy."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text(tr("当前设置：", "Now: ") + modeLabel).font(.caption).foregroundStyle(.secondary)
                        Button(tr("修改…", "Change…"), action: openSettings).buttonStyle(.link).font(.caption)
                    }
                }
                Text(tr("正在运行的会话", "Sessions running")).font(.headline)
                if sessions.isEmpty { Text(tr("现在没有在运行的 AI agent 会话。", "No AI agent sessions are running.")).foregroundStyle(.secondary) }
                ForEach(sessions, id: \.id) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).fontWeight(.medium)
                                if let sub = r.subtitle { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                            Text(formatBytes(r.cost.memory)).monospacedDigit().foregroundStyle(.secondary)
                            Button(tr("留言…", "Message…")) { writingTo = r.id; draft = "" }
                        }
                        if writingTo == r.id {
                            HStack {
                                TextField(tr("比如：先别跑大构建，等内存缓下来", "e.g. hold off big builds until memory settles"), text: $draft)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { model.tell(r, draft); writingTo = nil }
                                Button(tr("发送", "Send")) { model.tell(r, draft); writingTo = nil }.disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                                Button(tr("取消", "Cancel")) { writingTo = nil }
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                Text(tr("最近的记录", "Recent")).font(.headline)
                if model.events.isEmpty {
                    Text(tr("还没有。运行 mopsy mcp install 给 Claude Code 和 Codex 装上 Mopsy 的 hook 之后，这里会记下被拦下或放行的重活。",
                            "Nothing yet. Once mopsy mcp install has added Mopsy's hooks to Claude Code and Codex, heavy work held back or let through shows up here."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(model.events) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: icon(e.kind)).foregroundStyle(color(e.kind)).frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.summary).textSelection(.enabled)
                            if let c = e.command { Text(c).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer()
                        Text(AssistantView.when(e.at)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { model.reloadLog() }
    }

    private var modeLabel: String {
        switch app.settings.stewardMode {
        case .remind: return tr("只提醒", "only tell")
        case .hold: return tr("先拦下，有空间了再通知", "hold back, tell when there is room")
        case .free: return tr("先腾出内存再放行", "make room, then let it run")
        }
    }

    private func icon(_ k: StewardEvent.Kind) -> String {
        switch k {
        case .held: return "hand.raised"
        case .reminded: return "exclamationmark.bubble"
        case .freed: return "arrow.down.circle"
        case .resumed: return "play.circle"
        case .message: return "text.bubble"
        }
    }

    private func color(_ k: StewardEvent.Kind) -> Color {
        switch k {
        case .held: return .orange
        case .freed, .resumed: return .green
        default: return .secondary
        }
    }
}

/// One question or answer. Answers render their Markdown, say what they looked at, and carry their suggestions.
private struct TurnView: View {
    let turn: Turn
    @ObservedObject var model: AssistantModel
    @State private var showSteps = false

    var body: some View {
        if turn.role == .user {
            HStack {
                Spacer(minLength: 60)
                Text(turn.text).textSelection(.enabled)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let e = turn.error {
                    Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                } else {
                    Markdown(text: turn.text)
                }
                if !turn.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(turn.suggestions) { s in SuggestionRow(s: s, outcome: model.done[s.id]) { model.perform(s) } }
                    }
                }
                let looked = turn.steps.filter { $0.tool != "suggest_action" }
                if !looked.isEmpty {
                    DisclosureGroup(isExpanded: $showSteps) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(looked.enumerated()), id: \.offset) { _, s in
                                Text("· " + s.label + (s.detail.isEmpty || s.tool == "request_action" ? "" : "  (\(s.detail))"))
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }
                    } label: {
                        Text(tr("查看了 \(looked.count) 项", "Looked at \(plural(looked.count, "thing", "things"))")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct SuggestionRow: View {
    let s: SuggestedAction
    let outcome: String?
    let run: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).fontWeight(.medium).lineLimit(1)
                let meta = [s.memory > 0 ? formatBytes(s.memory) : nil, s.reason.isEmpty ? nil : s.reason].compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                if let outcome { Text(outcome).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button(s.actionTitle + (s.risk >= RiskTier.restartable.rawValue ? "…" : ""), action: run)
                .disabled(outcome != nil)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// What it is doing while it thinks.
private struct LiveSteps: View {
    let steps: [Step]
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(steps.last?.label ?? tr("正在想…", "Thinking…")).foregroundStyle(.secondary)
                Spacer()
                Button(tr("停止", "Stop"), action: stop).controlSize(.small)
            }
            ForEach(Array(steps.dropLast().enumerated()), id: \.offset) { _, s in
                Text("✓ " + s.label).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Markdown as the model writes it: paragraphs, lists and headings line by line, inline styles within each line.
struct Markdown: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let t): inline(t).font(.headline)
                case .bullet(let t, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        inline(t)
                    }.padding(.leading, CGFloat(level) * 14)
                case .numbered(let n, let t):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(n).foregroundStyle(.secondary).monospacedDigit()
                        inline(t)
                    }
                case .code(let t):
                    Text(t).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                case .paragraph(let t): inline(t)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func inline(_ s: String) -> Text {
        let a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        return Text(a)
    }

    enum Block { case heading(String), bullet(String, Int), numbered(String, String), code(String), paragraph(String) }

    var blocks: [Block] { Self.parse(text) }

    static func parse(_ text: String) -> [Block] {
        var out: [Block] = [], para: [String] = [], code: [String]? = nil
        func flush() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para = [] } }
        for raw in text.components(separatedBy: "\n") {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(raw); continue }
            let indent = raw.prefix { $0 == " " }.count
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("#") {
                flush(); out.append(.heading(String(line.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces))); continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flush(); out.append(.bullet(String(line.dropFirst(2)), min(indent / 2, 3))); continue
            }
            if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty,
               line[line.index(after: dot)...].hasPrefix(" ") {
                flush(); out.append(.numbered(String(line[...dot]), String(line[line.index(dot, offsetBy: 2)...]))); continue
            }
            para.append(line)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        return out
    }
}
