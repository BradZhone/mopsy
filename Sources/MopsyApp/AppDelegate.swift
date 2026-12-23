import AppKit
import SwiftUI
import MopsyCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let model = AppModel()
    private let notifier = Notifier()
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var assistantWindow: NSWindow?
    /// Made on first use; its conversations live on disk, so closing the window loses nothing.
    private lazy var assistant = AssistantModel(app: model)
    /// Same panel as the popover, in a normal window: for when the menu bar icon is hidden behind the notch.
    private var panelWindow: NSPanel?
    private var lastTitle = ""
    private var ticks = 0

    func applicationDidFinishLaunching(_ note: Notification) {
        installMainMenu()
        // One menu bar icon is enough. Read-only `--snapshot` renders (used by the docs and checks) don't count.
        if let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current }
            if !others.isEmpty {
                let table = ProcTable.snapshot(.full)
                if others.contains(where: { !(table.procs[$0.processIdentifier]?.argv.contains("--snapshot") ?? false) }) {
                    NSApp.terminate(nil)
                    return
                }
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Keeps the position the user ⌘-drags it to across launches.
        statusItem.autosaveName = "MopsyStatusItem"
        statusItem.behavior = []
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.setAccessibilityLabel("Mopsy")

        popover.behavior = .transient
        popover.delegate = self

        notifier.model = model
        notifier.openPanel = { [weak self] in self?.showPopover() }
        model.onNotify = { [weak self] in self?.notifier.post($0) }
        model.onTick = { [weak self] in
            guard let self else { return }
            self.updateStatusItem()
            self.ticks += 1
            if self.ticks % 15 == 0 { self.checkStatusItemVisible() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.model.didWake()
        }
        model.start()
        updateStatusItem()
        // On a notched MacBook with a crowded menu bar, macOS hides the newest icons. If ours is one of them,
        // the app would look like it never opened, so show the panel in a window instead.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.checkStatusItemVisible()
            if !self.model.settings.onboarded { self.showWelcome() } else if self.model.menuBarHidden { self.showPanelWindow() }
        }
    }

    /// A menu bar app has no main menu of its own, and without one ⌘V has no Paste command to reach the focused
    /// text field (the assistant's API key field, for one). The menu bar item itself is untouched: this only
    /// supplies the commands the system menu bar shows while one of the app's windows is frontmost.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: tr("退出 Mopsy", "Quit Mopsy"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let editTitle = tr("编辑", "Edit")
        let editItem = NSMenuItem(title: editTitle, action: nil, keyEquivalent: "")
        main.addItem(editItem)
        let edit = NSMenu(title: editTitle)
        editItem.submenu = edit
        // nil target: each command goes to the focused responder, which is what makes them work in any text field.
        edit.addItem(withTitle: tr("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = main
    }

    /// First launch only: pick a starting point. Closing the window counts as "skip".
    private func showWelcome() {
        let w = NSWindow(contentViewController: NSHostingController(rootView: OnboardingView(model: model, notifier: notifier) { [weak self] in
            self?.welcomeWindow?.close()
        }))
        w.title = "Mopsy"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        welcomeWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// Double-clicking the app (Finder, Spotlight, Launchpad) while it already runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        checkStatusItemVisible()
        if model.menuBarHidden { showPanelWindow() } else { showPopover() }
        return false
    }

    private func checkStatusItemVisible() {
        guard let w = statusItem?.button?.window else { return }
        let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(w.windowNumber)) as? [[String: Any]]
        var onscreen = info?.first?[kCGWindowIsOnscreen as String] as? Bool ?? true
        // For testing the hidden-icon path without rearranging the real menu bar.
        if ProcessInfo.processInfo.environment["MOPSY_PRETEND_HIDDEN"] == "1" { onscreen = false }
        if model.menuBarHidden != !onscreen { model.menuBarHidden = !onscreen }
    }

    func applicationWillTerminate(_ note: Notification) { model.resumeAllPaused() }

    // MARK: Menu bar item

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let s = model.stats, settings = model.settings
        var parts: [String] = []
        if settings.showMemoryInMenuBar { parts.append(String(format: "%2.0f%%", s.memoryFraction * 100)) }
        if settings.showSwapInMenuBar && s.swapTotal > 0 { parts.append("⇄" + formatBytes(s.swapUsed)) }
        if settings.showCPUInMenuBar { parts.append(String(format: "CPU %2.0f%%", model.cpu * 100)) }
        let badge = model.badgeCount
        let paused = model.pausedUntil != nil
        let key = "\(parts)|\(badge)|\(paused)|\(s.pressure.rawValue)|\(Int(s.memoryFraction * 20))|\(L10n.current.rawValue)"
        guard key != lastTitle else { return }
        lastTitle = key

        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let title = NSMutableAttributedString()
        if parts.isEmpty {
            button.image = MenuBarIcon.bar(fraction: s.memoryFraction, level: s.pressure)
        } else if parts.count == 1 && !settings.showMemoryInMenuBar {
            title.append(NSAttributedString(string: " " + parts[0], attributes: [.font: font, .baselineOffset: 0.5]))
            button.image = MenuBarIcon.bar(fraction: s.memoryFraction, level: s.pressure)
        } else if parts.count == 1 {
            button.image = MenuBarIcon.compact(fraction: s.memoryFraction, level: s.pressure, top: parts[0], bottom: [], badge: badge, large: true)
        } else {
            // Two or three numbers on one line no longer fit beside the notch; stack them in two short rows instead.
            var bottom: [(String, String)] = []
            if settings.showSwapInMenuBar && s.swapTotal > 0 { bottom.append(("S", formatBytes(s.swapUsed))) }
            if settings.showCPUInMenuBar { bottom.append(("C", String(format: "%.0f%%", model.cpu * 100))) }
            let top = settings.showMemoryInMenuBar ? String(format: "%.0f%%", s.memoryFraction * 100) : nil
            button.image = MenuBarIcon.compact(fraction: s.memoryFraction, level: s.pressure, top: top, bottom: bottom, badge: badge)
        }
        if badge > 0 && (parts.isEmpty || (parts.count == 1 && !settings.showMemoryInMenuBar)) {
            title.append(NSAttributedString(string: " ⚠\(badge)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.systemOrange]))
        }
        if paused { title.append(NSAttributedString(string: " ⏸", attributes: [.font: font])) }
        button.attributedTitle = title
        // Showing more numbers may push the icon behind the notch; find out soon rather than on the next periodic check.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.checkStatusItemVisible() }
        button.toolTip = (parts.count > 1 ? tr("M 内存，S swap，C CPU。", "M memory, S swap, C CPU. ") : "")
            + tr("内存 \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory))，压力\(s.pressure.label)；swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))",
                 "Memory \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory)), pressure \(s.pressure.label); swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))")
            + (badge > 0 ? tr("；\(badge) 项可清理", "; \(plural(badge, "item", "items")) to clean") : "")
        settingsWindow?.title = tr("Mopsy 设置", "Mopsy Settings")
    }

    // MARK: Popover and windows

    /// A SwiftUI view observing the model re-renders on every 2-second tick even while its popover or window is
    /// closed, and that redraw was most of the app's idle CPU. So the panel's view exists only while it is shown.
    private func makePanelHost() -> NSHostingController<PanelView> {
        let host = NSHostingController(rootView: PanelView(model: model, openSettings: { [weak self] tab in self?.openSettings(tab) },
                                                           openAssistant: { [weak self] q in self?.openAssistant(q) },
                                                           quit: { NSApp.terminate(nil) }))
        if #available(macOS 13.0, *) { host.sizingOptions = .preferredContentSize }
        return host
    }

    func popoverWillShow(_ notification: Notification) { model.panelVisible = true }
    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        model.panelVisible = panelWindow?.isVisible ?? false
    }
    func windowWillClose(_ notification: Notification) {
        if let w = notification.object as? NSPanel, w === panelWindow {
            DispatchQueue.main.async { w.contentViewController = nil }
            model.panelVisible = popover.isShown
        } else if let w = notification.object as? NSWindow, w === settingsWindow {
            DispatchQueue.main.async { w.contentViewController = nil }
        } else if let w = notification.object as? NSWindow, w === assistantWindow {
            // Like the panel: no view (and no redraws) while it is closed.
            DispatchQueue.main.async { w.contentViewController = nil }
        } else if let w = notification.object as? NSWindow, w === welcomeWindow {
            if !model.settings.onboarded { model.settings.onboarded = true }
            DispatchQueue.main.async { [weak self] in self?.welcomeWindow = nil }
        }
    }

    private func showPanelWindow() {
        if panelWindow == nil {
            let host = makePanelHost()
            let w = NSPanel(contentViewController: host)
            w.setContentSize(host.view.fittingSize)
            w.title = "Mopsy"
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.isFloatingPanel = false
            w.isReleasedWhenClosed = false
            w.delegate = self
            // Must also appear over full-screen apps (the menu bar, and so the popover, does).
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.level = .floating
            w.hidesOnDeactivate = false
            panelWindow = w
        }
        if let w = panelWindow, w.contentViewController == nil { w.contentViewController = makePanelHost() }
        // Top-right of the screen with the menu bar, placed after SwiftUI has sized the content.
        if let w = panelWindow, !w.isVisible, let screen = NSScreen.screens.first {
            if let v = w.contentViewController?.view, v.fittingSize.width > 100 { w.setContentSize(v.fittingSize) }
            let f = screen.visibleFrame
            w.setFrameTopLeftPoint(NSPoint(x: f.maxX - w.frame.width - 16, y: f.maxY - 8))
        }
        if model.lastScan == nil || Date().timeIntervalSince(model.lastScan!) > 10 { model.scan() }
        model.panelVisible = true
        NSApp.activate(ignoringOtherApps: true)
        // A menu bar app is often not allowed to become active (macOS 14+); show the window regardless.
        panelWindow?.orderFrontRegardless()
        panelWindow?.makeKey()

    }

    @objc private func togglePopover() {
        popover.isShown ? popover.performClose(nil) : showPopover()
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if let last = model.lastScan, Date().timeIntervalSince(last) > 10 { model.scan() } else if model.lastScan == nil { model.scan() }
        if popover.contentViewController == nil { popover.contentViewController = makePanelHost() }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// The assistant's window; a question from the panel starts or continues the selected conversation there.
    private func openAssistant(_ question: String?) {
        popover.performClose(nil)
        let makeView = { [unowned self] in
            NSHostingController(rootView: AssistantView(model: assistant, app: model, openSettings: { [weak self] in self?.openSettings(.assistant) }))
        }
        if assistantWindow == nil {
            let w = NSWindow(contentViewController: makeView())
            w.title = tr("Mopsy 助手", "Mopsy Assistant")
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 820, height: 600))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("MopsyAssistant")
            if w.frame.origin == .zero { w.center() }
            assistantWindow = w
        } else if assistantWindow?.contentViewController == nil {
            let size = assistantWindow!.contentLayoutRect.size
            assistantWindow?.contentViewController = makeView()
            assistantWindow?.setContentSize(size)
        }
        assistant.reload()
        if let q = question?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            // A question from the panel continues a recent conversation, or starts a new one.
            if let c = assistant.current, Date().timeIntervalSince(c.updated) > 30 * 60 { assistant.newChat() }
            assistant.ask(q)
        }
        NSApp.activate(ignoringOtherApps: true)
        assistantWindow?.makeKeyAndOrderFront(nil)
    }

    /// Nil keeps the tab the user last looked at, as Settings windows on the Mac do.
    private func openSettings(_ tab: AppModel.SettingsTab?) {
        popover.performClose(nil)
        panelWindow?.close()
        if let tab { model.settingsTab = tab }
        if model.settingsTab == .history { model.reloadJournal() }
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, notifier: notifier)))
            w.title = tr("Mopsy 设置", "Mopsy Settings")
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 720, height: 560))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        } else if settingsWindow?.contentViewController == nil {
            let size = settingsWindow!.contentLayoutRect.size
            settingsWindow?.contentViewController = NSHostingController(rootView: SettingsView(model: model, notifier: notifier))
            settingsWindow?.setContentSize(size)
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
