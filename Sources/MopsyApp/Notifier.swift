import AppKit
import MopsyKit
import SweepCore
import UserNotifications

/// System notifications with 清理 / 忽略 buttons. If the user (or ad-hoc signing) denies them,
/// the menu bar badge still shows pending items.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Message {
        case findings([Finding])
        case autoCleaned([Finding], freed: UInt64, failed: [String])
        case pressure(SystemStats, reclaimable: [Finding], idleContainers: [ContainerGroup], top: [AppUsage], jobs: [HeavyJob], restartHint: String?)
        case growth([GrowthAlert])
        case emulated([EmulatedContainer])
        case agentRequests([PendingAction])
        case assistant(String)
    }

    private(set) var authorized = false
    private let center: UNUserNotificationCenter?
    weak var model: AppModel?
    var openPanel: (() -> Void)?

    init(readOnly: Bool = false) {
        // UNUserNotificationCenter throws an exception outside a real app bundle (e.g. `swift run`).
        center = readOnly || Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
        super.init()
        guard let center else { return }
        center.delegate = self
        let clean = UNNotificationAction(identifier: "clean", title: tr("清理", "Clean"), options: [])
        let ignore = UNNotificationAction(identifier: "ignore", title: tr("忽略这个", "Ignore"), options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "finding", actions: [clean, ignore], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "info", actions: [], intentIdentifiers: [], options: []),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] ok, _ in
            DispatchQueue.main.async { self?.authorized = ok }
        }
        center.getNotificationSettings { [weak self] s in
            DispatchQueue.main.async { self?.authorized = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional }
        }
    }

    func post(_ m: Message) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = "info"
        switch m {
        case .findings(let fs) where fs.count == 1:
            let f = fs[0]
            content.title = tr("可以清理：\(f.displayName)", "Can be cleaned: \(f.displayName)")
            content.subtitle = tr("\(f.title) · 约 \(formatBytes(f.reclaimBytes))", "\(f.title) · about \(formatBytes(f.reclaimBytes))")
            content.body = f.reasons.dropFirst().prefix(3).joined(separator: tr("；", "; "))
            content.categoryIdentifier = "finding"
            content.userInfo = ["finding": f.id]
        case .findings(let fs):
            let total = fs.reduce(UInt64(0)) { $0 + $1.reclaimBytes }
            content.title = tr("发现 \(fs.count) 个残留进程，约 \(formatBytes(total))", "Found \(fs.count) leftover \(fs.count == 1 ? "process" : "processes"), about \(formatBytes(total))")
            content.body = fs.prefix(4).map { "· \($0.displayName)  \(formatBytes($0.reclaimBytes))" }.joined(separator: "\n")
        case .autoCleaned(let fs, let freed, let failed):
            content.title = tr("已自动清理 \(fs.count - failed.count) 项，约 \(formatBytes(freed))", "Auto-cleaned \(fs.count - failed.count) \(fs.count - failed.count == 1 ? "item" : "items"), about \(formatBytes(freed))")
            content.body = (fs.prefix(4).map { "· \($0.displayName)" } + failed.map { "✗ \($0)" }).joined(separator: "\n")
        case .assistant(let text):
            content.title = tr("Mopsy 助手处理了内存不足", "Mopsy assistant handled low memory")
            content.body = text
        case .agentRequests(let rs):
            let r = rs[0]
            content.title = rs.count == 1 ? tr("\(r.agent) 请求：\(r.actionTitle)「\(r.resourceTitle)」", "\(r.agent) asks to \(r.actionTitle.lowercased()) “\(r.resourceTitle)”")
                                          : tr("\(rs.count) 个 agent 请求等你确认", "\(rs.count) agent requests are waiting for you")
            content.body = (r.reason.map { tr("理由：\($0)\n", "Reason: \($0)\n") } ?? "") + tr("在菜单栏面板里批准或拒绝。", "Approve or deny it in the menu bar panel.")
        case .growth(let alerts):
            let a = alerts[0]
            let who = a.app.map { tr("\($0) 的 \(a.name)", "\(a.name) of \($0)") } ?? a.name
            content.title = alerts.count == 1 ? tr("\(who) 内存还在涨", "\(who) keeps using more memory") : tr("\(alerts.count) 个进程内存还在涨", "\(alerts.count) processes keep using more memory")
            content.body = alerts.prefix(3).map {
                tr("\($0.app ?? $0.name)：\(formatAge($0.over)) 内从 \(formatBytes($0.from)) 涨到 \(formatBytes($0.to))",
                   "\($0.app ?? $0.name): up from \(formatBytes($0.from)) to \(formatBytes($0.to)) in \(formatAge($0.over))")
            }.joined(separator: "\n") + tr("\n可能是内存泄漏，重启它通常能把内存还回来。", "\nThis may be a memory leak. Restarting it usually gives the memory back.")
        case .pressure(let s, let reclaimable, let idle, let top, let jobs, let restartHint):
            content.title = tr("内存快不够了：swap 已用 \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))", "Memory is running low: swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal)) used")
            var lines: [String] = []
            if !jobs.isEmpty {
                lines.append(tr("正在跑的大任务：", "Big running tasks: ")
                             + jobs.map { "\($0.name)\($0.session.map { tr("（\($0)）", " (\($0))") } ?? "") \(formatBytes($0.bytes))" }.joined(separator: tr("，", ", "))
                             + tr("。可以在面板里暂停", ". You can pause them in the panel"))
            }
            if !top.isEmpty { lines.append(tr("占得最多：", "Using the most: ") + top.map { "\($0.name) \(formatBytes($0.bytes))" }.joined(separator: tr("，", ", "))) }
            if !reclaimable.isEmpty {
                let total = reclaimable.reduce(UInt64(0)) { $0 + $1.reclaimBytes }
                lines.append(tr("可回收约 \(formatBytes(total))：", "About \(formatBytes(total)) can be reclaimed: ")
                             + reclaimable.prefix(3).map { "\($0.displayName) \(formatBytes($0.reclaimBytes))" }.joined(separator: tr("，", ", ")))
            }
            if !idle.isEmpty {
                lines.append(tr("闲置的容器：", "Idle containers: ") + idle.prefix(3).map { "\($0.project) \(formatBytes($0.memory))" }.joined(separator: tr("，", ", ")))
            }
            if let restartHint { lines.append(restartHint) }
            content.body = lines.isEmpty ? tr("没有发现可清理的残留进程。点开看看谁占内存最多。", "No leftover processes to clean. Open Mopsy to see what uses the most memory.") : lines.joined(separator: "\n")
        case .emulated(let es):
            let e = es[0]
            let where_ = e.cwd.flatMap(projectLabel).map { tr("（\($0)）", " (\($0))") } ?? ""
            content.title = tr("有容器在模拟运行 \(e.container.arch == "?" ? "x86" : e.container.arch)\(where_)",
                               "A container is emulating \(e.container.arch == "?" ? "x86" : e.container.arch)\(where_)")
            content.body = tr("Apple 芯片运行 x86 镜像要边翻译边执行，同样的工作要多花几倍 CPU，是常见的卡顿原因。",
                              "On Apple silicon an x86 image is translated as it runs, so the same work takes several times the CPU. This is a common cause of slowdowns.")
                + (e.command.map { "\n\($0)" } ?? "")
        }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["finding"] as? String
        let action = response.actionIdentifier
        DispatchQueue.main.async { [weak self] in
            defer { done() }
            guard let self, let model = self.model else { return }
            let f = id.flatMap { id in model.findings.first { $0.id == id } }
            switch action {
            case "clean": if let f { model.clean([f]) }
            case "ignore": if let f { model.ignore(f, always: false) }
            default: self.openPanel?()
            }
        }
    }
}
