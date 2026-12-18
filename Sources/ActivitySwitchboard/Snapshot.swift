import SwiftUI
import AppKit

/// Check mode: `ActivitySwitchboard --snapshot <folder>` saves PNGs of the panel and the menu bar label, then quits.
@MainActor
enum Snapshot {
    static var active = false
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        // --intel: sample data of a Mac Pro (with --fans 6) or of a MacBook Air.
        // --fans <n> and --model <name>, with --demo: shows the panel as another Mac would.
        func option(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        let demoFans = option("--fans").flatMap { Int($0) } ?? 1
        let dir = URL(fileURLWithPath: args[i + 1])
        active = true
        // Pictures must not change the user's own settings: put them back as they were on exit.
        let domain = Bundle.main.bundleIdentifier ?? "app.activityswitchboard"
        let saved = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        atexit_b { UserDefaults.standard.setPersistentDomain(saved, forName: domain); UserDefaults.standard.synchronize() }
        // Draw at a larger size for print or video: SNAPSHOT_SCALE=4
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
            if demoFans == 6 {      // the fans of a Mac Pro from 2010
                let k: [(String, Double, Double, Double)] = [("PCI", 925, 800, 4500), ("PS", 600, 600, 2800), ("EXHAUST", 600, 600, 2800),
                                                             ("INTAKE", 600, 600, 2800), ("BOOSTA", 1114, 800, 5200), ("BOOSTB", 1114, 800, 5200)]
                m.fan.fans = k.map { FanInfo(rpm: $0.1, min: $0.2, max: $0.3, name: $0.0) }
            } else if demoFans != 1 { m.fan.fans = (0..<demoFans).map { FanInfo(rpm: 2140 + 37 * Double($0), min: 1350, max: 5900 + 400 * Double($0)) } }
        }
        if args.contains("--demo"), !args.contains("--intel"), demoFans == 1 {
            let g = 1_073_741_824.0
            m.cores = [46, 39, 31, 24, 52, 28, 12, 6]
            m.cpu = 30; m.cpuUser = 21; m.cpuSystem = 9
            m.memory = MemoryInfo(used: 9.8 * g, total: 16 * g, compressed: 1.9 * g, swap: 0.4 * g)
            m.disk = DiskInfo(free: 214e9, total: 494e9)
            m.temps = [48, 45, 35, 29]
            m.battery = BatteryInfo(charge: 78, health: 91, capacity: (4644, 5103), cycles: 214, designCycles: 1000,
                                    minutes: 372, temperature: 29, watts: -7.4)
            m.gpus = [GPUInfo(name: "Apple M2", usage: 27, memoryUsed: 734e6, memoryTotal: nil, temperature: 45, clock: nil)]
            m.netDown = (0..<40).map { 2.1e6 + 1.6e6 * sin(Double($0) / 3) }
            m.netUp = (0..<40).map { 3.2e5 + 2.4e5 * cos(Double($0) / 4) }
        }
        if args.contains("--demo"), args.contains("--intel") {
            let pro = demoFans == 6, g = 1_073_741_824.0
            m.efficiencyCores = 0
            m.battery = pro ? nil : BatteryInfo(charge: 64, health: 76, capacity: (5434, 7150), cycles: 687, designCycles: 1000, charging: true,
                                                plugged: true, minutes: 71, temperature: 31, watts: 28.6, adapter: 45)
            m.diskName = L("Disk")
            m.chip = pro ? "Intel Xeon X5680" : "Intel Core i5-5250U"
            m.gpus = [pro ? GPUInfo(name: "AMD Radeon RX 580", usage: 46, memoryUsed: 2.9e9, memoryTotal: 8 * g, temperature: 58, clock: 1340)
                          : GPUInfo(name: "Intel HD Graphics 6000", usage: 22, memoryUsed: 412e6, memoryTotal: nil, temperature: 51, clock: nil)]
            m.cores = pro ? (0..<24).map { Double(10 + $0 * 37 % 55) } : [48, 19, 41, 16]
            m.cpu = m.cores.reduce(0, +) / Double(m.cores.count); m.cpuSystem = m.cpu * 0.3; m.cpuUser = m.cpu - m.cpuSystem
            m.memory = pro ? MemoryInfo(used: 21.4 * g, total: 64 * g, compressed: 2.6 * g) : MemoryInfo(used: 5.2 * g, total: 8 * g, compressed: 0.7 * g, swap: 0.3 * g)
            m.disk = pro ? DiskInfo(free: 612e9, total: 1e12) : DiskInfo(free: 98e9, total: 251e9)
            m.temps = pro ? [52, 58, 34, nil] : [56, 51, 36, 30]
            m.netDown = (0..<40).map { 2.1e6 + 1.6e6 * sin(Double($0) / 3) }
            m.netUp = (0..<40).map { 3.2e5 + 2.4e5 * cos(Double($0) / 4) }
            if !pro { m.fan.fans = [FanInfo(rpm: 2140, min: 1200, max: 6500, name: "Exhaust")] }
        }
        save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
             dir.appendingPathComponent("panel.png"))
        if args.contains("--demo") { m.history.fillDemo() }
        for (i, name) in ["cpu", "memory"].enumerated() {
            m.chart = i
            save(PanelView(monitor: m).background(Color(red: 0.13, green: 0.13, blue: 0.16)).environment(\.colorScheme, .dark),
                 dir.appendingPathComponent("chart-\(name).png"))
        }
        m.chart = nil
        m.newVersion = "1.6.0"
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
        m.tab = 3
        fanShot("privacy")
        m.tab = 4
        fanShot("settings")
        // The label on a dark and on a light menu bar, normal, high and very high.
        for dark in [true, false] {
            for (n, v) in [(30.0, 61.0, 48.0), (72, 61, 79), (94, 88, 93)].enumerated() {
                let l = [Gauge.cpu.level(v.0, previous: 0), Gauge.memory.level(v.1, previous: 0), Gauge.temp.level(v.2, previous: 0)]
                let i = LabelDrawer.image(cores: m.cores.map { min(100, $0 * v.0 / 30) }, cpu: v.0, ram: v.1, temp: v.2, levels: l, dark: dark)
                let v = Image(nsImage: i).renderingMode(i.isTemplate ? .template : .original).foregroundColor(dark ? .white : .black)
                save(v.padding(.horizontal, 10).padding(.vertical, 3).background(dark ? Color(white: 0.13) : Color(white: 0.93)),
                     dir.appendingPathComponent("label-\(dark ? "dark" : "light")-\(n).png"))
            }
        }
        if m.battery != nil { m.tab = 5; fanShot("battery") }
        // Other orders and units, then back to what the user had.
        let order = BarItem.order, f = Units.fahrenheit
        for (n, o) in [[BarItem.cpu, .temp, .ram, .cores], [.temp, .cpu, .ram, .cores], [.cores, .cpu, .ram, .temp]].enumerated() {
            BarItem.order = o; Units.fahrenheit = n == 1
            let i = LabelDrawer.image(cores: m.cores, cpu: 72, ram: 61, temp: 79, levels: [1, 0, 1], dark: true)
            save(Image(nsImage: i).padding(.horizontal, 10).padding(.vertical, 3).background(Color(white: 0.13)),
                 dir.appendingPathComponent("label-order-\(n).png"))
        }
        BarItem.order = order; Units.fahrenheit = f
        m.tab = 2
        fanShot("auto")
        m.fan.askInstall = true; fanShot("install"); m.fan.askInstall = false
        m.fan.manual = true
        let linked = m.fan.linked
        m.fan.linked = true
        m.fan.targets = m.fan.fans.map { _ in 4000 }
        if m.fan.usesPercent { m.fan.setLevel(0.4) }
        if args.contains("--demo") { m.fan.fans = m.fan.fans.enumerated().map { FanInfo(rpm: m.fan.targets[$0.offset] + 6 - 11 * Double($0.offset), min: $0.element.min, max: $0.element.max, name: $0.element.name) } }
        fanShot("manual")
        if m.fan.fans.count > 1 {
            m.fan.linked = false
            m.fan.targets = m.fan.fans.indices.map { m.fan.usesPercent ? m.fan.targets[$0] + 90 * Double($0) : 4000 - 650 * Double($0) }
            m.fan.fans = zip(m.fan.fans, m.fan.targets).map { FanInfo(rpm: $1 + 6, min: $0.min, max: $0.max, name: $0.name) }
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
        guard #available(macOS 13, *) else {
            let h = NSHostingView(rootView: v)
            h.frame = NSRect(origin: .zero, size: h.fittingSize)
            let w = NSWindow(contentRect: h.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.contentView = h
            h.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { return }
            h.cacheDisplay(in: h.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            return
        }
        let r = ImageRenderer(content: v); r.scale = Double(ProcessInfo.processInfo.environment["SNAPSHOT_SCALE"] ?? "") ?? 2
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
