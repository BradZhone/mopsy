import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct TCPEndpoint: Hashable {
    public let localPort: Int
    public let remotePort: Int
}

public struct ListenSocket: Hashable {
    public let port: Int
    /// True when bound to 0.0.0.0 / :: — reachable from the LAN, not just this Mac.
    public let wildcard: Bool
}

public struct SocketInfo {
    public var listening: [ListenSocket] = []
    public var established: [TCPEndpoint] = []
}

/// TCP sockets of the scanned pids (only same-uid pids are readable without root).
public struct SocketMap {
    public let byPid: [pid_t: SocketInfo]
    let ownerOfConnection: [TCPEndpoint: pid_t]
    let ownerOfListen: [Int: pid_t]

    init(byPid: [pid_t: SocketInfo]) {
        self.byPid = byPid
        var owner: [TCPEndpoint: pid_t] = [:]
        var listen: [Int: pid_t] = [:]
        for (pid, info) in byPid {
            for ep in info.established { owner[ep] = pid }
            for l in info.listening { listen[l.port] = pid }
        }
        ownerOfConnection = owner
        ownerOfListen = listen
    }

    #if os(macOS)
    public static func scan(_ pids: [pid_t]) -> SocketMap {
        var byPid: [pid_t: SocketInfo] = [:]
        for pid in pids {
            let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard bytes > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 16)
            let used = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
            guard used > 0 else { continue }
            var info = SocketInfo()
            for fd in fds.prefix(Int(used) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                var si = socket_fdinfo()
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &si, Int32(MemoryLayout<socket_fdinfo>.size))
                        == Int32(MemoryLayout<socket_fdinfo>.size),
                      si.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
                let tcp = si.psi.soi_proto.pri_tcp
                let ini = tcp.tcpsi_ini
                let lport = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: ini.insi_lport)))
                let fport = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: ini.insi_fport)))
                if tcp.tcpsi_state == TSI_S_LISTEN {
                    info.listening.append(ListenSocket(port: lport, wildcard: isWildcard(ini)))
                } else if tcp.tcpsi_state == TSI_S_ESTABLISHED {
                    info.established.append(TCPEndpoint(localPort: lport, remotePort: fport))
                }
            }
            byPid[pid] = info
        }
        return SocketMap(byPid: byPid)
    }
    #endif

    /// Inbound connections to the tree's listening ports whose other end is outside the tree.
    /// A peer we cannot see (other uid, or a remote host) counts as outside.
    public func externalClients(of tree: Set<pid_t>) -> [pid_t?] {
        let ports = Set(tree.flatMap { byPid[$0]?.listening.map(\.port) ?? [] })
        var out: [pid_t?] = []
        for pid in tree {
            for ep in byPid[pid]?.established ?? [] where ports.contains(ep.localPort) {
                let peer = ownerOfConnection[TCPEndpoint(localPort: ep.remotePort, remotePort: ep.localPort)]
                if let peer, tree.contains(peer) { continue }
                out.append(peer)
            }
        }
        return out
    }

    /// Connections the tree opened to a port another of our own processes listens on, e.g. a Playwright daemon
    /// driving an Electron app's debug port. Ports listened on by unreadable or remote hosts never match.
    public func outboundPeers(of tree: Set<pid_t>) -> [(pid: pid_t, port: Int)] {
        var out: [(pid_t, Int)] = [], seen = Set<String>()
        for pid in tree {
            for ep in byPid[pid]?.established ?? [] {
                guard let peer = ownerOfListen[ep.remotePort], !tree.contains(peer),
                      ownerOfConnection[TCPEndpoint(localPort: ep.remotePort, remotePort: ep.localPort)] == peer,
                      seen.insert("\(peer):\(ep.remotePort)").inserted else { continue }
                out.append((peer, ep.remotePort))
            }
        }
        return out
    }

    public func listening(of tree: [pid_t]) -> [ListenSocket] {
        Array(Set(tree.flatMap { byPid[$0]?.listening ?? [] })).sorted { $0.port < $1.port }
    }
}

#if os(macOS)
private func isWildcard(_ ini: in_sockinfo) -> Bool {
    if ini.insi_vflag & UInt8(INI_IPV6) != 0 {
        return withUnsafeBytes(of: ini.insi_laddr.ina_6) { $0.allSatisfy { $0 == 0 } }
    }
    return ini.insi_laddr.ina_46.i46a_addr4.s_addr == 0
}
#endif
