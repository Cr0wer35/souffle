#if LIVE_CORRECTION_PROBE
import Darwin
import Foundation

/// Ce qu'une app et ses processus d'aide consomment, pour `WebFieldMeasure`.
struct AppLoad: CustomStringConvertible {
    let cpuPercent: Double
    let megabytes: Int

    var description: String { String(format: "%.1f%%/%dMB", cpuPercent, megabytes) }

    /// Bloque le thread pendant `window`.
    static func measure(_ bundlePath: String?, over window: Duration) -> AppLoad {
        guard let bundlePath else { return AppLoad(cpuPercent: -1, megabytes: -1) }
        let processes = processes(under: bundlePath + "/")
        let start = ContinuousClock.now
        let before = usage(of: processes)
        Thread.sleep(forTimeInterval: window / .seconds(1))
        let after = usage(of: processes)
        let seconds = start.duration(to: .now) / .seconds(1)
        return AppLoad(cpuPercent: (after.cpuSeconds - before.cpuSeconds) / seconds * 100, megabytes: Int(after.bytes / 1_048_576))
    }

    private static func processes(under path: String) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(count, 0)).filter { pid in
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
            return String(cString: buffer).hasPrefix(path)
        }
    }

    private static func usage(of processes: [pid_t]) -> (cpuSeconds: Double, bytes: UInt64) {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        let secondsPerTick = Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
        return processes.reduce(into: (0, 0)) { total, pid in
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard status == 0 else { return }
            total.cpuSeconds += Double(info.ri_user_time + info.ri_system_time) * secondsPerTick
            total.bytes += info.ri_phys_footprint
        }
    }
}
#endif
