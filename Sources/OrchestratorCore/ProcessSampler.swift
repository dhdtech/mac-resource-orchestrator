import Foundation
import Darwin

public final class ProcessSampler {
    private var prevCPU: [Int32: UInt64] = [:]
    private var prevTime: TimeInterval?
    private let coreCount: Int = Int(ProcessInfo.processInfo.activeProcessorCount)
    private let totalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64

    public init() {
        var tb = mach_timebase_info()
        mach_timebase_info(&tb)
        timebaseNumer = UInt64(tb.numer)
        timebaseDenom = UInt64(tb.denom)
    }

    /// proc_pid_rusage returns CPU time in Mach absolute-time ticks, not nanoseconds.
    private func ticksToSeconds(_ ticks: UInt64) -> Double {
        Double(ticks) * Double(timebaseNumer) / Double(timebaseDenom) / 1e9
    }

    public func sample() -> MachineSnapshot {
        let now = Date().timeIntervalSince1970
        let elapsed = prevTime.map { max(now - $0, 0.001) } ?? 1.0
        let pids = currentPIDs()
        var out: [ProcessSample] = []
        var newCPU: [Int32: UInt64] = [:]

        for pid in pids {
            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else { continue }
            var usage = rusage_info_current()
            let ru = withUnsafeMutablePointer(to: &usage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
                }
            }
            let cpuTimeTicks = ru == 0 ? (usage.ri_user_time + usage.ri_system_time) : 0
            let prev = prevCPU[pid] ?? cpuTimeTicks
            let deltaTicks = cpuTimeTicks >= prev ? (cpuTimeTicks - prev) : 0
            let cpuPct = min(100, ticksToSeconds(deltaTicks) / elapsed / Double(coreCount) * 100)
            newCPU[pid] = cpuTimeTicks
            let name = withUnsafeBytes(of: bsd.pbi_name) { raw -> String in
                let bytes = raw.prefix { $0 != 0 }
                let s = String(bytes: bytes, encoding: .utf8) ?? ""
                return s.isEmpty ? commName(bsd) : s
            }
            let frozen = bsd.pbi_status == UInt32(SSTOP)
            out.append(ProcessSample(
                pid: pid, ppid: Int32(bsd.pbi_ppid), name: name,
                cpuPercent: cpuPct,
                rssBytes: ru == 0 ? usage.ri_resident_size : 0,
                uid: bsd.pbi_uid, isFrozen: frozen,
                path: executablePath(pid),
                commandLine: commandLine(pid)))
        }
        prevCPU = newCPU
        prevTime = now
        let used = usedMemoryGB()
        let load = loadAverage()
        let totalCPU = out.reduce(0) { $0 + $1.cpuPercent }
        return MachineSnapshot(processes: out, cpuPercent: min(100, totalCPU),
                               usedMemoryGB: used, totalMemoryGB: Double(totalMemoryBytes) / 1_073_741_824,
                               loadAverage: load, coreCount: coreCount)
    }

    /// Executable path via proc_pidpath; "" when denied or unavailable.
    private func executablePath(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return "" }
        return String(cString: buffer)
    }

    /// Full argv via sysctl KERN_PROCARGS2; capped at ~1000 chars, "" when unavailable.
    private func commandLine(_ pid: Int32) -> String {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 4 else { return "" }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &size, nil, 0) == 0, size > 4 else { return "" }
        let data = Data(buffer[0..<min(size, buffer.count)])
        let joined = ProcArgsParser.parse(data).joined(separator: " ")
        return joined.count > 1000 ? String(joined.prefix(1000)) : joined
    }

    private func currentPIDs() -> [Int32] {
        let maxCount = 8192
        var pids = [pid_t](repeating: 0, count: maxCount)
        // proc_listallpids returns the NUMBER of pids written, not bytes.
        let count = proc_listallpids(&pids, Int32(maxCount * MemoryLayout<pid_t>.size))
        guard count > 0 else { return [] }
        return Array(pids.prefix(Int(count))).filter { $0 > 0 }
    }

    private func commName(_ bsd: proc_bsdinfo) -> String {
        withUnsafeBytes(of: bsd.pbi_comm) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(bytes: bytes, encoding: .utf8) ?? "pid"
        }
    }

    private func usedMemoryGB() -> Double {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        // Match DHDTech.io desktop: free = free + inactive pages; used = total - free.
        let freeBytes = UInt64(stats.free_count + stats.inactive_count) * UInt64(pageSize)
        let usedBytes = totalMemoryBytes > freeBytes ? (totalMemoryBytes - freeBytes) : 0
        return Double(usedBytes) / 1_073_741_824
    }

    private func loadAverage() -> Double {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) > 0 ? loads[0] : 0
    }
}
