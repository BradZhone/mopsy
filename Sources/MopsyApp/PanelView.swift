import MopsyKit
import SwiftUI
import MopsyCore

struct PanelView: View {
    @ObservedObject var model: AppModel
    let openSettings: (AppModel.SettingsTab?) -> Void
    var openAssistant: (String?) -> Void = { _ in }
    let quit: () -> Void
    @State private var expanded: String?
    @State private var showAllInfo = ProcessInfo.processInfo.environment["MOPSY_EXPAND_INFO"] == "1"
    @State private var listHeight: CGFloat = 0

    /// The panel must never be taller than the screen: an NSPopover that no longer fits below its icon is
    /// moved to wherever it does fit, which made it jump sideways when 仅提示 was expanded.
    private var listMaxHeight: CGFloat {
        let screen = NSScreen.screens.map(\.visibleFrame.height).min() ?? 800
        if ProcessInfo.processInfo.environment["MOPSY_FULL_LIST"] == "1" { return 4000 }
        return max(220, screen - 360 - (model.menuBarHidden ? 170 : 0))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.menuBarHidden { menuBarHint.padding([.horizontal, .top], 12) }
            SystemHeader(model: model).padding(12)
            Divider()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    let risk = model.memoryRisk
                    if model.settings.assistantEnabled {
                        AskBox(model: model, open: openAssistant).padding([.horizontal, .top], 12)
                    }
                    if !model.agentRequests.isEmpty {
                        AgentRequestsSection(requests: model.agentRequests, approve: { model.approve($0) }, deny: { model.deny($0) })
                            .padding([.horizontal, .top], 12)
                    }
                    if risk.level != .none {
                        RiskBox(risk: risk, cleanable: model.cleanable, idle: model.idleContainerGroups,
                                top: Array(model.allApps.prefix(3)), jobs: model.jobs).padding([.horizontal, .top], 12)
                    }
                    if (risk.level != .none && !model.jobs.isEmpty) || !model.paused.isEmpty {
                        JobsSection(jobs: model.jobs, paused: model.paused,
                                    pause: { model.pause($0) }, end: { model.end($0) },
                                    resume: { model.resume($0) }, endPaused: { model.end($0) }).padding([.horizontal, .top], 12)
                    }
                    // What can be cleaned comes right after "why it's slow", ahead of the longer lists.
                    cleanSection.padding([.horizontal, .top], 12)
                    Divider().padding(.top, 12)
                    AppsSection(apps: model.allApps, growth: model.growth, tasksShownAbove: !model.jobs.isEmpty,
                                terminate: { model.terminate($0) }, forceTerminate: { model.terminate($0, force: true) }).padding(12)
                    if !model.aiResources.isEmpty || !model.agentTasks.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            PluginSection(title: tr("AI 工具", "AI tools"), note: tr("会话和本地模型；内存已算在上面的 App 里", "Sessions and local models; memory counted in apps above"),
                                          resources: model.aiResources, act: { model.act($0, $1) })
                            if !model.agentTasks.isEmpty { AgentTasksList(tasks: model.agentTasks) }
                        }.padding(12)
                    }
                    if !model.devResources.isEmpty {
                        Divider()
                        PluginSection(title: tr("开发服务与虚拟机", "Dev services and VMs"),
                                      note: tr("你启动的服务、模拟器和虚拟机，停掉就能腾出内存", "Services, simulators and VMs you started; stopping them frees memory"),
                                      resources: model.devResources, act: { model.act($0, $1) }).padding(12)
                    }
                    if model.diskResources.reduce(0, { $0 + ($1.cost.disk ?? 0) }) >= 1 << 30 {
                        Divider()
                        PluginSection(title: tr("磁盘：开发缓存", "Disk: developer caches"),
                                      note: tr("共 \(formatBytes(model.diskResources.reduce(0) { $0 + ($1.cost.disk ?? 0) }))，都能重建", "\(formatBytes(model.diskResources.reduce(0) { $0 + ($1.cost.disk ?? 0) })) in total, all rebuildable"),
                                      resources: model.diskResources, act: { model.act($0, $1) }).padding(12)
                    }
                    if model.settings.dockerEnabled, let d = model.docker {
                        Divider()
                        ContainersSection(status: d, idleHours: model.settings.dockerIdleHours, stopping: model.stoppingGroups,
                                          stop: { model.stopGroup($0) }).padding(12)
                    }
                    ServersSection(model: model.servers)
                    if !model.infoOnly.isEmpty {
                        Divider()
                        infoSection.padding(12)
                    }
                }
                .background(GeometryReader { g in Color.clear.preference(key: ListHeightKey.self, value: g.size.height) })
            }
            .frame(height: min(max(listHeight, 1), listMaxHeight))
            .onPreferenceChange(ListHeightKey.self) { listHeight = $0 }
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 9)
        }
        .frame(width: 440)
        .font(.system(size: 12))
    }

    private var menuBarHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(tr("菜单栏放不下，Mopsy 的图标被刘海挡住了", "The menu bar is full, so the notch is hiding Mopsy's icon"), systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
            Group {
                Text(tr("菜单栏图标太多时，macOS 会把放不下的藏起来。腾出位置，图标就会出现：", "When there are too many menu bar icons, macOS hides the ones that don't fit. Make room and the icon will appear:"))
                hintBullet(tr("退出几个不常用的菜单栏 App", "Quit a few menu bar apps you rarely use"))
                hintBullet(tr("或者按住 ⌘，把 Wi‑Fi、聚焦这类系统图标拖出菜单栏", "Or hold ⌘ and drag system icons such as Wi‑Fi and Spotlight out of the menu bar"))
                Text(tr("图标出现后，按住 ⌘ 把它往右拖，以后就不容易再被挤掉。", "Once the icon appears, hold ⌘ and drag it to the right so it is less likely to be pushed out again.")).padding(.top, 2)
                Text(tr("在那之前，按 ⌘ 空格搜「Mopsy」，就能打开这个窗口。", "Until then, press ⌘ Space and search for “Mopsy” to open this window.")).padding(.top, 2)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
    }

    private func hintBullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("•")
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.padding(.leading, 4)
    }

    private var cleanSection: some View {
        let items = model.cleanable
        let total = items.reduce(UInt64(0)) { $0 + $1.reclaimBytes }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(text: tr("可以清理", "Ready to clean"))
                if !items.isEmpty { Text(tr("约 \(formatBytes(total))", "about \(formatBytes(total))")).foregroundStyle(.secondary) }
                Spacer()
                if model.scanning { ProgressView().controlSize(.small) }
                if let t = model.lastScan { Text(relative(t)).foregroundStyle(.tertiary) }
            }
            if items.isEmpty {
                Text(model.lastScan == nil ? tr("正在扫描…", "Scanning…")
                     : model.memoryRisk.level != .none && !model.jobs.isEmpty
                     ? tr("没有残留进程。现在卡是因为上面这些正在跑的任务，它们不是垃圾，所以不会被自动清理。",
                          "No leftover processes. The slowdown comes from the running tasks above. They aren't junk, so they won't be cleaned automatically.")
                     : tr("没有发现需要清理的残留进程", "No leftover processes to clean"))
                    .foregroundStyle(.secondary).padding(.vertical, 4).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(items.prefix(8)) { f in row(f) }
                if items.count > 8 { Text(tr("还有 \(items.count - 8) 项，先清理上面的再看", "\(items.count - 8) more. Clean the ones above first.")).foregroundStyle(.secondary) }
            }
        }
    }

    private var infoSection: some View {
        let items = model.infoOnly
        return VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { showAllInfo.toggle() } } label: {
                HStack {
                    Image(systemName: showAllInfo ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                    SectionTitle(text: tr("仅提示", "Info only"))
                    Text(tr("\(items.count) 项", "\(plural(items.count, "item", "items"))")).foregroundStyle(.secondary)
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if showAllInfo { ForEach(items.prefix(12)) { f in row(f) } }
        }
    }

    private func row(_ f: Finding) -> some View {
        FindingRow(finding: f, mode: model.settings.mode(f.rule), busy: model.busy.contains(f.id), auto: model.autoStatus[f.id],
                   expanded: Binding(get: { expanded == f.id }, set: { expanded = $0 ? f.id : nil }),
                   clean: { model.clean([f]) },
                   forceClean: { confirmForce(f) },
                   ignoreOnce: { model.ignore(f, always: false) },
                   ignoreAlways: { model.ignore(f, always: true) })
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let t = model.toast {
                Text(t).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let v = model.updateAvailable {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle").foregroundStyle(.tint)
                    Text(tr("有新版本 \(v)：在终端运行 mopsy update（Homebrew：brew upgrade --cask mopsy）", "Mopsy \(v) is available: run mopsy update (Homebrew: brew upgrade --cask mopsy)"))
                        .font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2)
                    Spacer(minLength: 4)
                    Button(tr("看看新功能", "What’s new")) {
                        NSWorkspace.shared.open(URL(string: "https://github.com/BradZhone/mopsy/releases/tag/v\(v)")!)
                    }.controlSize(.small)
                }
            }
            HStack(spacing: 10) {
                Button(tr("全部清理 \(model.cleanable.count) 项", "Clean All (\(model.cleanable.count))")) { confirmCleanAll() }
                    .disabled(model.cleanable.isEmpty)
                    .keyboardShortcut(.defaultAction)
                Spacer()
                IconButton(symbol: "arrow.clockwise", help: tr("立即扫描", "Scan now")) { model.scan() }
                if model.pausedUntil != nil {
                    IconButton(symbol: "play.fill", help: tr("恢复自动清理", "Resume auto-clean")) { model.pause(hours: nil) }
                } else {
                    IconButton(symbol: "pause.fill", help: tr("暂停自动清理 1 小时", "Pause auto-clean for 1 hour")) { model.pause(hours: 1) }
                }
                IconButton(symbol: "clock.arrow.circlepath", help: tr("清理记录", "Cleanup history")) { openSettings(.history) }
                IconButton(symbol: "gearshape", help: tr("设置", "Settings")) { openSettings(nil) }
                IconButton(symbol: "power", help: tr("退出 Mopsy", "Quit Mopsy")) { quit() }
            }
            statusLine
        }
    }

    private var statusLine: some View {
        let auto = model.settings.ruleModes.values.filter { $0 == .auto }.count
        let rules = plural(auto, "rule", "rules")
        var text = auto == 0 ? tr("自动清理：未开启（在设置里把规则设成「自动」）", "Auto-clean: off (set rules to “Auto” in Settings)")
            : model.settings.shadowMode ? tr("自动清理：\(auto) 条规则处于影子模式，只记录不动手", "Auto-clean: \(rules) in shadow mode, logging only")
            : tr("自动清理：\(auto) 条规则已开启", "Auto-clean: on for \(rules)")
        if auto > 0 && model.pendingAutoCount > 0 {
            text += tr(" · \(model.pendingAutoCount) 项等闲置够久后自动清理",
                       " · \(plural(model.pendingAutoCount, "item", "items")) will be cleaned once idle long enough")
        }
        if let p = model.pausedUntil {
            text += tr(" · 已暂停到 \(p.formatted(date: .omitted, time: .shortened))", " · paused until \(p.formatted(date: .omitted, time: .shortened))")
        }
        return Text(text).font(.system(size: 11)).foregroundStyle(.tertiary)
    }

    private func confirmCleanAll() {
        let items = model.cleanable
        let alert = NSAlert()
        let size = formatBytes(items.reduce(0) { $0 + $1.reclaimBytes })
        alert.messageText = tr("清理 \(items.count) 项，约 \(size)？", "Clean \(plural(items.count, "item", "items")), about \(size)?")
        alert.informativeText = items.prefix(10).map {
            tr("· \($0.displayName)（\($0.tree.count) 个进程）", "· \($0.displayName) (\(plural($0.tree.count, "process", "processes")))")
        }.joined(separator: "\n")
            + tr("\n\n每一项会先请它正常退出，5 秒内不退的再强制结束。清理记录可在「清理记录」里查看。",
                 "\n\nEach one is first asked to quit normally and is force-quit if it hasn't exited after 5 seconds. You can review what was cleaned in Cleanup History.")
        alert.addButton(withTitle: tr("清理", "Clean"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { model.clean(items) }
    }

    private func confirmForce(_ f: Finding) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = f.blockers.isEmpty ? tr("看不出它是不是还有用，确定清理？", "Can't tell whether it's still needed. Clean it?")
            : tr("它看起来还在被使用，仍然清理？", "It looks like it's still in use. Clean it anyway?")
        let why = f.blockers.isEmpty ? (f.needsConfirmReason.map { [$0] } ?? []) : f.blockers.map { "✗ \($0)" }
        alert.informativeText = "\(f.displayName)\n\(f.root.commandLine)\n\n" + why.joined(separator: "\n")
        alert.addButton(withTitle: tr("仍然清理", "Clean Anyway"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { model.clean([f]) }
    }
}

private struct ListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Header

private struct SystemHeader: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let s = model.stats
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("内存 \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory))", "Memory \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory))")).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                Spacer()
                PressurePill(level: s.pressure)
            }
            HStack(spacing: 14) {
                Metric(label: tr("App 内存", "App memory"), value: formatBytes(s.appMemory))
                Metric(label: tr("压缩", "Compressed"), value: formatBytes(s.compressed))
                Metric(label: "swap", value: s.swapTotal == 0 ? tr("未用", "none") : "\(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))")
                Metric(label: "CPU", value: String(format: "%.0f%%", model.cpu * 100))
                Metric(label: tr("换页", "Paging"), value: model.paging < 1_048_576 ? tr("很少", "low")
                       : tr("\(formatBytes(UInt64(model.paging)))/秒", "\(formatBytes(UInt64(model.paging)))/s"))
                    .help(tr("每秒在内存和磁盘 swap 之间搬动的数据量。持续超过十几 M/秒就会明显卡顿。",
                             "How much data moves between memory and swap on disk each second. Staying above 10–20M/s causes noticeable lag."))
            }
            Sparkline(samples: model.history, memoryColor: pressureColor(s.pressure)).frame(height: 34)
            HStack(spacing: 12) {
                Legend(color: pressureColor(s.pressure), text: tr("内存", "Memory"))
                Legend(color: .purple, text: "swap")
                Legend(color: .blue.opacity(0.6), text: "CPU")
                Spacer()
                Text(tr("最近 3 分钟", "Last 3 minutes")).foregroundStyle(.tertiary)
            }.font(.system(size: 10))
        }
    }
}

