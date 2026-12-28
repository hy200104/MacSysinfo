import Darwin
import Foundation

/// Raw memory counters read from the kernel. Page counts come from
/// `host_statistics64(HOST_VM_INFO64)`; `totalBytes` comes from `hw.memsize`.
public struct MemoryCounters: Equatable, Sendable {
    public let totalBytes: UInt64
    public let pageSize: UInt64
    public let activePages: UInt64
    public let inactivePages: UInt64
    public let freePages: UInt64
    public let speculativePages: UInt64
    public let wiredPages: UInt64
    public let compressedPages: UInt64

    public init(totalBytes: UInt64,
                pageSize: UInt64,
                activePages: UInt64,
                inactivePages: UInt64,
                freePages: UInt64,
                speculativePages: UInt64,
                wiredPages: UInt64,
                compressedPages: UInt64) {
        self.totalBytes = totalBytes
        self.pageSize = pageSize
        self.activePages = activePages
        self.inactivePages = inactivePages
        self.freePages = freePages
        self.speculativePages = speculativePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
    }
}

/// Swap file usage in bytes, as reported by `sysctl vm.swapusage`.
public struct SwapUsage: Equatable, Sendable {
    public let usedBytes: UInt64
    public let totalBytes: UInt64

    public init(usedBytes: UInt64, totalBytes: UInt64) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
    }
}

/// Where the memory readings come from, so the derivation can be tested
/// without touching the live kernel counters.
public protocol MemoryReading {
    func readCounters() -> MemoryCounters?
    func readSwapUsage() -> SwapUsage?
}

/// Live reader: `hw.memsize` + `host_statistics64(HOST_VM_INFO64)` for memory,
/// `sysctl vm.swapusage` for swap. Read-only, needs no privileges.
public final class SystemMemoryReader: MemoryReading {
    public init() {}

    public func readCounters() -> MemoryCounters? {
        guard let totalBytes = sysctlUInt64("hw.memsize"), totalBytes > 0,
              let pageSize = sysctlInt("hw.pagesize"), pageSize > 0 else {
            return nil
        }

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        return MemoryCounters(
            totalBytes: totalBytes,
            pageSize: pageSize,
            activePages: UInt64(stats.active_count),
            inactivePages: UInt64(stats.inactive_count),
            freePages: UInt64(stats.free_count),
            speculativePages: UInt64(stats.speculative_count),
            wiredPages: UInt64(stats.wire_count),
            compressedPages: UInt64(stats.compressor_page_count)
        )
    }

    public func readSwapUsage() -> SwapUsage? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return SwapUsage(usedBytes: UInt64(usage.xsu_used),
                         totalBytes: UInt64(usage.xsu_total))
    }

    private func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    private func sysctlInt(_ name: String) -> UInt64? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 else { return nil }
        return UInt64(value)
    }
}

/// Pure derivations over the raw counters.
public enum MemoryMetrics {
    /// Memory pressure as a whole percentage (0...100): the share of physical
    /// memory that is *not* immediately available, i.e.
    /// `1 - (active + inactive + free + speculative) / totalPages`.
    ///
    /// These are the same four page queues xnu uses for its
    /// `memorystatus_level` "available non-compressed memory" value in
    /// `vm_pressure_response()`; Apple's `memory_pressure` tool prints that
    /// value as "System-wide memory free percentage", so this percentage is
    /// its complement (100% minus the free percentage). Wired pages, the
    /// compressor and any other non-available pages count as pressure.
    ///
    /// Returns `nil` when the counters are unusable (no page size, no total).
    public static func pressurePercent(from counters: MemoryCounters) -> Int? {
        guard counters.pageSize > 0, counters.totalBytes > 0 else { return nil }
        let totalPages = counters.totalBytes / counters.pageSize
        guard totalPages > 0 else { return nil }

        let available = counters.activePages
            + counters.inactivePages
            + counters.freePages
            + counters.speculativePages
        let usedPages = totalPages > available ? totalPages - available : 0
        let percent = (Double(usedPages) / Double(totalPages) * 100).rounded()
        return Int(min(100, max(0, percent)))
    }
}
