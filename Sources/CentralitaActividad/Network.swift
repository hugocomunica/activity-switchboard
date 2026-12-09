import Foundation
import Darwin

/// Tráfico de red total de las interfaces físicas (Wi-Fi, Ethernet...), con contadores de 64 bits.
final class NetworkSampler {
    private var last: (rx: UInt64, tx: UInt64, time: UInt64)?
    private(set) var interfaceName = ""

    /// Devuelve bytes/s de bajada y subida desde la muestra anterior.
    func sample() -> (down: Double, up: Double) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return (0, 0) }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return (0, 0) }

        var rx: UInt64 = 0, tx: UInt64 = 0
        var busiest: (name: String, bytes: UInt64) = ("", 0)
        var offset = 0
        buf.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.load(fromByteOffset: offset, as: if_msghdr.self)
                if hdr.ifm_type == UInt8(RTM_IFINFO2) {
                    let m = raw.load(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if_indextoname(UInt32(m.ifm_index), &nameBuf)
                    let name = String(cString: nameBuf)
                    // Solo interfaces físicas: evita contar dos veces el tráfico de VPN o puentes.
                    if name.hasPrefix("en"), m.ifm_flags & IFF_UP != 0 {
                        let d = m.ifm_data
                        rx &+= d.ifi_ibytes; tx &+= d.ifi_obytes
                        if d.ifi_ibytes + d.ifi_obytes > busiest.bytes { busiest = (name, d.ifi_ibytes + d.ifi_obytes) }
                    }
                }
                offset += Int(hdr.ifm_msglen)
                if hdr.ifm_msglen == 0 { break }
            }
        }
        interfaceName = busiest.name
        let now = mach_absolute_time()
        defer { last = (rx, tx, now) }
        guard let l = last, rx >= l.rx, tx >= l.tx else { return (0, 0) }
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
        let secs = Double(now - l.time) * Double(tb.numer) / Double(tb.denom) / 1e9
        guard secs > 0 else { return (0, 0) }
        return (Double(rx - l.rx) / secs, Double(tx - l.tx) / secs)
    }
}

/// "1,2 MB/s", "350 KB/s"...
func rate(_ bytesPerSec: Double) -> String {
    let units = ["B/s", "KB/s", "MB/s", "GB/s"]
    var v = bytesPerSec, i = 0
    while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
    return decimal(v, v < 10 && i > 0 ? 1 : 0) + " " + units[i]
}
