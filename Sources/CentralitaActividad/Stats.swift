import Foundation
import Darwin
import AppKit

func sysctlInt(_ name: String) -> Int {
    var v: Int64 = 0; var size = MemoryLayout<Int64>.size
    if sysctlbyname(name, &v, &size, nil, 0) != 0 { return 0 }
    return size == 4 ? Int(Int32(truncatingIfNeeded: v)) : Int(v)
}

func sysctlString(_ name: String) -> String {
    var size = 0
    sysctlbyname(name, nil, &size, nil, 0)
    var buf = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname(name, &buf, &size, nil, 0)
    return String(cString: buf)
}

/// Uso de CPU por núcleo a partir de las diferencias de ticks entre muestras.
final class CPUSampler {
    private var previous: [(busy: UInt64, total: UInt64)] = []
    private var prevSplit: (user: UInt64, sys: UInt64, total: UInt64) = (0, 0, 0)
    /// Uso global repartido entre procesos de usuario y del sistema (%).
    private(set) var user: Double = 0
    private(set) var system: Double = 0

    func sample() -> [Double] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }

        var current: [(busy: UInt64, total: UInt64)] = []
        var su: UInt64 = 0, ss: UInt64 = 0, st: UInt64 = 0
        for i in 0..<Int(count) {
            let base = Int(CPU_STATE_MAX) * i
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let sys = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            current.append((user + sys + nice, user + sys + nice + idle))
            su += user + nice; ss += sys; st += user + sys + nice + idle
        }
        if prevSplit.total > 0, st > prevSplit.total {
            let dt = Double(st - prevSplit.total)
            self.user = Double(su &- prevSplit.user) / dt * 100
            self.system = Double(ss &- prevSplit.sys) / dt * 100
        }
        prevSplit = (su, ss, st)
        defer { previous = current }
        guard previous.count == current.count else { return current.map { _ in 0 } }
        return zip(current, previous).map { c, p in
            let total = Double(c.total &- p.total)
            return total > 0 ? min(100, Double(c.busy &- p.busy) / total * 100) : 0
        }
    }
}

struct MemoryInfo { var used: Double; var total: Double; var compressed: Double = 0; var swap: Double = 0 }

func memoryInfo() -> MemoryInfo {
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let r = withUnsafeMutablePointer(to: &stats) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
        }
    }
    guard r == KERN_SUCCESS else { return MemoryInfo(used: 0, total: total) }
    let page = Double(vm_kernel_page_size)
    // Igual que Monitor de Actividad: memoria de apps + con cable + comprimida.
    let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
    let used = (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    var swap = xsw_usage(); var size = MemoryLayout<xsw_usage>.size
    sysctlbyname("vm.swapusage", &swap, &size, nil, 0)
    return MemoryInfo(used: min(used, total), total: total,
                      compressed: Double(stats.compressor_page_count) * page, swap: Double(swap.xsu_used))
}

struct DiskInfo { var free: Double; var total: Double }

func diskInfo() -> DiskInfo {
    let url = URL(fileURLWithPath: "/")
    let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
    return DiskInfo(free: Double(v?.volumeAvailableCapacityForImportantUsage ?? 0),
                    total: Double(v?.volumeTotalCapacity ?? 0))
}

struct TopProcess: Identifiable { let id: Int32; let name: String; let cpu: Double; let memory: Double }

/// Procesos que más CPU usan. Solo se ejecuta con el panel abierto.
final class ProcessSampler {
    /// Última muestra por proceso (solo los del usuario: los demás no dejan leerse sin root).
    private(set) var lastRecords: [Int32: (cpu: Double, memory: Double)] = [:]
    private var previous: [Int32: UInt64] = [:]
    private var lastTime: UInt64 = 0
    private var names: [Int32: String] = [:]
    private let timebase: Double = {
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()

    func reset() { previous.removeAll(); lastTime = 0 }

    func sample(limit: Int = 3) -> [TopProcess] {
        let now = mach_absolute_time()
        var pids = [Int32](repeating: 0, count: 4096)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        guard n > 0 else { return [] }
        let elapsedNs = lastTime > 0 ? Double(now - lastTime) * timebase : 0
        let me = getpid()
        var current: [Int32: UInt64] = [:]
        var result: [TopProcess] = []
        var records: [Int32: (cpu: Double, memory: Double)] = [:]
        for pid in pids.prefix(n) where pid > 0 && pid != me {
            var info = rusage_info_v2()
            let ok = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard ok == 0 else { continue }
            let cpuTime = info.ri_user_time + info.ri_system_time
            current[pid] = cpuTime
            records[pid] = (0, Double(info.ri_phys_footprint))
            guard elapsedNs > 0, let prev = previous[pid], cpuTime >= prev else { continue }
            let pct = Double(cpuTime - prev) * timebase / elapsedNs * 100
            records[pid] = (pct, Double(info.ri_phys_footprint))
            result.append(TopProcess(id: pid, name: name(pid), cpu: pct, memory: Double(info.ri_phys_footprint)))
        }
        previous = current
        lastRecords = records
        lastTime = now
        names = names.filter { current[$0.key] != nil }
        // Agrupa los procesos auxiliares con su app ("Brave Browser Helper (Renderer)" → "Brave Browser").
        var grouped: [String: TopProcess] = [:]
        for p in result {
            if let g = grouped[p.name] {
                grouped[p.name] = TopProcess(id: g.id, name: g.name, cpu: g.cpu + p.cpu, memory: g.memory + p.memory)
            } else { grouped[p.name] = p }
        }
        return Array(grouped.values.sorted { $0.cpu == $1.cpu ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(limit))
    }

    private func name(_ pid: Int32) -> String {
        if let n = names[pid] { return n }
        if let app = NSRunningApplication(processIdentifier: pid)?.localizedName { names[pid] = app; return app }
        var buf = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buf, UInt32(buf.count))
        var n = String(cString: buf)
        if n.isEmpty { n = "pid \(pid)" }
        if let r = n.range(of: " Helper") { n = String(n[..<r.lowerBound]) }
        names[pid] = n
        return n
    }
}
