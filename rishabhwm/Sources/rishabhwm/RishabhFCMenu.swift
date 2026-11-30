import AppKit

/// "rishabhfc" submenu in rishabhwm's menu bar item, so the two tools share one icon.
/// rishabhfc leaves out its own icon whenever rishabhwm is installed.
final class RishabhFCMenu: NSObject, NSMenuDelegate {
    private static let bundleID = "com.rishabh.rishabhfc"
    private static let label = "com.rishabh.rishabhfc"
    private static let app = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications/rishabhfc.app")
    private static let log = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/rishabhfc.log")

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: app.path) }

    let item = NSMenuItem(title: "rishabhfc", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    override init() {
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        [
            "Drag a file, then tap:",
            "  ⇧ Shift — convert",
            "  ⌘ Command — tools",
            "  ⌃ Control — file actions",
        ].forEach { menu.addItem(Self.info($0)) }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Log", action: #selector(openLog), keyEquivalent: "").target = self
        toggleItem.target = self
        toggleItem.action = #selector(toggle)
        menu.addItem(toggleItem)
        item.submenu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        toggleItem.title = running == nil ? "Start rishabhfc" : "Quit rishabhfc"
    }

    private var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first
    }

    private static func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func openLog() { NSWorkspace.shared.open(Self.log) }

    /// Quitting exits cleanly, so the LaunchAgent leaves it off until next login; starting goes through launchd.
    @objc private func toggle() {
        if let app = running {
            app.terminate()
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["kickstart", "gui/\(getuid())/\(Self.label)"]
        do {
            try process.run()
        } catch {
            Log.error("could not start rishabhfc: \(error.localizedDescription)")
        }
    }
}
