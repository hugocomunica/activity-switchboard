import SwiftUI
import AppKit

@MainActor
final class Monitor: ObservableObject {
    @Published var cores: [Double] = []
    @Published var cpu: Double = 0
    @Published var cpuUser: Double = 0
    @Published var cpuSystem: Double = 0
    @Published var memory = MemoryInfo(used: 0, total: 1)
    @Published var disk = DiskInfo(free: 0, total: 1)
    @Published var temps: [Double?] = [nil, nil, nil, nil]
    @Published var top: [TopProcess] = []
    @Published var netDown: [Double] = Array(repeating: 0, count: 40)
    @Published var netUp: [Double] = Array(repeating: 0, count: 40)
    var netInterface: String { net.interfaceName }
    private let net = NetworkSampler()
    var onUpdate: (() -> Void)?
    var onResize: (() -> Void)?
    @Published var tab = 0              // 0 Monitor, 1 Apps, 2 Ventilador
    @Published var processTab = 0       // 0 Abiertas, 1 Segundo plano, 2 Sin usar, 3 Arranque
    @Published var groups: [AppGroup] = []
    @Published var startup: [StartupItem]? = nil
    @Published var confirm: String? = nil       // elemento que está pidiendo confirmación
    @Published var message: String? = nil
    @Published var inactive: [AppGroup] = []
    private let grouper = ProcessGrouper()
    let fan = FanController()

    let efficiencyCores: Int
    let chip = sysctlString("machdep.cpu.brand_string")
    private let cpuSampler = CPUSampler()
    private let procSampler = ProcessSampler()
    private let sensors = Temperatures()
    private var timer: Timer?
    private var tick = 0
    var panelOpen = false {
        didSet {
            guard panelOpen != oldValue else { return }
            if panelOpen { procSampler.reset(); _ = procSampler.sample(); refresh(full: true) }
        }
    }

    init() {
        // En Apple Silicon los núcleos de eficiencia (perflevel1) van primero.
        let levels = sysctlInt("hw.nperflevels")
        efficiencyCores = levels > 1 ? sysctlInt("hw.perflevel1.logicalcpu") : 0
        _ = cpuSampler.sample()
        _ = net.sample()
        refresh(full: true)
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(full: false) }
        }
        t.tolerance = 0.5 // deja que macOS agrupe despertares y ahorre energía
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func refresh(full: Bool) {
        tick += 1
        let c = cpuSampler.sample()
        if !c.isEmpty { cores = c; cpu = c.reduce(0, +) / Double(c.count); cpuUser = cpuSampler.user; cpuSystem = cpuSampler.system }
        memory = memoryInfo()
        if full || panelOpen || tick % 2 == 0 { temps = sensors.read() }
        if full || tick % 15 == 0 { disk = diskInfo() }
        let n = net.sample()
        netDown = Array(netDown.dropFirst()) + [n.down]
        netUp = Array(netUp.dropFirst()) + [n.up]
        if panelOpen {
            top = procSampler.sample(limit: 6)
            groups = grouper.groups(from: procSampler.lastRecords)
            inactive = ProcessGrouper.inactive(groups)
        }
        fan.tick(panelOpen: panelOpen)
        onUpdate?()
    }

    var ramPercent: Double { memory.used / memory.total * 100 }

    var uptime: String {
        var tv = timeval(); var size = MemoryLayout<timeval>.size
        sysctlbyname("kern.boottime", &tv, &size, nil, 0)
        let secs = Int(Date().timeIntervalSince1970) - tv.tv_sec
        let d = secs / 86400, h = secs % 86400 / 3600, m = secs % 3600 / 60
        return d > 0 ? L("%d d %d h", d, h) : "\(h) h \(m) min"
    }
}
