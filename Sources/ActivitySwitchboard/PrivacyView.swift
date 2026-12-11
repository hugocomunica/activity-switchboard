import SwiftUI

/// What the app does with your data, opened from the gear menu.
struct PrivacyView: View {
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield").font(.system(size: 24)).foregroundStyle(Palette.ok)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Your privacy comes first")).font(.system(size: 15, weight: .bold))
                    Text(L("We do not collect a single kilobyte about you.")).font(.system(size: 11.5)).foregroundStyle(Palette.sub)
                }
            }
            .padding(.vertical, 4)
            row("chart.bar.xaxis", L("No analytics, ads or account"), L("We have no interest in knowing who you are or what you do with your Mac."))
            row("desktopcomputer", L("Everything stays on your Mac"), L("Apps, processes and temperatures are read only to show them to you."))
            row("network", L("Only one connection"), L("At most once a day it asks GitHub for the latest version. GitHub sees your IP address, as with any web page. You can turn it off from the gear."))
            row("chevron.left.forwardslash.chevron.right", L("Open source"), L("Anyone can check it on GitHub."))
            Button(action: done) {
                Text(L("Got it")).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.cpu.opacity(0.85))).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Palette.down).frame(width: 22).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(text).font(.system(size: 11.5)).foregroundStyle(Palette.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }
}
