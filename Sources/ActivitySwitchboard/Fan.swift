import Foundation
import AppKit
import IOKit

struct FanInfo {
    let rpm: Double; let min: Double; let max: Double
    var name: String? = nil
    /// Intel fans never stop, so 0 rpm means that it is unplugged (or broken). Apple silicon does stop them.
    var silent: Bool { name != nil && rpm < 1 }
}

/// "MacBook Pro (14-inch, 2023)", or "Mac Pro (5,1)" on Intel Macs, which do not know their full name.
let macModel: String = {
    let e = IORegistryEntryFromPath(0, "IODeviceTree:/product")
    if e != 0 {
        defer { IOObjectRelease(e) }
        if let d = IORegistryEntryCreateCFProperty(e, "product-name" as CFString, nil, 0)?.takeRetainedValue() as? Data {
            return String(decoding: d.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
    let id = sysctlString("hw.model")
    let name = id.prefix { !$0.isNumber }
    let names = ["MacBookAir": "MacBook Air", "MacBookPro": "MacBook Pro", "MacPro": "Mac Pro", "Macmini": "Mac mini", "iMacPro": "iMac Pro"]
    return "\(names[String(name)] ?? String(name)) (\(id.dropFirst(name.count)))"
}()

/// Reads the fan (no permission needed) and talks to the privileged helper to change it.
@MainActor
final class FanController: ObservableObject {
    @Published var fans: [FanInfo] = []
    @Published var manual = false
    @Published var busy = false
    @Published var outdated = false         // a helper is installed, but from an older version
    @Published var askInstall = false
    @Published var message: String? = nil
    @Published var targets: [Double] = []   // rpm chosen on the sliders, one per fan
    @Published var applying = false         // M3 and M4 take a few seconds to hand over the fans
    @Published var linked = UserDefaults.standard.object(forKey: "fansLinked") as? Bool ?? true {
        didSet { if !Snapshot.active { UserDefaults.standard.set(linked, forKey: "fansLinked") } }
    }
    var model = macModel

    private let smc = SMC()
    private var activity: NSObjectProtocol?
    private var ticks = 0
    private var sending = false
    private var wantsManual = false         // avoids going back to manual if Automatic is pressed meanwhile

    private nonisolated static let label = "app.activityswitchboard.fan"
    private nonisolated static let socketPath = "/var/run/\(label).sock"
    private nonisolated static let version = 4
    private nonisolated static let queue = DispatchQueue(label: "fan", qos: .utility)
    static var installed: Bool { FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/\(label).plist") }

    /// Limits of one fan, or of all of them together when they share a slider.
    func range(_ i: Int?) -> ClosedRange<Double> {
        let f = i.map { fans.indices.contains($0) ? [fans[$0]] : [] } ?? fans
        guard let lo = f.map(\.min).min(), let hi = f.map(\.max).max(), hi > lo else { return 0...1 }
        return lo...hi
    }

    /// The fans are so different (a Mac Pro) that sharing one speed makes no sense: they share a percentage.
    var usesPercent: Bool {
        guard let lo = fans.map(\.max).min(), let hi = fans.map(\.max).max() else { return false }
        return hi > lo * 1.3
    }

    /// The shared position, from 0 to 1 between each fan's own limits.
    var level: Double {
        zip(targets, fans).map { ($0 - $1.min) / ($1.max - $1.min) }.max() ?? 0
    }
    func setLevel(_ v: Double) { targets = fans.map { $0.min + ($0.max - $0.min) * min(max(v, 0), 1) } }

    private func share() {
        if usesPercent { setLevel(level) } else if let t = targets.max() { setTarget(t, fan: nil) }
    }

    /// Intel Macs name their fans. Apple silicon does not: on laptops fan 0 is on the left and fan 1 on the right.
    func name(_ i: Int, short: Bool = false) -> String {
        if fans.count == 1 { return L("Fan") }
        let given = fans.indices.contains(i) ? fans[i].name?.uppercased() ?? "" : ""
        switch given {
        case "PCI": return "PCI"
        case "PS": return short ? L("Power") : L("Power supply")
        case "EXHAUST": return L("Exhaust")
        case "INTAKE": return L("Intake")
        case "BOOSTA": return "CPU A"
        case "BOOSTB": return "CPU B"
        default: break
        }
        if fans.count == 2, model.hasPrefix("MacBook") {
            return (given.isEmpty ? i == 0 : given.contains("LEFT")) ? (short ? L("Left") : L("Left fan")) : (short ? L("Right") : L("Right fan"))
        }
        return L("Fan %d", i + 1)
    }

    /// The shared slider moves every fan; each one stays within its own limits.
    func setTarget(_ rpm: Double, fan i: Int?) {
        for f in fans.indices where i == nil || i == f { targets[f] = min(max(rpm, fans[f].min), fans[f].max) }
    }

    func setLinked(_ on: Bool) {
        linked = on
        if on { share(); apply() }
    }

    private func targetsFromCurrentSpeed() {
        targets = fans.map { min(max($0.rpm, $0.min), $0.max) }
        if linked { share() }
    }

    init() {
        read()
        targetsFromCurrentSpeed()
    }

    func read() {
        guard let smc else { return }
        let n = smc.readByte(SMC.fourCC("FNum")).map(Int.init) ?? 0
        // Same rule as the helper: stop at the first fan that cannot be read, so the numbering matches.
        var found: [FanInfo] = []
        for i in 0..<min(n, 8) {
            guard let rpm = smc.readFloat(SMC.fourCC("F\(i)Ac")),
                  let lo = smc.readFloat(SMC.fourCC("F\(i)Mn")),
                  let hi = smc.readFloat(SMC.fourCC("F\(i)Mx")), lo > 0, hi > lo, hi < 20000 else { break }
            found.append(FanInfo(rpm: rpm, min: lo, max: hi, name: fans.indices.contains(i) ? fans[i].name : smc.fanName(i)))
        }
        if found.count == fans.count || fans.isEmpty { fans = found }   // one bad read must not drop a fan
        if targets.count != fans.count { targetsFromCurrentSpeed() }
    }

    /// Called by Monitor every 2 s (panel open) or 5 s (closed). Does nothing in automatic mode with the panel closed.
    func tick(panelOpen: Bool) {
        if panelOpen { read() }
        guard manual else { return }
        ticks += 1
        // Heartbeat: when it stops, the helper puts the fan back to automatic.
        if !panelOpen || ticks % 3 == 0, !sending { send("keep") }
    }

    /// Nothing in progress: the app can restart without affecting the fan.
    var idle: Bool { !manual && !busy && !sending && !wantsManual }

    // MARK: Actions

    func chooseManual() {
        guard !busy, !manual else { return }
        message = nil
        if !Self.installed || outdated { askInstall = true; return }
        targetsFromCurrentSpeed()
        apply()
    }

    func chooseAuto() {
        askInstall = false
        message = nil
        wantsManual = false
        guard manual || sending else { return }   // also while a switch to manual is in flight
        send("auto")
    }

    func apply() {
        wantsManual = true
        applying = !manual
        send("set " + targets.map { String(Int($0.rounded())) }.joined(separator: " "))
    }

    func install() {
        askInstall = false
        runScript("install \(getuid())") { [weak self] ok in
            guard let self else { return }
            if ok { self.outdated = false; self.chooseManual() } else { self.message = L("Not installed. The fan stays on automatic.") }
        }
    }

    func uninstall() {
        runScript("uninstall") { [weak self] ok in
            guard ok else { return }
            self?.setManual(false)
            self?.message = L("Component removed. The fan is back to automatic.")
        }
    }

    /// On quit: waits for the reply so the fan is never left in manual.
    func restoreOnQuit() {
        guard manual || wantsManual else { return }
        wantsManual = false     // a late heartbeat reply must not ask for manual again
        _ = Self.request("auto")
    }

    /// On launch: start in automatic in case the previous run was killed.
    func resetOnLaunch() { if Self.installed { send("auto") } }

    // MARK: Internals

    private func setManual(_ on: Bool) {
        if manual != on { manual = on }
        if on, activity == nil {
            // Without this, App Nap could delay the heartbeat.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Manual fan control")
        } else if !on, let a = activity {
            ProcessInfo.processInfo.endActivity(a); activity = nil
        }
    }

    private func send(_ command: String) {
        sending = true
        Self.queue.async {
            // Right after installing, the helper needs a moment to get ready.
            var r = Self.request(command)
            for _ in 0..<(command == "keep" ? 0 : 10) where r == nil { usleep(200_000); r = Self.request(command) }
            let reply = r
            DispatchQueue.main.async { self.sending = false; self.handle(command, reply) }
        }
    }

    private func handle(_ command: String, _ reply: [String]?) {
        if command != "keep" { applying = false }
        guard let reply, reply.count == 4 else {
            if command == "keep" { return }     // a one-off failure; if it persists the helper reverts by itself
            setManual(false)
            if command != "auto" { message = L("The fan component is not responding. Check that it is allowed in Settings > Login Items.") }
            return
        }
        let isManual = reply[1] == "manual"
        outdated = reply[0] != "\(Self.version)"
        if outdated, command.hasPrefix("set") { send("auto"); setManual(false); askInstall = true; return }
        if command == "keep", !isManual, reply[3] == "timeout" || reply[3] == "ok" {
            if wantsManual { apply() }          // the Mac was asleep or the helper restarted
            return
        }
        setManual(isManual)
        guard command != "auto", !isManual else { return }
        wantsManual = false
        switch reply[3] {
        case "heat": message = L("The chip was very hot, so macOS is controlling the fan again.")
        case "sensor": message = L("The temperature could not be read, so it is back to automatic.")
        default: message = L("macOS did not accept the change. The fan stays on automatic.")
        }
    }

    private nonisolated static func request(_ command: String) -> [String]? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: 20, tv_usec: 0)    // M3 and M4 take several seconds to hand over the fans
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: socketPath.utf8.prefix($0.count - 1)) }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { return nil }
        let msg = Array((command + "\n").utf8)
        guard Darwin.send(fd, msg, msg.count, 0) == msg.count else { return nil }
        var buf = [UInt8](repeating: 0, count: 96)
        let n = recv(fd, &buf, buf.count, 0)
        guard n > 0 else { return nil }
        return String(decoding: buf[0..<n], as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Runs fan-helper.sh as administrator. macOS asks for the password; the app never sees it.
    private func runScript(_ args: String, done: @escaping @MainActor (Bool) -> Void) {
        guard !busy, let script = Bundle.main.path(forResource: "fan-helper", ofType: "sh") else { return }
        busy = true
        let shell = "/bin/sh '" + script.replacingOccurrences(of: "'", with: "'\\''") + "' " + args
        let quoted = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let prompt = L("Activity Switchboard needs permission for the fan component.").replacingOccurrences(of: "\"", with: "'")
        let source = "do shell script \"\(quoted)\" with prompt \"\(prompt)\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", source]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            var ok = false
            do { try p.run(); p.waitUntilExit(); ok = p.terminationStatus == 0 } catch {}
            let result = ok
            DispatchQueue.main.async { self.busy = false; done(result) }
        }
    }
}
