import SwiftUI
import AppKit
import ServiceManagement

enum Palette {
    static let cpu = Color(red: 0.039, green: 0.518, blue: 1.0)       // #0A84FF
    static let ram = Color(red: 0.749, green: 0.353, blue: 0.949)     // #BF5AF2
    static let disk = Color(red: 1.0, green: 0.624, blue: 0.039)      // #FF9F0A
    static let ok = Color(red: 0.188, green: 0.820, blue: 0.345)      // #30D158
    static let warn = disk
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
                memorySection
                coreSection
                tempSection
                networkSection
                topSection
            } else if monitor.tab == 1 {
                ProcessesView(monitor: monitor)
            } else {
                FanView(monitor: monitor, fan: monitor.fan)
            }
            footer
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(width: 372)
        .foregroundStyle(Color(white: 0.96))
        .onChange(of: monitor.tab) { _ in monitor.onResize?() }
    }

    private var status: (String, Color) {
        let t = monitor.temps[0] ?? 0
        if t >= 85 { return (L("Temperatura alta"), Palette.hot) }
        if monitor.cpu >= 85 { return (L("Carga alta"), Palette.warn) }
        if monitor.ramPercent >= 90 { return (L("Memoria justa"), Palette.warn) }
        if monitor.fan.manual { return (L("Ventilador manual"), Palette.warn) }
        if !monitor.inactive.isEmpty { return (L("%d sin usar", monitor.inactive.count), Palette.warn) }
        return (L("Todo normal"), Palette.ok)
    }

    private func tabButton(_ title: String, _ symbol: String, _ index: Int) -> some View {
        Button { monitor.tab = index } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(monitor.tab == index ? Color.white : Palette.sub)
            .frame(maxWidth: .infinity).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7).fill(monitor.tab == index ? Palette.cpu.opacity(0.85) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                tabButton(L("Monitor"), "gauge.with.dots.needle.33percent", 0)
                tabButton(L("Apps"), "square.stack.3d.up", 1)
                tabButton(L("Ventilador"), "fan", 2)
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 9).fill(Palette.chip))
            HStack {
                Text("Centralita de Actividad · \(monitor.chip) · \(monitor.uptime)")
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
                .help(monitor.fan.manual ? L("Ver el ventilador") : monitor.inactive.isEmpty ? "" : L("Ver las apps que llevan rato sin usarse"))
            }
        }
    }

    private var rings: some View {
        let m = monitor.memory, d = monitor.disk
        let diskUsed = d.total > 0 ? (d.total - d.free) / d.total * 100 : 0
        return HStack(spacing: 8) {
            RingCard(label: "CPU", percent: monitor.cpu, color: Palette.cpu,
                     detail: "", userSystem: (monitor.cpuUser, monitor.cpuSystem), secondary: monitor.cpuSystem, secondaryColor: Palette.hot)
            RingCard(label: L("Memoria"), percent: monitor.ramPercent, color: Palette.ram,
                     detail: L("%@ de %d GB", decimal(gb(m.used)), Int(gb(m.total).rounded())),
                     secondary: m.compressed / m.total * 100, secondaryColor: Palette.ramCompressed)
            RingCard(label: L("Disco"), percent: diskUsed, color: Palette.disk,
                     detail: L("%d GB libres", Int(d.free / 1e9)))
        }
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
            cell(L("Física"), m.total, nil)
            cell(L("Usada"), m.used, Palette.ram)
            cell(L("Comprimida"), m.compressed, Palette.ramCompressed)
            cell(L("En disco"), m.swap, nil)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    private var coreSection: some View {
        let e = monitor.efficiencyCores
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Carga por núcleo")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(L("E eficiencia · P rendimiento")).font(.system(size: 10.5)).foregroundStyle(Palette.sub)
            }
            HStack(spacing: 5) {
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
                        Text(isE ? "E\(i + 1)" : "P\(i - e + 1)")
                            .font(.system(size: 9.5)).foregroundStyle(Palette.sub)
                    }
                }
            }
        }
    }

    private var tempSection: some View {
        let names = ["CPU", "GPU", "SSD", L("Batería")]
        let items = monitor.temps.enumerated().compactMap { i, v in v.map { (names[i], $0) } }
        return Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(L("Temperaturas")).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if let f = monitor.fan.fans.first {
                            Text(L("Ventilador %@ rpm", rpmText(f.rpm))).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
                        }
                    }
                    HStack(spacing: 10) {
                        ForEach(items, id: \.0) { name, v in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(name).font(.system(size: 10.5)).foregroundStyle(Palette.sub)
                                Text("\(Int(v.rounded())) °C").font(.system(size: 12, weight: .semibold).monospacedDigit())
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
                NetCard(title: L("Bajada"), symbol: "arrow.down", history: monitor.netDown, color: Palette.down)
                NetCard(title: L("Subida"), symbol: "arrow.up", history: monitor.netUp, color: Palette.up)
            }
        }
    }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Lo que más consume")).font(.system(size: 12, weight: .semibold))
            if monitor.top.isEmpty {
                Text(L("Midiendo…")).font(.system(size: 11.5)).foregroundStyle(Palette.sub)
            }
            ForEach(monitor.top) { p in
                HStack {
                    Text(p.name).lineLimit(1)
                    Spacer()
                    Text("\(percentText(p.cpu)) CPU · \(memText(p.memory))")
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

    private var gearIcon: some View { Image(systemName: "gearshape").font(.system(size: 13)) }
    /// Sustituto del menú para las capturas (el renderizador de imágenes no dibuja Menu).
    private var gear: some View {
        gearIcon.frame(width: 36, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(Palette.chip))
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider().overlay(Color.white.opacity(0.12)).padding(.bottom, 10)
            HStack(spacing: 8) {
                footerButton(L("Monitor de Actividad"), "/System/Applications/Utilities/Activity Monitor.app")
                footerButton(L("Ajustes del Sistema"), "/System/Applications/System Settings.app")

                if Snapshot.active { gear } else { Menu {
                    Toggle(L("Abrir al iniciar sesión"), isOn: Binding(
                        get: { SMAppService.mainApp.status == .enabled },
                        set: { on in
                            if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        }))
                    if FanController.installed {
                        Button(L("Quitar el componente del ventilador")) { monitor.fan.uninstall() }
                    }
                    Divider()
                    Button(L("Salir")) { NSApp.terminate(nil) }
                } label: {
                    gearIcon
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 36, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.chip))
                .accessibilityLabel(L("Ajustes")) }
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
    var secondary: Double = 0          // parte del total que se pinta en otro color (sistema)
    var secondaryColor: Color = .clear

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Palette.track, lineWidth: 7)
                if secondary > 0.5 {
                    // Usuario en azul, sistema a continuación en rojo.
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
                Text(L("%d %%", Int(percent.rounded())))
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
            }
            .frame(width: 56, height: 56)
            .padding(.top, 2)
            Text(label).font(.system(size: 12, weight: .semibold))
            if let us = userSystem {
                // Leyenda de los dos colores del anillo.
                HStack(spacing: 8) {
                    legend(L("usuario"), L("Usu"), us.0, color)
                    legend(L("sistema"), L("Sis"), us.1, secondaryColor)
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

/// Minigráfica de área con escala automática.
struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { g in
            let peak = max(values.max() ?? 0, 10_000) // mínimo 10 KB/s para que el reposo se vea plano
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
