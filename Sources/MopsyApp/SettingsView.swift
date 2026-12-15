import MopsyKit
import SwiftUI
import MopsyCore
import MopsyPlugins

struct SettingsView: View {
    @ObservedObject var model: AppModel
    let notifier: Notifier

    var body: some View {
        TabView(selection: $model.settingsTab) {
            RulesTab(model: model).tabItem { Label(tr("规则", "Rules"), systemImage: "list.bullet.rectangle") }.tag(AppModel.SettingsTab.rules)
            ProtectTab(model: model).tabItem { Label(tr("保护名单", "Protected"), systemImage: "lock.shield") }.tag(AppModel.SettingsTab.protect)
            PluginsTab(model: model).tabItem { Label(tr("插件", "Plugins"), systemImage: "puzzlepiece.extension") }.tag(AppModel.SettingsTab.plugins)
            AssistantTab(model: model).tabItem { Label(tr("助手", "Assistant"), systemImage: "sparkles") }.tag(AppModel.SettingsTab.assistant)
            GeneralTab(model: model, notifier: notifier).tabItem { Label(tr("通用", "General"), systemImage: "gearshape") }.tag(AppModel.SettingsTab.general)
            HistoryTab(model: model).tabItem { Label(tr("清理记录", "History"), systemImage: "clock.arrow.circlepath") }.tag(AppModel.SettingsTab.history)
        }
        .padding(16)
        .frame(minWidth: 680, minHeight: 520)
    }
}

// MARK: - Rules

