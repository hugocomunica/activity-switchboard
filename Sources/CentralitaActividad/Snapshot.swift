import SwiftUI
import AppKit

/// Modo de comprobación: `CentralitaActividad --snapshot <carpeta>` guarda PNG del panel y la barra y sale.
@MainActor
enum Snapshot {
    static var active = false
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        active = true
        let m = Monitor()
        m.panelOpen = true
        RunLoop.main.run(until: Date().addingTimeInterval(2.2))
        // --demo: nombres de ejemplo, para no publicar las apps de nadie en las capturas.
        if args.contains("--demo") {
            let sample: [(String, Double, Double)] = [("Safari", 12, 1.4e9), ("Xcode", 9, 2.1e9), ("Mail", 4, 310e6),
                                                      ("Music", 3, 280e6), ("Notes", 1, 120e6), ("Finder", 1, 190e6)]
            m.top = sample.enumerated().map { TopProcess(id: Int32($0.offset), name: $0.element.0, cpu: $0.element.1, memory: $0.element.2) }
        }
        save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
             dir.appendingPathComponent("panel.png"))
        m.tab = 1
        m.startup = Startup.load()
        for t in [1, 2, 3, 0] {
            m.processTab = t
            save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
                 dir.appendingPathComponent("procesos\(t).png"))
        }
        // Una confirmación abierta: es donde los textos largos van más justos.
        m.confirm = m.groups.filter { !$0.isBackground }.max { $0.memory < $1.memory }?.id
        save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
             dir.appendingPathComponent("confirmar.png"))
        m.confirm = nil
        // Estados del ventilador solo para la captura: no se envía nada al componente.
        func fanShot(_ name: String) {
            save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
                 dir.appendingPathComponent("ventilador-\(name).png"))
        }
        m.tab = 2
        fanShot("auto")
        m.fan.askInstall = true; fanShot("instalar"); m.fan.askInstall = false
        m.fan.manual = true; m.fan.target = 4000; fanShot("manual"); m.fan.manual = false
        let img = LabelDrawer.image(cores: m.cores, cpu: m.cpu, ram: m.ramPercent, temp: m.temps[0])
        if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("barra.png"))
        }
        print("temps", m.temps, "top", m.top.map { "\($0.name) \(Int($0.cpu))%" })
        exit(0)
    }
    private static func save<V: View>(_ v: V, _ url: URL) {
        let r = ImageRenderer(content: v); r.scale = 2
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
