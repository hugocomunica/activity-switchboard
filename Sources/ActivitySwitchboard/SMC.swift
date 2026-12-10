import Foundation
import IOKit

/// Minimal SMC (System Management Controller) reader for temperatures and fans.
/// Discovers the keys once at launch and then reads only the chosen ones.
final class SMC {
    private struct Version { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0, release: UInt16 = 0 }
    private struct PLimit { var version: UInt16 = 0, length: UInt16 = 0, cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
    private struct KeyInfo { var dataSize: UInt32 = 0, dataType: UInt32 = 0, dataAttributes: UInt8 = 0 }
    private typealias Bytes32 = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                 UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                 UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                 UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    private struct Param {
        var key: UInt32 = 0
        var vers = Version()
        var pLimit = PLimit()
        var keyInfo = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0, status: UInt8 = 0, data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes32 = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                              0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private var conn: io_connect_t = 0
    private var infoCache: [UInt32: KeyInfo] = [:]
    private static let fltType = fourCC("flt ")

    init?() {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        guard IOServiceOpen(svc, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }
    deinit { IOServiceClose(conn) }

    static func fourCC(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    static func string(_ v: UInt32) -> String {
        String(bytes: [UInt8(v >> 24), UInt8(v >> 16 & 0xff), UInt8(v >> 8 & 0xff), UInt8(v & 0xff)], encoding: .ascii) ?? ""
    }

    private func call(_ input: inout Param) -> Param? {
        var out = Param()
        var size = MemoryLayout<Param>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<Param>.stride, &out, &size)
        return r == kIOReturnSuccess && out.result == 0 ? out : nil
    }

    private func info(_ key: UInt32) -> KeyInfo? {
        if let i = infoCache[key] { return i }
        var p = Param(); p.key = key; p.data8 = 9
        guard let o = call(&p) else { return nil }
        infoCache[key] = o.keyInfo
        return o.keyInfo
    }

    /// Reads a float key (temperatures on Apple silicon).
    func readFloat(_ key: UInt32) -> Double? {
        guard let i = info(key), i.dataType == Self.fltType else { return nil }
        var p = Param(); p.key = key; p.keyInfo = i; p.data8 = 5
        guard let o = call(&p) else { return nil }
        let f = withUnsafeBytes(of: o.bytes) { $0.load(as: Float.self) }
        return Double(f)
    }

    /// Reads a one-byte key (for example, the number of fans).
    func readByte(_ key: UInt32) -> UInt8? {
        guard let i = info(key), i.dataSize == 1 else { return nil }
        var p = Param(); p.key = key; p.keyInfo = i; p.data8 = 5
        return call(&p)?.bytes.0
    }

    /// All keys starting with "T" (temperatures).
    func temperatureKeys() -> [UInt32] {
        var p = Param(); p.key = Self.fourCC("#KEY"); p.data8 = 9
        guard let ki = call(&p)?.keyInfo else { return [] }
        var q = Param(); q.key = Self.fourCC("#KEY"); q.keyInfo = ki; q.data8 = 5
        guard let o = call(&q) else { return [] }
        let n = UInt32(o.bytes.0) << 24 | UInt32(o.bytes.1) << 16 | UInt32(o.bytes.2) << 8 | UInt32(o.bytes.3)
        var keys: [UInt32] = []
        for i in 0..<n {
            var r = Param(); r.data8 = 8; r.data32 = i
            if let k = call(&r)?.key, k >> 24 == UInt32(UInt8(ascii: "T")) { keys.append(k) }
        }
        return keys
    }
}

/// Groups the sensors into CPU, GPU, SSD and battery.
final class Temperatures {
    private let smc = SMC()
    private var groups: [[UInt32]] = [[], [], [], []] // CPU, GPU, SSD, battery

    init() {
        guard let smc else { return }
        let keys = smc.temperatureKeys()
        // On M3 the performance cores and the GPU are "Tf" instead of "Tp" and "Tg"; the next digit tells them apart.
        let isM3 = !keys.contains { SMC.string($0).hasPrefix("Tp") }
        for k in keys {
            let name = SMC.string(k)
            guard let v = smc.readFloat(k), v > 5, v < 130 else { continue }
            if name.hasPrefix("Tp") || name.hasPrefix("Te") { groups[0].append(k) }
            else if name.hasPrefix("Tg") { groups[1].append(k) }
            else if isM3, name.hasPrefix("Tf"), let d = name.dropFirst(2).first?.wholeNumberValue, d & 3 != 3 { groups[d & 3 == 0 ? 0 : 1].append(k) }
            else if name.hasPrefix("TH0") { groups[2].append(k) }
            else if name.hasPrefix("TB") && name.hasSuffix("T") { groups[3].append(k) }
        }
        // A few sensors per group give a reliable average, and each read costs one SMC call.
        let limits = [8, 4, 2, 3]
        groups = groups.enumerated().map { i, keys in
            keys.count <= limits[i] ? keys : stride(from: 0, to: keys.count, by: keys.count / limits[i]).prefix(limits[i]).map { keys[$0] }
        }
    }

    /// Returns [CPU, GPU, SSD, battery]; nil when there is no sensor.
    func read() -> [Double?] {
        groups.enumerated().map { _, keys in
            let vals = keys.compactMap { smc?.readFloat($0) }.filter { $0 > 5 && $0 < 130 }
            guard !vals.isEmpty else { return nil }
            return vals.reduce(0, +) / Double(vals.count)
        }
    }
}
