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
                HStack(spacing: 8) {
                    ForEach(fan.fans.indices, id: \.self) { i in
                        card(fan.fans.count > 1 ? L("Fan %d", i + 1) : L("Speed now"), rpmText(fan.fans[i].rpm), L("rpm"),
                             fan.fans[i].rpm / fan.fans[i].max, Palette.down)
                    }
                    if let t = monitor.temps[0] { card("CPU", "\(Int(t.rounded()))", "°C", t / 105, Palette.temp(t)) }
                }
                HStack(spacing: 2) {
                    mode(L("Automatic"), !fan.manual) { fan.chooseAuto() }
                    mode(L("Manual"), fan.manual) { fan.chooseManual() }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))
                .disabled(fan.busy)

                if fan.askInstall { installCard }
                else if fan.busy { note(L("Waiting for your password in the macOS window…")) }
                else if fan.manual { slider }
                else { note(L("macOS sets the speed based on temperature.")) }

                if let m = fan.message {
                    Text(m).font(.system(size: 11)).foregroundStyle(Palette.warn).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: fan.manual) { _ in monitor.onResize?() }
        .onChange(of: fan.askInstall) { _ in monitor.onResize?() }
        .onChange(of: fan.busy) { _ in monitor.onResize?() }
        .onChange(of: fan.message) { _ in monitor.onResize?() }
    }

    private var slider: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Chosen speed")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(L("%@ rpm", rpmText(fan.target))).font(.system(size: 14, weight: .bold).monospacedDigit())
            }
            // Applied when the slider is released, not on every pixel.
            if Snapshot.active { sliderPicture } else {
                Slider(value: $fan.target, in: fan.range) { editing in if !editing { fan.apply() } }
                    .tint(Palette.cpu)
                    .accessibilityLabel(L("Fan speed"))
            }
            HStack {
                Text(L("Min. %@", rpmText(fan.range.lowerBound)))
                Spacer()
                Text(L("Max. %@", rpmText(fan.range.upperBound)))
            }
            .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
            note(L("Goes back to automatic if you quit the app or the chip gets too hot."))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    /// Stand-in for the slider in snapshots (ImageRenderer does not draw Slider).
    private var sliderPicture: some View {
        let f = (fan.target - fan.range.lowerBound) / (fan.range.upperBound - fan.range.lowerBound)
        return Bar(fraction: f, color: Palette.cpu).frame(height: 20)
            .overlay { GeometryReader { g in Circle().fill(.white).frame(width: 16, height: 16).position(x: 8 + (g.size.width - 16) * f, y: 10) } }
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
            Text(title).font(.system(size: 11)).foregroundStyle(Palette.sub)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 22, weight: .bold).monospacedDigit())
                Text(unit).font(.system(size: 11)).foregroundStyle(Palette.sub)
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