private struct RulesTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let shadow = model.shadowCounts()
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: $model.settings.shadowMode) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("影子模式", "Shadow mode")).fontWeight(.semibold)
                                Text(tr("开着时，设成「自动」的规则不会真的动手，只把「本来会清掉什么」记进清理记录。看一周没有误判，再关掉影子模式。",
                                         "While on, rules set to “\(RuleMode.auto.label)” don’t act. They only record in History what they would have cleaned. Once a week passes with no wrong calls, turn shadow mode off."))
                                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        HStack(spacing: 18) {
                            Stepper(tr("每条规则每小时最多自动清理 \(model.settings.maxAutoCleansPerRulePerHour) 次",
                                       "At most \(model.settings.maxAutoCleansPerRulePerHour) auto-cleans per rule per hour"),
                                    value: $model.settings.maxAutoCleansPerRulePerHour, in: 1...20)
                            Stepper(tr("全部合计 \(model.settings.maxAutoCleansPerHour) 次", "\(model.settings.maxAutoCleansPerHour) in total"), value: $model.settings.maxAutoCleansPerHour, in: 1...50)
                        }.font(.system(size: 12))
                        Text(tr("开机或启动后 \(Int(model.settings.graceAfterLaunchMinutes)) 分钟、睡眠唤醒后 \(Int(model.settings.graceAfterWakeMinutes)) 分钟内不会自动清理。同一个进程要连续两次扫描都被判为可清理，才会自动动手。",
                                 "Nothing is auto-cleaned in the first \(Int(model.settings.graceAfterLaunchMinutes)) minutes after startup or \(Int(model.settings.graceAfterWakeMinutes)) minutes after waking from sleep. A process must be judged cleanable in two scans in a row before it is cleaned automatically."))
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Stepper(tr("由还开着的 Agent 会话启动的，要连续闲置 \(Int(model.settings.liveSessionIdleMinutes)) 分钟才自动清理",
                                   "Processes started by a still-open agent session must be idle for \(Int(model.settings.liveSessionIdleMinutes)) minutes before auto-cleaning"),
                                value: $model.settings.liveSessionIdleMinutes, in: 5...240, step: 5).font(.system(size: 12))
                        Text(tr("Agent 可能过一会儿还要用它启动的开发服务器。这段时间里只要有连接、日志更新或 CPU 忙，就重新计时。",
                                 "The agent may come back to a dev server it started. Any connection, log update or CPU activity in that time restarts the countdown."))
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox {
                    VStack(spacing: 0) {
                        ForEach(ruleCatalog, id: \.id) { r in
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).fontWeight(.medium)
                                    Text(r.detail + (r.cleanable ? "" : tr("（只提示，不会清理）", " (reported only, never cleaned)")))
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                    if model.settings.mode(r.id) == .auto, let c = autoCondition(r.id, model.settings) {
                                        Text(c).font(.system(size: 11)).foregroundStyle(.blue).fixedSize(horizontal: false, vertical: true)
                                    }
                                    if let n = shadow[r.id], n > 0 {
                                        Text(tr("影子模式下，过去 7 天本来会自动清理 \(n) 次", "Shadow mode: would have auto-cleaned \(n) \(n == 1 ? "time" : "times") in the past 7 days")).font(.system(size: 11)).foregroundStyle(.orange)
                                    }
                                }
                                Spacer()
                                Picker("", selection: modeBinding(r.id)) {
                                    ForEach(r.cleanable ? RuleMode.allCases : [.off, .list], id: \.self) { Text($0.label).tag($0) }
                                }
                                .pickerStyle(.segmented).labelsHidden().frame(width: r.cleanable ? 210 : 105)
                            }
                            .padding(.vertical, 7)
                            if r.id != ruleCatalog.last?.id { Divider() }
                        }
                    }.padding(.horizontal, 6)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("「询问」：发通知，你点了才清理。「只列出」：只在面板里显示，不发通知。",
                            "“\(RuleMode.ask.label)”: sends a notification and cleans only when you click. “\(RuleMode.list.label)”: shows in the panel only, no notification."))
                    Text(tr("「自动」：标着「可自动清理」的直接清理；标着「建议清理」的照样发通知问你；",
                            "“\(RuleMode.auto.label)”: items marked “\(Verdict.autoClean.label)” are cleaned right away; items marked “\(Verdict.ask.label)” still ask you by notification;"))
                    Text(tr("「仅提示」的只列出，要清理就在面板里点「清理…」。",
                            "items marked “\(Verdict.observe.label)” are only listed. To clean one, click “Clean…” in the panel."))
                }.font(.system(size: 11)).foregroundStyle(.secondary)

                GroupBox(tr("判断阈值", "Thresholds")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Stepper(tr("启动不到 \(Int(model.settings.minAgeMinutes)) 分钟的不动", "Leave processes younger than \(Int(model.settings.minAgeMinutes)) minutes alone"), value: $model.settings.minAgeMinutes, in: 1...240, step: 5)
                        Stepper(tr("日志 \(Int(model.settings.logQuietMinutes)) 分钟内更新过就算还在用", "In use if its log changed in the last \(Int(model.settings.logQuietMinutes)) minutes"), value: $model.settings.logQuietMinutes, in: 1...240, step: 5)
                        Stepper(tr("整棵进程树 CPU 超过 \(Int(model.settings.idleCPUPercent))% 算还在用", "In use if the whole process tree uses over \(Int(model.settings.idleCPUPercent))% CPU"), value: $model.settings.idleCPUPercent, in: 1...50)
                        Stepper(tr("caffeinate 运行超过 \(Int(model.settings.caffeinateMaxHours)) 小时才提示", "Report caffeinate only after it runs \(Int(model.settings.caffeinateMaxHours)) \(Int(model.settings.caffeinateMaxHours) == 1 ? "hour" : "hours")"), value: $model.settings.caffeinateMaxHours, in: 1...48)
                        Stepper(tr("单个进程超过 \(String(format: "%.0f", model.settings.memoryHogGB))G 算内存大户", "A single process over \(String(format: "%.0f", model.settings.memoryHogGB))G is a memory hog"), value: $model.settings.memoryHogGB, in: 1...32)
                        Stepper(tr("同样的命令有 \(model.settings.duplicateThreshold) 份以上算重复", "\(model.settings.duplicateThreshold) or more copies of the same command count as duplicates"), value: $model.settings.duplicateThreshold, in: 2...20)
                    }.font(.system(size: 12)).padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(4)
        }
    }

    private func modeBinding(_ id: String) -> Binding<RuleMode> {
        Binding(get: { model.settings.mode(id) }, set: { model.settings.ruleModes[id] = $0 })
    }
}

