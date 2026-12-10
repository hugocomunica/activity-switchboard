import Foundation
import IOKit

/// What the graphics driver reports. Each one reports different things: what is missing stays nil and is not shown.
struct GPUInfo {
    var name: String
    var usage: Double?          // %
    var memoryUsed: Double?     // bytes
    var memoryTotal: Double?    // nil when it shares the memory of the Mac
    var temperature: Double?
    var clock: Double?          // MHz
}

/// Reads every graphics card (no permission needed). It is only called with the panel open.
func readGPUs() -> [GPUInfo] {
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(0, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(it) }
    var found: [GPUInfo] = []
    while case let s = IOIteratorNext(it), s != 0 {
        defer { IOObjectRelease(s) }
        guard let p = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any] else { continue }
        func number(_ keys: String...) -> Double? { keys.lazy.compactMap { (p[$0] as? NSNumber)?.doubleValue }.first }

        // Name and memory are in the card, one or more levels above its driver.
        func above(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(s, kIOServicePlane, key as CFString, nil, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        func text(_ v: Any?) -> String? {
            (v as? String) ?? (v as? Data).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        func integer(_ v: Any?) -> Double? {
            (v as? NSNumber)?.doubleValue ?? (v as? Data).map { $0.prefix(8).reversed().reduce(0) { $0 * 256 + Double($1) } }
        }
        var name = text(above("model")) ?? ""
        if name.isEmpty || name == sysctlString("hw.model") { name = "GPU" }

        var g = GPUInfo(name: name)
        g.usage = number("Device Utilization %", "GPU Activity(%)").map { min(max($0, 0), 100) }
        g.temperature = number("Temperature(C)").flatMap { $0 > 5 && $0 < 130 ? $0 : nil }
        g.clock = number("Core Clock(MHz)").flatMap { $0 > 0 ? $0 : nil }
        // Only cards with their own memory report how much of it is free. The rest use the memory of the Mac.
        if let free = number("vramFreeBytes"), free > 0 {
            let total = integer(above("ATY,memsize")) ?? integer(above("VRAM,totalMB")).map { $0 * 1_048_576 }
            g.memoryUsed = number("vramUsedBytes") ?? total.map { max($0 - free, 0) } ?? number("inUseVidMemoryBytes")
            g.memoryTotal = total ?? g.memoryUsed.map { $0 + free }
        } else {
            g.memoryUsed = number("In use system memory", "inUseSysMemoryBytes").flatMap { $0 > 0 ? $0 : nil }
        }
        if g.usage != nil || g.memoryUsed != nil { found.append(g) }
    }
    return Array(found.sorted { ($0.memoryTotal ?? 0) > ($1.memoryTotal ?? 0) }.prefix(2))
}