private struct Metric: View {
    let label: String, value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}

private struct PressurePill: View {
    let level: PressureLevel
    var body: some View {
        Text(tr("内存压力 \(level.label)", "Memory pressure: \(level.label)"))
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(pressureColor(level).opacity(0.18)))
            .foregroundStyle(pressureColor(level))
    }
}

func pressureColor(_ l: PressureLevel) -> Color { l == .critical ? .red : l == .warning ? .orange : .green }

private struct Legend: View {
    let color: Color, text: String
    var body: some View {
        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 10, height: 3); Text(text).foregroundStyle(.secondary) }
    }
}

private struct Sparkline: View {
    let samples: [AppModel.Sample]
    let memoryColor: Color
    var body: some View {
        Canvas { ctx, size in
            guard samples.count > 1 else { return }
            let n = 90.0
            func path(_ v: (AppModel.Sample) -> Double) -> Path {
                var p = Path()
                // Fills from the left while history is short, then scrolls; never piles up at the right edge.
                for (i, s) in samples.enumerated() {
                    let x = size.width * Double(i) / (n - 1)
                    let y = size.height * (1 - min(1, max(0, v(s)))) * 0.92 + 1
                    i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                }
                return p
            }
            ctx.stroke(path(\.cpu), with: .color(.blue.opacity(0.45)), lineWidth: 1)
            ctx.stroke(path(\.swap), with: .color(.purple), lineWidth: 1.5)
            ctx.stroke(path(\.memory), with: .color(memoryColor), lineWidth: 1.5)
        }
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.04)))
        .overlay(alignment: .trailing) {
            if samples.count < 30 {
                Text(tr("正在收集数据，3 分钟后填满", "Collecting data, full in 3 minutes")).font(.system(size: 10)).foregroundStyle(.tertiary).padding(.trailing, 8)
            }
        }
    }
}

