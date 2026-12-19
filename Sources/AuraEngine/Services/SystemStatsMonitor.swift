import Foundation
import Darwin
import IOKit.ps
import Combine

/// Lightweight macOS system telemetry (CPU %, Memory GB/%, Battery %) for Rainmeter-style desktop widgets.
final class SystemStatsMonitor: ObservableObject {
    static let shared = SystemStatsMonitor()

    @Published private(set) var cpuPercent: Int = 0
    @Published private(set) var memoryUsedGB: Double = 0
    @Published private(set) var memoryTotalGB: Double = 0
    @Published private(set) var memoryPercent: Int = 0
    @Published private(set) var batteryPercent: Int? = nil
    @Published private(set) var isCharging: Bool = false

    private var timer: Timer?
    private var prevCPUInfo: host_cpu_load_info?
    private var isRunning = false

    private init() {
        memoryTotalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
    }

    func setActive(_ active: Bool) {
        if active && !isRunning {
            isRunning = true
            sample()
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                self?.sample()
            }
        } else if !active && isRunning {
            isRunning = false
            timer?.invalidate()
            timer = nil
        }
    }

    private func sample() {
        cpuPercent = readCPUUsage()
        let (used, pct) = readMemoryUsage()
        memoryUsedGB = used
        memoryPercent = pct
        let (bat, charging) = readBattery()
        batteryPercent = bat
        isCharging = charging
    }

    private func readCPUUsage() -> Int {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info()
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return cpuPercent }

        defer { prevCPUInfo = info }
        guard let prev = prevCPUInfo else { return 0 }

        let userDiff = Double(info.cpu_ticks.0 - prev.cpu_ticks.0)
        let sysDiff = Double(info.cpu_ticks.1 - prev.cpu_ticks.1)
        let idleDiff = Double(info.cpu_ticks.2 - prev.cpu_ticks.2)
        let niceDiff = Double(info.cpu_ticks.3 - prev.cpu_ticks.3)
        let total = userDiff + sysDiff + idleDiff + niceDiff
        guard total > 0 else { return 0 }
        return max(0, min(100, Int(round(((userDiff + sysDiff + niceDiff) / total) * 100.0))))
    }

    private func readMemoryUsage() -> (Double, Int) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, 0) }
        let pageSize = Double(vm_kernel_page_size)
        let active = Double(stats.active_count) * pageSize
        let wired = Double(stats.wire_count) * pageSize
        let compressed = Double(stats.compressor_page_count) * pageSize
        let usedGB = (active + wired + compressed) / 1_073_741_824.0
        let pct = memoryTotalGB > 0 ? max(0, min(100, Int(round((usedGB / memoryTotalGB) * 100.0)))) : 0
        return (usedGB, pct)
    }

    private func readBattery() -> (Int?, Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return (nil, false)
        }
        for src in list {
            if let desc = IOPSGetPowerSourceDescription(snapshot, src)?.takeUnretainedValue() as? [String: Any],
               let cap = desc[kIOPSCurrentCapacityKey] as? Int,
               let maxCap = desc[kIOPSMaxCapacityKey] as? Int,
               maxCap > 0 {
                let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
                return (Int(round(Double(cap) / Double(maxCap) * 100.0)), charging)
            }
        }
        return (nil, false)
    }
}
