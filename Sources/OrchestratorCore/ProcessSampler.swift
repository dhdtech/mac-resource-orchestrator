import Foundation
import Darwin

public final class ProcessSampler {
    private struct ProcessDetails {
        let path: String
        let commandLine: String
    }

    private struct CheapSample {
        let pid: Int32
        let ppid: Int32
        let name: String
        let cpuPercent: Double
        let rssBytes: UInt64
        let uid: uid_t
        let isFrozen: Bool
        let startedAt: Date?
        var priority: Double {
            cpuPercent * ProcessSampler.cpuToBytesWeight + Double(rssBytes)
        }
    }

    /// Guards `prevCPU`, `prevTime` and `detailsCache`.
    private let lock = NSLock()
    private var prevCPU: [Int32: UInt64] = [:]
    private var prevTime: TimeInterval?
    private var detailsCache: [Int32: ProcessDetails] = [:]

    private let coreCount: Int = Int(ProcessInfo.processInfo.activeProcessorCount)
    private let totalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64

    /// Number of uncached processes whose expensive path/commandLine are
    /// resolved on each sampling tick. Cached entries only cost a lookup.
    private static let detailFetchLimit = 120
    /// Weight turning CPU percent into a memory-comparable score: 1% CPU ~ 100 MB.
    private static let cpuToBytesWeight: Double = 107_374_182.4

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
        lock.lock()
        let previousTime = prevTime
        let previousCPU = prevCPU
        lock.unlock()
        let elapsed = previousTime.map { max(now - $0, 0.001) } ?? 1.0
        let pids = currentPIDs()
        var cheap: [CheapSample] = []
        cheap.reserveCapacity(pids.count)
        var newCPU: [Int32: UInt64] = [:]
        newCPU.reserveCapacity(pids.count)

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
            let prev = previousCPU[pid] ?? cpuTimeTicks
            let deltaTicks = cpuTimeTicks >= prev ? (cpuTimeTicks - prev) : 0
            let cpuPct = min(100, ticksToSeconds(deltaTicks) / elapsed / Double(coreCount) * 100)
            newCPU[pid] = cpuTimeTicks
            let name = withUnsafeBytes(of: bsd.pbi_name) { raw -> String in
                let bytes = raw.prefix { $0 != 0 }
                let s = String(bytes: bytes, encoding: .utf8) ?? ""
                return s.isEmpty ? commName(bsd) : s
            }
            let frozen = bsd.pbi_status == UInt32(SSTOP)
            let tvsec = bsd.pbi_start_tvsec
            let tvusec = bsd.pbi_start_tvusec
            let startedAt: Date? = tvsec > 0
                ? Date(timeIntervalSince1970: Double(tvsec) + Double(tvusec) / 1_000_000)
                : nil
            cheap.append(CheapSample(pid: pid, ppid: Int32(bsd.pbi_ppid), name: name,
                                     cpuPercent: cpuPct,
                                     rssBytes: ru == 0 ? usage.ri_resident_size : 0,
                                     uid: bsd.pbi_uid, isFrozen: frozen,
                                     startedAt: startedAt))
        }

        let livePIDs = Set(cheap.map(\.pid))
        let topPIDs = selectDetailPIDs(from: cheap)

        lock.lock()
        detailsCache = detailsCache.filter { livePIDs.contains($0.key) }
        var detailsForAll: [Int32: ProcessDetails] = [:]
        detailsForAll.reserveCapacity(cheap.count)
        for c in cheap {
            if let cached = detailsCache[c.pid] { detailsForAll[c.pid] = cached }
        }
        var missing: [Int32] = []
        for pid in topPIDs where detailsCache[pid] == nil { missing.append(pid) }
        lock.unlock()

        var fetched: [Int32: ProcessDetails] = [:]
        for pid in missing {
            let path = executablePath(pid)
            let cmd = commandLine(pid)
            if !path.isEmpty || !cmd.isEmpty {
                fetched[pid] = ProcessDetails(path: path, commandLine: cmd)
            }
        }

        lock.lock()
        for (pid, detail) in fetched where detailsCache[pid] == nil {
            detailsCache[pid] = detail
        }
        for pid in missing {
            if let detail = detailsCache[pid] { detailsForAll[pid] = detail }
        }
        prevCPU = newCPU
        prevTime = now
        lock.unlock()

        var out: [ProcessSample] = []
        out.reserveCapacity(cheap.count)
        for c in cheap {
            let detail = detailsForAll[c.pid]
            out.append(ProcessSample(pid: c.pid, ppid: c.ppid, name: c.name,
                                     cpuPercent: c.cpuPercent, rssBytes: c.rssBytes,
                                     uid: c.uid, isFrozen: c.isFrozen,
                                     path: detail?.path ?? "",
                                     commandLine: detail?.commandLine ?? "",
                                     startedAt: c.startedAt))
        }

        let used = usedMemoryGB()
        let load = loadAverage()
        let totalCPU = out.reduce(0) { $0 + $1.cpuPercent }
        return MachineSnapshot(processes: out, cpuPercent: min(100, totalCPU),
                               usedMemoryGB: used, totalMemoryGB: Double(totalMemoryBytes) / 1_073_741_824,
                               loadAverage: load, coreCount: coreCount)
    }

    /// On-demand detail fetch for the detail sheet. Safe to call from any
    /// thread and concurrently with `sample()`; fills the same per-pid cache.
    public func details(for pid: Int32) -> (path: String, commandLine: String)? {
        guard pid > 0 else { return nil }
        lock.lock()
        if let cached = detailsCache[pid] {
            lock.unlock()
            return (cached.path, cached.commandLine)
        }
        lock.unlock()
        let path = executablePath(pid)
        let cmd = commandLine(pid)
        guard !(path.isEmpty && cmd.isEmpty) else { return nil }
        let detail = ProcessDetails(path: path, commandLine: cmd)
        lock.lock()
        detailsCache[pid] = detail
        lock.unlock()
        return (path, cmd)
    }

    private func selectDetailPIDs(from samples: [CheapSample]) -> [Int32] {
        guard samples.count > Self.detailFetchLimit else { return samples.map(\.pid) }
        return samples
            .sorted { $0.priority > $1.priority }
            .prefix(Self.detailFetchLimit)
            .map(\.pid)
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