// MARK: - Plugins

/// Resources from plugins without a section of their own: title, cost, and the actions the plugin offers.
/// Every button goes through the model to the broker, which asks for confirmation by risk tier.
struct PluginSection: View {
    let title: String
    let note: String?
    let resources: [Resource]
    let act: (Resource, ActionDescriptor) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { SectionTitle(text: title); if let note { Text(note).foregroundStyle(.tertiary).lineLimit(1) } }
            ForEach(resources.prefix(8)) { r in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        if let s = r.subtitle, !s.isEmpty { Text(s).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    if let cpu = r.cost.cpu, cpu >= 1 { Text("CPU \(Int(cpu))%").monospacedDigit().foregroundStyle(.secondary) }
                    if r.cost.memory > 0 { Text(formatBytes(r.cost.memory)).monospacedDigit() }
                    else if let d = r.cost.disk, d > 0 { Text(formatBytes(d)).monospacedDigit().foregroundStyle(.secondary) }
                    ForEach(r.actions, id: \.id) { a in
                        Button(a.risk >= .restartable ? a.title + "…" : a.title) { act(r, a) }.controlSize(.small)
                    }
                }
            }
        }
    }
}

// MARK: - Agents

/// "Ask Mopsy": a question here opens the assistant's window and continues there, with the conversation so far.
private struct AskBox: View {
    @ObservedObject var model: AppModel
    let open: (String?) -> Void
    @State private var question = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(.tint)
                TextField(tr("问 Mopsy：为什么卡？能腾出多少内存？", "Ask Mopsy: why is it slow? what can I free?"), text: $question)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { let q = question; question = ""; open(q) }
                Button { open(nil) } label: { Image(systemName: "bubble.left.and.bubble.right") }
                    .buttonStyle(.borderless).help(tr("打开对话窗口", "Open the chat window"))
            }
            if let reply = model.assistantReply {
                // What the assistant did on its own when memory ran low.
                Text(reply).font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Actions agents asked for over MCP that need the user. Approving runs it as the user's own action.
struct AgentRequestsSection: View {
    let requests: [PendingAction]
    let approve: (PendingAction) -> Void
    let deny: (PendingAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(.blue)
                Text(tr("Agent 请求你确认", "Agents are asking you")).font(.system(size: 12, weight: .semibold))
            }
            ForEach(requests) { p in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(tr("\(p.agent) 想\(p.actionTitle)「\(p.resourceTitle)」", "\(p.agent) asks: \(p.actionTitle) “\(p.resourceTitle)”"))
                            .fontWeight(.medium).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        Button(tr("拒绝", "Deny")) { deny(p) }.controlSize(.small)
                        Button(tr("批准", "Approve")) { approve(p) }.controlSize(.small).keyboardShortcut(.defaultAction)
                    }
                    Text((p.reason.map { tr("理由：\($0) · ", "Reason: \($0) · ") } ?? "") + p.risk.label)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.08)))
    }
}

