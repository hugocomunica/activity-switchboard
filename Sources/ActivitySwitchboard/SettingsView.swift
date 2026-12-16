import SwiftUI
import AppKit

/// A figure of the menu bar label that can change colour, with the values where it turns yellow and red.
enum Gauge: String, CaseIterable {
    case cpu = "CPU", memory = "RAM", temp = "TEMP"

    var limits: (warn: Double, hot: Double) {
        switch self {
        case .cpu: return (60, 85)
        case .memory: return (85, 95)
        case .temp: return (75, 90)
        }
    }

    var colored: Bool {
        get { UserDefaults.standard.object(forKey: "color\(rawValue)") as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "color\(rawValue)") }
    }

    /// 0 normal, 1 high, 2 very high. It goes down 4 points later than it goes up, so the colour does not flicker.
    func level(_ value: Double?, previous: Int) -> Int {
        guard colored, let value else { return 0 }
        func reached(_ limit: Double, _ level: Int) -> Bool { value >= limit - (previous >= level ? 4 : 0) }
        return reached(limits.hot, 2) ? 2 : reached(limits.warn, 1) ? 1 : 0
    }
}

/// Opened from the gear menu.
struct SettingsView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Settings")).font(.system(size: 15, weight: .bold)).padding(.vertical, 2)
            card(L("Colours in the menu bar"), L("White when normal, yellow when high and red when very high.")) {
                gauge(.cpu, L("Processor (CPU)"), "%")
                gauge(.memory, L("Memory"), "%")
                gauge(.temp, L("Temperature"), "°")
            }
            card(L("General"), nil) {
                row(L("Open at login"), nil, LoginItem.enabled) { LoginItem.enabled = $0 }
                row(L("Check for new versions"), nil, Updates.enabled) { Updates.enabled = $0; monitor.checkVersion() }
                if FanController.installed {
                    Button { monitor.tab = 2; monitor.fan.uninstall() } label: {
                        Text(L("Remove the fan component")).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.down)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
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

    private func gauge(_ g: Gauge, _ title: String, _ unit: String) -> some View {
        row(title, (g.limits, unit), g.colored) { g.colored = $0 }
    }

    private func row(_ title: String, _ limits: ((warn: Double, hot: Double), String)?, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 6)
            if let (l, unit) = limits {
                HStack(spacing: 8) {
                    mark(Palette.alert, l.warn, unit)
                    mark(Palette.hot, l.hot, unit)
                }
                .opacity(on ? 1 : 0.35)
            }
            if Snapshot.active { picture(on) } else {
                Toggle("", isOn: Binding(get: { on }, set: { set($0); monitor.settingsChanged() }))
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(Palette.cpu)
                    .accessibilityLabel(title)
            }
        }
    }

    private func mark(_ color: Color, _ value: Double, _ unit: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(Int(value))\(unit)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.sub)
        }
    }

    /// ImageRenderer does not draw switches.
    private func picture(_ on: Bool) -> some View {
        Capsule().fill(on ? Palette.cpu : Palette.track).frame(width: 26, height: 15)
            .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(1.5) }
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
