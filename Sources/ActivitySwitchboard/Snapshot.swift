import SwiftUI
import AppKit

/// Check mode: `ActivitySwitchboard --snapshot <folder>` saves PNGs of the panel and the menu bar label, then quits.
@MainActor
enum Snapshot {
    static var active = false
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        // --fans <n> and --model <name>, with --demo: shows the panel as another Mac would.
        func option(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        let demoFans = option("--fans").flatMap { Int($0) } ?? 1
        let dir = URL(fileURLWithPath: args[i + 1])
        active = true
        let m = Monitor()
        if let model = option("--model") { m.fan.model = model }
        m.panelOpen = true
        RunLoop.main.run(until: Date().addingTimeInterval(2.2))
        m.startup = Startup.load()     // before the sample data: waiting for launchctl lets the timer refresh everything
        // --demo: sample process names, so screenshots do not show anyone's apps.
        if args.contains("--demo") {
            let sample: [(String, Double, Double)] = [("Safari", 12, 1.4e9), ("Xcode", 9, 2.1e9), ("Mail", 4, 310e6),
                                                      ("Music", 3, 280e6), ("Notes", 1, 120e6), ("Finder", 1, 190e6)]
            m.top = sample.enumerated().map { TopProcess(id: Int32($0.offset), name: $0.element.0, cpu: $0.element.1, memory: $0.element.2) }
            let apps: [(String, String, Int, Double, Double, Double)] = [
                ("Safari", "/Applications/Safari.app", 14, 12, 1.4e9, 0), ("Photos", "/System/Applications/Photos.app", 4, 2, 720e6, 25),
                ("Mail", "/System/Applications/Mail.app", 3, 4, 310e6, 6), ("Music", "/System/Applications/Music.app", 3, 3, 280e6, 12),
                ("Maps", "/System/Applications/Maps.app", 2, 1, 240e6, 18), ("Calendar", "/System/Applications/Calendar.app", 1, 0, 150e6, 9),
                ("Notes", "/System/Applications/Notes.app", 1, 1, 120e6, 3), ("Preview", "/System/Applications/Preview.app", 1, 0, 95e6, 21)]
            m.groups = apps.map { a in
                AppGroup(id: a.1, name: a.0, pids: Array(repeating: 0, count: a.2), cpu: a.3, memory: a.4, app: .current,
                         lastUsed: Date().addingTimeInterval(-a.5 * 60), isFront: a.5 == 0)
            }
            m.inactive = []
            m.fan.fans = [FanInfo(rpm: 2140, min: 1199, max: 7199)]
            if demoFans != 1 { m.fan.fans = (0..<demoFans).map { FanInfo(rpm: 2140 + 37 * Double($0), min: 1350, max: 5900 + 400 * Double($0)) } }
        }
        save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
             dir.appendingPathComponent("panel.png"))
        m.newVersion = "1.3.0"
        save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
             dir.appendingPathComponent("update.png"))
        m.newVersion = nil
        m.tab = 1
        for t in [1, 2, 3, 0] {
            m.processTab = t
            save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
                 dir.appendingPathComponent("apps\(t).png"))
        }
        // An open confirmation: the tightest spot for long texts.
        m.confirm = m.groups.filter { !$0.isBackground }.max { $0.memory < $1.memory }?.id
        save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
             dir.appendingPathComponent("confirm.png"))
        m.confirm = nil
        // Fan states for the snapshot only: nothing is sent to the helper.
        func fanShot(_ name: String) {
            save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
                 dir.appendingPathComponent("fan-\(name).png"))
        }
        m.tab = 2
        fanShot("auto")
        m.fan.askInstall = true; fanShot("install"); m.fan.askInstall = false
        m.fan.manual = true
        let linked = m.fan.linked
        m.fan.linked = true
        m.fan.targets = m.fan.fans.map { _ in 4000 }
        if args.contains("--demo") { m.fan.fans = m.fan.fans.enumerated().map { FanInfo(rpm: 4006 - 11 * Double($0.offset), min: $0.element.min, max: $0.element.max) } }
        fanShot("manual")
        if m.fan.fans.count > 1 {
            m.fan.linked = false
            m.fan.targets = m.fan.fans.indices.map { 4000 - 650 * Double($0) }
            m.fan.fans = zip(m.fan.fans, m.fan.targets).map { FanInfo(rpm: $1 + 6, min: $0.min, max: $0.max) }
            fanShot("separate")
        }
        m.fan.linked = linked
        m.fan.manual = false
        let img = LabelDrawer.image(cores: m.cores, cpu: m.cpu, ram: m.ramPercent, temp: m.temps[0])
        if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("menubar.png"))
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