/// Work agents registered before starting it.
private struct AgentTasksList: View {
    let tasks: [AgentTask]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("Agent 登记的任务", "Tasks agents registered")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(tasks) { t in
                HStack(spacing: 6) {
                    Text(t.name).lineLimit(1).truncationMode(.middle)
                    Text(t.agent).foregroundStyle(.tertiary).lineLimit(1)
                    if t.priority != .normal {
                        Text(t.priority == .low ? tr("低优先级", "low priority") : tr("高优先级", "high priority"))
                            .font(.system(size: 10)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    }
                    Spacer(minLength: 6)
                    if let b = t.expectedBytes { Text(tr("预计 \(formatBytes(b))", "expects \(formatBytes(b))")).foregroundStyle(.secondary).monospacedDigit() }
                }
            }
        }
    }
}

// MARK: - Apps

private struct AppsSection: View {
    let apps: [AppUsage]
    let growth: [GrowthAlert]
    let tasksShownAbove: Bool
    let terminate: (AppUsage) -> Void
    let forceTerminate: (AppUsage) -> Void
    @State private var expanded: String?

    var body: some View {
        let top = apps.first?.bytes ?? 1
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SectionTitle(text: tr("谁在占内存", "Memory by app"))
                Text(tasksShownAbove ? tr("不含上面列出的任务；含压缩和 swap 里的部分", "Excludes tasks above; incl. compressed and swap")
                     : tr("每个程序的总量，含压缩和 swap 里的部分", "Total per app, incl. compressed and swap")).foregroundStyle(.tertiary).lineLimit(1)
            }
            ForEach(apps.prefix(5)) { a in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Button { withAnimation(.easeOut(duration: 0.15)) { expanded = expanded == a.id ? nil : a.id } } label: {
                            Image(systemName: expanded == a.id ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .semibold)).frame(width: 10)
                        }.buttonStyle(.plain).disabled(a.otherUser || a.members.isEmpty)
                        Text(a.name).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(a.ownerGone ? Color.orange : a.otherUser ? Color.secondary : Color.primary)
                            .help(a.otherUser ? tr("其他用户（比如 root）运行的程序。Mopsy 不会动它，要释放内存需要在它自己的设置里退出或重启。",
                                                 "Run by another user (such as root). Mopsy won't touch it. To free its memory, quit or restart it from its own settings.") : "")
                        if a.processes > 1 { Text(tr("\(a.processes) 个进程", "\(a.processes) processes")).foregroundStyle(.tertiary).lineLimit(1).fixedSize() }
                        Spacer(minLength: 6)
                        GeometryReader { g in
                            RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.35))
                                .frame(width: max(2, g.size.width * CGFloat(Double(a.bytes) / Double(top))))
                        }.frame(width: 70, height: 6)
                        Text(formatBytes(a.bytes)).monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                    if expanded == a.id { actions(for: a) }
                }
            }
            ForEach(growth.prefix(3)) { g in
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
                    Text(tr("\(g.app.map { "\($0) · " } ?? "")\(g.name)：\(formatAge(g.over)) 内涨了 \(formatBytes(g.grown))，现在 \(formatBytes(g.to))",
                            "\(g.app.map { "\($0) · " } ?? "")\(g.name): up \(formatBytes(g.grown)) in \(formatAge(g.over)), now \(formatBytes(g.to))"))
                        .lineLimit(1).truncationMode(.middle)
                }
                .font(.system(size: 11)).foregroundStyle(.orange)
                .help(tr("持续增长可能是内存泄漏。重启这个程序通常能把内存还回来。进程 \(g.identity.pid)",
                     "Steady growth may be a memory leak. Restarting the program usually gives the memory back. PID \(g.identity.pid)"))
            }
        }
    }

    @ViewBuilder
    private func actions(for a: AppUsage) -> some View {
        if a.otherUser {
            Text(tr("这是其他用户或系统服务的进程，不能从这里结束。", "These processes belong to another user or a system service and can't be ended from here."))
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 18).fixedSize(horizontal: false, vertical: true)
        } else if a.members.isEmpty {
            Text(tr("没有读取到可操作的进程。", "Couldn't read any processes to act on."))
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 18)
        } else {
            HStack(spacing: 8) {
                Text(tr("结束前会先请求正常退出", "Asks them to quit normally first")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button(tr("退出…", "Quit…")) { terminate(a) }.controlSize(.small)
                Button(tr("强制结束…", "Force Quit…")) { forceTerminate(a) }.controlSize(.small)
                    .tint(.red).help(tr("直接结束这组进程，未保存的数据会丢失", "Ends these processes immediately. Unsaved data will be lost."))
            }
            .padding(.leading, 18).padding(.vertical, 3)
        }
    }
}