// MARK: - Protect list

private struct ProtectTab: View {
    @ObservedObject var model: AppModel
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("命令行或工作目录匹配下面任意一条正则的进程（包括它所在的整棵进程树）永远不会被报告或清理。LaunchAgents 里登记的服务、系统路径和已注册的 App 本来就会被跳过。",
                     "A process whose command line or working folder matches any regex below (with its whole process tree) is never reported or cleaned. Services registered in LaunchAgents, system paths and registered apps are always skipped."))
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(Array(model.settings.protectPatterns.enumerated()), id: \.offset) { i, p in
                    HStack {
                        Text(p).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        if !Settings.isValidPattern(p) { Text(tr("正则写错了，已跳过", "Invalid regex, skipped")).foregroundStyle(.red).font(.system(size: 11)) }
                        Spacer()
                        Button { model.settings.protectPatterns.remove(at: i) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help(tr("删除", "Remove"))
                    }
                }
            }.frame(minHeight: 180)
            HStack {
                TextField(tr("新增一条，比如 Work/my-app（整个项目目录）、my-server\\.js 或 \\bollama\\b", "Add one, e.g. Work/my-app (a whole project folder), my-server\\.js or \\bollama\\b"), text: $draft).font(.system(size: 12, design: .monospaced))
                    .onSubmit(add)
                Button(tr("添加", "Add"), action: add).disabled(!Settings.isValidPattern(draft))
            }
            if !draft.isEmpty && !Settings.isValidPattern(draft) { Text(tr("正则不合法", "Invalid regex")).foregroundStyle(.red).font(.system(size: 11)) }

            Divider()
            HStack {
                Text(tr("「忽略这一次」的进程：\(model.settings.ignoredIdentities.count) 个", "Processes ignored once: \(model.settings.ignoredIdentities.count)")).fontWeight(.medium)
                Text(tr("进程退出后自动移除", "Removed when the process exits")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(tr("全部清除", "Clear All")) { model.settings.ignoredIdentities = [] }.disabled(model.settings.ignoredIdentities.isEmpty)
            }
        }.padding(4)
    }

    private func add() {
        let p = draft.trimmingCharacters(in: .whitespaces)
        guard Settings.isValidPattern(p), !model.settings.protectPatterns.contains(p) else { return }
        model.settings.protectPatterns.append(p)
        draft = ""
    }
}

// MARK: - General

// MARK: - Plugins

