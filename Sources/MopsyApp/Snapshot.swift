import AppKit
import SwiftUI
import MopsyCore
import MopsySteward
import MopsyKit

/// `MopsyApp --snapshot DIR [dark] [--demo]`: renders the panel and each settings tab to PNGs, then exits.
/// Live data by default; `--demo` uses the made-up machine in `Demo`, for pictures that get published.
/// Used for screenshots in the docs and for checking the UI without Screen Recording permission. Read-only:
/// the model never cleans, notifies, or writes settings in this mode.
enum Snapshot {
    static func run(to dir: URL, dark: Bool, demo: Bool = false) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let model = AppModel(readOnly: true)
        model.menuBarHidden = ProcessInfo.processInfo.environment["MOPSY_PRETEND_HIDDEN"] == "1"
        if demo { model.loadDemo() } else { model.start(); model.panelVisible = true }
        let suffix = dark ? "-dark" : ""
        DispatchQueue.main.asyncAfter(deadline: .now() + (demo ? 1 : 7)) {
            render(PanelView(model: model, openSettings: { _ in }, quit: {})
                .background(Color(nsColor: .windowBackgroundColor)), width: 440, to: dir.appendingPathComponent("panel\(suffix).png"))
            for (tab, name) in [(AppModel.SettingsTab.general, "general"), (.rules, "rules"), (.protect, "protect"), (.alerts, "alerts"), (.plugins, "plugins"), (.assistant, "assistant"), (.servers, "servers"), (.history, "history")] {
                model.settingsTab = tab
                render(SettingsView(model: model, notifier: Notifier(readOnly: true)), width: 720, height: tab == .general ? 860 : tab == .rules ? 1450 : tab == .plugins ? 1250 : tab == .assistant ? 1500 : tab == .alerts ? 720 : tab == .servers ? 640 : 600,
                       to: dir.appendingPathComponent("settings-\(name)\(suffix).png"))
            }
            let assistant = AssistantModel(app: model, store: demoConversations())
            var on = model.settings
            on.assistantEnabled = true
            model.settings = on
            render(AssistantView(model: assistant, app: model, openSettings: {})
                .background(Color(nsColor: .windowBackgroundColor)), width: 860, height: 640, to: dir.appendingPathComponent("assistant\(suffix).png"))
            let coordination = AssistantModel(app: model, store: demoConversations(), log: demoLog())
            coordination.selected = AssistantModel.logID
            coordination.reloadLog()
            render(AssistantView(model: coordination, app: model, openSettings: {})
                .background(Color(nsColor: .windowBackgroundColor)), width: 860, height: 640, to: dir.appendingPathComponent("coordination\(suffix).png"))
            render(OnboardingView(model: model, notifier: Notifier(readOnly: true), done: {})
                .background(Color(nsColor: .windowBackgroundColor)), width: 520, to: dir.appendingPathComponent("welcome\(suffix).png"))
            renderMenuBarIcons(to: dir.appendingPathComponent("menubar\(suffix).png"), dark: dark)
            renderLogo(to: dir.appendingPathComponent("logo\(suffix).png"), dark: dark)
            exit(0)
        }
    }

    /// A made-up conversation for the assistant's picture, kept in memory only.
    static func demoConversations() -> ConversationStore {
        let store = ConversationStore(url: nil)
        let older = store.start(tr("我的 AI agent 们在跑什么？", "What are my AI agents running?"))
        store.append(Turn(role: .user, text: tr("我的 AI agent 们在跑什么？", "What are my AI agents running?"), at: Date().addingTimeInterval(-7200)), to: older.id)
        let c = store.start(tr("为什么卡？", "Why is it slow?"))
        store.append(Turn(role: .user, text: tr("为什么卡？能腾出多少内存？", "Why is it slow? How much memory can I free?")), to: c.id)
        let text = tr("""
        **内存快满了，系统在频繁换页（每秒 24M），所以会卡。** 16G 用了 14G，swap 也用了 5.6G。
        
        能腾出来的主要有三块：
        - **webpack --mode production** 正在跑，占 4.3G、CPU 182%。是你自己的构建，建议先**暂停**，等内存缓下来再继续，进度不会丢。
        - 三个残留进程约 **2.6G**：`next dev`（两天没有连接）、`playwright-mcp`（启动它的 Claude Code 会话已经结束）、`vitest --watch`。
        - 闲着的本地模型 **qwen3:8b** 占 5.2G，卸载后下次用会自动再加载。
        
        下面的按钮点了才会执行，结束进程前会再问你一次。
        """, """
        **Memory is nearly full and the system is paging hard (24M/s), which is why it lags.** 14G of 16G is used, plus 5.6G of swap.
        
        Three things would free most of it:
        - **webpack --mode production** is running at 4.3G and 182% CPU. It's your own build, so **pause** it until memory settles; it keeps its progress.
        - Three leftovers hold about **2.6G**: `next dev` (no connections for two days), `playwright-mcp` (the Claude Code session that started it has ended) and `vitest --watch`.
        - The idle local model **qwen3:8b** holds 5.2G; unloading it is fine, it loads again next time it's used.
        
        Nothing runs until you press a button below, and ending a process asks once more.
        """)
        store.append(Turn(role: .assistant, text: text, steps: [Step(tool: "briefing", detail: ""), Step(tool: "explain", detail: "id: leftovers:52877")],
                          suggestions: [
                            SuggestedAction(resourceID: "jobs:demo", action: "pause", title: "webpack --mode production", actionTitle: tr("暂停", "Pause"),
                                            reason: tr("你自己的构建，暂停不丢进度", "Your own build; pausing keeps its progress"), risk: 1, memory: 4403 << 20),
                            SuggestedAction(resourceID: "leftovers:41210", action: "end", title: "next dev -p 3000", actionTitle: tr("结束", "End"),
                                            reason: tr("两天没有连接", "No connections for two days"), risk: 2, memory: 1400 << 20),
                            SuggestedAction(resourceID: "local-models:qwen3", action: "unload", title: "qwen3:8b", actionTitle: tr("卸载", "Unload"),
                                            reason: tr("闲置，下次用会自动加载", "Idle; it loads again when used"), risk: 1, memory: 5325 << 20),
                          ], tokens: 9800), to: c.id)
        return store
    }

    /// A made-up coordination log.
    static func demoLog() -> StewardLog {
        let log = StewardLog(url: nil)
        let claude = AgentSessionRef(id: "4242@1", agent: "Claude Code", pid: 4242, folder: "/Users/demo/code/storefront")
        let codex = AgentSessionRef(id: "5151@1", agent: "Codex", pid: 5151, folder: "/Users/demo/code/billing-api")
        let now = Date()
        log.add(StewardEvent(kind: .held, session: claude, command: "pnpm run build", summary: tr("拦下了 Claude Code · storefront 的 pnpm run build：内存快用完了", "Held back Claude Code · storefront's pnpm run build: memory nearly exhausted"), at: now.addingTimeInterval(-540)))
        log.add(StewardEvent(kind: .freed, session: codex, command: "cargo test", summary: tr("为 Codex · billing-api 的 cargo test 腾出了内存：卸载 qwen3:8b（5.2G）", "Made room for Codex · billing-api's cargo test: unloaded qwen3:8b (5.2G)"), at: now.addingTimeInterval(-420)))
        log.add(StewardEvent(kind: .resumed, session: claude, command: "pnpm run build", summary: tr("告诉 Claude Code · storefront 现在有空间了", "Told Claude Code · storefront there is room again"), at: now.addingTimeInterval(-120)))
        log.add(StewardEvent(kind: .message, session: codex, summary: tr("给 Codex：storefront 在构建，先别同时跑整套测试", "To Codex: storefront is building, don't run the full test suite at the same time"), at: now.addingTimeInterval(-60)))
        return log
    }

    private static func renderLogo(to url: URL, dark: Bool) {
        let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            ?? URL(fileURLWithPath: "Resources/AppIcon.icns")
        guard let icon = NSImage(contentsOf: iconURL) else { return }
        let canvas = NSSize(width: 512, height: 600)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1200, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = canvas
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill()
            NSRect(origin: .zero, size: canvas).fill()
            icon.draw(in: NSRect(x: 32, y: 54, width: 448, height: 448), from: .zero, operation: .sourceOver, fraction: 1)
            let title = "Mopsy"
            (title as NSString).draw(at: NSPoint(x: 32, y: 20), withAttributes: [
                .font: NSFont.systemFont(ofSize: 18, weight: .semibold),
                .foregroundColor: NSColor.labelColor,
            ])
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func renderMenuBarIcons(to url: URL, dark: Bool) {
        let cases: [(String, NSImage)] = [
            (tr("只显示内存", "Memory only"), MenuBarIcon.compact(fraction: 0.72, level: .warning, top: "72%", bottom: [], badge: 2, large: true)),
            (tr("内存 + swap", "Memory + swap"), MenuBarIcon.compact(fraction: 0.72, level: .warning, top: "72%", bottom: [("S", "22G")], badge: 2)),
            (tr("内存 + CPU", "Memory + CPU"), MenuBarIcon.compact(fraction: 0.45, level: .normal, top: "45%", bottom: [("C", "31%")], badge: 0)),
            (tr("内存 + swap + CPU", "Memory + swap + CPU"), MenuBarIcon.compact(fraction: 0.94, level: .critical, top: "94%", bottom: [("S", "30G"), ("C", "8%")], badge: 3)),
        ]
        let scale: CGFloat = 2, rowH: CGFloat = 30, w: CGFloat = 320
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(rowH * CGFloat(cases.count) * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: rowH * CGFloat(cases.count))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(x: 0, y: 0, width: w, height: rep.size.height).fill()
            for (i, c) in cases.enumerated() {
                let y = rep.size.height - CGFloat(i + 1) * rowH
                (c.0 as NSString).draw(at: NSPoint(x: 10, y: y + 8), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: dark ? NSColor.white.withAlphaComponent(0.9) : NSColor.black.withAlphaComponent(0.78)])
                c.1.draw(in: NSRect(x: 150, y: y + (rowH - c.1.size.height) / 2, width: c.1.size.width, height: c.1.size.height))
                ("\(Int(c.1.size.width))pt" as NSString).draw(at: NSPoint(x: 262, y: y + 8), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: dark ? NSColor.white.withAlphaComponent(0.75) : NSColor.black.withAlphaComponent(0.65)])
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func render<V: View>(_ view: V, width: CGFloat, height: CGFloat? = nil, to url: URL) {
        let host = NSHostingView(rootView: view)
        let size = height.map { NSSize(width: width, height: $0) } ?? NSSize(width: width, height: host.fittingSize.height)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let final = height == nil ? NSSize(width: width, height: host.fittingSize.height) : size
        window.setContentSize(final)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.display()
        // Ask the window server for our own window's pixels: unlike cacheDisplay, this includes scroll views.
        // Capturing a window owned by this process needs no Screen Recording permission.
        if let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]) {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: url)
        } else if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        window.orderOut(nil)
    }
}