// MARK: - Memory risk

private struct RiskBox: View {
    let risk: MemoryRisk
    let cleanable: [Finding]
    let idle: [ContainerGroup]
    let top: [AppUsage]
    let jobs: [HeavyJob]

    var body: some View {
        let color: Color = risk.level == .critical ? .red : .orange
        VStack(alignment: .leading, spacing: 4) {
            Label(risk.headline, systemImage: "exclamationmark.triangle.fill").fontWeight(.semibold).foregroundStyle(color)
            Group {
                Text(risk.detail)
                if !actions.isEmpty {
                    Text(tr("能做的：", "What you can do:")).padding(.top, 2)
                    ForEach(actions, id: \.self) { a in
                        HStack(alignment: .firstTextBaseline, spacing: 5) { Text("•"); Text(a).fixedSize(horizontal: false, vertical: true) }
                            .padding(.leading, 4)
                    }
                }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.1)))
    }

    private var actions: [String] {
        var out: [String] = []
        if let j = jobs.first {
            out.append(tr("先暂停或结束下面正在跑的大任务，最大的是 \(j.name)\u{00A0}\(formatBytes(j.bytes))",
                          "Pause or end the big tasks running below. The largest is \(j.name)\u{00A0}\(formatBytes(j.bytes))"))
        }
        if !cleanable.isEmpty {
            let size = formatBytes(cleanable.reduce(0) { $0 + $1.reclaimBytes })
            out.append(cleanable.count == 1 ? tr("清理下面的 1 项残留，约 \(size)", "Clean the leftover below, about \(size)")
                                            : tr("清理下面的 \(cleanable.count) 项残留，约 \(size)", "Clean the \(cleanable.count) leftovers below, about \(size)"))
        }
        if let g = idle.first {
            out.append(tr("停掉闲置的容器「\(g.project)」，约 \(formatBytes(g.memory))", "Stop the idle containers in “\(g.project)”, about \(formatBytes(g.memory))"))
        }
        if !top.isEmpty {
            out.append(tr("退出或重启占得最多的：", "Quit or restart the biggest users: ")
                       + top.map { "\($0.name)\u{00A0}\(formatBytes($0.bytes))" }.joined(separator: tr("、", ", ")))
        }
        if let hint = risk.restartHint { out.append(hint) }
        return out
    }
}

