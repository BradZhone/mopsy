import MopsyMCP
import MopsySteward
import SwiftUI
import MopsyCore

/// Settings → AI: what AI agents may do and how to connect them over MCP, then the optional built-in assistant
/// (the user's own model, its limits, standing instructions and what it remembers).
struct AssistantTab: View {
    @ObservedObject var model: AppModel
    @State private var key = ""
    @State private var keySaved = KeyStore.hasKey
    @State private var testResult: String?
    @State private var testing = false
    @State private var memories: [Steward.Memory] = []
    @State private var promptCopied = false
    /// Show the key as plain text, so a pasted value can be checked before saving.
    @State private var keyShown = false

    /// Endpoints people commonly use; picking one fills in the format and base URL.
    private let presets: [(String, String, String)] = [
        ("OpenAI", "openai", "https://api.openai.com/v1"),
        ("Anthropic", "anthropic", "https://api.anthropic.com"),
        ("OpenRouter", "openai", "https://openrouter.ai/api/v1"),
        ("DeepSeek", "openai", "https://api.deepseek.com/v1"),
        ("Ollama", "openai", "http://localhost:11434/v1"),
        ("LM Studio", "openai", "http://localhost:1234/v1"),
    ]

    /// Common limits, plus the current value when it was set to something else from the command line.
    private var budgetChoices: [Int] {
        let presets = [100_000, 200_000, 500_000, 1_000_000, 2_000_000, 5_000_000, 10_000_000]
        let current = model.settings.assistantDailyTokens
        return (presets.contains(current) || current <= 0 ? presets : (presets + [current]).sorted()) + [0]
    }

    /// The CLI inside this app bundle: agents launch it directly.
    private var cli: String { Bundle.main.bundlePath + "/Contents/Resources/mopsy" }

    private var mcpSetups: [(String, String)] {
        let exe = cli
        return [("Claude Code", "claude mcp add --scope user mopsy -- \"\(exe)\" mcp"),
                ("Codex", "codex mcp add mopsy -- \"\(exe)\" mcp"),
                ("Cursor / Windsurf / Cline", "{ \"mcpServers\": { \"mopsy\": { \"command\": \"\(exe)\", \"args\": [\"mcp\"] } } }")]
    }


