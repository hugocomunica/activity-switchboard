import SwiftUI
import AppKit

enum Palette {
    static let cpu = Color(red: 0.039, green: 0.518, blue: 1.0)       // #0A84FF
    static let ram = Color(red: 0.749, green: 0.353, blue: 0.949)     // #BF5AF2
    static let disk = Color(red: 1.0, green: 0.624, blue: 0.039)      // #FF9F0A
    static let ok = Color(red: 0.188, green: 0.820, blue: 0.345)      // #30D158
    static let warn = disk
    static let alert = Color(red: 1.0, green: 0.839, blue: 0.039)     // #FFD60A
    static let hot = Color(red: 1.0, green: 0.271, blue: 0.227)       // #FF453A
    static let sub = Color(red: 0.659, green: 0.659, blue: 0.702)     // #A8A8B3
    static let card = Color.white.opacity(0.06)
    static let track = Color.white.opacity(0.12)
    static let chip = Color.white.opacity(0.10)
    static let ramCompressed = Color(red: 1.0, green: 0.392, blue: 0.784) // #FF64C8
    static let down = Color(red: 0.392, green: 0.824, blue: 1.0)      // #64D2FF
    static let up = Color(red: 1.0, green: 0.216, blue: 0.373)        // #FF375F

    static func temp(_ v: Double) -> Color { v < 60 ? ok : v < 78 ? warn : hot }
}

func gb(_ bytes: Double) -> Double { bytes / 1_073_741_824 }

// MARK: - Panel