// MARK: - Heavy tasks

private struct JobsSection: View {
    let jobs: [HeavyJob]
    let paused: [PausedJob]
    let pause: (HeavyJob) -> Void
    let end: (HeavyJob) -> Void
    let resume: (PausedJob) -> Void
    let endPaused: (PausedJob) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle(text: tr("正在拖慢电脑的任务", "Tasks slowing your Mac"))
                Text(tr("你自己在跑的，不是残留", "Started by you, not leftovers")).foregroundStyle(.tertiary).lineLimit(1)
            }
            ForEach(paused) { p in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                        Text(p.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(formatBytes(p.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        Button(tr("继续", "Resume"), action: { resume(p) }).controlSize(.small)
                        Button(tr("结束…", "End…"), action: { endPaused(p) }).controlSize(.small)
                    }
                    Text(([p.session.map { "tmux \($0)" }, projectLabel(p.cwd), tr("已暂停 \(formatAge(Date().timeIntervalSince(p.at)))", "paused \(formatAge(Date().timeIntervalSince(p.at)))")] as [String?])
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.orange).lineLimit(1)
                }
            }
            ForEach(jobs) { j in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(j.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(j.root.commandLine)
                        Spacer(minLength: 4)
                        Text(j.cpu.map { String(format: "CPU %.0f%%", $0) } ?? "CPU …").monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        Text(formatBytes(j.bytes)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        Button(tr("暂停…", "Pause…"), action: { pause(j) }).controlSize(.small)
                            .help(tr("先停下来，进度不丢，之后点「继续」接着跑", "Stops it for now without losing progress. Click Resume to carry on."))
                        Button(tr("结束…", "End…"), action: { end(j) }).controlSize(.small)
                    }
                    Text(([j.session.map { "tmux \($0)" }, projectLabel(j.root.cwd), tr("运行 \(formatAge(j.root.age))", "running \(formatAge(j.root.age))"),
                           j.members.count > 1 ? tr("\(j.members.count) 个进程", "\(j.members.count) processes") : nil] as [String?])
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if !jobs.isEmpty {
                Text(tr("「暂停」让它先停下、不再抢内存和 CPU，进度不会丢；退出 Mopsy 时会自动让它继续。",
                         "Pause stops a task from competing for memory and CPU without losing progress. Quitting Mopsy resumes it automatically."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Containers

private struct ContainersSection: View {
    let status: DockerStatus
    let idleHours: Double
    let stopping: Set<String>
    let stop: (ContainerGroup) -> Void
    @State private var open: Bool?

    var body: some View {
        let idle = status.groups.filter { $0.isIdle(after: idleHours) }
        let expanded = open ?? (!idle.isEmpty || !status.emulated.isEmpty)
        let cpu = status.groups.compactMap(\.cpu).reduce(0, +)
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open = !expanded } } label: {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                    SectionTitle(text: tr("容器", "Containers"))
                    Text(tr("\(status.engine) · \(status.running) 个在运行 · 虚拟机占 \(formatBytes(status.vmFootprint))",
                            "\(status.engine) · \(status.running) running · VM \(formatBytes(status.vmFootprint))"))
                        .foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    if !idle.isEmpty { Text(tr("\(idle.count) 组闲置", "\(plural(idle.count, "idle group", "idle groups"))")).foregroundStyle(.orange).fixedSize() }
                    else if status.running > 0 { Text(String(format: "CPU %.0f%%", cpu)).foregroundStyle(.tertiary).monospacedDigit() }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)

            if !status.emulated.isEmpty { EmulatedBox(items: status.emulated) }
            if expanded {
                if status.groups.isEmpty { Text(tr("没有容器在运行", "No containers running")).foregroundStyle(.secondary) }
                ForEach(status.groups) { g in
                    GroupRow(g: g, idle: g.isIdle(after: idleHours), stopping: stopping.contains(g.id)) { stop(g) }
                }
                if !status.groups.isEmpty {
                    Text(tr("「停止」会停掉这一组的全部容器，容器和里面的数据都会保留，之后可以在「清理记录」里一键重新启动。",
                         "Stop halts every container in the group. The containers and their data are kept, and you can start them again with one click in Cleanup History."))
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let d = status.disk { diskLine(d) }
            }
        }
    }

    private func diskLine(_ d: DiskUsage) -> some View {
        var parts = [tr("镜像 \(formatBytes(d.imagesTotal))，其中没有容器在用的 \(formatBytes(d.imagesUnused))",
                       "images \(formatBytes(d.imagesTotal)) (\(formatBytes(d.imagesUnused)) not used by any container)")]
        if d.stoppedContainers > 0 {
            parts.append(tr("已停止的容器 \(d.stoppedContainers) 个", "\(plural(d.stoppedContainers, "stopped container", "stopped containers"))"))
        }
        if d.volumesUnused > 0 { parts.append(tr("没在用的数据卷 \(formatBytes(d.volumesUnused))", "\(formatBytes(d.volumesUnused)) of unused volumes")) }
        return Text(tr("磁盘：", "Disk: ") + parts.joined(separator: tr("，", ", "))
                    + tr("。这些只占磁盘，不会让电脑变慢。", ". These only take disk space and don't slow your Mac down."))
            .font(.system(size: 11)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            .help(tr("要腾磁盘可以运行 docker image prune、docker container prune。数据卷里可能有数据库数据，删之前先确认。",
                     "To free disk space, run docker image prune and docker container prune. Volumes may hold database data, so check before deleting them."))
    }
}

private struct GroupRow: View {
    let g: ContainerGroup
    let idle: Bool
    let stopping: Bool
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(g.project).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(tr("\(g.containers.count) 个容器", "\(plural(g.containers.count, "container", "containers"))")).foregroundStyle(.tertiary).lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                Text(g.cpu.map { String(format: "CPU %.0f%%", $0) } ?? "CPU …").monospacedDigit().foregroundStyle(.secondary)
                    .fixedSize().frame(minWidth: 54, alignment: .trailing)
                Text(formatBytes(g.memory)).monospacedDigit().foregroundStyle(.secondary).fixedSize().frame(minWidth: 40, alignment: .trailing)
                if stopping { ProgressView().controlSize(.small) }
                else { Button(tr("停止", "Stop"), action: stop).controlSize(.small)
                    .help(tr("停止这一组容器。容器和数据卷都会保留，可以再启动。", "Stops this group of containers. Containers and volumes are kept and can be started again.")) }
            }
            Text(usage).font(.system(size: 11)).foregroundStyle(idle ? Color.orange : Color.secondary).lineLimit(1)
                .help(g.workdir.map { tr("项目目录：\($0)", "Project folder: \($0)") } ?? g.containers.map(\.name).joined(separator: tr("、", ", ")))
        }.padding(.vertical, 2)
    }

    private var usage: String {
        if g.connections > 0 {
            return tr("正在被使用：本机有 \(g.connections) 个连接", "In use: \(plural(g.connections, "local connection", "local connections"))")
        }
        guard let t = g.idleFor else { return tr("没有映射到本机的端口，判断不了是否在用", "No ports mapped to this Mac, so can't tell if it's in use") }
        let span = t < 60 ? tr("不到 1 分钟", "under 1 minute") : formatAge(t)
        switch (idle, g.idleIsLowerBound) {
        case (true, true): return tr("开始观察以来 \(span) 都没有程序连接，可以停掉腾内存", "No connections in the \(span) since watching began; stop it to free memory")
        case (true, false): return tr("已经 \(span) 没有程序连接，可以停掉腾内存", "No connections for \(span); stop it to free memory")
        case (false, true): return tr("刚开始观察（\(span)），还没看到有程序连接", "Just started watching (\(span)), no connections seen yet")
        case (false, false): return t < 60 ? tr("刚刚还有程序在用", "In use just now") : tr("\(span) 前还有程序在用", "Last used \(span) ago")
        }
    }
}

/// All containers running an image for another CPU, in one box with the explanation once.
private struct EmulatedBox: View {
    let items: [EmulatedContainer]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(items.count == 1 ? tr("1 个容器在模拟运行 x86", "1 container is emulating x86") : tr("\(items.count) 个容器在模拟运行 x86", "\(items.count) containers are emulating x86"), systemImage: "exclamationmark.triangle.fill")
                .fontWeight(.semibold).foregroundStyle(.orange)
            ForEach(items) { e in
                HStack(spacing: 6) {
                    Text(e.container.project == e.container.name ? e.container.name : "\(e.container.project) / \(e.container.name)")
                        .lineLimit(1).truncationMode(.middle)
                    if let p = e.cwd.flatMap(projectLabel) { Text(tr("来自 \(p)", "from \(p)")).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer()
                    Text(e.container.cpu.map { String(format: "CPU %.0f%%", $0) } ?? tr("构建中", "building")).monospacedDigit().foregroundStyle(.orange)
                }.help(e.command ?? "")
            }
            Text(tr("Apple 芯片运行 x86 镜像要边翻译边执行，同样的工作要多花几倍 CPU，是常见的卡顿原因。",
                     "On Apple silicon, x86 images are translated while they run, so the same work takes several times the CPU. This is a common cause of slowdowns."))
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.1)))
    }
}

