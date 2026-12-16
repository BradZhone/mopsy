import AppKit
import Combine
import MopsyKit
import MopsySteward
import MopsyCore
import MopsyPanel
import MopsyPlugins

/// All app state. Lives on the main thread; scans and reaps run on their own serial queues.
final class AppModel: ObservableObject {
    struct Sample { let memory: Double; let swap: Double; let cpu: Double }
    enum Outcome { case cleaned(UInt64), gone, failed(String) }
    enum SettingsTab: Hashable { case general, rules, protect, alerts, plugins, assistant, servers, history }

    @Published private(set) var stats = SystemStats.read()
    @Published private(set) var cpu: Double = 0
    @Published private(set) var history: [Sample] = []
    @Published private(set) var apps: [AppUsage] = []
    @Published private(set) var growth: [GrowthAlert] = []
    /// The menu bar icon is not on screen (macOS hides icons that don't fit beside the notch).
    @Published var menuBarHidden = false
    @Published private(set) var findings: [Finding] = []
    /// What automation is doing about each finding of a rule set to 自动.
    @Published private(set) var autoStatus: [String: AutoStatus] = [:]
    /// Big processes of other users (root services): the per-app list would otherwise miss them.
    @Published private(set) var otherApps: [AppUsage] = []
    /// Bytes per second moved between RAM and swap.
    @Published private(set) var paging: Double = 0
    /// The user's own running tasks that use the most memory or CPU (not leftovers), heaviest first.
    @Published private(set) var jobs: [HeavyJob] = []
    @Published private(set) var paused: [PausedJob] = []
    /// AI agent sessions and loaded local models, while the panel is open.
    @Published private(set) var aiResources: [Resource] = []
    /// Running VMs, clusters and developer services, while the panel is open.
    @Published private(set) var devResources: [Resource] = []
    /// Rebuildable developer caches on disk. Sized in the background, at most every ten minutes.
    @Published private(set) var diskResources: [Resource] = []
    private var diskSizing = false
    private var lastDiskRead = Date.distantPast
    /// A newer release than this one, when the daily check found one.
    @Published private(set) var updateAvailable: String?
    private var lastUpdateCheck = Date.distantPast

    /// The built-in assistant's last answer, and whether it is thinking.
    @Published private(set) var assistantReply: String?
    @Published private(set) var assistantBusy = false
    lazy var steward = Steward(settings: { [settingsBox] in settingsBox.value },
                               memoryURL: readOnly ? nil : Paths.supportDir.appendingPathComponent("assistant-memory.json"),
                               usageURL: readOnly ? nil : Paths.supportDir.appendingPathComponent("assistant-usage.json"))

    /// Actions agents asked for over MCP that wait for the user, and the work they registered.
    @Published private(set) var agentRequests: [PendingAction] = []
    /// Servers from `mopsy remote`. The demo shows made-up ones; read-only snapshots of the real Mac show none.
    lazy var servers = ServersModel(hub: readOnly ? RemoteHub(store: RemoteHostStore(url: nil)) : RemoteHub())
    @Published private(set) var agentTasks: [AgentTask] = []
    private lazy var pendingStore = PendingActionStore(url: readOnly ? nil : Paths.supportDir.appendingPathComponent("pending-actions.json"))
    private lazy var taskStore = AgentTaskStore(url: readOnly ? nil : Paths.supportDir.appendingPathComponent("agent-tasks.json"))
    private var notifiedRequests = Set<String>()
    private var lastAgentPoll = Date.distantPast
    private let pagingSampler = PagingSampler()
    private var lastOtherAppsRead = Date.distantPast
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var lastScan: Date?
    @Published private(set) var scanning = false
    @Published private(set) var journalEntries: [JournalEntry] = []
    @Published private(set) var toast: String?
    @Published var settingsTab: SettingsTab = .rules
    @Published var settings: Settings { didSet { settingsChanged(from: oldValue) } }

    var pausedUntil: Date? { policy.pausedUntil.flatMap { $0 > Date() ? $0 : nil } }
    let journal = Journal()
    var onNotify: ((Notifier.Message) -> Void)?
    var onTick: (() -> Void)?

    private var policy = PolicyState()
    private var pressure = PressureWatch()
    private let cpuSampler = CPUSampler()
    private var lastUsageTable: ProcTable?
    private var timers: [Timer] = []
    private var scanTimer: Timer?
    private var saveWork: DispatchWorkItem?
    /// When the settings file last changed, as far as this app knows: its own saves and loads. A newer date means
    /// someone else wrote it (`mopsy config`, a hand edit), so the app picks the change up instead of overwriting it.
    private var settingsFileDate: Date?
    private var rescanWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private let scanQueue = DispatchQueue(label: "mopsy.scan", qos: .utility)
    private let reapQueue = DispatchQueue(label: "mopsy.reap", qos: .userInitiated)
    // Every action goes through the broker, the same gate the CLI and agents use.
    private let leftoversPlugin = LeftoversPlugin()
    private lazy var jobsPlugin = JobsPlugin(store: readOnly ? PausedJobStore(url: nil) : PausedJobStore())
    private let appsPlugin = AppsPlugin()
    // Containers are polled by the app's own monitor; the plugin is here so approved agent requests can stop them.
    private lazy var registry = PluginRegistry([leftoversPlugin, jobsPlugin, appsPlugin, AgentsPlugin(), LocalModelsPlugin(),
                                                ContainersPlugin(), VMsPlugin(), DevServicesPlugin(), DiskPlugin()]
                                               + (readOnly ? [] : PackPlugin.load().plugins))
    /// Ids of user-installed plugins (JSON packs and external executables), shown with the AI tools' generic rows.
    private lazy var userPluginIDs = Set(registry.plugins.map(\.manifest.id).filter { $0.hasPrefix("pack.") || $0.hasPrefix("ext.") })
    /// Every installed plugin, for the settings screen. Containers are polled by the app itself, so their manifest
    /// is listed here and their switch is `dockerEnabled`.
    lazy var pluginManifests: [PluginManifest] = registry.plugins.map(\.manifest)
    private lazy var broker = ActionBroker(registry: registry, settings: { [settingsBox] in settingsBox.value },
                                           journal: readOnly ? nil : journal)
    /// The settings as plain data for the broker, which runs on the reap queue.
    private let settingsBox = SettingsBox()
    private let growthTracker = GrowthTracker()
    /// While the panel is closed nobody sees the per-app list, so it is only refreshed right before each scan.
    var panelVisible = false {
        didSet { if panelVisible && !oldValue { refreshUsage(); pollDocker(force: true); refreshOtherApps(); refreshDisk(); servers.refresh() } }
    }

