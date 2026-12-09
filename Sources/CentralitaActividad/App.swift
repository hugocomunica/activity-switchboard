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

/// AppKit puro para la barra de menús: dibujar la etiqueta con NSString es mucho más barato
/// que mantener una escena SwiftUI viva. El panel SwiftUI solo existe mientras está abierto.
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
        statusItem.button?.setAccessibilityLabel("Centralita de Actividad")
        monitor.onUpdate = { [weak self] in self?.updateLabel() }
        monitor.onResize = { [weak self] in DispatchQueue.main.async { self?.resizePanel() } }
        updateLabel()
        monitor.fan.resetOnLaunch()
    }

    func applicationWillTerminate(_ n: Notification) { monitor.fan.restoreOnQuit() }

    private func updateLabel() {
        statusItem.button?.image = LabelDrawer.image(cores: monitor.cores, cpu: monitor.cpu,
                                                     ram: monitor.ramPercent, temp: monitor.temps[0])
    }

    @objc private func toggle() { panel == nil ? open() : close() }

    private var host: NSView?
    private var scrolls = false

    /// Ajusta la altura del panel al contenido de la pestaña, manteniendo el borde de arriba.
    private func resizePanel() {
        guard let panel, let host, !scrolls, let screen = panel.screen?.visibleFrame else { return }
        var h = host.fittingSize.height
        h = min(h, screen.height - 16)
        var f = panel.frame
        let top = f.maxY
        f.size.height = h
        f.origin.y = max(screen.minY + 8, top - h)
        panel.setFrame(f, display: true)
    }

    private func open() {
        guard let button = statusItem.button, let win = button.window else { return }
        let screen = win.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        var size = NSHostingView(rootView: PanelView(monitor: monitor)).fittingSize
        let host: NSView
        scrolls = size.height > screen.height - 16
        if scrolls {
            // Pantalla pequeña: el panel se desplaza en vez de cortarse.
            size.height = screen.height - 16
            host = NSHostingView(rootView: ScrollView { PanelView(monitor: monitor) })
        } else {
            host = NSHostingView(rootView: PanelView(monitor: monitor))
        }

        // Fondo oscuro sólido: sin desenfoque en tiempo real, más barato para la GPU.
        // El contenedor nace ya con el tamaño final; si naciera a 0, el autoresizing
        // agrandaría el panel SwiftUI al doble y quedaría desplazado y cortado.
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
        p.setFrameOrigin(NSPoint(x: x, y: max(screen.minY + 8, b.minY - size.height - 6)))
        p.orderFrontRegardless()
        p.makeKey()
        panel = p
        self.host = host
        button.highlight(true)
        monitor.panelOpen = true

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                // La ventana de contraseña de macOS es de otro proceso: no cerrar el panel al pulsar en ella.
                guard let self, !self.monitor.fan.busy else { return }
                self.close()
            }
        }
    }

    func close() {
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
        host = nil
        statusItem.button?.highlight(false)
        monitor.panelOpen = false
    }
}

/// Dibuja la etiqueta de la barra como imagen plantilla (macOS la tiñe según el fondo).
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

/// Panel sin bordes que acepta teclado y clics a la primera.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { (NSApp.delegate as? AppDelegate)?.close() }
}
