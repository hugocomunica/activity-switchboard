import SwiftUI
import IOKit
import IOKit.ps

struct BatteryInfo {
    var charge: Double              // %
    var health: Double?             // % of the original capacity, as in System Settings
    var capacity: (full: Double, design: Double)?    // mAh
    var cycles: Int?
    var designCycles: Int?
    var charging = false
    var plugged = false
    var service = false             // macOS recommends having it checked
    var minutes: Int?               // until empty, or until full while charging
    var temperature: Double?
    var watts: Double = 0           // positive while charging
    var adapter: Int?               // watts of the charger
}

/// nil on Macs without a battery.
func readBattery() -> BatteryInfo? {
    let s = IOServiceGetMatchingService(0, IOServiceMatching("AppleSmartBattery"))
    guard s != 0 else { return nil }
    defer { IOObjectRelease(s) }
    func top(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
    let data = top("BatteryData") as? [String: Any] ?? [:]      // recent systems keep the raw capacities here
    func num(_ k: String) -> Double? { ((top(k) ?? data[k]) as? NSNumber)?.doubleValue }
    guard (top("BatteryInstalled") as? Bool) != false, let now = num("CurrentCapacity"), let max = num("MaxCapacity"), max > 0 else { return nil }

    var b = BatteryInfo(charge: min(100, now / max * 100))
    // Apple silicon gives MaxCapacity as a percentage and Intel in mAh.
    if let design = num("DesignCapacity"), design > 100,
       let full = [num("NominalChargeCapacity"), num("AppleRawMaxCapacity"), max].compactMap({ $0 }).first(where: { $0 > 100 }) {
        b.capacity = (full, design)
        b.health = min(100, full / design * 100)
    }
    b.cycles = num("CycleCount").map { Int($0) }
    b.designCycles = num("DesignCycleCount9C").map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
    b.charging = (top("IsCharging") as? Bool) ?? false
    b.plugged = (top("ExternalConnected") as? Bool) ?? false
    if let t = num("TimeRemaining"), t > 0, t < 6000, b.charging || !b.plugged { b.minutes = Int(t) }
    if let t = num("Temperature"), t > 0 { b.temperature = t / 100 }
    // Amperage is signed, but some systems give it as an unsigned 64-bit number.
    if let a = (top("Amperage") as? NSNumber)?.int64Value, let v = num("Voltage") { b.watts = Double(a) * v / 1e6 }
    if b.plugged, let w = ((top("AdapterDetails") as? [String: Any])?["Watts"] as? NSNumber)?.intValue, w > 0 { b.adapter = w }

    if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
       let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
        for p in list {
            guard let d = IOPSGetPowerSourceDescription(info, p)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            b.service = !((d[kIOPSBatteryHealthConditionKey] as? String) ?? "").isEmpty || d[kIOPSBatteryHealthKey] as? String == kIOPSPoorValue
        }
    }
    return b
}

struct BatteryView: View {
    let b: BatteryInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                big(L("Charge"), b.charge, state, b.charge <= 10 ? Palette.hot : b.charge <= 20 ? Palette.alert : Palette.ok)
                if let h = b.health { big(L("Health"), h, L("of its original capacity"), b.service ? Palette.hot : h < 80 ? Palette.alert : Palette.ok) }
            }
            VStack(spacing: 9) {
                line(L("Condition"), b.service ? L("Service recommended") : L("Normal"), b.service ? Palette.hot : Palette.ok)
                if let c = b.cycles { line(L("Charge cycles"), b.designCycles.map { L("%d of %d", c, $0) } ?? "\(c)") }
                if let c = b.capacity { line(L("Capacity"), L("%@ of %@ mAh", rpmText(c.full), rpmText(c.design))) }
                if let t = b.temperature { line(L("Temperature"), "\(Int(t.rounded())) °C") }
                if abs(b.watts) >= 0.1 { line(b.watts > 0 ? L("Charging power") : L("Power in use"), "\(decimal(abs(b.watts))) W") }
                if let w = b.adapter { line(L("Charger"), "\(w) W") }
            }
            .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
            if b.health != nil {
                Text(L("It is normal to lose some capacity with use. Below 80%, the battery lasts noticeably less."))
                    .font(.system(size: 11)).foregroundStyle(Palette.sub).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var state: String {
        let time = b.minutes.map { "\($0 / 60) h \($0 % 60) min" }
        if b.charging { return time.map { L("Charging · %@ left", $0) } ?? L("Charging") }
        if b.plugged { return L("Plugged in") }
        return time.map { L("%@ left", $0) } ?? L("On battery")
    }

    private func big(_ title: String, _ value: Double, _ detail: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11)).foregroundStyle(Palette.sub)
            Text(percentText(value)).font(.system(size: 22, weight: .bold).monospacedDigit())
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.track)
                    Capsule().fill(color).frame(width: g.size.width * min(1, value / 100))
                }
            }
            .frame(height: 4)
            Text(detail).font(.system(size: 10.5)).foregroundStyle(Palette.sub).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    private func line(_ title: String, _ value: String, _ dot: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(Palette.sub)
            Spacer(minLength: 6)
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.system(size: 12)).lineLimit(1)
    }
}