    /// `du` over large caches takes seconds, so it runs on its own queue and never holds up the panel.
    func refreshDisk(force: Bool = false) {
        guard !readOnly, !diskSizing, force || Date().timeIntervalSince(lastDiskRead) > 600,
              !settings.disabledPlugins.contains(DiskPlugin.id) else { return }
        diskSizing = true
        let settings = self.settings
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let ctx = CollectContext(settings: settings, table: ProcTable(procs: []), before: nil)
            let found = self.registry.collect(ctx, only: [DiskPlugin.id]).resources
            DispatchQueue.main.async {
                self.diskSizing = false
                self.lastDiskRead = Date()
                self.diskResources = found
            }
        }
    }

    @Published private(set) var docker: DockerStatus?
    @Published private(set) var stoppingGroups: Set<String> = []
    private lazy var dockerMonitor = DockerMonitor(storeURL: readOnly ? nil : Paths.supportDir.appendingPathComponent("docker-activity.json"))
    private let dockerQueue = DispatchQueue(label: "mopsy.docker", qos: .utility)
    private var dockerPolling = false
    private var lastDockerPoll = Date.distantPast
    private var lastScanTable: ProcTable?

    /// Read-only models (used by `--snapshot`) never clean, notify, or save settings.
    let readOnly: Bool

    init(readOnly: Bool = false) {
        self.readOnly = readOnly
        settings = Settings.load()
        L10n.language = settings.language
        settingsBox.value = settings
        policy.graceUntil = Date().addingTimeInterval(settings.graceAfterLaunchMinutes * 60)
    }

    // MARK: Timers

    func start() {
        // Nothing stays frozen behind the user's back: whatever an earlier run (or the CLI) paused is resumed.
        if !readOnly { jobsPlugin.store.resumeAll() }
        _ = cpuSampler.sample()
        tick()
        refreshUsage { [weak self] in self?.scan() }
        timers = [every(2) { [weak self] in self?.tick() },
                  every(5) { [weak self] in if self?.panelVisible == true { self?.refreshUsage(); self?.refreshOtherApps(); self?.servers.refresh() } },
                  every(15) { [weak self] in self?.pollDocker() }]
        pollDocker(force: true)
        rescheduleScan()
        reloadJournal()
    }

    private func every(_ seconds: TimeInterval, _ body: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: seconds, repeats: true) { _ in body() }
        t.tolerance = seconds / 5
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    private func rescheduleScan() {
        scanTimer?.invalidate()
        // A fresh usage snapshot right before the scan gives the CPU baseline: the scan's CPU % is averaged over that gap.
        scanTimer = every(max(10, settings.scanIntervalSeconds)) { [weak self] in
            guard let self else { return }
            if self.panelVisible { self.scan() } else { self.refreshUsage { self.rescanSoon(2) } }
        }
    }

    private func tick() {
        stats = SystemStats.read()
        if let c = cpuSampler.sample() { cpu = c }
        paging = pagingSampler.sample(stats)
        history.append(Sample(memory: stats.memoryFraction, swap: stats.swapTotal == 0 ? 0 : 1 - stats.swapFreeFraction, cpu: cpu))
        if history.count > 90 { history.removeFirst(history.count - 90) }
        pollAgents()
        pickUpSettingsWrittenElsewhere()
        checkForUpdate()
        if pressure.update(stats, settings: settings, now: Date()) {
            refreshOtherApps(force: true) { [weak self] in
                guard let self else { return }
                self.onNotify?(.pressure(self.stats, reclaimable: self.cleanable, idleContainers: self.idleContainerGroups,
                                         top: Array(self.allApps.prefix(3)), jobs: Array(self.jobs.prefix(3)),
                                         restartHint: self.memoryRisk.restartHint))
                if self.settings.assistantEnabled && self.settings.assistantActsOnPressure { self.assistantHandlesPressure() }
            }
        }
        onTick?()
    }

    private func refreshUsage(then: (() -> Void)? = nil) {
        let settings = self.settings
        // Command lines and folders are only read when someone will look at the task list.
        let wantJobs = panelVisible || memoryRisk.level != .none || !paused.isEmpty
        let wantAI = panelVisible
        let before = lastUsageTable
        let pausedIDs = Set(paused.map(\.id))
        scanQueue.async { [weak self] in
            guard let self else { return }
            let table = ProcTable.snapshot(wantJobs ? .full : .usage)
            // Jobs run first and claim their processes, so the per-app totals don't count them again.
            let ctx = CollectContext(settings: settings, table: table, before: before)
            // AI sessions and local models only matter to someone looking (they cost an HTTP call to each local runtime).
            let ai: Set<String> = wantAI ? Set([AgentsPlugin.id, LocalModelsPlugin.id, VMsPlugin.id, DevServicesPlugin.id]).union(self.userPluginIDs) : []
            let found = self.registry.collect(ctx, only: Set(wantJobs ? [JobsPlugin.id, AppsPlugin.id] : [AppsPlugin.id]).union(ai)).resources
            let aiFound = found.filter { $0.plugin == AgentsPlugin.id || $0.plugin == LocalModelsPlugin.id }
            let devFound = found.filter { $0.plugin == VMsPlugin.id || $0.plugin == DevServicesPlugin.id || self.userPluginIDs.contains($0.plugin) }
            let jobs = found.compactMap(self.jobsPlugin.job).filter { !pausedIDs.contains($0.id) }
            let usage = found.compactMap(self.appsPlugin.app)
            let grown = self.growthTracker.update(table, uid: getuid(), settings: settings, now: Date())
            let paused = self.jobsPlugin.store.all
            DispatchQueue.main.async {
                self.jobs = jobs
                self.paused = paused
                if wantAI { self.aiResources = aiFound; self.devResources = devFound }
                self.lastUsageTable = table
                self.apps = usage
                self.growth = grown.all
                if !grown.new.isEmpty && !self.readOnly { self.onNotify?(.growth(grown.new)) }
                then?()
            }
        }
    }

    /// Own apps and other users' big processes, largest first.
    var allApps: [AppUsage] { (apps + otherApps).sorted { $0.bytes > $1.bytes } }

    var memoryRisk: MemoryRisk { MemoryRisk.assess(stats, uptime: systemUptime(), paging: paging) }

    /// `top` costs about 0.4 s of CPU, so at most once a minute and only when someone looks.
    func refreshOtherApps(force: Bool = false, then: (() -> Void)? = nil) {
        guard force || Date().timeIntervalSince(lastOtherAppsRead) >= 60 else { then?(); return }
        lastOtherAppsRead = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let big = otherUsersBigProcesses()
            DispatchQueue.main.async { self?.otherApps = big; then?() }
        }
    }

    // MARK: Scanning and policy

    func scan() {
        guard !scanning else { return }
        scanning = true
        let before = lastUsageTable
        let settings = self.settings
        scanQueue.async { [weak self] in
            guard let self else { return }
            let ctx = CollectContext(settings: settings, inputs: ScanInputs.live(before: before))
            let found = self.registry.collect(ctx, only: [LeftoversPlugin.id]).resources.compactMap(self.leftoversPlugin.finding)
            DispatchQueue.main.async {
                self.lastScanTable = ctx.table
                self.finishScan(found, at: ctx.now)
            }
        }
    }

    private func finishScan(_ found: [Finding], at takenAt: Date) {
        scanning = false
        lastScan = takenAt
        let visible = visibleFindings(found, settings: settings).filter { !busy.contains($0.id) }
        // Rows being cleaned stay on screen (marked 清理中) until their reap finishes.
        findings = findings.filter { busy.contains($0.id) } + visible
        pruneIgnored(liveKeys: Set(found.map(\.root.identity.key)))

        guard !readOnly else {
            var preview = policy
            autoStatus = decide(visible, settings: settings, state: &preview, now: Date()).status
            onTick?()
            return
        }
        let d = decide(visible, settings: settings, state: &policy, now: Date())
        autoStatus = d.status
        for f in d.shadow { journal.append(JournalEntry(kind: .wouldClean, finding: f)) }
        if !d.shadow.isEmpty { reloadJournal() }
        if !d.autoClean.isEmpty { clean(d.autoClean, auto: true) }
        if !d.notify.isEmpty { onNotify?(.findings(d.notify)) }
        onTick?()
    }

    /// Ignored identities only matter while the process lives.
    private func pruneIgnored(liveKeys: Set<String>) {
        let kept = settings.ignoredIdentities.filter { key in
            liveKeys.contains(key) || ProcIdentity(key: key).map(MopsyCore.isAlive) == true
        }
        if kept.count != settings.ignoredIdentities.count { settings.ignoredIdentities = kept }
    }

    // MARK: Actions

    var cleanable: [Finding] { findings.filter { $0.verdict != .observe && $0.cleanable && settings.mode($0.rule) != .list } }
    var infoOnly: [Finding] {
        let ids = Set(cleanable.map(\.id))
        // A big process that already shows up as a running task is not repeated as a memory hog.
        let inJobs = Set(jobs.flatMap { $0.members.map(\.pid) })
        return findings.filter { !ids.contains($0.id) && !($0.rule == RuleID.memoryHog && inJobs.contains($0.root.pid)) }
    }
    /// Items waiting for automation will go away on their own; the badge counts what needs the user.
    var badgeCount: Int { cleanable.filter { if case .due = autoStatus[$0.id] { return false }; return true }.count }
    var pendingAutoCount: Int { cleanable.filter { if case .due = autoStatus[$0.id] { return true }; return false }.count }

    func clean(_ items: [Finding], auto: Bool = false) {
        guard !readOnly else { return }
        let todo = items.filter { $0.cleanable && !busy.contains($0.id) }
        guard !todo.isEmpty else { return }
        busy.formUnion(todo.map(\.id))
        if auto { for f in todo { policy.noteAutoClean(rule: f.rule, at: Date()) } }
        reapQueue.async { [weak self] in
            var outcomes: [(Finding, Outcome)] = []
            guard let self else { return }
            for f in todo {
                // Manual cleans were confirmed in the panel; automatic ones are checked against the rule's suggestion.
                let o = self.broker.perform(ActionRequest(resourceID: LeftoversPlugin.id + ":" + f.id, action: LeftoversPlugin.end.id,
                                                          origin: auto ? .rule(f.rule) : .user, confirmed: !auto))
                let outcome: Outcome = o.status == .gone ? .gone : o.status == .done ? .cleaned(f.reclaimBytes) : .failed(o.message)
                outcomes.append((f, outcome))
            }
            DispatchQueue.main.async { self.finishClean(outcomes, auto: auto) }
        }
    }

    private func finishClean(_ outcomes: [(Finding, Outcome)], auto: Bool) {
        let ids = Set(outcomes.map { $0.0.id })
        busy.subtract(ids)
        findings.removeAll { ids.contains($0.id) }
        var freed: UInt64 = 0, failed: [String] = []
        for (f, o) in outcomes {
            switch o {
            case .cleaned(let b): freed += b
            case .gone: break
            case .failed(let why): failed.append(tr("\(f.displayName)：\(why)", "\(f.displayName): \(why)"))
            }
        }
        let done = outcomes.count - failed.count
        var msg = tr("已清理 \(done) 项，约 \(formatBytes(freed))", "Cleaned \(plural(done, "item", "items")), about \(formatBytes(freed))")
        if !failed.isEmpty { msg += tr("；\(failed.count) 项失败", "; \(failed.count) failed") }
        show(toast: msg)
        if auto { onNotify?(.autoCleaned(outcomes.map(\.0), freed: freed, failed: failed)) }
        reloadJournal()
        refreshUsage()
        rescanSoon(1.5)
    }

    func terminate(_ app: AppUsage, force: Bool = false) {
        guard !readOnly, !app.otherUser, !app.members.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = force ? .critical : .warning
        alert.messageText = force ? tr("强制结束「\(app.name)」？", "Force quit “\(app.name)”?") : tr("退出「\(app.name)」？", "Quit “\(app.name)”?")
        let action = force ? tr("会直接结束这 \(app.processes) 个进程，未保存的数据会丢失。", "This ends \(plural(app.processes, "process", "processes")) right away. Unsaved data will be lost.")
            : tr("会先请求程序自己退出，再给它 \(formatAge(4)) 清理时间；不会自动强制结束。", "Mopsy asks the app to quit, then gives it \(formatAge(4)) to clean up. It is never force quit automatically.")
        alert.informativeText = tr("约占 \(formatBytes(app.bytes))。\n\n\(action)", "Uses about \(formatBytes(app.bytes)).\n\n\(action)")
            + (force ? tr("\n\n只会处理本次看到的进程，并逐一核对 PID 和启动时间，不会跟着 PID 复用误杀别的程序。", "\n\nOnly the processes seen just now are ended, each checked by PID and start time, so a reused PID never takes down another program.")
                     : tr("\n\n如果它仍不退出，之后可以再点「强制结束」。", "\n\nIf it still doesn’t quit, you can click “Force Quit” afterwards."))
        alert.addButton(withTitle: force ? tr("强制结束", "Force Quit") : tr("退出", "Quit"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        reapQueue.async { [weak self] in
            guard let self else { return }
            let o = self.broker.perform(ActionRequest(resourceID: AppsPlugin.id + ":" + app.id,
                                                      action: force ? AppsPlugin.forceQuit.id : AppsPlugin.quit.id,
                                                      origin: .user, confirmed: true))
            DispatchQueue.main.async { self.finishTerminate(app, outcome: o, force: force) }
        }
    }

    private func finishTerminate(_ app: AppUsage, outcome o: ActionOutcome, force: Bool) {
        if o.status == .refused || o.status == .needsConfirmation {
            show(toast: tr("不能结束 \(app.name)：\(o.message)", "Can’t quit \(app.name): \(o.message)"))
        } else if o.status == .failed && !force {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = tr("「\(app.name)」还有进程没有退出", "Some of “\(app.name)” hasn’t quit")
            alert.informativeText = tr("它可能正在保存数据，或者没有响应。要直接强制结束吗？\n\n强制结束会丢失未保存的数据。",
                                       "It may be saving data, or it isn’t responding. Force quit it now?\n\nForce quitting loses unsaved data.")
            alert.addButton(withTitle: tr("强制结束", "Force Quit"))
            alert.addButton(withTitle: tr("稍后处理", "Later"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { terminate(app, force: true) }
        } else {
            show(toast: o.status == .failed ? tr("强制结束 \(app.name) 时\(o.message)", "Force quitting \(app.name): \(o.message)")
                                         : tr("\(o.message)（\(app.processes) 个进程）", "\(o.message) (\(plural(app.processes, "process", "processes")))"))
        }
        reloadJournal()
        refreshUsage()
    }

    // MARK: Heavy tasks

    func pause(_ job: HeavyJob) {
        guard !readOnly else { return }
        let alert = NSAlert()
        alert.messageText = tr("暂停「\(job.name)」？", "Pause “\(job.name)”?")
        let session = job.session.map { tr("tmux 会话：\($0)", "tmux session: \($0)") + "\n" } ?? ""
        let folder = tr("目录：\(job.root.cwd)", "Folder: \(job.root.cwd)")
        alert.informativeText = "\(job.root.commandLine)\n\(session)\(folder)\n\n" + tr(
            "暂停后它不再占 CPU，系统可以把它的 \(formatBytes(job.bytes)) 内存慢慢挪到 swap，腾给你正在用的程序。它的进度不会丢，点「继续」就从停下的地方接着跑。\n\n如果它是个服务（比如别的程序连着的 API），暂停期间那些程序会一直等它的回应。退出 Mopsy 时会自动让它继续。",
            "While paused it uses no CPU, and macOS can gradually move its \(formatBytes(job.bytes)) of memory to swap, freeing it for the apps you are using. Its progress is kept: click “Resume” and it continues where it stopped.\n\nIf it is a service (say, an API other programs talk to), those programs will keep waiting for it while it is paused. Quitting Mopsy resumes it automatically.")
        alert.addButton(withTitle: tr("暂停", "Pause"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        perform(ActionRequest(resourceID: JobsPlugin.id + ":" + job.id, action: JobsPlugin.pause.id, origin: .user))
    }

    func resume(_ p: PausedJob) {
        perform(ActionRequest(resourceID: JobsPlugin.id + ":" + p.id, action: JobsPlugin.resume.id, origin: .user))
    }

    /// Runs one request on the reap queue. A resource the latest collection describes differently (a task paused a
    /// moment ago still offers 暂停, not 继续) is collected again once before giving up.
    private func perform(_ req: ActionRequest, then: ((ActionOutcome) -> Void)? = nil) {
        guard !readOnly else { return }
        let settings = self.settings, before = lastUsageTable
        reapQueue.async { [weak self] in
            guard let self else { return }
            var o = self.broker.perform(req)
            if o.status == .refused, let plugin = req.resourceID.split(separator: ":").first.map(String.init) {
                let ctx = CollectContext(settings: settings, table: ProcTable.snapshot(.full), before: before)
                _ = self.registry.collect(ctx, only: [plugin])
                o = self.broker.perform(req)
            }
            DispatchQueue.main.async {
                self.show(toast: o.message)
                then?(o)
                self.refreshUsage()
            }
        }
    }

    /// A button from a plugin section. Anything above 可撤销 is confirmed here first; the broker checks the rest.
    func act(_ r: Resource, _ a: ActionDescriptor) {
        guard !readOnly else { return }
        if a.risk >= .restartable {
            let alert = NSAlert()
            alert.alertStyle = a.risk == .destructive ? .critical : .warning
            alert.messageText = tr("\(a.title)「\(r.title)」？", "\(a.title) “\(r.title)”?")
            alert.informativeText = [r.subtitle, r.cost.memory > 0 ? tr("约占 \(formatBytes(r.cost.memory))", "Uses about \(formatBytes(r.cost.memory))") : nil,
                                     a.risk == .destructive ? tr("这个操作可能丢失未保存的数据。", "This may lose unsaved data.")
                                                            : tr("之后需要的话可以重新启动它。", "You can start it again later if you need it.")]
                .compactMap { $0 }.joined(separator: "\n\n")
            alert.addButton(withTitle: a.title)
            alert.addButton(withTitle: tr("取消", "Cancel"))
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        perform(ActionRequest(resourceID: r.id, action: a.id, origin: .user, confirmed: true))
    }

    /// A button the assistant suggested: the same confirmation and broker as the panel's own buttons.
    func act(suggested s: SuggestedAction, then: ((ActionOutcome) -> Void)? = nil) {
        guard !readOnly else { return }
        let risk = RiskTier(rawValue: s.risk) ?? .restartable
        if risk >= .restartable {
            let alert = NSAlert()
            alert.alertStyle = risk == .destructive ? .critical : .warning
            alert.messageText = tr("\(s.actionTitle)「\(s.title)」？", "\(s.actionTitle) “\(s.title)”?")
            alert.informativeText = [s.reason.isEmpty ? nil : s.reason, s.memory > 0 ? tr("约占 \(formatBytes(s.memory))", "Uses about \(formatBytes(s.memory))") : nil,
                                     risk == .destructive ? tr("这个操作可能丢失未保存的数据。", "This may lose unsaved data.")
                                                          : tr("之后需要的话可以重新启动它。", "You can start it again later if you need it.")]
                .compactMap { $0 }.joined(separator: "\n\n")
            alert.addButton(withTitle: s.actionTitle)
            alert.addButton(withTitle: tr("取消", "Cancel"))
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        perform(ActionRequest(resourceID: s.resourceID, action: s.action, origin: .user, confirmed: true), then: then)
    }

    // MARK: Updates

    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    /// Once a day: the latest release's tag from the GitHub API. Shown in the panel footer; updating stays manual.
    private func checkForUpdate() {
        guard !readOnly, settings.checkForUpdates, Date().timeIntervalSince(lastUpdateCheck) > 86400 else { return }
        lastUpdateCheck = Date()
        guard let url = URL(string: "https://api.github.com/repos/BradZhone/mopsy/releases/latest") else { return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession(configuration: .ephemeral).dataTask(with: req) { [weak self] data, _, _ in
            guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = o["tag_name"] as? String, tag.hasPrefix("v") else { return }
            let latest = String(tag.dropFirst())
            DispatchQueue.main.async {
                self?.updateAvailable = Self.isNewer(latest, than: Self.currentVersion) ? latest : nil
            }
        }.resume()
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Assistant

    /// Shows a request the assistant just made without waiting for the next poll.
    func pollAgentRequestsSoon() { lastAgentPoll = .distantPast }

    /// Memory just ran critically low: the assistant looks, acts within what agents may do, and says what it did.
    private func assistantHandlesPressure() {
        guard !assistantBusy else { return }
        assistantBusy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let prompt = "Memory on this Mac is running critically low right now. Look at what is using it, then do what you may to relieve it (prefer pausing low-priority registered tasks, unloading idle local models, cleaning leftovers). Report in two or three sentences what you did and what still needs the user."
            let answer = try? self.steward.ask(prompt)
            let text = answer?.text ?? ""
            // Kept with the conversations, so what it did can be read back (and its suggestions pressed) later.
            if let answer, !text.isEmpty {
                let store = ConversationStore()
                let c = store.start(tr("内存严重不足时自动处理", "Handled when memory ran critically low"))
                store.append(Turn(role: .assistant, text: text, steps: answer.trail, suggestions: answer.suggestions, tokens: answer.tokens), to: c.id)
            }
            DispatchQueue.main.async {
                self.assistantBusy = false
                guard !text.isEmpty else { return }
                self.assistantReply = text
                self.onNotify?(.assistant(text))
            }
        }
    }

    // MARK: Agents (MCP)

    /// Every few seconds: requests waiting for the user and registered tasks. Both are small files the MCP server writes.
    private func pollAgents() {
        guard !readOnly, Date().timeIntervalSince(lastAgentPoll) >= 4 else { return }
        lastAgentPoll = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let waiting = self.pendingStore.waiting, tasks = self.taskStore.live()
            DispatchQueue.main.async {
                let fresh = waiting.filter { !self.notifiedRequests.contains($0.id) }
                self.notifiedRequests.formUnion(fresh.map(\.id))
                if self.agentRequests != waiting { self.agentRequests = waiting }
                if self.agentTasks != tasks { self.agentTasks = tasks }
                if !fresh.isEmpty { self.onNotify?(.agentRequests(fresh)) }
            }
        }
    }

    /// The user approved an agent's request: it runs as the user's own action, so it is journaled like one.
    func approve(_ p: PendingAction) {
        guard !readOnly else { return }
        if p.risk == .destructive {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = tr("\(p.actionTitle)「\(p.resourceTitle)」？", "\(p.actionTitle) “\(p.resourceTitle)”?")
            alert.informativeText = tr("这是 \(p.agent) 请求的操作，可能会丢失未保存的数据。", "\(p.agent) asked for this. It can lose unsaved data.")
            alert.addButton(withTitle: p.actionTitle)
            alert.addButton(withTitle: tr("取消", "Cancel"))
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        pendingStore.set(p.id, status: .approved)
        agentRequests.removeAll { $0.id == p.id }
        perform(ActionRequest(resourceID: p.resourceID, action: p.action, origin: .user, confirmed: true)) { [weak self] o in
            self?.pendingStore.set(p.id, status: o.succeeded ? .done : .failed, outcome: o.message)
        }
    }

    func deny(_ p: PendingAction) {
        pendingStore.set(p.id, status: .denied, outcome: tr("用户拒绝了", "The user declined"))
        agentRequests.removeAll { $0.id == p.id }
    }

    func resumeAllPaused() {
        jobsPlugin.store.resumeAll()
        paused = []
    }

    func end(_ job: HeavyJob) {
        end(identity: job.root.identity, name: job.name, bytes: job.bytes, detail: job.root.commandLine, resourceID: JobsPlugin.id + ":" + job.id)
    }

    func end(_ p: PausedJob) {
        guard let id = ProcIdentity(key: p.root) else { return }
        end(identity: id, name: p.name, bytes: p.bytes, detail: p.cwd, resourceID: JobsPlugin.id + ":" + p.id)
    }

    private func end(identity: ProcIdentity, name: String, bytes: UInt64, detail: String, resourceID: String) {
        guard !readOnly else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tr("结束「\(name)」？", "End “\(name)”?")
        alert.informativeText = "\(detail)\n\n" + tr("这是一个正在运行的任务，不是残留进程。结束后它没做完的工作就没了，要再跑得重新启动它。如果只是想先让电脑不卡，可以用「暂停」。",
            "This is a running task, not a leftover process. Ending it loses any unfinished work; to run it again you have to start it over. If you only want the Mac to stop lagging for now, use “Pause”.")
        alert.addButton(withTitle: tr("结束", "End"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        reapQueue.async { [weak self] in
            guard let self else { return }
            let o = self.broker.perform(ActionRequest(resourceID: resourceID, action: JobsPlugin.end.id, origin: .user, confirmed: true))
            DispatchQueue.main.async {
                self.paused.removeAll { $0.id == identity.key }
                self.jobs.removeAll { $0.id == identity.key }
                self.show(toast: o.succeeded ? tr("已结束 \(name)，约腾出 \(formatBytes(bytes))", "Ended \(name), freeing about \(formatBytes(bytes))")
                                              : tr("结束 \(name) 失败：\(o.message)", "Couldn’t end \(name): \(o.message)"))
                self.refreshUsage()
            }
        }
    }

    // MARK: Containers

    var idleContainerGroups: [ContainerGroup] {
        guard settings.dockerEnabled else { return [] }
        return docker?.groups.filter { $0.isIdle(after: settings.dockerIdleHours) } ?? []
    }

    /// Every 15 s while the panel is open or an emulated container is running, otherwise every minute.
    func pollDocker(force: Bool = false) {
        guard settings.dockerEnabled, !dockerPolling else { if !settings.dockerEnabled { docker = nil }; return }
        let busy = panelVisible || !(docker?.emulated.isEmpty ?? true)
        guard force || busy || Date().timeIntervalSince(lastDockerPoll) >= 58 else { return }
        dockerPolling = true
        lastDockerPoll = Date()
        let table = lastScanTable, withDisk = panelVisible
        dockerQueue.async { [weak self] in
            guard let self else { return }
            let status = self.dockerMonitor.poll(procs: table, withDisk: withDisk)
            let alerts = status.map { self.dockerMonitor.newEmulationAlerts($0) } ?? []
            DispatchQueue.main.async {
                self.dockerPolling = false
                self.docker = status
                if !alerts.isEmpty && !self.readOnly && self.settings.dockerEmulationAlert { self.onNotify?(.emulated(alerts)) }
            }
        }
    }

    func stopGroup(_ g: ContainerGroup) {
        guard !readOnly, !stoppingGroups.contains(g.id) else { return }
        let alert = NSAlert()
        alert.messageText = tr("停止「\(g.project)」的 \(g.containers.count) 个容器？", "Stop \(plural(g.containers.count, "container", "containers")) of “\(g.project)”?")
        var info = tr("大约能腾出 \(formatBytes(g.memory)) 内存。容器和数据卷都会保留，数据不会丢。",
                       "This frees about \(formatBytes(g.memory)) of memory. The containers and volumes are kept, so no data is lost.")
        if g.connections > 0 { info += tr("\n\n⚠ 现在还有 \(g.connections) 个连接在用它，停了之后用它的程序会连不上。",
                                         "\n\n⚠ Connections still using it: \(g.connections). Programs using it won’t be able to connect once it stops.") }
        else if let t = g.idleFor {
            info += g.idleIsLowerBound ? tr("\n\n已经至少 \(formatAge(t)) 没有程序连接它。", "\n\nNothing has connected to it for at least \(formatAge(t)).")
                                       : tr("\n\n已经 \(formatAge(t)) 没有程序连接它。", "\n\nNothing has connected to it for \(formatAge(t)).")
        }
        info += g.isSupabase ? tr("\n\n要再用时，在项目目录运行 supabase start，或在「清理记录」里点「重新启动」。",
                                  "\n\nTo use it again, run supabase start in the project folder, or click “Restart” in History.")
                             : tr("\n\n要再用时，在「清理记录」里点「重新启动」，或运行 docker start。",
                                  "\n\nTo use it again, click “Restart” in History, or run docker start.")
        alert.informativeText = info
        alert.addButton(withTitle: tr("停止", "Stop"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        stoppingGroups.insert(g.id)
        dockerQueue.async { [weak self] in
            guard let self else { return }
            let failures = self.dockerMonitor.stop(g)
            DispatchQueue.main.async {
                self.stoppingGroups.remove(g.id)
                self.journal.append(JournalEntry(stopped: g, failures: failures))
                self.show(toast: failures.isEmpty ? tr("已停止 \(g.project)，约腾出 \(formatBytes(g.memory))", "Stopped \(g.project), freeing about \(formatBytes(g.memory))")
                                                  : tr("停止 \(g.project) 时有 \(failures.count) 个容器失败",
                                                       "\(plural(failures.count, "container", "containers")) of \(g.project) failed to stop"))
                self.reloadJournal()
                self.pollDocker(force: true)
            }
        }
    }

    func ignore(_ f: Finding, always: Bool) {
        if always {
            let pattern = Settings.protectPattern(for: f.root)
            if !settings.protectPatterns.contains(pattern) { settings.protectPatterns.append(pattern) }
            show(toast: tr("以后不再提示匹配「\(pattern)」的进程", "Processes matching “\(pattern)” won’t be reported again"))
        } else {
            settings.ignoredIdentities.append(f.root.identity.key)
            show(toast: tr("这个进程不再提示，直到它退出", "This process won’t be reported again until it exits"))
        }
        findings.removeAll { $0.id == f.id }
    }

    func pause(hours: Double?) {
        policy.pausedUntil = hours.map { Date().addingTimeInterval($0 * 3600) }
        objectWillChange.send()
        onTick?()
    }

    func didWake() {
        policy.graceUntil = Date().addingTimeInterval(settings.graceAfterWakeMinutes * 60)
        _ = cpuSampler.sample()
        rescanSoon(5)
    }

    func restartEntry(_ e: JournalEntry) {
        do {
            let pid = try restart(e, journal: journal)
            if e.isContainers {
                show(toast: tr("已启动 \(e.argv.count) 个容器", "Started \(plural(e.argv.count, "container", "containers"))"))
                pollDocker(force: true)
            } else {
                show(toast: tr("已重新启动，新进程 \(pid)，输出在 ~/Library/Logs/Mopsy/restarted/", "Restarted as process \(pid); output goes to ~/Library/Logs/Mopsy/restarted/"))
            }
        } catch {
            show(toast: tr("重新启动失败：\(error.localizedDescription)", "Restart failed: \(error.localizedDescription)"))
        }
        reloadJournal()
    }

    func reloadJournal() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let entries = self.journal.recent(300)
            DispatchQueue.main.async { self.journalEntries = entries }
        }
    }

    func reloadSettingsFromDisk() { settings = Settings.load(); settingsFileDate = Self.settingsFileModified() }

    private static func settingsFileModified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: Paths.settingsFile.path))?[.modificationDate] as? Date
    }

    private func pickUpSettingsWrittenElsewhere() {
        guard !readOnly, saveWork == nil, let date = Self.settingsFileModified() else { return }
        guard let known = settingsFileDate else { settingsFileDate = date; return }
        guard date > known else { return }
        settingsFileDate = date
        let fresh = Settings.load()
        if fresh != settings { settings = fresh }
    }

    /// "Would have auto-cleaned" counts per rule over the last 7 days, to help decide whether to turn a rule on.
    func shadowCounts() -> [String: Int] {
        let since = Date().addingTimeInterval(-7 * 86400)
        return Dictionary(grouping: journalEntries.filter { $0.kind == .wouldClean && $0.time > since }, by: \.rule).mapValues(\.count)
    }

    /// Fills the model from `Demo` instead of the machine. Snapshot-only: nothing is scanned, timed or saved.
    func loadDemo() {
        precondition(readOnly, "demo data is for read-only snapshot models")
        var demoSettings = Settings()
        demoSettings.language = settings.language
        settings = demoSettings
        stats = Demo.stats
        cpu = Demo.cpu
        paging = Demo.paging
        history = Demo.history.map { Sample(memory: $0.memory, swap: $0.swap, cpu: $0.cpu) }
        apps = Demo.apps
        otherApps = []
        jobs = Demo.jobs
        docker = Demo.docker
        findings = visibleFindings(Demo.findings, settings: settings)
        var preview = policy
        autoStatus = decide(findings, settings: settings, state: &preview, now: Date()).status
        journalEntries = Demo.journal
        lastScan = Date().addingTimeInterval(-7)
        agentRequests = [PendingAction(resourceID: "leftovers:demo", action: "end", actionTitle: LeftoversPlugin.end.title,
                                       resourceTitle: "next dev 3000", risk: .restartable, agent: "Claude Code",
                                       reason: tr("要跑一次 6G 的构建，先腾内存", "about to run a 6 GB build; freeing memory first"))]
        devResources = [
            Resource(plugin: DevServicesPlugin.id, localID: "brew/postgresql@16", kind: .service, title: "postgresql@16",
                     subtitle: tr("Homebrew 服务", "Homebrew service"), cost: Cost(memory: 210 << 20), actions: [DevServicesPlugin.stop]),
            Resource(plugin: DevServicesPlugin.id, localID: "gradle/demo", kind: .service, title: tr("Gradle 守护进程", "Gradle daemon"),
                     subtitle: tr("android-app · 运行 2d 3h", "android-app · running 2d 3h"), cost: Cost(memory: 1_300 << 20), actions: [DevServicesPlugin.stop]),
            Resource(plugin: VMsPlugin.id, localID: "Colima/default", kind: .vm, title: "default",
                     subtitle: tr("Colima · 分配 4.0G 内存", "Colima · 4.0G allocated"), actions: [VMsPlugin.stop]),
        ]
        agentTasks = [AgentTask(name: tr("索引 storefront 代码库", "index the storefront repo"), agent: "Codex",
                                expectedBytes: 3 << 30, priority: .low)]
        servers = ServersModel(hub: PanelDemo.hub())
        servers.loadNow(opening: "gpu-box")
        aiResources = [
            Resource(plugin: AgentsPlugin.id, localID: "demo-claude", kind: .agentSession, title: "Claude Code",
                     subtitle: tr("storefront · 14 个进程 · 4 个 MCP 服务 · 运行 3 小时", "storefront · 14 processes · 4 MCP servers · running 3 h"), cost: Cost(memory: 1_150 << 20),
                     actions: [AgentsPlugin.end]),
            Resource(plugin: AgentsPlugin.id, localID: "demo-codex", kind: .agentSession, title: "Codex",
                     subtitle: tr("billing-api · 5 个进程 · 1 个 MCP 服务 · 运行 40 分钟", "billing-api · 5 processes · 1 MCP server · running 40 min"), cost: Cost(memory: 420 << 20),
                     actions: [AgentsPlugin.end]),
            Resource(plugin: LocalModelsPlugin.id, localID: "ollama/qwen3:8b", kind: .model, title: "qwen3:8b",
                     subtitle: tr("Ollama · 4 分钟后自动卸载", "Ollama · unloads automatically in 4 min"), state: .idle, cost: Cost(memory: 5_300 << 20),
                     actions: [LocalModelsPlugin.unload]),
        ]
    }

    // MARK: Helpers

    private func settingsChanged(from old: Settings) {
        L10n.language = settings.language
        settingsBox.value = settings
        guard !readOnly else { return }
        saveWork?.cancel()
        let s = settings
        let work = DispatchWorkItem { [weak self] in
            try? s.save()
            self?.settingsFileDate = Self.settingsFileModified()
            self?.saveWork = nil
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        if old.scanIntervalSeconds != settings.scanIntervalSeconds { rescheduleScan() }
        var a = old, b = settings
        a.ignoredIdentities = []; b.ignoredIdentities = []
        if a != b { rescanSoon(0.8) }
        onTick?()
    }

    func rescanSoon(_ delay: TimeInterval) {
        rescanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func show(toast text: String) {
        toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }
}


/// Settings shared with the broker on the reap queue.
private final class SettingsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = Settings()
    var value: Settings {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
