import MopsySteward
import SwiftUI
import MopsyCore

/// Settings → Assistant: connect the user's own model, set limits and standing instructions, and see what it remembers.
struct AssistantTab: View {
    @ObservedObject var model: AppModel
    @State private var key = ""
    @State private var keySaved = Keychain.hasKey
    @State private var testResult: String?
    @State private var testing = false
    @State private var memories: [Steward.Memory] = []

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

    var body: some View {
        Form {
            Section {
                Toggle(tr("开启内置助手", "Turn on the assistant"), isOn: $model.settings.assistantEnabled)
                Text(tr("助手用你自己的模型，通过和 MCP 一样的工具查看这台 Mac，并在「AI agent 的权限」允许的范围内动手；超出的操作会在菜单栏等你批准。不配置就不会联网。",
                        "The assistant uses your own model. It looks at this Mac through the same tools as MCP agents and acts only within “AI agent permissions”; anything more waits for your approval in the menu bar. Nothing goes online until you set it up."))
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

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
                    SecureField(keySaved ? tr("已保存在钥匙串里（输入新的会替换）", "Saved in the Keychain (type to replace)") : "API Key", text: $key)
                    Button(tr("保存", "Save")) {
                        keySaved = Keychain.setAPIKey(key) && !key.isEmpty
                        key = ""
                    }.disabled(key.isEmpty)
                    if keySaved {
                        Button(tr("删除", "Remove")) { Keychain.setAPIKey(""); keySaved = false }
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
                Text(tr("本地的 Ollama、LM Studio 不需要 Key。Key 只存在钥匙串里，不写进设置文件和日志。",
                        "Local Ollama and LM Studio need no key. The key is kept only in the Keychain, never in the settings file or logs."))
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