private struct PluginsTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(model.pluginManifests, id: \.id) { m in
                    Toggle(isOn: enabled(m.id)) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(m.name).fontWeight(.medium)
                                Text(audience(m.audience)).font(.system(size: 10)).padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                                Text("v\(m.version)").font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                            Text(m.summary).font(.system(size: 11)).foregroundStyle(.secondary)
                            Text(tr("权限：", "Permissions: ") + m.capabilities.map(capability).sorted().joined(separator: tr("、", ", ")))
                                .font(.system(size: 11)).foregroundStyle(.tertiary)
                        }
                    }
                }
            } header: {
                Text(tr("已安装的插件", "Installed plugins"))
            } footer: {
                Text(tr("每个插件只能做它声明了权限的事；结束、退出、停止等操作都要经过同一个安全关卡，按风险决定要不要先问你。关掉的插件不再扫描，也不能执行任何操作。",
                         "Each plugin can only do what it declares permissions for. Ending, quitting and stopping all go through the same safety gate, which decides by risk whether to ask you first. A plugin that is off no longer scans and cannot run any action."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Picker(tr("AI agent 不用问你就能做的事", "Allowed without asking"), selection: $model.settings.agentAutonomy) {
                    Text(tr("只能查看", "View only")).tag(0)
                    Text(tr("可撤销的操作：暂停任务、卸载本地模型", "Undoable: pause tasks, unload models")).tag(1)
                    Text(tr("也能结束残留进程、停止服务", "Also end leftovers, stop services")).tag(2)
                }
                Text(tr("通过 MCP 接入的 agent 和内置管家都按这个来。超出的操作会出现在菜单栏面板里等你批准。不管怎么设，agent 都不能替你确认，强制结束、删除文件这类可能丢数据的操作永远要你自己点。",
                         "Applies to agents connected over MCP and to the built-in assistant. Anything beyond it waits for your approval in the menu bar panel. Whatever you choose, an agent can never confirm for you: actions that may lose data, like force quitting or deleting files, always need your own click."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(tr("AI agent 的权限", "AI agent permissions"))
            }

            Section {
                ForEach(mcpSetups, id: \.0) { name, command in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name).fontWeight(.medium)
                            Text(command).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button(tr("复制", "Copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                        }.controlSize(.small)
                    }
                }
                Text(tr("接入后，agent 可以在开始大任务前问 Mopsy 内存够不够、登记自己在跑什么，也能请求清理；它们登记的任务和请求会显示在面板里。",
                         "Once connected, an agent can ask Mopsy whether there is memory for a big task, register what it runs, and request cleanups; its tasks and requests show up in the panel."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(tr("接入 AI agent（MCP）", "Connect AI agents (MCP)"))
            }
        }
        .formStyle(.grouped)
    }

    /// The CLI inside this app bundle: agents launch it directly.
    private var mcpSetups: [(String, String)] {
        let exe = Bundle.main.bundlePath + "/Contents/Resources/mopsy"
        return [("Claude Code", "claude mcp add --scope user mopsy -- \"\(exe)\" mcp"),
                ("Codex", "codex mcp add mopsy -- \"\(exe)\" mcp"),
                ("Cursor / Windsurf / Cline", "{ \"mcpServers\": { \"mopsy\": { \"command\": \"\(exe)\", \"args\": [\"mcp\"] } } }")]
    }

    private func enabled(_ id: String) -> Binding<Bool> {
        if id == ContainersPlugin.id { return $model.settings.dockerEnabled }
        return Binding(get: { !model.settings.disabledPlugins.contains(id) },
                       set: { on in
                           model.settings.disabledPlugins.removeAll { $0 == id }
                           if !on { model.settings.disabledPlugins.append(id) }
                       })
    }

    private func audience(_ a: Audience) -> String {
        switch a {
        case .everyone: return tr("所有人", "Everyone")
        case .developer: return tr("开发者", "Developers")
        case .ai: return tr("AI 用户", "AI users")
        }
    }

    private func capability(_ c: Capability) -> String {
        switch c {
        case .readProcesses: return tr("查看进程", "read processes")
        case .readEnvironment: return tr("读进程环境变量", "read process environment")
        case .signalProcesses: return tr("结束或暂停自己的进程", "end or pause your processes")
        case .quitApps: return tr("退出 App", "quit apps")
        case .runCommands: return tr("运行声明过的命令", "run declared commands")
        case .readFiles: return tr("读文件", "read files")
        case .trashFiles: return tr("移到废纸篓", "move to Trash")
        case .localNetwork: return tr("连接本机服务", "connect to local services")
        case .remoteNetwork: return tr("连接远程服务", "connect to remote services")
        }
    }
}

private struct GeneralTab: View {
    @ObservedObject var model: AppModel
    let notifier: Notifier
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker(tr("语言", "Language") + (L10n.current == .en ? "" : " / Language"), selection: $model.settings.language) {
                    ForEach(Language.allCases, id: \.self) { l in
                        Text(l == .system ? "\(l.nativeName) (\(L10n.systemLanguage.nativeName))" : l.nativeName).tag(l)
                    }
                }
            }
            Section(tr("更新", "Updates")) {
                Toggle(tr("每天检查一次有没有新版本", "Check for a new version once a day"), isOn: $model.settings.checkForUpdates)
                Text(tr("只向 GitHub 请求最新版本号，不发送这台 Mac 的任何信息；更新需要你自己运行 mopsy update 或 brew upgrade。",
                        "Only asks GitHub for the latest version number, and sends nothing about this Mac. Updating stays up to you (mopsy update or brew upgrade)."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section(tr("菜单栏", "Menu bar")) {
                Toggle(tr("内存占用百分比（左边的条按内存压力变色）", "Memory used, in percent (the bar on the left changes color with memory pressure)"), isOn: $model.settings.showMemoryInMenuBar)
                Toggle(tr("swap 已用量", "Swap used"), isOn: $model.settings.showSwapInMenuBar)
                Toggle("CPU", isOn: $model.settings.showCPUInMenuBar)
                Text(tr("同时显示两项以上时，菜单栏会改成上下两行的紧凑样式：M 是内存，S 是 swap，C 是 CPU，左边竖条的颜色表示内存压力。在有刘海的 MacBook 上，菜单栏放不下时 macOS 会把图标藏起来，显示的项目越多越容易被藏。",
                         "With two or more items, the menu bar switches to a compact two-row style: M is memory, S is swap, C is CPU, and the color of the bar on the left shows memory pressure. On a MacBook with a notch, macOS hides icons that don’t fit, and the more items you show, the more likely the icon is hidden."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.menuBarHidden {
                    Text(tr("现在菜单栏放不下，图标已经被藏起来了。少显示几项，或退出几个菜单栏 App 腾出位置。",
                             "The menu bar is full right now, so the icon is hidden. Show fewer items, or quit a few menu bar apps to make room."))
                        .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section(tr("扫描", "Scanning")) {
                Picker(tr("多久扫描一次残留进程", "Scan for leftover processes every"), selection: $model.settings.scanIntervalSeconds) {
                    ForEach([15.0, 30, 60, 120, 300], id: \.self) { Text($0 < 60 ? tr("\(Int($0)) 秒", "\(Int($0)) seconds") : tr("\(Int($0 / 60)) 分钟", "\(Int($0 / 60)) \(Int($0 / 60) == 1 ? "minute" : "minutes")")).tag($0) }
                }
                Text(tr("一次完整扫描约 0.15 秒 CPU。内存和 CPU 数字每 2 秒刷新。", "A full scan costs about 0.15 s of CPU. Memory and CPU numbers refresh every 2 seconds.")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Section(tr("通知", "Notifications")) {
                Toggle(tr("发现可以清理的进程时通知我", "Notify me when there are processes to clean"), isOn: $model.settings.notifyOnAsk)
                Toggle(tr("内存压力持续偏高时提醒，并列出可回收的内存", "Alert me when memory pressure stays high, with what can be reclaimed"), isOn: $model.settings.pressureAlert)
                Toggle(tr("某个进程内存持续上涨时提醒（可能是泄漏）", "Alert me when a process keeps growing in memory (possible leak)"), isOn: $model.settings.growthAlert)
                Picker(tr("涨多少算", "Growth of at least"), selection: $model.settings.growthAlertMB) {
                    ForEach(Array(Set([300.0, 500, 1000, 2000, model.settings.growthAlertMB])).sorted(), id: \.self) {
                        Text($0 >= 1000 ? "\(Int($0 / 1000))G" : "\(Int($0))M").tag($0)
                    }
                }.disabled(!model.settings.growthAlert)
                Picker(tr("在多长时间内", "Within"), selection: $model.settings.growthWindowMinutes) {
                    ForEach(Array(Set([5.0, 10, 30, 60, model.settings.growthWindowMinutes])).sorted(), id: \.self) {
                        Text(tr("\(Int($0)) 分钟", "\(Int($0)) minutes")).tag($0)
                    }
                }.disabled(!model.settings.growthAlert)
                Picker(tr("swap 剩余低于这个比例时也提醒", "Also alert when free swap drops below"), selection: $model.settings.pressureAlertSwapFreePercent) {
                    ForEach(Array(Set([5.0, 10, 15, 20, 30, model.settings.pressureAlertSwapFreePercent])).sorted(), id: \.self) {
                        Text("\(Int($0))%").tag($0)
                    }
                }
                if !notifier.authorized {
                    Text(tr("系统通知没有打开。到 系统设置 → 通知 → Mopsy 打开；没打开时，菜单栏上的 ⚠ 数字照样会提示。",
                             "Notifications are off. Turn them on in System Settings → Notifications → Mopsy. While they are off, the ⚠ count in the menu bar still shows what needs attention."))
                        .font(.system(size: 11)).foregroundStyle(.orange)
                }
            }
            Section(tr("容器（Docker / OrbStack）", "Containers (Docker / OrbStack)")) {
                Toggle(tr("在面板里显示容器", "Show containers in the panel"), isOn: $model.settings.dockerEnabled)
                Picker(tr("多久没有程序连接算闲置", "Idle after no connections for"), selection: $model.settings.dockerIdleHours) {
                    ForEach(Array(Set([1.0, 2, 4, 8, 24, model.settings.dockerIdleHours])).sorted(), id: \.self) {
                        Text(tr("\(Int($0)) 小时", "\(Int($0)) \(Int($0) == 1 ? "hour" : "hours")")).tag($0)
                    }
                }.disabled(!model.settings.dockerEnabled)
                Toggle(tr("有容器在模拟运行 x86、持续占满 CPU 时提醒", "Alert me when a container emulating x86 keeps the CPU busy"), isOn: $model.settings.dockerEmulationAlert)
                    .disabled(!model.settings.dockerEnabled)
                Text(tr("闲置是看本机程序有没有连接容器映射出来的端口。闲置的容器只会提示，要你点「停止」才会停；停止后容器和数据卷都会保留。",
                         "A container is idle when no program on this Mac connects to its published ports. Idle containers are only reported; they stop when you click “Stop”, and their containers and volumes are kept."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section(tr("启动", "Startup")) {
                Toggle(tr("登录时自动启动", "Open at login"), isOn: Binding(get: { loginEnabled }, set: { on in
                    do { try LoginItem.setEnabled(on); loginEnabled = LoginItem.isEnabled; loginError = nil }
                    catch { loginError = error.localizedDescription }
                }))
                if let loginError { Text(loginError).foregroundStyle(.red).font(.system(size: 11)) }
            }
            Section(tr("文件", "Files")) {
                HStack {
                    Button(tr("在访达中显示设置文件", "Show Settings File in Finder")) { revealSettings() }
                    Button(tr("重新读取设置文件", "Reload Settings File")) { model.reloadSettingsFromDisk() }
                    Button(tr("打开日志文件夹", "Open Logs Folder")) { NSWorkspace.shared.open(Paths.logsDir) }
                }
                Text(tr("命令行工具 mopsy 读的是同一个设置文件：\(Paths.settingsFile.path)", "The mopsy command-line tool reads the same settings file: \(Paths.settingsFile.path)"))
                    .font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }

    private func revealSettings() {
        if !FileManager.default.fileExists(atPath: Paths.settingsFile.path) { try? model.settings.save() }
        NSWorkspace.shared.activateFileViewerSelecting([Paths.settingsFile])
    }
}

// MARK: - History

private struct HistoryTab: View {
    @ObservedObject var model: AppModel
    @State private var filter = "all"

    var body: some View {
        let entries = model.journalEntries.filter { e in
            switch filter {
            case "cleaned": return e.kind == .cleaned || e.kind == .autoCleaned || e.kind == .restarted || e.kind == .containersStopped || e.kind == .appExited || e.kind == .appForceKilled
            case "shadow": return e.kind == .wouldClean
            case "failed": return e.kind == .failed || e.kind == .appTerminationFailed
            default: return true
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("", selection: $filter) {
                    Text(tr("全部", "All")).tag("all"); Text(tr("已清理", "Cleaned")).tag("cleaned"); Text(tr("影子模式", "Shadow")).tag("shadow"); Text(tr("失败", "Failed")).tag("failed")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 300)
                Spacer()
                if let t = model.toast { Text(t).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                Button(tr("在访达中显示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([Paths.journalFile]) }
            }
            if entries.isEmpty {
                Spacer()
                Text(tr("还没有记录", "No history yet")).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                List(entries) { e in HistoryRow(entry: e) { confirmRestart(e) } }
            }
        }.padding(4)
    }

    private func confirmRestart(_ e: JournalEntry) {
        let alert = NSAlert()
        alert.messageText = tr("重新启动这个命令？", "Restart this command?")
        alert.informativeText = e.commandLine + (e.cwd.isEmpty ? "" : tr("\n\n目录：\(e.cwd)", "\n\nFolder: \(e.cwd)"))
            + tr("\n\n只是尽力还原：原来的环境变量和终端没有保存，输出会写到 ~/Library/Logs/Mopsy/restarted/。",
                 "\n\nThis is a best-effort restore: the original environment variables and terminal were not saved. Output goes to ~/Library/Logs/Mopsy/restarted/.")
        alert.addButton(withTitle: tr("重新启动", "Restart"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { model.restartEntry(e) }
    }
}

private struct HistoryRow: View {
    let entry: JournalEntry
    let restart: () -> Void

    var body: some View {
        let e = entry
        HStack(alignment: .top, spacing: 10) {
            Text(e.rule == "job" && e.kind == .cleaned ? tr("结束任务", "Ended task") : label(e.kind)).font(.system(size: 11, weight: .semibold)).foregroundStyle(color(e.kind)).frame(width: L10n.isChinese ? 64 : 80, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(e.isContainers ? tr("容器：", "Containers: ") + short(e.argv.joined(separator: tr("、", ", ")), 60)
                                        : shortCommand(argv: e.argv, fallback: (e.executable as NSString).lastPathComponent)).fontWeight(.medium)
                    if !e.ports.isEmpty { Text(e.ports.map { ":\($0)" }.joined(separator: " ")).foregroundStyle(.secondary) }
                    Text(ruleInfo(e.rule)?.title ?? (e.rule == "job" ? tr("正在运行的任务", "Running task") : e.rule)).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
                Text(detail(e)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(e.time.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(dateLocale))).font(.system(size: 11)).foregroundStyle(.secondary)
                if e.canRestart { Button(tr("重新启动", "Restart"), action: restart).controlSize(.small) }
            }
        }.padding(.vertical, 3)
    }

    /// Dates follow the interface language: an English UI on a Chinese system shows English dates.
    private var dateLocale: Locale {
        L10n.current == L10n.systemLanguage ? .current : Locale(identifier: L10n.current.tag)
    }
    private func label(_ k: JournalEntry.Kind) -> String {
        switch k {
        case .cleaned: return tr("手动清理", "Cleaned")
        case .autoCleaned: return tr("自动清理", "Auto-cleaned")
        case .wouldClean: return tr("影子模式", "Shadow")
        case .failed: return tr("失败", "Failed")
        case .restarted: return tr("重新启动", "Restarted")
        case .containersStopped: return tr("停止容器", "Stopped")
        case .appExited: return tr("已退出", "Quit")
        case .appForceKilled: return tr("强制结束", "Force quit")
        case .appTerminationFailed: return tr("退出失败", "Quit failed")
        }
    }
    private func color(_ k: JournalEntry.Kind) -> Color {
        switch k {
        case .failed, .appTerminationFailed, .appForceKilled: return .red
        case .wouldClean: return .orange
        case .restarted: return .blue
        case .containersStopped: return .purple
        default: return .green
        }
    }
    private func detail(_ e: JournalEntry) -> String {
        var parts = e.rule == "app-usage"
            ? [tr("约占 \(formatBytes(e.bytes))", "about \(formatBytes(e.bytes))")]
            : [tr("\(e.treeSize) 个进程", "\(e.treeSize) \(e.treeSize == 1 ? "process" : "processes")"), formatBytes(e.bytes)]
        if let p = projectLabel(e.cwd) { parts.insert(p, at: 0) }
        if let r = e.report {
            if r.alreadyGone { parts.append(tr("已经自己退出了", "had already exited")) }
            else if r.refused == nil { parts.append(tr("正常退出 \(r.exitedOnTerm.count)、强制结束 \(r.killed.count)", "\(r.exitedOnTerm.count) exited, \(r.killed.count) killed")
                                                       + (r.survivors.isEmpty ? "" : tr("、残留 \(r.survivors.count)", ", \(r.survivors.count) left"))) }
        }
        if let n = e.note { parts.append(n) }
        return parts.joined(separator: " · ")
    }
}
