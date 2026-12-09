import SwiftUI
import AppKit

func memText(_ bytes: Double) -> String {
    bytes < 1e9 ? "\(Int(bytes / 1_048_576)) MB" : decimal(gb(bytes)) + " GB"
}

/// Apps tab: open, background, unused and startup.
struct ProcessesView: View {
    @ObservedObject var monitor: Monitor
    // State lives in Monitor: the @State macro is not available with only the Command Line Tools.
    private var startup: [StartupItem]? { monitor.startup }
    private var confirm: String? {
        get { monitor.confirm }
        nonmutating set { monitor.confirm = newValue }
    }
    private var message: String? {
        get { monitor.message }
        nonmutating set { monitor.message = newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                segment(L("Open"), 0)
                segment(L("Background"), 1)
                segment(L("Unused (%d)", monitor.inactive.count), 2)
                segment(L("Startup"), 3)
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))

            switch monitor.processTab {
            case 0: groupsList(monitor.groups.filter { !$0.isBackground }.sorted { $0.memory > $1.memory },
                               empty: L("Measuring…"),
                               note: L("Open apps with windows. Closing lets you save first."))
            case 1: groupsList(monitor.groups.filter { $0.isBackground }.sorted { $0.memory > $1.memory },
                               empty: L("Measuring…"),
                               note: L("Programs without windows running behind. System ones are hidden."))
            case 2: groupsList(monitor.inactive,
                               empty: L("No app has been unused for over 30 min while using resources."),
                               note: L("Open apps unused for over 30 min that use a lot of resources."))
            default: startupList
            }
        }
        .onChange(of: monitor.processTab) { _ in confirm = nil; message = nil }
    }

    private func segment(_ title: String, _ i: Int) -> some View {
        Button { monitor.processTab = i } label: {
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 3)
                .foregroundStyle(monitor.processTab == i ? Color(white: 0.96) : Palette.sub)
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(monitor.processTab == i ? Palette.chip : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Regular ScrollView; a plain stack in snapshots (ImageRenderer does not draw ScrollView).
    @ViewBuilder private func scroller<C: View>(_ height: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        if Snapshot.active {
            VStack(spacing: 4) { content() }.frame(height: height, alignment: .top).clipped()
        } else {
            ScrollView { LazyVStack(spacing: 4) { content() } }.frame(height: height)
        }
    }

    // MARK: Apps

    private func groupsList(_ groups: [AppGroup], empty: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Totals for the list below.
            HStack {
                Text(note).font(.system(size: 10.5)).foregroundStyle(Palette.sub)
                Spacer(minLength: 0)
            }
            if !groups.isEmpty {
                HStack(spacing: 6) {
                    total(L("Apps"), "\(groups.count)")
                    total(L("Processes"), "\(groups.reduce(0) { $0 + $1.pids.count })")
                    total(L("CPU"), percentText(groups.reduce(0) { $0 + $1.cpu }))
                    total(L("RAM"), memText(groups.reduce(0) { $0 + $1.memory }))
                }
            }
            scroller(390) {
                    if groups.isEmpty {
                        Text(empty).font(.system(size: 11.5)).foregroundStyle(Palette.sub)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                    }
                    ForEach(groups) { g in groupRow(g) }
            }
            if let message { Text(message).font(.system(size: 11)).foregroundStyle(Palette.warn) }
        }
    }

    private func total(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(Palette.sub)
            Text(value).font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))
    }

    private func groupRow(_ g: AppGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                IconCache.image(g.id).resizable().frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text(subtitle(g)).font(.system(size: 10)).foregroundStyle(Palette.sub).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(memText(g.memory)).font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    Text("\(percentText(g.cpu)) CPU").font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.sub)
                }
                if confirm != g.id {
                    smallButton(L("Close")) { confirm = g.id }
                }
            }
            if confirm == g.id {
                HStack(spacing: 6) {
                    Text(g.app != nil ? L("Close %@? It will ask you to save if needed.", g.name)
                                      : L("Close its processes (%d)?", g.pids.count))
                        .font(.system(size: 10.5)).foregroundStyle(Palette.sub).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    smallButton(L("No")) { confirm = nil }
                    smallButton(L("Close"), tint: Palette.warn) { ProcessGrouper.close(g); confirm = nil }
                    smallButton(L("Force"), tint: Palette.hot) { ProcessGrouper.forceClose(g); confirm = nil }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))
    }

    private func subtitle(_ g: AppGroup) -> String {
        var parts = [g.pids.count == 1 ? L("1 process") : L("%d processes", g.pids.count)]
        if g.isFront {
            parts.append(L("in front"))
        } else if let used = g.lastUsed, g.app != nil {
            let mins = Int(Date().timeIntervalSince(used) / 60)
            parts.append(mins < 1 ? L("behind") : mins < 60 ? L("unused for %d min", mins) : L("unused for %d h %d min", mins / 60, mins % 60))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Startup

    private var startupList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("What opens by itself when your Mac starts. Turning it off deletes nothing, and you can turn it back on."))
                .font(.system(size: 10.5)).foregroundStyle(Palette.sub).fixedSize(horizontal: false, vertical: true)
            scroller(390) {
                    if let items = startup {
                        ForEach(items) { item in startupRow(item) }
                    } else {
                        Text(L("Reading…")).font(.system(size: 11.5)).foregroundStyle(Palette.sub)
                    }
            }
            HStack {
                if let message { Text(message).font(.system(size: 11)).foregroundStyle(Palette.warn) }
                Spacer()
                Button {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                } label: {
                    Text(L("macOS Login Items…")).foregroundStyle(Palette.down).contentShape(Rectangle())
                }
                .buttonStyle(.plain).font(.system(size: 11))
            }
        }
        .onAppear { if startup == nil { reloadStartup() } }
    }

    private func startupRow(_ item: StartupItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(item.disabled ? Palette.track : (item.running ? Palette.ok : Palette.sub))
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text("\(item.disabled ? L("Off") : item.running ? L("Running now") : L("On")) · \(L(item.scope.rawValue))")
                        .font(.system(size: 10)).foregroundStyle(Palette.sub).lineLimit(1)
                }
                Spacer(minLength: 4)
                if confirm != item.id {
                    smallButton(item.disabled ? L("Turn on") : L("Turn off")) { confirm = item.id }
                }
            }
            .help(item.program)
            if confirm == item.id {
                HStack(spacing: 6) {
                    Text(item.disabled ? L("It will open at startup again.") : L("It will stop opening at startup and stops now."))
                        .font(.system(size: 10.5)).foregroundStyle(Palette.sub)
                    Spacer(minLength: 4)
                    smallButton(L("No")) { confirm = nil }
                    smallButton(L("Yes"), tint: Palette.warn) {
                        let ok = Startup.setEnabled(item, item.disabled)
                        message = ok ? nil : L("Could not change %@.", item.name)
                        confirm = nil
                        reloadStartup()
                    }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))
    }

    private func reloadStartup() {
        DispatchQueue.global(qos: .utility).async {
            let items = Startup.load()
            DispatchQueue.main.async { monitor.startup = items }
        }
    }

    private func smallButton(_ title: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                .padding(.horizontal, 9).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.chip))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]
    /// ImageRenderer does not draw NSImage icons, so snapshots use a CGImage.
    static func image(_ path: String) -> Image {
        let i = icon(path)
        guard Snapshot.active else { return Image(nsImage: i) }
        // Redrawn in plain 8-bit sRGB: with the original colour space the whole image comes out dimmed.
        guard let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Image(systemName: "app") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        i.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64))
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage().map { Image(decorative: $0, scale: 1) } ?? Image(systemName: "app")
    }
    static func icon(_ path: String) -> NSImage {
        if let i = cache[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        i.size = NSSize(width: 20, height: 20)
        cache[path] = i
        return i
    }
}
