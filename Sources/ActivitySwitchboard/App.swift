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
            c.environment = self.monitor.grouper.savedState()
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
    private func updateLabel() {
        // Redrawing the menu bar is the most expensive part: skip it when nothing visible changed.
        // Two threads per bar on a Mac with many cores: 24 bars would take half the menu bar.
        let c = monitor.cores
        let bars = c.count > 12 ? stride(from: 0, to: c.count - 1, by: 2).map { (c[$0] + c[$0 + 1]) / 2 } : c
        let now = bars.map { Int(($0 / 12.5).rounded()) }
            + [monitor.cpu, monitor.ramPercent, monitor.temps[0] ?? -1].map { Int($0.rounded()) }
        guard now != drawn else { return }
        drawn = now
        statusItem.button?.image = LabelDrawer.image(cores: bars, cpu: monitor.cpu,
                                                     ram: monitor.ramPercent, temp: monitor.temps[0])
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
        monitor.newVersion = Updates.available
        Updates.check { [weak monitor] in monitor?.newVersion = Updates.available }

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
        scheduleRestart()
    }
}

/// Draws the menu bar label as a template image (macOS tints it to match the background).
enum LabelDrawer {
    private static let small = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let big = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)

    static func image(cores: [Double], cpu: Double, ram: Double, temp: Double?) -> NSImage {
        var stats = [("CPU", "\(Int(cpu.rounded()))%"), ("RAM", "\(Int(ram.rounded()))%")]
        if let temp { stats.append(("TEMP", "\(Int(temp.rounded()))°")) }
        let titleAttr: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor.black.withAlphaComponent(0.7)]
        let valueAttr: [NSAttributedString.Key: Any] = [.font: big, .foregroundColor: NSColor.black]
        let widths = stats.map { max(($0.0 as NSString).size(withAttributes: titleAttr).width,
                                     ($0.1 as NSString).size(withAttributes: valueAttr).width) }
        let barsW = CGFloat(cores.count) * 3.5
        let width = 2 + barsW + widths.reduce(0) { $0 + 7 + ceil($1) } + 2
        let h: CGFloat = 22

        let img = NSImage(size: NSSize(width: width, height: h), flipped: false) { _ in
            NSColor.black.setFill()
            var x: CGFloat = 2
            for c in cores {
                let bh = max(2, CGFloat(c) / 100 * 14)
                NSBezierPath(roundedRect: NSRect(x: x, y: 4, width: 2, height: bh), xRadius: 0.75, yRadius: 0.75).fill()
                x += 3.5
            }
            for (i, s) in stats.enumerated() {
                x += 7
                (s.0 as NSString).draw(at: NSPoint(x: x, y: 11.5), withAttributes: titleAttr)
                (s.1 as NSString).draw(at: NSPoint(x: x, y: -0.5), withAttributes: valueAttr)
                x += ceil(widths[i])
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

/// Borderless panel that accepts keyboard input and first clicks.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (NSApp.delegate as? AppDelegate)?.close() }
}