struct PanelView: View {
    @ObservedObject var monitor: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if monitor.tab == 0 {
                rings
                if monitor.chart == 0 { HistoryChart(title: L("CPU in the last hour"), points: monitor.history.cpu, color: Palette.cpu) }
                if monitor.chart == 1 { HistoryChart(title: L("Memory in the last hour"), points: monitor.history.memory, color: Palette.ram) }
                memorySection
                coreSection
                ForEach(monitor.gpus.indices, id: \.self) { gpuSection(monitor.gpus[$0]) }
                tempSection
                networkSection
                topSection
            } else if monitor.tab == 1 {
                ProcessesView(monitor: monitor)
            } else if monitor.tab == 3 {
                PrivacyView { monitor.tab = 0 }
            } else if monitor.tab == 5, let b = monitor.battery {
                BatteryView(b: b)
            } else if monitor.tab == 4 {
                SettingsView(monitor: monitor)
            } else {
                FanView(monitor: monitor, fan: monitor.fan)
            }
            footer
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 15)
        .overlay(alignment: .bottom) {
            let new = monitor.newVersion
            Button { open(new == nil ? Updates.repo : Updates.download) } label: {
                Text(new.map { L("Update to %@", $0) } ?? L("Version %@", Updates.current))
                    .font(.system(size: new == nil ? 9 : 10, weight: new == nil ? .regular : .semibold))
                    .foregroundStyle(new == nil ? Palette.sub : Palette.down)
                    .padding(.horizontal, 8).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.bottom, 2)
            .help(new == nil ? L("View on GitHub") : L("Download the new version"))
        }
        .frame(width: 372)
        .foregroundStyle(Color(white: 0.96))
        .onChange(of: monitor.tab) { _ in monitor.onResize?() }
    }

    private var status: (String, Color) {
        let t = monitor.temps[0] ?? 0
        if t >= 85 { return (L("High temperature"), Palette.hot) }
        if monitor.cpu >= 85 { return (L("High load"), Palette.warn) }
        if monitor.ramPercent >= 90 { return (L("Low memory"), Palette.warn) }
        if monitor.fan.manual { return (L("Manual fan"), Palette.warn) }
        if !monitor.inactive.isEmpty { return (L("%d unused", monitor.inactive.count), Palette.warn) }
        return (L("All good"), Palette.ok)
    }

    private func tabButton(_ title: String, _ symbol: String, _ index: Int) -> some View {
        Button { monitor.tab = index } label: {
            // Four tabs need smaller text.
            let four = monitor.battery != nil && !monitor.fan.fans.isEmpty
            HStack(spacing: four ? 4 : 5) {
                Image(systemName: symbol).font(.system(size: four ? 10 : 11, weight: .semibold))
                Text(title).font(.system(size: four ? 12 : 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).fixedSize(horizontal: four, vertical: false)
            }
            .foregroundStyle(monitor.tab == index ? Color.white : Palette.sub)
            .padding(.horizontal, four ? 6 : 0)
            .frame(maxWidth: .infinity).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7).fill(monitor.tab == index ? Palette.cpu.opacity(0.85) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                tabButton(L("Monitor"), Symbols.gauge, 0)
                tabButton(L("Apps"), "square.stack.3d.up", 1)
                if !monitor.fan.fans.isEmpty { tabButton(L("Fan"), Symbols.fan, 2) }     // a MacBook Air with Apple silicon has none
                if monitor.battery != nil { tabButton(L("Battery"), "battery.75", 5) }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 9).fill(Palette.chip))
            HStack {
                Text("\(L("Activity Switchboard")) · \(monitor.chip) · \(monitor.uptime)")
                    .font(.system(size: 11)).foregroundStyle(Palette.sub).lineLimit(1)
                Spacer(minLength: 6)
                Button {
                    if monitor.fan.manual { monitor.tab = 2 }
                    else if !monitor.inactive.isEmpty { monitor.tab = 1; monitor.processTab = 2 }
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(status.1).frame(width: 7, height: 7)
                        Text(status.0).font(.system(size: 11, weight: .semibold)).fixedSize()
                    }
                    .padding(.horizontal, 9).frame(height: 18)
                    .background(Capsule().fill(Palette.chip))
                }
                .buttonStyle(.plain)
                .help(monitor.fan.manual ? L("Show the fan") : monitor.inactive.isEmpty ? "" : L("Show apps you have not used for a while"))
            }
        }
    }

    private var rings: some View {
        let m = monitor.memory, d = monitor.disk
        let diskUsed = d.total > 0 ? (d.total - d.free) / d.total * 100 : 0
        return HStack(spacing: 8) {
            chartButton(0, RingCard(label: "CPU", percent: monitor.cpu, color: Palette.cpu,
                     detail: "", userSystem: (monitor.cpuUser, monitor.cpuSystem), secondary: monitor.cpuSystem, secondaryColor: Palette.hot))
            chartButton(1, RingCard(label: L("Memory"), percent: monitor.ramPercent, color: Palette.ram,
                     detail: L("%@ of %d GB", decimal(gb(m.used)), Int(gb(m.total).rounded())),
                     secondary: m.compressed / m.total * 100, secondaryColor: Palette.ramCompressed))
            RingCard(label: L("Disk"), percent: diskUsed, color: Palette.disk,
                     detail: L("%d GB free", Int(d.free / 1e9)))
        }
    }

    /// CPU and Memory open the last hour below the rings.
    private func chartButton(_ i: Int, _ card: RingCard) -> some View {
        Button {
            monitor.chart = monitor.chart == i ? nil : i
            monitor.onResize?()
        } label: {
            card.overlay(alignment: .topTrailing) {
                Image(systemName: "chart.xyaxis.line").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(monitor.chart == i ? Palette.down : Palette.sub.opacity(0.7)).padding(7)
            }
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(monitor.chart == i ? Palette.down.opacity(0.7) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Show the last hour"))
    }

    private var memorySection: some View {
        let m = monitor.memory
        func cell(_ title: String, _ bytes: Double, _ dot: Color?) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if let dot { Circle().fill(dot).frame(width: 6, height: 6) }
                    Text(title).font(.system(size: 10.5)).foregroundStyle(Palette.sub).lineLimit(1).minimumScaleFactor(0.8)
                }
                Text("\(decimal(gb(bytes))) GB").font(.system(size: 12, weight: .semibold).monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        return HStack(spacing: 6) {
            cell(L("Physical"), m.total, nil)
            cell(L("Used"), m.used, Palette.ram)
            cell(L("Compressed"), m.compressed, Palette.ramCompressed)
            cell(L("Swap"), m.swap, nil)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    /// Intel cores are all the same. With many cores there is only room for the number, or not even that.
    private func coreName(_ i: Int, _ e: Int) -> String {
        if monitor.cores.count > 24 { return " " }
        if e == 0 || monitor.cores.count > 16 { return "\(i + 1)" }
        return i < e ? "E\(i + 1)" : "P\(i - e + 1)"
    }

    private var coreSection: some View {
        let e = monitor.efficiencyCores
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Load per core")).font(.system(size: 12, weight: .semibold))
                Spacer()
                if e > 0 { Text(L("E efficiency · P performance")).font(.system(size: 10.5)).foregroundStyle(Palette.sub) }
            }
            HStack(spacing: monitor.cores.count > 12 ? 3 : 5) {
                ForEach(monitor.cores.indices, id: \.self) { i in
                    let isE = i < e
                    VStack(spacing: 4) {
                        GeometryReader { g in
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 4).fill(Palette.track)
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(isE ? Palette.cpu.opacity(0.6) : Palette.cpu)
                                    .frame(height: g.size.height * monitor.cores[i] / 100)
                            }
                        }
                        .frame(height: 24)
                        Text(coreName(i, e))
                            .font(.system(size: monitor.cores.count > 16 ? 8 : 9.5)).lineLimit(1).fixedSize().foregroundStyle(Palette.sub)
                    }
                }
            }
        }
    }

    /// The graphics card: only what its driver reports, so each Mac shows its own.
    private func gpuSection(_ g: GPUInfo) -> some View {
        func cell(_ title: String, _ value: String, _ fraction: Double?, _ color: Color) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 10.5)).foregroundStyle(Palette.sub).lineLimit(1).minimumScaleFactor(0.8)
                Text(value).font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                Bar(fraction: fraction ?? 0, color: color).opacity(fraction == nil ? 0 : 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Graphics")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(g.name).font(.system(size: 10.5)).foregroundStyle(Palette.sub).lineLimit(1)
            }
            HStack(spacing: 10) {
                if let u = g.usage { cell(L("Load"), percentText(u), u / 100, Palette.cpu) }
                if let m = g.memoryUsed {
                    cell(L("Memory"), g.memoryTotal.map { L("%@ of %d GB", decimal(gb(m)), Int(gb($0).rounded())) } ?? memText(m),
                         m / (g.memoryTotal ?? monitor.memory.total), Palette.ram)
                }
                if let t = g.temperature { cell(L("Temperature"), Units.text(t), t / 105, Palette.temp(t)) }
                if let c = g.clock { cell(L("Clock"), "\(Int(c)) MHz", nil, Palette.cpu) }
            }
        }
    }

    private var fanSpeeds: String {
        let v = monitor.fan.fans.filter { !$0.silent }.map(\.rpm)
        if v.count > 2, let lo = v.min(), let hi = v.max() { return "\(rpmText(lo))–\(rpmText(hi))" }
        return v.map { rpmText($0) }.joined(separator: " · ")
    }

    private var tempSection: some View {
        let names = ["CPU", "GPU", monitor.diskName, L("Battery")]
        let shown = monitor.gpus.contains { $0.temperature != nil }      // already in its own section
        let items = monitor.temps.enumerated().compactMap { i, v in i == 1 && shown ? nil : v.map { (names[i], $0) } }
        return Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(L("Temperatures")).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if !monitor.fan.fans.isEmpty {
                            Text(L("Fan %@ rpm", fanSpeeds)).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
                        }
                    }
                    HStack(spacing: 10) {
                        ForEach(items, id: \.0) { name, v in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(name).font(.system(size: 10.5)).foregroundStyle(Palette.sub)
                                Text(Units.text(v)).font(.system(size: 12, weight: .semibold).monospacedDigit())
                                Bar(fraction: v / 105, color: Palette.temp(v))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }

    private var networkSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                NetCard(title: L("Download"), symbol: "arrow.down", history: monitor.netDown, color: Palette.down)
                NetCard(title: L("Upload"), symbol: "arrow.up", history: monitor.netUp, color: Palette.up)
            }
        }
    }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Top processes")).font(.system(size: 12, weight: .semibold))
            // Always the same rows: the panel takes its height before the first processes arrive.
            ForEach(0..<monitor.topCount, id: \.self) { i in
                let p = i < monitor.top.count ? monitor.top[i] : nil
                HStack {
                    Text(p?.name ?? (i == 0 ? L("Measuring…") : " ")).lineLimit(1)
                        .foregroundStyle(p == nil ? Palette.sub : .white)
                    Spacer()
                    Text(p.map { "\(percentText($0.cpu)) CPU · \(memText($0.memory))" } ?? "")
                        .foregroundStyle(Palette.sub).monospacedDigit()
                }
                .font(.system(size: 11.5))
            }
        }
    }

    private func footerButton(_ title: String, _ appPath: String) -> some View {
        Button {
            (NSApp.delegate as? AppDelegate)?.close()
            NSWorkspace.shared.open(URL(fileURLWithPath: appPath))
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.chip))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open(_ url: URL) {
        (NSApp.delegate as? AppDelegate)?.close()
        NSWorkspace.shared.open(url)
    }

    private var gear: some View {
        Image(systemName: "gearshape").font(.system(size: 16)).frame(width: 40, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(Palette.chip))
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider().overlay(Color.white.opacity(0.12)).padding(.bottom, 8)
            HStack(spacing: 8) {
                footerButton(L("Activity Monitor"), "/System/Applications/Utilities/Activity Monitor.app")
                footerButton(L("System Settings"), "/System/Applications/System Settings.app")

                // ImageRenderer does not draw Menu.
                if Snapshot.active { gear } else { Menu {
                    Button(L("Settings…")) { monitor.tab = 4 }
                    Button(L("Privacy")) { monitor.tab = 3 }
                    Button(L("View on GitHub")) { open(Updates.repo) }
                    if let v = monitor.newVersion { Button(L("Update to %@", v)) { open(Updates.download) } }
                    Divider()
                    Button(L("Quit")) { NSApp.terminate(nil) }
                } label: {
                    gear.contentShape(Rectangle())
                }
                .modifier(PlainMenu())
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(L("Settings")) }
            }
        }
    }
}

