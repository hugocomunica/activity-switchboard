import Foundation
import AppKit

/// An app (or a standalone program) with all its processes.
struct AppGroup: Identifiable {
    let id: String            // path of the .app or the executable
    let name: String
    let pids: [Int32]
    let cpu: Double
    let memory: Double
    let app: NSRunningApplication?   // the windowed app, if any
    let lastUsed: Date?
    let isFront: Bool
    var isBackground: Bool { app == nil }
}

/// Groups processes by app, leaves system ones out and knows when each app was last used.
@MainActor
final class ProcessGrouper {
    private var paths: [Int32: String] = [:]
    private var lastActive: [Int32: Date] = [:]
    private var started = Date()
    private static let systemPrefixes = ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/", "/private/", "/Library/Developer/CommandLineTools/"]
    static let inactiveAfter: TimeInterval = 30 * 60

    init() {
        // Cheap: macOS notifies us when the active app changes, so there is no polling.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated { self?.lastActive[pid] = Date() }
        }
        // Saved by the previous run when the app restarted itself to free memory.
        if let saved = ProcessInfo.processInfo.environment[Self.stateKey] {
            let parts = saved.split(separator: ",")
            if let t = parts.first.flatMap({ Double($0) }) { started = Date(timeIntervalSince1970: t) }
            for p in parts.dropFirst() {
                let kv = p.split(separator: ":")
                if kv.count == 2, let pid = Int32(kv[0]), let t = Double(kv[1]) { lastActive[pid] = Date(timeIntervalSince1970: t) }
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication { lastActive[front.processIdentifier] = Date() }
    }

    private static let stateKey = "ACTIVITY_SWITCHBOARD_STATE"

    /// Keeps the "unused for" times across a self-restart.
    func savedState() -> [String: String] {
        let used = lastActive.map { "\($0.key):\(Int($0.value.timeIntervalSince1970))" }
        return [Self.stateKey: (["\(Int(started.timeIntervalSince1970))"] + used).joined(separator: ",")]
    }

    func groups(from records: [Int32: (cpu: Double, memory: Double)]) -> [AppGroup] {
        let me = Bundle.main.bundlePath
        var regular: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let p = app.bundleURL?.path { regular[p] = app }
        }
        var acc: [String: (pids: [Int32], cpu: Double, mem: Double)] = [:]
        for (pid, r) in records {
            guard let path = path(pid), !Self.systemPrefixes.contains(where: path.hasPrefix) else { continue }
            let key = Self.groupKey(path)
            guard key != me else { continue }
            var g = acc[key] ?? ([], 0, 0)
            g.pids.append(pid); g.cpu += r.cpu; g.mem += r.memory
            acc[key] = g
        }
        paths = paths.filter { records[$0.key] != nil }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return acc.map { key, g in
            let app = regular[key]
            var used: Date? = nil
            if let app {
                if app.processIdentifier == front { used = Date() }
                else { used = lastActive[app.processIdentifier] ?? max(app.launchDate ?? started, started) }
            }
            return AppGroup(id: key, name: Self.displayName(key, app), pids: g.pids, cpu: g.cpu,
                            memory: g.mem, app: app, lastUsed: used,
                            isFront: app != nil && app?.processIdentifier == front)
        }
    }

    /// Windowed apps that have been unused for a while and use a lot of resources.
    static func inactive(_ groups: [AppGroup]) -> [AppGroup] {
        groups.filter { g in
            guard let used = g.lastUsed, g.app != nil else { return false }
            return Date().timeIntervalSince(used) > inactiveAfter && (g.memory > 300_000_000 || g.cpu > 2)
        }.sorted { $0.memory > $1.memory }
    }

    private func path(_ pid: Int32) -> String? {
        if let p = paths[pid] { return p }
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        let p = String(cString: buf)
        paths[pid] = p
        return p
    }

    /// "/Applications/Brave Browser.app/Contents/.../Helper.app/..." → "/Applications/Brave Browser.app"
    static func groupKey(_ path: String) -> String {
        if let r = path.range(of: ".app/") { return String(path[..<r.lowerBound]) + ".app" }
        return path
    }