// MARK: - Finding row

private struct FindingRow: View {
    let finding: Finding
    let mode: RuleMode
    let busy: Bool
    let auto: AutoStatus?
    @Binding var expanded: Bool
    let clean: () -> Void
    let forceClean: () -> Void
    let ignoreOnce: () -> Void
    let ignoreAlways: () -> Void

    var body: some View {
        let f = finding
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VerdictPill(verdict: mode == .list && f.verdict != .observe ? .observe : f.verdict)
                Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                    Text(f.displayName).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.plain)
                Spacer(minLength: 4)
                Text(formatBytes(f.reclaimBytes)).monospacedDigit().foregroundStyle(.secondary)
                if busy {
                    ProgressView().controlSize(.small)
                    Text(tr("清理中", "Cleaning")).foregroundStyle(.secondary)
                } else if f.cleanable && f.verdict != .observe {
                    Button(tr("清理", "Clean"), action: clean).controlSize(.small)
                } else if f.cleanable {
                    Button(tr("清理…", "Clean…"), action: forceClean).controlSize(.small)
                        .help(tr("证据不够确定，确认后再清理", "The evidence isn't conclusive. Confirm before cleaning."))
                }
            }
            Text(f.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            if !expanded, !f.headline.isEmpty {
                Text(f.headline).font(.system(size: 11)).foregroundStyle(f.blockers.isEmpty ? Color.secondary : Color.orange).lineLimit(1)
            }
            if !busy, let line = autoLine {
                Label(line.text, systemImage: line.symbol).font(.system(size: 11)).foregroundStyle(line.color).lineLimit(expanded ? 3 : 1)
            }
            if expanded { details }
        }
        .padding(.vertical, 3)
    }

    private var autoLine: (text: String, symbol: String, color: Color)? {
        switch auto {
        case .due(let at)?:
            let wait = at.timeIntervalSinceNow
            let when = wait < 90 ? tr("下次扫描时", "at the next scan") : tr("约 \(formatAge(wait))后", "in about \(formatAge(wait))")
            return (tr("\(when)自动清理；期间有人用它就重新计时", "Auto-cleans \(when); the timer restarts if anything uses it"), "clock", .secondary)
        case .held(let why)?: return (tr("没有自动清理：\(why)", "Not auto-cleaned: \(why)"), "pause.circle", .orange)
        case .needsConfirm(let why)?: return (tr("要你确认：\(why)", "Needs your confirmation: \(why)"), "hand.raised", .secondary)
        case nil: return nil
        }
    }

    private var details: some View {
        let f = finding
        return VStack(alignment: .leading, spacing: 3) {
            Text(f.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(Array(f.reasons.enumerated()), id: \.offset) { _, r in Text("✓ " + r).foregroundStyle(.secondary) }
            ForEach(Array(f.blockers.enumerated()), id: \.offset) { _, b in Text("✗ " + b).foregroundStyle(.orange) }
            Text(f.root.commandLine).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                .lineLimit(3).textSelection(.enabled)
            if !f.root.cwd.isEmpty {
                Text(f.root.cwd).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing: 8) {
                Button(tr("忽略这一次", "Ignore Once"), action: ignoreOnce).controlSize(.small)
                Button(tr("以后都不提示这类", "Never Show This Kind"), action: ignoreAlways).controlSize(.small)
                Spacer()
                Text(tr("进程 \(String(f.root.pid))", "PID \(String(f.root.pid))")).font(.system(size: 10)).foregroundStyle(.tertiary)
            }.padding(.top, 2)
        }
        .font(.system(size: 11))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
    }
}

private struct VerdictPill: View {
    let verdict: Verdict
    var body: some View {
        let color: Color = verdict == .autoClean ? .red : verdict == .ask ? .orange : .gray
        Text(verdict.label).font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
            .fixedSize()
    }
}

private struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 12, weight: .semibold)) }
}

private struct IconButton: View {
    let symbol: String, help: String, action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 16) }
            .buttonStyle(.borderless).help(help)
    }
}

/// "1 item" / "3 items": English count with a singular or plural noun.

func relative(_ d: Date) -> String {
    let s = Int(Date().timeIntervalSince(d))
    return s < 60 ? tr("\(s) 秒前", "\(s)s ago") : tr("\(s / 60) 分钟前", "\(s / 60) min ago")
}
