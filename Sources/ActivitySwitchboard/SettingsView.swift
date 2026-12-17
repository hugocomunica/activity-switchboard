import SwiftUI
import AppKit

private let prefs = UserDefaults.standard

/// A figure of the menu bar label that can change colour, with the values where it turns yellow and red.
enum Gauge: String, CaseIterable {
    case cpu = "CPU", memory = "RAM", temp = "TEMP"

    var defaults: (warn: Double, hot: Double) {
        switch self {
        case .cpu: return (60, 85)
        case .memory: return (85, 95)
        case .temp: return (75, 90)
        }
    }
    /// Where the slider starts and ends (°C for the temperature).
    var range: ClosedRange<Double> { self == .temp ? 40...105 : 10...100 }

    var limits: (warn: Double, hot: Double) {
        get { (prefs.object(forKey: "warn\(rawValue)") as? Double ?? defaults.warn, prefs.object(forKey: "hot\(rawValue)") as? Double ?? defaults.hot) }
        nonmutating set { prefs.set(newValue.warn, forKey: "warn\(rawValue)"); prefs.set(newValue.hot, forKey: "hot\(rawValue)") }
    }

    var colored: Bool {
        get { prefs.object(forKey: "color\(rawValue)") as? Bool ?? true }
        nonmutating set { prefs.set(newValue, forKey: "color\(rawValue)") }
    }

    /// 0 normal, 1 high, 2 very high. It goes down 4 points later than it goes up, so the colour does not flicker.
    func level(_ value: Double?, previous: Int) -> Int {
        guard colored, let value else { return 0 }
        func reached(_ limit: Double, _ level: Int) -> Bool { value >= limit - (previous >= level ? 4 : 0) }
        return reached(limits.hot, 2) ? 2 : reached(limits.warn, 1) ? 1 : 0
    }
}

/// What the menu bar label shows, in order.
enum BarItem: String, CaseIterable {
    case cores, cpu, ram, temp

    var title: String {
        switch self {
        case .cores: return L("Bars per core")
        case .cpu: return L("Processor (CPU)")
        case .ram: return L("Memory")
        case .temp: return L("Temperature")
        }
    }

    static var order: [BarItem] {
        get {
            let saved = (prefs.string(forKey: "barOrder") ?? "").split(separator: ",").compactMap { BarItem(rawValue: String($0)) }
            return saved + allCases.filter { !saved.contains($0) }
        }
        set { prefs.set(newValue.map(\.rawValue).joined(separator: ","), forKey: "barOrder") }
    }
    var shown: Bool {
        get { prefs.object(forKey: "bar.\(rawValue)") as? Bool ?? true }
        nonmutating set { prefs.set(newValue, forKey: "bar.\(rawValue)") }
    }
    static var visible: [BarItem] {
        let v = order.filter(\.shown)
        return v.isEmpty ? [.cpu] : v
    }
}

/// °C or °F, chosen in Settings. Every limit inside the app stays in °C.
enum Units {
    static var fahrenheit: Bool {
        get { prefs.bool(forKey: "fahrenheit") }
        set { prefs.set(newValue, forKey: "fahrenheit") }
    }
    static func number(_ celsius: Double) -> Int { Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()) }
    static var symbol: String { fahrenheit ? "°F" : "°C" }
    /// "48 °C"
    static func text(_ celsius: Double) -> String { "\(number(celsius)) \(symbol)" }
}

/// Seconds between readings with the panel open; closed, the label is updated less often.
enum Refresh {
    static let choices = [1.0, 2, 5]
    static var open: Double {
        get { let v = prefs.double(forKey: "refresh"); return choices.contains(v) ? v : 2 }
        set { prefs.set(newValue, forKey: "refresh") }
    }
    static var closed: Double { open >= 5 ? 10 : 5 }
}

