import SwiftUI

/// Fan tab: rpm, temperature, Automatic / Manual and the speed slider.
struct FanView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var fan: FanController

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if fan.fans.isEmpty {
                Text(L("This Mac has no fan.")).font(.system(size: 12)).foregroundStyle(Palette.sub)
            } else {
                cards
                HStack(spacing: 2) {
                    mode(L("Automatic"), !fan.manual) { fan.chooseAuto() }
                    mode(L("Manual"), fan.manual) { fan.chooseManual() }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))
                .disabled(fan.busy)

                if fan.askInstall { installCard }
                else if fan.busy { note(L("Waiting for your password in the macOS window…")) }
                else if fan.manual { sliders }
                else if fan.applying { note(L("Asking macOS to hand over the fans…")) }
                else { note(L("macOS sets the speed based on temperature.")) }

                if let m = fan.message {
                    Text(m).font(.system(size: 11)).foregroundStyle(Palette.warn).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: fan.manual) { _ in monitor.onResize?() }
        .onChange(of: fan.askInstall) { _ in monitor.onResize?() }
        .onChange(of: fan.linked) { _ in monitor.onResize?() }
        .onChange(of: fan.applying) { _ in monitor.onResize?() }
        .onChange(of: fan.busy) { _ in monitor.onResize?() }
        .onChange(of: fan.message) { _ in monitor.onResize?() }
    }

    /// One card per fan plus the CPU temperature: in one row up to two fans, in three columns beyond that.
    @ViewBuilder private var cards: some View {
        let many = fan.fans.count > 2
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: many ? 3 : fan.fans.count + (monitor.temps[0] == nil ? 0 : 1)), spacing: 8) {
            ForEach(fan.fans.indices, id: \.self) { i in
                let f = fan.fans[i]
                card(fan.fans.count > 1 ? fan.name(i, short: true) : L("Speed now"), f.silent ? "—" : rpmText(f.rpm), f.silent ? L("No signal") : L("rpm"),
                     f.rpm / f.max, Palette.down)
            }
            if let t = monitor.temps[0] { card("CPU", "\(Units.number(t))", Units.symbol, t / 105, Palette.temp(t)) }
        }
        if !fan.model.isEmpty { note(fan.model) }
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 10) {
            if fan.fans.count > 1 {
                HStack {
                    Text(L("Same speed for all fans")).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if Snapshot.active { switchPicture } else {
                        Toggle("", isOn: Binding(get: { fan.linked }, set: { fan.setLinked($0) }))
                            .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(Palette.cpu)
                            .accessibilityLabel(L("Same speed for all fans"))
                    }
                }
            }
            if fan.linked && fan.usesPercent { percentSlider }
            else if fan.linked || fan.fans.count == 1 { slider(nil) }
            else { ForEach(fan.fans.indices.filter { !fan.fans[$0].silent }, id: \.self) { slider($0) } }
            note(L("Goes back to automatic if you quit the app or the chip gets too hot."))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    /// The slider of one fan, or the shared one (nil).
    private func slider(_ i: Int?) -> some View {
        let range = fan.range(i)
        let value = i.map { fan.targets.indices.contains($0) ? fan.targets[$0] : range.lowerBound } ?? fan.targets.max() ?? range.lowerBound
        let title = i.map { fan.name($0) } ?? L("Chosen speed")
        return VStack(alignment: .leading, spacing: i == nil ? 8 : 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(L("%@ rpm", rpmText(value))).font(.system(size: 14, weight: .bold).monospacedDigit())
            }
            // Applied when the slider is released, not on every pixel.
            if Snapshot.active { sliderPicture((value - range.lowerBound) / (range.upperBound - range.lowerBound)) } else {
                Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: { fan.setTarget($0, fan: i) }), in: range) { editing in
                    if !editing { fan.apply() }
                }
                .tint(Palette.cpu)
                .accessibilityLabel(i == nil ? L("Fan speed") : title)
            }
            if fan.fans.count <= 2 {        // with six fans there is no room for the limits
                HStack {
                    Text(L("Min. %@", rpmText(range.lowerBound)))
                    Spacer()
                    Text(L("Max. %@", rpmText(range.upperBound)))
                }
                .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
            }
        }
    }

    /// For fans with very different limits: 0 % is the minimum of each one and 100 % its maximum.
    private var percentSlider: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Chosen speed")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(percentText(fan.level * 100)).font(.system(size: 14, weight: .bold).monospacedDigit())
            }
            if Snapshot.active { sliderPicture(fan.level) } else {
                Slider(value: Binding(get: { min(max(fan.level, 0), 1) }, set: { fan.setLevel($0) }), in: 0...1) { editing in
                    if !editing { fan.apply() }
                }
                .tint(Palette.cpu)
                .accessibilityLabel(L("Fan speed"))
            }
        }
    }

    /// Stand-ins for snapshots (ImageRenderer does not draw Slider or Toggle).
    private func sliderPicture(_ f: Double) -> some View {
        Bar(fraction: f, color: Palette.cpu).frame(height: 20)
            .overlay { GeometryReader { g in Circle().fill(.white).frame(width: 16, height: 16).position(x: 8 + (g.size.width - 16) * f, y: 10) } }
    }
    private var switchPicture: some View {
        Capsule().fill(fan.linked ? Palette.cpu : Palette.track).frame(width: 26, height: 15)
            .overlay(alignment: fan.linked ? .trailing : .leading) { Circle().fill(.white).padding(2) }
    }

    private var installCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            note(fan.outdated ? L("There is a fixed version of the fan component. macOS will ask for your password once more to update it.") : L("Changing the speed requires a small component with administrator rights. macOS will ask for your password once. You can remove it from the gear menu."))
            HStack(spacing: 8) {
                action(L("Not now"), Palette.chip) { fan.askInstall = false }
                action(fan.outdated ? L("Update") : L("Install"), Palette.cpu.opacity(0.85)) { fan.install() }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.system(size: 11)).foregroundStyle(Palette.sub).fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ title: String, _ value: String, _ unit: String, _ fraction: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(Palette.sub).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: fan.fans.count > 1 ? 18 : 22, weight: .bold).monospacedDigit()).fixedSize()
                Text(unit).font(.system(size: 11)).foregroundStyle(Palette.sub).lineLimit(1).minimumScaleFactor(0.6)
            }
            Bar(fraction: fraction, color: color)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.card))
    }

    private func mode(_ title: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? Color.white : Palette.sub)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Palette.cpu.opacity(0.85) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func action(_ title: String, _ bg: Color, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(bg))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
