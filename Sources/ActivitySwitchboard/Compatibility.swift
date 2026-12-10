import SwiftUI
import AppKit
import ServiceManagement

/// What macOS 12 does not have. It is the last version for many Intel Macs.

enum Symbols {
    static let gauge = pick("gauge.with.dots.needle.33percent", "gauge")
    static let fan = pick("fan", "fanblades")
    private static func pick(_ new: String, _ old: String) -> String {
        NSImage(systemSymbolName: new, accessibilityDescription: nil) == nil ? old : new
    }
}

/// "Open at login": SMAppService from macOS 13, a small launch agent before.
enum LoginItem {
    private static let agent = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/app.activityswitchboard.login.plist")

    static var enabled: Bool {
        get {
            if #available(macOS 13, *) { return SMAppService.mainApp.status == .enabled }
            return FileManager.default.fileExists(atPath: agent.path)
        }
        set {
            if #available(macOS 13, *) {
                if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                try? FileManager.default.removeItem(at: agent)      // left from before updating macOS
                return
            }
            guard newValue else { try? FileManager.default.removeItem(at: agent); return }
            let plist: [String: Any] = ["Label": "app.activityswitchboard.login", "RunAtLoad": true,
                                        "ProgramArguments": ["/usr/bin/open", "-g", Bundle.main.bundlePath]]
            try? FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: agent)
        }
    }
}

/// A menu that shows only its label. With .borderlessButton AppKit draws the label slightly off centre.
struct PlainMenu: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 13, *) { content.menuStyle(.button).buttonStyle(.plain) }
        else { content.menuStyle(.borderlessButton) }
    }
}