    var body: some View {
        Form {
            Section {
                Picker(tr("AI agent 不用问你就能做的事", "Allowed without asking"), selection: $model.settings.agentAutonomy) {
                    Text(tr("只能查看", "View only")).tag(0)
                    Text(tr("可撤销的操作：暂停任务、卸载本地模型", "Undoable: pause tasks, unload models")).tag(1)
                    Text(tr("也能结束残留进程、停止服务", "Also end leftovers, stop services")).tag(2)
                }
                Text(tr("通过 MCP 接入的 agent 和内置管家都按这个来。超出的操作会出现在菜单栏面板里等你批准。不管怎么设，agent 都不能替你确认，强制结束、删除文件这类可能丢数据的操作永远要你自己点。",
                         "Applies to agents connected over MCP and to the built-in assistant. Anything beyond it waits for your approval in the menu bar panel. Whatever you choose, an agent can never confirm for you: actions that may lose data, like force quitting or deleting files, always need your own click."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Picker(tr("内存快用完时，agent 要跑重活", "When memory is nearly gone and an agent starts heavy work"), selection: $model.settings.stewardMode) {
                    Text(tr("只提醒它", "Only tell it")).tag(Settings.StewardMode.remind)
                    Text(tr("先拦下，说明原因，有空间了再通知它", "Hold it back, say why, tell it when there is room")).tag(Settings.StewardMode.hold)
                    Text(tr("先腾出内存再放行", "Make room first, then let it run")).tag(Settings.StewardMode.free)
                }
                Text(tr("重活指构建、测试、打包、容器、本地模型这类命令。Claude Code 和 Codex 装了 Mopsy 的 hook 才会经过这一步（mopsy mcp install 会装上）。腾内存只做上面允许 agent 做的事：暂停低优先级任务、卸载闲置模型；结束残留进程要先允许「也能结束残留进程」。",
                        "Heavy work means builds, tests, bundlers, containers and local models. It applies to Claude Code and Codex with Mopsy's hooks (mopsy mcp install adds them). Making room only does what agents are allowed above: pausing low-priority tasks and unloading idle models; ending leftovers needs “Also end leftovers”."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(tr("AI agent 的权限", "AI agent permissions"))
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("最省事：把这句话发给你的 AI", "Easiest: send this to your AI")).fontWeight(.medium)
                        Spacer()
                        Button(promptCopied ? tr("已复制", "Copied") : tr("复制", "Copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(MCPInstall.agentPrompt(exe: cli), forType: .string)
                            promptCopied = true
                        }.controlSize(.small)
                    }
                    Text(MCPInstall.agentPrompt(exe: cli).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Text(tr("它会运行 mopsy mcp install，把 Mopsy 写进它自己的 MCP 设置（Claude Code、Codex、Cursor、Windsurf、Gemini CLI、ZCode），改之前会备份原文件。也可以在终端里自己运行 mopsy mcp install，一次接入这台 Mac 上找到的所有 agent。",
                            "It runs mopsy mcp install, which adds Mopsy to its own MCP settings (Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode) and backs up the file first. Or run mopsy mcp install in a terminal yourself to set up every agent found on this Mac at once."))
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(mcpSetups, id: \.0) { name, command in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name).fontWeight(.medium)
                            // Shown with ~ for the home folder; Copy puts the full path on the clipboard.
                            Text(command.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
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
            Section {
                Toggle(tr("开启内置助手", "Turn on the assistant"), isOn: $model.settings.assistantEnabled)
                Text(tr("助手用你自己的模型，通过和 MCP 一样的工具查看这台 Mac，并在「AI agent 的权限」允许的范围内动手；超出的操作会在菜单栏等你批准。不配置就不会联网。",
                        "The assistant uses your own model. It looks at this Mac through the same tools as MCP agents and acts only within “AI agent permissions”; anything more waits for your approval in the menu bar. Nothing goes online until you set it up."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: { Text(tr("内置助手", "Built-in assistant")) }

            Section {
                HStack(spacing: 6) {
                    Text(tr("快速填写", "Presets")).foregroundStyle(.secondary)
                    ForEach(presets, id: \.0) { name, format, url in
                        Button(name) { model.settings.assistantFormat = format; model.settings.assistantBaseURL = url }.controlSize(.small)
                    }
                }
                Picker(tr("接口格式", "API format"), selection: $model.settings.assistantFormat) {
                    Text(tr("OpenAI 格式（/chat/completions）", "OpenAI format (/chat/completions)")).tag("openai")
                    Text(tr("Anthropic 格式（/v1/messages）", "Anthropic format (/v1/messages)")).tag("anthropic")
                }
                TextField("Base URL", text: $model.settings.assistantBaseURL)
                if LLMClient.sendsKeyInPlaintext(model.settings.assistantBaseURL) {
                    Label(tr("这是 http 地址，Key 和对话会明文经过网络。只在可信的内网里这样用。",
                             "This is a plain http address: the key and the conversation cross the network unencrypted. Use it only on a network you trust."),
                          systemImage: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(.orange)
                }
                TextField(tr("模型名", "Model"), text: $model.settings.assistantModel, prompt: Text("gpt-5-mini, claude-sonnet-4-5, qwen3:14b…"))
                HStack {
                    let placeholder = keySaved ? tr("已加密保存在这台电脑上（输入新的会替换）", "Saved, encrypted for this computer (type to replace)") : "API Key"
                    if keyShown {
                        TextField(placeholder, text: $key).textFieldStyle(.plain)
                    } else {
                        SecureField(placeholder, text: $key)
                    }
                    Button(tr("粘贴", "Paste")) {
                        let pasted = NSPasteboard.general.string(forType: .string) ?? ""
                        let trimmed = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { key = trimmed }
                    }
                    Button(keyShown ? tr("隐藏", "Hide") : tr("显示", "Show")) { keyShown.toggle() }
                    Button(tr("保存", "Save")) {
                        keySaved = KeyStore.setAPIKey(key) && !key.isEmpty
                        key = ""
                    }.disabled(key.isEmpty)
                    if keySaved {
                        Button(tr("删除", "Remove")) { KeyStore.setAPIKey(""); keySaved = false }
                    }
                }
                HStack {
                    Button(testing ? tr("测试中…", "Testing…") : tr("测试连接", "Test connection")) {
                        testing = true
                        testResult = nil
                        DispatchQueue.global().async {
                            let r: String
                            do { r = "✓ " + (try model.steward.testConnection()) } catch { r = "✗ \(error)" }
                            DispatchQueue.main.async { testResult = r; testing = false }
                        }
                    }.disabled(testing || model.settings.assistantModel.isEmpty)
                    if let testResult { Text(testResult).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }
                }
                Text(tr("本地的 Ollama、LM Studio 不需要 Key。Key 加密后存在这台电脑上，换一台电脑就解不开；不写进设置文件和日志。",
                        "Local Ollama and LM Studio need no key. The key is stored encrypted for this computer, so a copy can't be opened on another one, and never goes into the settings file or logs."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } header: { Text(tr("模型", "Model")) }

            Section {
                Picker(tr("每天最多用", "Daily token limit"), selection: $model.settings.assistantDailyTokens) {
                    ForEach(budgetChoices, id: \.self) { Text(Steward.tokenLabel($0)).tag($0) }
                }
                let used = model.steward.tokensUsedToday()
                let usedText = used == 0 ? "0" : Steward.tokenLabel(used)
                Text(tr("今天已用 \(usedText)。一次带工具的提问大约用 1.5–2.5 万 token，到上限后当天停用，第二天恢复。命令行可以设成任意值：mopsy config assistant.daily-tokens 3m",
                        "\(usedText) used today. A question with tool calls takes about 15–25k tokens; at the limit the assistant stops until tomorrow. Any value works from the command line: mopsy config assistant.daily-tokens 3m"))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Toggle(tr("内存严重不足时让助手自己处理，然后发通知告诉我", "When memory runs critically low, let the assistant handle it and notify me"),
                       isOn: $model.settings.assistantActsOnPressure)
                Text(tr("发给模型的内容会先去掉主目录路径、用户名、token、密钥和邮箱。", "Before anything is sent, home folder paths, user names, tokens, keys and e-mail addresses are removed."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } header: { Text(tr("限制", "Limits")) }

            Section {
                TextEditor(text: $model.settings.assistantNotes).font(.system(size: 12)).frame(minHeight: 70)
                Text(tr("比如：「cg-index 是重要任务，不要暂停」「晚上 11 点后可以结束测试进程」。", "For example: “cg-index matters, never pause it” or “after 11 pm you may end test runs”."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } header: { Text(tr("给助手的长期说明", "Standing instructions")) }

            Section {
                if memories.isEmpty {
                    Text(tr("还没有记住任何东西。", "Nothing remembered yet.")).foregroundStyle(.secondary)
                }
                ForEach(memories) { m in
                    HStack {
                        Text(m.text).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(tr("删除", "Delete")) {
                            model.steward.memory.update { $0.removeAll { $0.id == m.id } }
                            memories = model.steward.memory.all
                        }.controlSize(.small)
                    }
                }
            } header: { Text(tr("助手记住的事", "What the assistant remembers")) }
        }
        .formStyle(.grouped)
        .onAppear { memories = model.steward.memory.all }
    }
}
