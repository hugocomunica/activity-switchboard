import SwiftUI
import AppKit

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        MainActor.assumeIsolated {
            Snapshot.runIfRequested()
            let delegate = AppDelegate()
            app.delegate = delegate
            withExtendedLifetime(delegate) { app.run() }
        }
    }
}

/// Plain AppKit for the menu bar: drawing the label with NSString is much cheaper
/// than keeping a SwiftUI scene alive. The SwiftUI panel only exists while it is open.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let monitor = Monitor()
    private var panel: NSPanel?
    private var clickMonitor: Any?

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggle)
        statusItem.button?.setAccessibilityLabel(L("Activity Switchboard"))
        monitor.onUpdate = { [weak self] in self?.updateLabel() }
        monitor.onResize = { [weak self] in DispatchQueue.main.async { self?.resizePanel() } }
        updateLabel()
        // A label with colours is not tinted by macOS: redraw it when the menu bar changes between light and dark.
        appearance = statusItem.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateLabel() }
        }
        monitor.fan.resetOnLaunch()
    }

    /// Opening the app again shows the panel: macOS hides the icon when the menu bar is full.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if panel == nil { open() }
        return false
    }

    func applicationWillTerminate(_ n: Notification) { monitor.fan.restoreOnQuit() }

    /// SwiftUI keeps about 12 MB after the panel closes and there is no way to unload it,
    /// so a minute later the app opens a fresh copy of itself and quits once that copy is running.
    /// (execv would be simpler, but macOS does not show the menu bar item of the new image.)
    private var restart: DispatchWorkItem?
    private func scheduleRestart(after seconds: Double = 60) {
        restart?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.panel == nil else { return }
            guard self.monitor.fan.idle else { return self.scheduleRestart() }
            let c = NSWorkspace.OpenConfiguration()
            c.createsNewApplicationInstance = true
            c.activates = false
            c.addsToRecentItems = false
            c.environment = self.monitor.grouper.savedState().merging(self.monitor.history.saved()) { a, _ in a }
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { [weak self] new, _ in
                // Leave the new icon time to appear, so the menu bar is never empty.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    guard let self, let new, !new.isTerminated else { return }
                    // The panel was opened meanwhile: keep this copy, it tries again after closing.
                    if self.panel != nil || !self.monitor.fan.idle { new.forceTerminate() } else { exit(0) }
                }
            }
        }
        restart = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    private var drawn: [Int] = []
    private var levels = [0, 0, 0]       // colour of CPU, RAM and TEMP
    private var appearance: NSKeyValueObservation?
    private func updateLabel() {
        // Redrawing the menu bar is the most expensive part: skip it when nothing visible changed.
        // Two threads per bar on a Mac with many cores: 24 bars would take half the menu bar.
        let c = monitor.cores
        let bars = c.count > 12 ? stride(from: 0, to: c.count - 1, by: 2).map { (c[$0] + c[$0 + 1]) / 2 } : c
        let values = [monitor.cpu, monitor.ramPercent, monitor.temps[0]]
        levels = zip(Gauge.allCases, zip(values, levels)).map { $0.level($1.0, previous: $1.1) }
        let dark = statusItem.button?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .aqua
        let now = bars.map { Int(($0 / 12.5).rounded()) }
            + [monitor.cpu, monitor.ramPercent, monitor.temps[0] ?? -1].map { Int($0.rounded()) } + levels + [dark ? 1 : 0, monitor.settingsStamp]
        guard now != drawn else { return }
        drawn = now
        statusItem.button?.image = LabelDrawer.image(cores: bars, cpu: monitor.cpu,
                                                     ram: monitor.ramPercent, temp: monitor.temps[0], levels: levels, dark: dark)
    }

    @objc private func toggle() { panel == nil ? open() : close() }

    private var host: NSView?
    private var scrolls = false

    /// Fits the panel height to the current tab, keeping the top edge in place.
    private func resizePanel() {
        guard let panel, let host, !scrolls, let screen = panel.screen?.visibleFrame else { return }
        let h = host.fittingSize.height
        if h > screen.height - 16 { close(); open(); return }      // it no longer fits: open it with scrolling
        var f = panel.frame
        let top = f.maxY
        f.size.height = h
        f.origin.y = max(screen.minY + 8, top - h)
        panel.setFrame(f, display: true)
    }

    private func open() {
        guard let button = statusItem.button, let win = button.window else { return }
        restart?.cancel()
        let screen = win.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        var size = NSHostingView(rootView: PanelView(monitor: monitor)).fittingSize
        let host: NSView
        scrolls = size.height > screen.height - 16
        if scrolls {
            // Small screen: the panel scrolls instead of being cut off.
            size.height = screen.height - 16
            host = NSHostingView(rootView: ScrollView { PanelView(monitor: monitor) })
        } else {
            host = NSHostingView(rootView: PanelView(monitor: monitor))
        }

        // Solid dark background: no live blur, cheaper for the GPU.
        // The container is created at its final size; starting at 0, autoresizing
        // would double the SwiftUI panel and leave it shifted and clipped.
        let effect = NSView(frame: NSRect(origin: .zero, size: size))
        effect.wantsLayer = true
        effect.layer?.backgroundColor = NSColor(red: 0.13, green: 0.13, blue: 0.157, alpha: 1).cgColor
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1
        effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)

        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .transient]
        p.contentView = effect

        let b = win.convertToScreen(button.convert(button.bounds, to: nil))
        var x = b.midX - size.width / 2
        x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
        p.setFrameOrigin(NSPoint(x: x, y: max(screen.minY + 8, min(b.minY, screen.maxY) - size.height - 6)))
        p.orderFrontRegardless()
        p.makeKey()
        panel = p
        self.host = host
        button.highlight(true)
        monitor.panelOpen = true
        monitor.checkVersion()

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                // The macOS password dialog belongs to another process: clicking it must not close the panel.
                guard let self, !self.monitor.fan.busy else { return }
                self.close()
            }
        }
    }

    func close() {
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        guard panel != nil else { return }
        panel?.orderOut(nil)
        panel = nil
        host = nil
        statusItem.button?.highlight(false)
        monitor.panelOpen = false
        monitor.chart = nil
        scheduleRestart()
    }
}

