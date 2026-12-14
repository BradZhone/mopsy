#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

public enum PressureLevel: Int, Codable, Comparable {
    case normal = 1, warning = 2, critical = 4
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var label: String {
        switch self {
        case .normal: return tr("正常", "Normal")
        case .warning: return tr("警告", "Warning")
        case .critical: return tr("严重", "Critical")
        }
    }
}

public struct SystemStats {
    public let totalMemory: UInt64
    public let appMemory: UInt64
    public let wired: UInt64
    public let compressed: UInt64
    public let swapUsed: UInt64
    public let swapTotal: UInt64
    public let pressure: PressureLevel
    public let loadAverage: (Double, Double, Double)
    /// Pages moved between RAM and swap since boot. Their rate, not the swap size, is what makes a Mac feel stuck.
    public var swapIns: UInt64 = 0
    public var swapOuts: UInt64 = 0

    /// What Activity Monitor calls "Memory Used".
    public var memoryUsed: UInt64 { appMemory + wired + compressed }
    public var memoryFraction: Double { totalMemory == 0 ? 0 : min(1, Double(memoryUsed) / Double(totalMemory)) }
    public var swapFreeFraction: Double { swapTotal == 0 ? 1 : Double(swapTotal - min(swapUsed, swapTotal)) / Double(swapTotal) }

}

#if os(macOS)
extension SystemStats {
    public static func read() -> SystemStats {
        var total: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &total, &size, nil, 0)

        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        let page = UInt64(vm_kernel_page_size)

        var swap = xsw_usage()
        size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)

        var level: Int32 = 0
        size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)

        var la = [Double](repeating: 0, count: 3)
        getloadavg(&la, 3)

        let internalPages = UInt64(vm.internal_page_count), purgeable = UInt64(vm.purgeable_count)
        return SystemStats(
            totalMemory: total,
            appMemory: (internalPages > purgeable ? internalPages - purgeable : 0) * page,
            wired: UInt64(vm.wire_count) * page,
            compressed: UInt64(vm.compressor_page_count) * page,
            swapUsed: swap.xsu_used,
            swapTotal: swap.xsu_total,
            pressure: PressureLevel(rawValue: Int(level)) ?? .normal,
            loadAverage: (la[0], la[1], la[2]),
            swapIns: UInt64(vm.swapins),
            swapOuts: UInt64(vm.swapouts)
        )
    }
}

private let hostPort = mach_host_self()

/// Bytes in one VM page.
public let pageSize = UInt64(vm_kernel_page_size)
#endif


/// Bytes per second moved between RAM and swap, smoothed over the last few samples.
public final class PagingSampler {
    private var last: (ins: UInt64, outs: UInt64, at: Date)?
    private var smoothed: Double = 0
    public init() {}

    public func sample(_ s: SystemStats, now: Date = Date()) -> Double {
        defer { last = (s.swapIns, s.swapOuts, now) }
        guard let last, now > last.at, s.swapIns >= last.ins, s.swapOuts >= last.outs else { return smoothed }
        let pages = Double(s.swapIns - last.ins + s.swapOuts - last.outs)
        let rate = pages * Double(pageSize) / now.timeIntervalSince(last.at)
        smoothed = smoothed == 0 ? rate : smoothed * 0.6 + rate * 0.4
        return smoothed
    }
}

/// Whole-machine CPU usage between two calls, from host-wide tick counters.
public final class CPUSampler {
    private var last: (busy: UInt64, total: UInt64)?
    public init() {}

    /// 0...1, or nil on the first call.
    public func sample() -> Double? {
        guard let now = cpuTicks() else { return nil }
        defer { last = now }
        guard let last, now.total > last.total else { return nil }
        return Double(now.busy - last.busy) / Double(now.total - last.total)
    }
}

#if os(macOS)
/// Busy and total CPU ticks since boot, all cores.
func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(hostPort, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let user = UInt64(t.0), system = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        return (busy: user + system + nice, total: user + system + nice + idle)
}
#endif
