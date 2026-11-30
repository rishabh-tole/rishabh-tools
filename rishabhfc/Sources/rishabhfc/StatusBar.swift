import AppKit

/// Menu bar item: how to use it, which optional encoders were found, log and quit.
/// Left out when rishabhwm is installed: its menu bar item carries a rishabhfc submenu instead,
/// so the two tools share one icon.
final class StatusBar: NSObject {
    private var item: NSStatusItem?
    private static let log = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/rishabhfc.log")
    private static let rishabhwmApp = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications/rishabhwm.app")

    /// True when rishabhwm's menu bar item stands in for this one.
    static var sharedWithRishabhWM: Bool { FileManager.default.fileExists(atPath: rishabhwmApp.path) }

    init(binaries: Binaries) {
        super.init()
        guard !Self.sharedWithRishabhWM else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath.circle", accessibilityDescription: "rishabhfc")
        let menu = NSMenu()
        [
            "Drag a file, then tap:",
            "  ⇧ Shift — convert",
            "  ⌘ Command — tools",
            "  ⌃ Control — file actions",
        ].forEach { menu.addItem(info($0)) }
        menu.addItem(.separator())
        menu.addItem(info(binaries.ffmpeg == nil ? "ffmpeg not found: fewer video/audio formats" : "ffmpeg: all video/audio formats"))
        menu.addItem(info(binaries.encoders.cwebp || binaries.encoders.ffmpeg ? "WebP: on" : "WebP: brew install webp"))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Log", action: #selector(openLog), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit rishabhfc", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        self.item = item
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func openLog() { NSWorkspace.shared.open(Self.log) }
    @objc private func quit() { NSApp.terminate(nil) }
}
