import Foundation
import MopsyCore
import MopsyKit

/// `mopsy remote`: the machines this one manages over SSH.
///
///   mopsy remote                         every machine with memory, pressure, leftovers and waiting requests
///   mopsy remote add NAME [TARGET]       add one (TARGET defaults to NAME: a Host in ~/.ssh/config, or user@host)
///   mopsy remote install NAME            install mopsy there with the release installer (asks first)
///   mopsy remote remove NAME
///   mopsy remote NAME status|resources   what `mopsy status` / `mopsy resources` would say there
///   mopsy remote NAME act ID ACTION      run one action there (above 可撤销 it needs --yes, as locally)
enum RemoteCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "remote" else { return nil }
        let rest = Array(args.dropFirst())
        let store = RemoteHostStore()
        switch rest.first {
        case nil, "list": return list(store)
        case "add": return add(Array(rest.dropFirst()), store)
        case "remove", "rm": return remove(rest.dropFirst().first, store)
        case "install": return install(rest.dropFirst().first, store, yes: rest.contains("--yes"))
        case let name?:
            guard let host = store.all.first(where: { $0.name == name }) else {
                fputs(tr("没有叫 \(name) 的机器。mopsy remote add \(name) 先添加。\n", "No machine named \(name). Add it with mopsy remote add \(name).\n"), stderr)
                return 2
            }
            return onHost(host, Array(rest.dropFirst()))
        }
    }

    // MARK: Managing the list

    private static func add(_ args: [String], _ store: RemoteHostStore) -> Int32 {
        let plain = args.filter { !$0.hasPrefix("--") }
        guard let name = plain.first else {
            print(tr("用法：mopsy remote add 名字 [ssh 地址]。地址可以是 ~/.ssh/config 里的 Host，或 user@host；不写就用名字。",
                     "Usage: mopsy remote add NAME [SSH-TARGET]. The target can be a Host from ~/.ssh/config or user@host; it defaults to NAME."))
            return 2
        }
        let target = plain.count > 1 ? plain[1] : name
        guard RemoteHost.isValidName(name) else { fputs(tr("名字只能用字母、数字和 - _ .\n", "Names may only use letters, digits and - _ .\n"), stderr); return 2 }
        guard RemoteHost.isValidTarget(target) else { fputs(tr("ssh 地址格式不对：\(target)\n", "Not a valid SSH target: \(target)\n"), stderr); return 2 }
        let host = RemoteHost(name: name, target: target)
        store.save(host)
        print(tr("已添加 \(name)（\(target)），正在连接…", "Added \(name) (\(target)); connecting…"))
        do {
            let s = try RemoteSession(host)
            print(tr("✓ 连上了：mopsy \(s.hello["mopsy"] ?? "?") · \(s.hello["platform"] ?? "?")", "✓ Connected: mopsy \(s.hello["mopsy"] ?? "?") · \(s.hello["platform"] ?? "?")"))
            s.close()
        } catch RemoteSession.Failure.notInstalled {
            print(tr("那台机器上还没装 mopsy。运行 mopsy remote install \(name) 安装（会先问你）。",
                     "mopsy isn't installed there yet. Run mopsy remote install \(name) to install it (it asks first)."))
        } catch {
            print(tr("✗ 暂时连不上：\(error)", "✗ Can't connect yet: \(error)"))
            print(tr("  Mopsy 用你平时的 ssh 配置和密钥，不会弹密码框。先确认 ssh \(target) 不用输密码就能登录（ssh-copy-id 或 ssh-agent）。",
                     "  Mopsy uses your normal ssh config and keys and never asks for a password. Check that ssh \(target) logs in without one (ssh-copy-id or ssh-agent)."))
        }
        return 0
    }

    private static func remove(_ name: String?, _ store: RemoteHostStore) -> Int32 {
        guard let name else { print(tr("用法：mopsy remote remove 名字", "Usage: mopsy remote remove NAME")); return 2 }
        guard store.remove(name) else { fputs(tr("没有叫 \(name) 的机器\n", "No machine named \(name)\n"), stderr); return 1 }
        print(tr("已移除 \(name)。那台机器上的 mopsy 不受影响。", "Removed \(name). Nothing changed on that machine."))
        return 0
    }

    /// Runs the release installer on the machine, after the user says yes. It is the same script as a local install
    /// and only writes to that user's home folder.
    private static func install(_ name: String?, _ store: RemoteHostStore, yes: Bool) -> Int32 {
        guard let name, let host = store.all.first(where: { $0.name == name }) else {
            print(tr("用法：mopsy remote install 名字（先用 mopsy remote add 添加）", "Usage: mopsy remote install NAME (add it first with mopsy remote add)")); return 2
        }
        let script = "https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh"
        if !yes {
            print(tr("将在 \(host.target) 上运行官方安装脚本（\(script)），把 mopsy 装到那个用户的 ~/.local/bin。继续吗？[y/N] ",
                     "This runs the official installer (\(script)) on \(host.target), installing mopsy into that user's ~/.local/bin. Continue? [y/N] "), terminator: "")
            fflush(stdout)
            guard let answer = readLine(), ["y", "yes", "是"].contains(answer.lowercased()) else { print(tr("已取消", "Cancelled")); return 1 }
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: RemoteSession.sshPath)
        p.arguments = ["-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "--", host.target,
                       "curl -fsSL \(script) | bash -s -- --no-launch"]
        do { try p.run() } catch { fputs("\(error)\n", stderr); return 1 }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { fputs(tr("安装失败（退出码 \(p.terminationStatus)）\n", "Install failed (exit \(p.terminationStatus))\n"), stderr); return 1 }
        print(tr("✓ 已在 \(name) 上安装", "✓ Installed on \(name)"))
        return 0
    }

    // MARK: Looking at machines

    private static func list(_ store: RemoteHostStore) -> Int32 {
        let hosts = store.all
        guard !hosts.isEmpty else {
            print(tr("还没有添加远程机器。mopsy remote add 名字 [ssh 地址] 添加一台，比如 mopsy remote add gpu-box me@10.0.0.8",
                     "No remote machines yet. Add one with mopsy remote add NAME [SSH-TARGET], e.g. mopsy remote add gpu-box me@10.0.0.8"))
            return 0
        }
        // All machines at once: each is its own SSH connection.
        var lines = [String](repeating: "", count: hosts.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: hosts.count) { i in
            let line = summary(hosts[i])
            lock.lock(); lines[i] = line; lock.unlock()
        }
        for l in lines { print(l) }
        return 0
    }

    static func summary(_ host: RemoteHost) -> String {
        do {
            let session = try RemoteSession(host)
            defer { session.close() }
            let state = try session.state()
            return "● \(host.name)  " + describe(state)
        } catch {
            return "✗ \(host.name)  \(error)"
        }
    }

    static func describe(_ state: [String: Any]) -> String {
        let m = state["machine"] as? [String: Any] ?? [:]
        func bytes(_ k: String) -> UInt64 { (m[k] as? NSNumber)?.uint64Value ?? 0 }
        let groups = state["groups"] as? [[String: Any]] ?? []
        let leftovers = groups.first { $0["plugin"] as? String == "leftovers" }?["resources"] as? [[String: Any]] ?? []
        let freeable = leftovers.reduce(UInt64(0)) { $0 + (($1["memory"] as? NSNumber)?.uint64Value ?? 0) }
        let pending = (state["pending"] as? [Any])?.count ?? 0
        var parts = [tr("内存 \(formatBytes(bytes("memory_used"))) / \(formatBytes(bytes("memory_total")))",
                        "memory \(formatBytes(bytes("memory_used"))) / \(formatBytes(bytes("memory_total")))")]
        if bytes("swap_total") > 0 { parts.append("swap \(formatBytes(bytes("swap_used")))") }
        if let risk = m["risk"] as? String, risk != "none" { parts.append(risk == "critical" ? tr("⚠ 内存快用完了", "⚠ almost out of memory") : tr("⚠ 内存紧张", "⚠ memory is tight")) }
        if !leftovers.isEmpty { parts.append(tr("\(leftovers.count) 个残留，可腾出 \(formatBytes(freeable))", "\(leftovers.count) leftovers, \(formatBytes(freeable)) to free")) }
        if pending > 0 { parts.append(tr("\(pending) 个请求等你批准", "\(pending) waiting for approval")) }
        parts.append("· \(state["platform"] ?? "?") · mopsy \(state["version"] ?? "?")")
        return parts.joined(separator: "  ")
    }

    private static func onHost(_ host: RemoteHost, _ args: [String]) -> Int32 {
        let session: RemoteSession
        do { session = try RemoteSession(host) } catch { fputs("\(host.name): \(error)\n", stderr); return 1 }
        defer { session.close() }
        do {
            switch args.first {
            case nil, "status":
                print("\(host.name)  " + describe(try session.state()))
                return 0
            case "resources":
                let state = try session.state()
                if args.contains("--json") {
                    let data = try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                    print(String(decoding: data, as: UTF8.self)); return 0
                }
                for g in state["groups"] as? [[String: Any]] ?? [] {
                    let rows = g["resources"] as? [[String: Any]] ?? []
                    print("\n## \(g["name"] ?? g["plugin"] ?? "")（\(rows.count)）")
                    for r in rows {
                        let mem = (r["memory"] as? NSNumber)?.uint64Value ?? 0, disk = (r["disk"] as? NSNumber)?.uint64Value ?? 0
                        print("\(r["title"] ?? "")  \(mem > 0 ? formatBytes(mem) : disk > 0 ? tr("磁盘 \(formatBytes(disk))", "disk \(formatBytes(disk))") : "")")
                        print("  id  \(r["id"] ?? "")")
                        let acts = (r["actions"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
                        if !acts.isEmpty { print(tr("  操作  ", "  actions  ") + acts.joined(separator: "  ")) }
                    }
                }
                return 0
            case "act":
                let plain = args.dropFirst().filter { !$0.hasPrefix("--") }
                guard plain.count == 2 else { print(tr("用法：mopsy remote 名字 act 资源id 操作 [--yes]", "Usage: mopsy remote NAME act RESOURCE-ID ACTION [--yes]")); return 2 }
                _ = try session.state()  // the remote side acts only on resources it has collected
                let (_, body) = try session.call("/api/act", body: ["id": plain[plain.startIndex], "action": plain[plain.startIndex + 1],
                                                                     "confirmed": args.contains("--yes")])
                let status = body["status"] as? String ?? ""
                print((body["message"] as? String ?? (body["error"] as? String ?? status))
                      + (status == "needsConfirmation" ? tr("。确认要执行就加上 --yes", ". Add --yes to go ahead") : ""))
                return status == "done" || status == "gone" ? 0 : status == "needsConfirmation" ? 3 : 1
            default:
                print(tr("可以用：status、resources、act", "Available: status, resources, act")); return 2
            }
        } catch {
            fputs("\(host.name): \(error)\n", stderr); return 1
        }
    }
}
