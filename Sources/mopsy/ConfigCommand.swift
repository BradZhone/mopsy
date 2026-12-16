import Foundation
import MopsyCore
import MopsySteward

/// `mopsy config`: read and change the settings people need without the Mac's Settings window (Linux, Windows,
/// scripts, a machine over SSH). Values are checked before anything is written.
///
///   mopsy config                              all keys and their values
///   mopsy config KEY                          one value
///   mopsy config KEY VALUE                    change it
enum ConfigCommand {
    struct Key {
        let name: String
        let help: () -> String
        let get: (Settings) -> String
        /// Nil when the value is accepted; otherwise why not.
        let set: (inout Settings, String) -> String?
    }

    static func onOff(_ v: String) -> Bool? {
        switch v.lowercased() {
        case "on", "true", "yes", "1", "开", "开启": return true
        case "off", "false", "no", "0", "关", "关闭": return false
        default: return nil
        }
    }

    static let keys: [Key] = [
        Key(name: "assistant.enabled", help: { tr("内置助手开关（on/off）", "The built-in assistant (on/off)") },
            get: { $0.assistantEnabled ? "on" : "off" },
            set: { s, v in guard let b = onOff(v) else { return tr("要填 on 或 off", "Use on or off") }; s.assistantEnabled = b; return nil }),
        Key(name: "assistant.format", help: { tr("接口格式（openai/anthropic）", "API format (openai/anthropic)") },
            get: { $0.assistantFormat },
            set: { s, v in
                guard LLMFormat(rawValue: v.lowercased()) != nil else { return tr("只能是 openai 或 anthropic", "Must be openai or anthropic") }
                s.assistantFormat = v.lowercased(); return nil }),
        Key(name: "assistant.base-url", help: { tr("接口地址，比如 https://api.openai.com/v1", "Base URL, e.g. https://api.openai.com/v1") },
            get: { $0.assistantBaseURL },
            set: { s, v in
                guard let u = URL(string: v), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else {
                    return tr("要是 http:// 或 https:// 开头的地址", "Must be an http:// or https:// address")
                }
                s.assistantBaseURL = v; return nil }),
        Key(name: "assistant.model", help: { tr("模型名", "Model name") },
            get: { $0.assistantModel },
            set: { s, v in s.assistantModel = v.trimmingCharacters(in: .whitespaces); return nil }),
        Key(name: "assistant.daily-tokens", help: { tr("每天最多用多少 token：500k、2m，或 unlimited 不限制", "Daily token limit: 500k, 2m, or unlimited") },
            get: { $0.assistantDailyTokens <= 0 ? "unlimited" : String($0.assistantDailyTokens) },
            set: { s, v in
                guard let n = Steward.parseTokens(v) else { return tr("看不懂这个数，可以写 500000、500k、2m 或 unlimited", "Not a number Mopsy understands; try 500000, 500k, 2m or unlimited") }
                if n > 0 && n < 10_000 { return tr("太少了，一次提问就要 1.5 万 token 以上", "Too low: one question takes over 15k tokens") }
                s.assistantDailyTokens = n; return nil }),
        Key(name: "assistant.acts-on-pressure", help: { tr("内存严重不足时让助手自己处理（on/off）", "Let the assistant act when memory runs critically low (on/off)") },
            get: { $0.assistantActsOnPressure ? "on" : "off" },
            set: { s, v in guard let b = onOff(v) else { return tr("要填 on 或 off", "Use on or off") }; s.assistantActsOnPressure = b; return nil }),
        Key(name: "agent.autonomy", help: { tr("AI agent 不用问就能做的事：0 只看，1 可撤销的（暂停、卸载），2 可重新启动的（结束）", "What AI agents may do without asking: 0 view only, 1 reversible (pause, unload), 2 restartable (end)") },
            get: { String($0.agentAutonomy) },
            set: { s, v in guard let n = Int(v), (0...2).contains(n) else { return tr("只能是 0、1 或 2", "Must be 0, 1 or 2") }; s.agentAutonomy = n; return nil }),
        Key(name: "steward.mode", help: { tr("内存快用完时，agent 要跑重活（构建、测试…）：remind 只提醒，hold 先拦下并说明原因（默认），free 先在 agent 权限内腾出内存再放行",
                                            "When an agent starts heavy work (builds, tests…) with memory nearly gone: remind only tells it, hold holds it back with the reason (default), free makes room first within agent permissions") },
            get: { $0.stewardMode.rawValue },
            set: { s, v in guard let m = Settings.StewardMode(rawValue: v) else { return tr("只能是 remind、hold 或 free", "Must be remind, hold or free") }; s.stewardMode = m; return nil }),
        Key(name: "language", help: { tr("界面语言：system（跟随系统）或 \(Language.codes)", "Language: system (follow the system) or \(Language.codes)") },
            get: { $0.language.rawValue },
            set: { s, v in guard let l = Language(code: v) else { return tr("不支持这个语言。可以用：system、\(Language.codes)", "Not a supported language. Use system or \(Language.codes)") }; s.language = l; return nil }),
        Key(name: "updates.check", help: { tr("每天检查一次新版本（on/off）", "Check for a new release once a day (on/off)") },
            get: { $0.checkForUpdates ? "on" : "off" },
            set: { s, v in guard let b = onOff(v) else { return tr("要填 on 或 off", "Use on or off") }; s.checkForUpdates = b; return nil }),
    ]

    static func run(_ args: [String]) -> Int32? {
        guard args.first == "config" else { return nil }
        let rest = Array(args.dropFirst().filter { !$0.hasPrefix("--") })
        var settings = Settings.load()
        guard let name = rest.first else {
            let width = keys.map(\.name.count).max() ?? 0
            for k in keys {
                print(k.name.padding(toLength: width + 2, withPad: " ", startingAt: 0) + k.get(settings))
                print(String(repeating: " ", count: width + 2) + k.help())
            }
            print(tr("\nAPI Key 不在这里，用 mopsy ask --set-key 保存。设置文件：", "\nThe API key isn't here; save it with mopsy ask --set-key. Settings file: ")
                  + Paths.settingsFile.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
            return 0
        }
        guard let key = keys.first(where: { $0.name == name }) else {
            fputs(tr("没有这个设置：\(name)。mopsy config 列出全部。\n", "No setting named \(name). mopsy config lists them all.\n"), stderr)
            return 2
        }
        guard rest.count >= 2 else { print(key.get(settings)); return 0 }
        if let why = key.set(&settings, rest.dropFirst().joined(separator: " ")) {
            fputs(why + "\n", stderr); return 2
        }
        do { try settings.save() } catch {
            fputs(tr("保存失败：\(error)\n", "Couldn't save: \(error)\n"), stderr); return 1
        }
        print("\(key.name) = \(key.get(settings))")
        return 0
    }
}
