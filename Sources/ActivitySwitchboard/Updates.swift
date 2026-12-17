import AppKit

/// Asks GitHub once a day, when the panel opens, whether there is a newer version. It sends nothing about
/// the Mac and installs nothing: "Update" opens the download page. It can be turned off from the gear menu.
@MainActor
enum Updates {
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let repo = URL(string: "https://github.com/hugocomunica/activity-switchboard")!
    static let download = URL(string: "https://github.com/hugocomunica/activity-switchboard/releases/latest")!
    static let donate = URL(string: "https://paypal.me/activityswitchboard")!
    private static let api = URL(string: "https://api.github.com/repos/hugocomunica/activity-switchboard/releases/latest")!
    private static let store = UserDefaults.standard

    static var enabled: Bool {
        get { store.object(forKey: "checkForUpdates") as? Bool ?? true }
        set { store.set(newValue, forKey: "checkForUpdates") }
    }

    /// The last version seen on GitHub, only if it is newer than this one.
    static var available: String? {
        guard !Snapshot.active, enabled, let v = store.string(forKey: "latestVersion") else { return nil }
        return isNewer(v, than: current) ? v : nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    static func check(_ done: @escaping @MainActor () -> Void) {
        guard enabled else { return }
        let now = Date().timeIntervalSince1970, last = store.double(forKey: "lastUpdateCheck")
        guard now - last > 86_400 || last > now else { return }
        store.set(now, forKey: "lastUpdateCheck")      // also when it fails: no retries without a connection
        Task {
            let config = URLSessionConfiguration.ephemeral
            // By default macOS adds the version of the app and of the system, and the language. GitHub requires a User-Agent.
            config.httpAdditionalHeaders = ["User-Agent": "ActivitySwitchboard", "Accept-Language": "en"]
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }
            guard let (data, reply) = try? await session.data(from: api), (reply as? HTTPURLResponse)?.statusCode == 200,
                  enabled, let tag = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["tag_name"] as? String else { return }
            let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard v.count < 16, v.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return }
            store.set(v, forKey: "latestVersion")
            done()
        }
    }
}