struct RingCard: View {
    let label: String
    let percent: Double
    let color: Color
    let detail: String
    var userSystem: (Double, Double)? = nil
    var secondary: Double = 0          // share of the total drawn in another colour (system)
    var secondaryColor: Color = .clear

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Palette.track, lineWidth: 7)
                if secondary > 0.5 {
                    // User in blue, followed by system in red.
                    let total = max(0.001, min(1, percent / 100))
                    let sys = min(total, secondary / 100)
                    Circle()
                        .trim(from: total - sys, to: total)
                        .stroke(secondaryColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, (percent - secondary) / 100)))
                    .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(L("%d%%", Int(percent.rounded())))
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
            }
            .frame(width: 56, height: 56)
            .padding(.top, 2)
            Text(label).font(.system(size: 12, weight: .semibold))
            if let us = userSystem {
                // Legend for the two ring colours.
                HStack(spacing: 8) {
                    legend(L("user"), L("User"), us.0, color)
                    legend(L("system"), L("Sys"), us.1, secondaryColor)
                }
            } else {
                Text(detail).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
                    .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8).padding(.bottom, 8)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
    }

    private func legend(_ title: String, _ short: String, _ v: Double, _ c: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text("\(short) \(Int(v.rounded()))").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .help("\(title): \(percentText(v))")
        .accessibilityLabel("\(title) \(percentText(v))")
    }
}

struct Bar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(color).frame(width: g.size.width * max(0, min(1, fraction)))
            }
        }
        .frame(height: 5)
    }
}

struct NetCard: View {
    let title: String
    let symbol: String
    let history: [Double]
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(color)
                Text(title).font(.system(size: 11)).foregroundStyle(Palette.sub)
                Spacer()
                Text(rate(history.last ?? 0)).font(.system(size: 11.5, weight: .semibold).monospacedDigit())
            }
            Sparkline(values: history, color: color).frame(height: 16)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }
}

/// Small auto-scaled area chart.
struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { g in
            let peak = max(values.max() ?? 0, 10_000) // at least 10 KB/s, so idle traffic looks flat
            let step = g.size.width / CGFloat(max(values.count - 1, 1))
            let pts = values.enumerated().map { i, v in
                CGPoint(x: CGFloat(i) * step, y: g.size.height * (1 - CGFloat(v / peak)))
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: g.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                    p.closeSubpath()
                }
                .fill(color.opacity(0.18))
                Path { p in
                    p.addLines(pts)
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
    }
}