    private static func displayName(_ key: String, _ app: NSRunningApplication?) -> String {
        if let n = app?.localizedName { return n }
        let last = (key as NSString).lastPathComponent
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }

    // MARK: Actions (always after confirming in the interface)

    static func close(_ g: AppGroup) {
        if let app = g.app { app.terminate() }            // asks the app to save and quit
        else { g.pids.forEach { kill($0, SIGTERM) } }
    }

    static func forceClose(_ g: AppGroup) {
        g.app?.forceTerminate()
        g.pids.forEach { kill($0, SIGKILL) }
    }
}

// MARK: - Startup

struct StartupItem: Identifiable {
    enum Scope: String { case user = "Your user", global = "All users", daemon = "System (asks for password)" }
    var id: String { plist }
    let label: String
    let plist: String
    let program: String
    let scope: Scope
    var disabled: Bool
    var running: Bool

    var name: String {
        // "com.adobe.ccxprocess" → "Adobe · ccxprocess"
        let parts = label.split(separator: ".")
        if parts.count >= 3 { return parts[1].capitalized + " · " + parts.dropFirst(2).joined(separator: ".") }
        return label
    }
}

enum Startup {
    static let uid = getuid()

    static func load() -> [StartupItem] {
        let disabled = disabledLabels("gui/\(uid)").merging(disabledLabels("system")) { a, _ in a }
        let running = runningLabels()
        var items: [StartupItem] = []
        let dirs: [(String, StartupItem.Scope)] = [
            (NSHomeDirectory() + "/Library/LaunchAgents", .user),
            ("/Library/LaunchAgents", .global),
            ("/Library/LaunchDaemons", .daemon)
        ]
        for (dir, scope) in dirs {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            for f in files where f.hasSuffix(".plist") {
                let path = dir + "/" + f
                guard let d = NSDictionary(contentsOfFile: path) as? [String: Any],
                      let label = d["Label"] as? String, !label.hasPrefix("com.apple.") else { continue }
                let program = (d["Program"] as? String) ?? ((d["ProgramArguments"] as? [String])?.first ?? "")
                items.append(StartupItem(label: label, plist: path, program: program, scope: scope,
                                         disabled: disabled[label] ?? (d["Disabled"] as? Bool ?? false),
                                         running: running.contains(label)))
            }
        }
        return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Turns an item off or on. Returns false on failure.
    static func setEnabled(_ item: StartupItem, _ enabled: Bool) -> Bool {
        guard item.label.allSatisfy({ $0.isLetter || $0.isNumber || "._-".contains($0) }) else { return false }
        switch item.scope {
        case .user, .global:
            let target = "gui/\(uid)/\(item.label)"
            if enabled {
                let ok = run("/bin/launchctl", ["enable", target]).status == 0
                _ = run("/bin/launchctl", ["bootstrap", "gui/\(uid)", item.plist])
                return ok
            } else {
                let ok = run("/bin/launchctl", ["disable", target]).status == 0
                _ = run("/bin/launchctl", ["bootout", target])
                return ok
            }
        case .daemon:
            // macOS itself asks for the administrator password.
            let cmd = enabled
                ? "launchctl enable system/\(item.label); launchctl bootstrap system '\(item.plist)'"
                : "launchctl disable system/\(item.label); launchctl bootout system/\(item.label)"
            let script = "do shell script \"\(cmd)\" with administrator privileges"
            return run("/usr/bin/osascript", ["-e", script]).status == 0
        }
    }

    private static func disabledLabels(_ domain: String) -> [String: Bool] {
        var out: [String: Bool] = [:]
        for line in run("/bin/launchctl", ["print-disabled", domain]).output.split(separator: "\n") {
            let parts = line.components(separatedBy: "=>")
            guard parts.count == 2 else { continue }
            let label = parts[0].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let v = parts[1].trimmingCharacters(in: .whitespaces)
            out[label] = v == "disabled" || v == "true"
        }
        return out
    }

    private static func runningLabels() -> Set<String> {
        var out = Set<String>()
        for line in run("/bin/launchctl", ["list"]).output.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: "\t")
            if cols.count == 3, cols[0] != "-" { out.insert(String(cols[2])) }
        }
        return out
    }

    @discardableResult
    private static func run(_ exe: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