/// Draws the menu bar label as a template image (macOS tints it to match the background), or in colour if a figure is high.
enum LabelDrawer {
    private static let small = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let big = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)

    /// Yellow and red. On a light menu bar they are darker, to be readable.
    private static func color(_ level: Int, dark: Bool) -> NSColor {
        level == 2 ? (dark ? NSColor(red: 1, green: 0.35, blue: 0.31, alpha: 1) : NSColor(red: 0.80, green: 0.05, blue: 0.03, alpha: 1))
                   : (dark ? NSColor(red: 1, green: 0.84, blue: 0.04, alpha: 1) : NSColor(red: 0.62, green: 0.40, blue: 0, alpha: 1))
    }

    static func image(cores: [Double], cpu: Double, ram: Double, temp: Double?, levels: [Int] = [0, 0, 0], dark: Bool = true) -> NSImage {
        let plain = levels.allSatisfy { $0 == 0 }, base: NSColor = plain || !dark ? .black : .white
        // Figures in the order chosen in Settings, with the colour level of each one.
        let items = BarItem.visible
        var stats: [(String, String, Int)] = []
        for item in items {
            switch item {
            case .cpu: stats.append(("CPU", "\(Int(cpu.rounded()))%", levels[0]))
            case .ram: stats.append(("RAM", "\(Int(ram.rounded()))%", levels[1]))
            case .temp: if let temp { stats.append(("TEMP", "\(Units.number(temp))°", levels[2])) }
            case .cores: break
            }
        }
        let showCores = items.contains(.cores)
        let before = items.firstIndex(of: .cores).map { i in items[..<i].filter { $0 != .temp || temp != nil }.count } ?? 0
        let titleAttr: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: base.withAlphaComponent(0.7)]
        let valueAttr: [NSAttributedString.Key: Any] = [.font: big, .foregroundColor: base]
        let widths = stats.map { max(($0.0 as NSString).size(withAttributes: titleAttr).width,
                                     ($0.1 as NSString).size(withAttributes: valueAttr).width) }
        let barsW = showCores ? CGFloat(cores.count) * 3.5 - 1.5 : 0
        let parts = stats.count + (showCores ? 1 : 0)
        let width = 2 + barsW + widths.reduce(0) { $0 + ceil($1) } + 7 * CGFloat(max(0, parts - 1)) + 2
        let h: CGFloat = 22

        let img = NSImage(size: NSSize(width: width, height: h), flipped: false) { _ in
            base.setFill()
            var x: CGFloat = 2
            func drawCores() {
                if x > 2 { x += 7 }
                for c in cores {
                    let bh = max(2, CGFloat(c) / 100 * 14)
                    NSBezierPath(roundedRect: NSRect(x: x, y: 4, width: 2, height: bh), xRadius: 0.75, yRadius: 0.75).fill()
                    x += 3.5
                }
                x -= 1.5
            }
            for (i, s) in stats.enumerated() {
                if showCores, i == before { drawCores() }
                if x > 2 { x += 7 }
                var t = titleAttr, v = valueAttr
                if s.2 > 0 { t[.foregroundColor] = color(s.2, dark: dark); v[.foregroundColor] = t[.foregroundColor] }
                (s.0 as NSString).draw(at: NSPoint(x: x, y: 11.5), withAttributes: t)
                (s.1 as NSString).draw(at: NSPoint(x: x, y: -0.5), withAttributes: v)
                x += ceil(widths[i])
            }
            if showCores, before >= stats.count { drawCores() }
            return true
        }
        img.isTemplate = plain
        return img
    }
}

/// Borderless panel that accepts keyboard input and first clicks.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (NSApp.delegate as? AppDelegate)?.close() }
}
