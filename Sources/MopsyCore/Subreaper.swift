import Foundation

// Linux: on a desktop, the user's service manager (`systemd --user`) is a child subreaper. What a terminal, an editor
// or an agent leaves behind is adopted by it rather than by pid 1, so its parent pid is the manager's. Those count as
// orphaned like the ones under pid 1, except the manager's own services (cgroup ending in a .service unit: pipewire,
// portals, anything `systemctl --user` runs), which are left alone the way launchd jobs are on macOS. The same goes
// for the user's processes in a system service (User= units), whose parent is pid 1.
public enum Subreaper {
    /// The per-user systemd instance: started by pid 1, owned by a normal user.
    public static func isUserManager(comm: String, uid: uid_t, ppid: pid_t) -> Bool {
        comm == "systemd" && uid != 0 && ppid == 1
    }

    /// /proc/<pid>/cgroup names a .service unit (cgroup v2's "0::" line, or v1's name=systemd hierarchy).
    public static func isService(cgroup: String) -> Bool {
        for line in cgroup.split(separator: "\n") where line.hasPrefix("0::") || line.contains(":name=systemd:") {
            guard let path = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).last else { continue }
            return path.split(separator: "/").last?.hasSuffix(".service") ?? false
        }
        return false
    }
}
