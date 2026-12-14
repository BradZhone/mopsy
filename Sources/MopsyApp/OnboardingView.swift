import SwiftUI
import MopsyCore

/// First launch: what Mopsy does, a starting point to pick, and the two system permissions that help.
/// Skipping keeps the cautious defaults; every choice stays adjustable in Settings.
struct OnboardingView: View {
    @ObservedObject var model: AppModel
    let notifier: Notifier
    let done: () -> Void
    @State private var preset: MopsyCore.Settings.Preset = .developer
    @State private var launchAtLogin = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("欢迎使用 Mopsy", "Welcome to Mopsy")).font(.system(size: 20, weight: .bold))
                    Text(tr("看清 Mac 为什么卡，安全地把内存要回来。", "Find out why your Mac is slow, and safely take the memory back."))
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                bullet("gauge.with.dots.needle.33percent", tr("菜单栏一直显示内存和换页，卡的时候告诉你是谁在拖慢电脑。", "The menu bar shows memory and paging; when things lag, Mopsy names what is slowing the Mac."))
                bullet("sparkles", tr("找出父进程已退出、没人用的开发服务、MCP 服务和 agent 留下的任务。", "It finds dev servers, MCP servers and agent tasks whose parent exited and nobody uses."))
                bullet("checkmark.shield", tr("不会悄悄动手：清理前先问你，每次操作都有记录，系统和其他用户的进程永远不碰。", "Nothing happens behind your back: it asks first, records every action, and never touches system or other users’ processes."))
            }

            Text(tr("你主要怎么用这台 Mac？", "How do you mostly use this Mac?")).font(.system(size: 13, weight: .semibold))
            VStack(spacing: 8) {
                choice(.everyday, tr("日常使用", "Everyday"), tr("只看内存、App 和残留进程，界面最简洁。", "Memory, apps and leftovers only; the simplest panel."))
                choice(.developer, tr("写代码", "Developer"), tr("再加上 AI 工具、容器、虚拟机和开发服务；清理前都先问你。", "Adds AI tools, containers, VMs and dev services; asks before every cleanup."))
                choice(.aiHeavy, tr("天天用 AI 写代码", "AI-heavy"),
                       tr("和写代码一样，另外 agent 和开发工具留下的残留闲置一段时间后会自动清理。", "Like Developer, plus leftovers that agents and dev tools leave behind are cleaned automatically once they sit idle."))
            }

            Toggle(tr("登录时自动启动", "Open at login"), isOn: $launchAtLogin)
            HStack {
                Button(tr("跳过", "Skip")) {
                    model.settings.onboarded = true
                    done()
                }
                Spacer()
                Button(tr("开始使用", "Get Started")) {
                    model.settings.apply(preset)
                    if launchAtLogin { try? LoginItem.setEnabled(true) }
                    done()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func choice(_ p: MopsyCore.Settings.Preset, _ title: String, _ detail: String) -> some View {
        Button { preset = p } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: preset == p ? "largecircle.fill.circle" : "circle").foregroundStyle(preset == p ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(preset == p ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