/// Opened from the gear menu.
struct SettingsView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Settings")).font(.system(size: 15, weight: .bold)).padding(.vertical, 2)
            card(L("Menu bar"), L("What it shows, and in which order.")) {
                let order = BarItem.order
                ForEach(Array(order.enumerated()), id: \.element) { i, item in
                    HStack(spacing: 8) {
                        Text(item.title).font(.system(size: 12)).lineLimit(1)
                        Spacer(minLength: 6)
                        smallButton("chevron.up", i > 0) { var o = order; o.swapAt(i, i - 1); BarItem.order = o; monitor.settingsChanged() }
                        smallButton("chevron.down", i < order.count - 1) { var o = order; o.swapAt(i, i + 1); BarItem.order = o; monitor.settingsChanged() }
                        switchView(item.shown, item.title) { item.shown = $0 }
                            .disabled(item.shown && BarItem.visible.count == 1)      // at least one stays
                    }
                }
            }
            card(L("Colours in the menu bar"), L("White when normal, yellow when high and red when very high. Drag the markers to change the limits.")) {
                gauge(.cpu, L("Processor (CPU)"))
                gauge(.memory, L("Memory"))
                gauge(.temp, L("Temperature"))
            }
            card(L("Panel"), nil) {
                HStack(spacing: 8) {
                    Text(L("Rows in Top processes")).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 6)
                    smallButton("minus", monitor.topCount > 1) { monitor.topCount -= 1 }
                    Text("\(monitor.topCount)").font(.system(size: 13, weight: .semibold).monospacedDigit()).frame(minWidth: 22)
                    smallButton("plus", monitor.topCount < 15) { monitor.topCount += 1 }
                }
                choice(L("Update every"), Refresh.choices.map { "\(Int($0)) s" }, Refresh.choices.firstIndex(of: Refresh.open) ?? 1) {
                    Refresh.open = Refresh.choices[$0]; monitor.reschedule()
                }
                choice(L("Temperature"), ["°C", "°F"], Units.fahrenheit ? 1 : 0) { Units.fahrenheit = $0 == 1 }
            }
            card(L("General"), nil) {
                row(L("Open at login"), LoginItem.enabled) { LoginItem.enabled = $0 }
                row(L("Check for new versions"), Updates.enabled) { Updates.enabled = $0; monitor.checkVersion() }
                if FanController.installed {
                    Button { monitor.tab = 2; monitor.fan.uninstall() } label: {
                        Text(L("Remove the fan component")).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.down)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            card(L("Support the project"), L("The app is free and will stay free. If you find it useful, you can buy us a coffee. It opens PayPal in your browser.")) {
                Button {
                    (NSApp.delegate as? AppDelegate)?.close()
                    NSWorkspace.shared.open(Updates.donate)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "cup.and.saucer.fill").font(.system(size: 12))
                        Text(L("Buy us a coffee")).font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Color.black.opacity(0.85))
                    .frame(maxWidth: .infinity).frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.alert))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            CloseButton { monitor.tab = 0 }
        }
    }

    private func card<C: View>(_ title: String, _ note: String?, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                if let note { Text(note).font(.system(size: 11)).foregroundStyle(Palette.sub).fixedSize(horizontal: false, vertical: true) }
            }
            content()
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    private func gauge(_ g: Gauge, _ title: String) -> some View {
        let l = g.limits, unit = g == .temp ? Units.symbol : "%"
        func shown(_ v: Double) -> String { g == .temp ? "\(Units.number(v))\(unit)" : "\(Int(v))\(unit)" }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 6)
                mark(Palette.alert, shown(l.warn))
                mark(Palette.hot, shown(l.hot))
                switchView(g.colored, title) { g.colored = $0 }
            }
            LimitSlider(range: g.range, warn: l.warn, hot: l.hot) { g.limits = ($0, $1); monitor.settingsChanged() }
                .opacity(g.colored ? 1 : 0.35).disabled(!g.colored)
        }
    }

    private func row(_ title: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 6)
            switchView(on, title, set)
        }
    }

    @ViewBuilder
    private func switchView(_ on: Bool, _ title: String, _ set: @escaping (Bool) -> Void) -> some View {
        if Snapshot.active {      // ImageRenderer does not draw switches
            Capsule().fill(on ? Palette.cpu : Palette.track).frame(width: 26, height: 15)
                .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(1.5) }
        } else {
            Toggle("", isOn: Binding(get: { on }, set: { set($0); monitor.settingsChanged() }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(Palette.cpu)
                .accessibilityLabel(title)
        }
    }

    /// A row of small buttons, the chosen one in blue.
    private func choice(_ title: String, _ options: [String], _ selected: Int, _ pick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 6)
            HStack(spacing: 2) {
                ForEach(options.indices, id: \.self) { i in
                    Button { pick(i); monitor.settingsChanged() } label: {
                        Text(options[i]).font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(i == selected ? Color.white : Palette.sub)
                            .frame(minWidth: 34).frame(height: 20)
                            .background(RoundedRectangle(cornerRadius: 5).fill(i == selected ? Palette.cpu.opacity(0.85) : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2).background(RoundedRectangle(cornerRadius: 7).fill(Palette.chip))
        }
    }

    private func smallButton(_ symbol: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).frame(width: 22, height: 19)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.chip)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.3)
    }

    private func mark(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.sub)
        }
    }
}

/// A track from green to yellow to red with two markers to drag: where yellow and red start.
struct LimitSlider: View {
    let range: ClosedRange<Double>
    let warn: Double
    let hot: Double
    let changed: (Double, Double) -> Void

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 14
            let x = { (v: Double) in 7 + (v - range.lowerBound) / (range.upperBound - range.lowerBound) * w }
            let value = { (px: Double) in (range.lowerBound + (px - 7) / w * (range.upperBound - range.lowerBound)).rounded() }
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Rectangle().fill(Palette.ok.opacity(0.55)).frame(width: max(0, x(warn) - 7))
                    Rectangle().fill(Palette.alert.opacity(0.7)).frame(width: max(0, x(hot) - x(warn)))
                    Rectangle().fill(Palette.hot.opacity(0.75))
                }
                .frame(height: 4).clipShape(Capsule()).padding(.horizontal, 7)
                knob(Palette.alert).offset(x: x(warn) - 7)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("limits")).onChanged { d in
                        changed(min(hot - 1, max(range.lowerBound, value(d.location.x))), hot)
                    })
                knob(Palette.hot).offset(x: x(hot) - 7)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("limits")).onChanged { d in
                        changed(warn, max(warn + 1, min(range.upperBound, value(d.location.x))))
                    })
            }
            .frame(height: g.size.height)
        }
        .coordinateSpace(name: "limits")
        .frame(height: 16)
    }

    private func knob(_ color: Color) -> some View {
        Circle().fill(Color.white).frame(width: 14, height: 14)
            .overlay(Circle().fill(color).padding(3.5))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
            .contentShape(Rectangle().inset(by: -6))
    }
}

struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(L("Close")).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.cpu.opacity(0.85))).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
