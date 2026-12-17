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
    @Published var battery: BatteryInfo? = nil
    @Published var gpus: [GPUInfo] = []
    @Published var top: [TopProcess] = []
    @Published var netDown: [Double] = Array(repeating: 0, count: 40)
    @Published var netUp: [Double] = Array(repeating: 0, count: 40)
    var netInterface: String { net.interfaceName }
    private let net = NetworkSampler()
    var onUpdate: (() -> Void)?
    var onResize: (() -> Void)?
    @Published var tab = 0              // 0 Monitor, 1 Apps, 2 Fan, 3 Privacy, 4 Settings (from the gear menu), 5 Battery
    @Published var newVersion: String? = nil     // on GitHub, if newer than this one
    @Published var processTab = 0       // 0 Open, 1 Background, 2 Unused, 3 Startup
    @Published var groups: [AppGroup] = []
    @Published var startup: [StartupItem]? = nil
    @Published var confirm: String? = nil       // item currently asking for confirmation
    @Published var message: String? = nil
    @Published var inactive: [AppGroup] = []
    let grouper = ProcessGrouper()
    let fan = FanController()
    let history = History()
    @Published var chart: Int? = nil    // the last hour under the rings: 0 CPU, 1 memory
    /// How many rows "Top processes" shows, chosen in Settings.
    var topCount: Int {
        get { min(15, max(1, UserDefaults.standard.object(forKey: "topCount") as? Int ?? 6)) }
        set { UserDefaults.standard.set(min(15, max(1, newValue)), forKey: "topCount"); objectWillChange.send() }
    }

    var efficiencyCores: Int
    var diskName = isAppleSilicon ? "SSD" : L("Disk")
    /// "Apple M2" or "Intel Xeon X5650".
    var chip = sysctlString("machdep.cpu.brand_string").components(separatedBy: "@")[0]
        .replacingOccurrences(of: "(R)", with: "").replacingOccurrences(of: "(TM)", with: "")
        .components(separatedBy: " ").filter { !$0.isEmpty && $0 != "CPU" }.joined(separator: " ")
    private let cpuSampler = CPUSampler()
    private let procSampler = ProcessSampler()
    private let sensors = Temperatures()
    private var timer: Timer?
    private var tick = 0
    var panelOpen = false {
        didSet {
            guard panelOpen != oldValue else { return }
            schedule()
            if panelOpen { procSampler.reset(); _ = procSampler.sample(); refresh(full: true) }
        }
    }

    /// Redraws the panel and the menu bar label.
    func settingsChanged() { objectWillChange.send(); settingsStamp += 1; onUpdate?() }
    var settingsStamp = 0

    func checkVersion() {
        newVersion = Updates.available
        Updates.check { [weak self] in self?.newVersion = Updates.available }
    }

    init() {
        // On Apple silicon the efficiency cores (perflevel1) come first.
        let levels = sysctlInt("hw.nperflevels")
        efficiencyCores = levels > 1 ? sysctlInt("hw.perflevel1.logicalcpu") : 0
        _ = cpuSampler.sample()
        _ = net.sample()
        refresh(full: true)
        schedule()
    }

    func reschedule() { schedule() }

    /// Every 2 s with the panel open (1, 2 or 5 s in Settings), every 5 s when only the menu bar label needs the data.
    private func schedule() {
        timer?.invalidate()
        let t = Timer(timeInterval: panelOpen ? Refresh.open : Refresh.closed, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(full: false) }
        }
        t.tolerance = panelOpen ? Refresh.open / 4 : 1 // lets macOS coalesce wake-ups and save energy
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func refresh(full: Bool) {
        tick += 1
        let c = cpuSampler.sample()
        if !c.isEmpty { cores = c; cpu = c.reduce(0, +) / Double(c.count); cpuUser = cpuSampler.user; cpuSystem = cpuSampler.system }
        memory = memoryInfo()
        if !Snapshot.active, !c.isEmpty { history.add(cpu: cpu, memory: ramPercent) }
        if full || panelOpen || tick % 2 == 0 { temps = sensors.read() }
        if full || panelOpen {
            gpus = readGPUs()
            battery = readBattery()
            // Cards that do not report their temperature have it in the SMC (the first one is the fastest).
            if !gpus.isEmpty, gpus[0].temperature == nil { gpus[0].temperature = temps[1] }
        }
        if full || tick % 15 == 0 { disk = diskInfo() }
        let n = net.sample()
        netDown = Array(netDown.dropFirst()) + [n.down]
        netUp = Array(netUp.dropFirst()) + [n.up]
        if panelOpen {
            top = procSampler.sample(limit: topCount)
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
