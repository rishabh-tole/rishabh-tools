import AppKit
import LockInCore

// Protocol, over distributed notifications so any app can drive it (the Vorssaint tile does):
//   com.rishabh.lockin.command  object "on" | "off" | "toggle" | "query"
//   com.rishabh.lockin.state    object "on" | "off", posted on every change and on "query"
let commandName = Notification.Name("com.rishabh.lockin.command")
let stateName = Notification.Name("com.rishabh.lockin.state")
let center = DistributedNotificationCenter.default()

// `lock-in on|off|toggle` from a shell signals the running app and exits.
if CommandLine.arguments.count > 1 {
    center.postNotificationName(commandName, object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)
    exit(0)
}

final class LockIn {
    private var overlays: [NSPanel] = []

    // Persisted, so a restart or reboot does not quietly end a lock-in.
    private var isOn = UserDefaults.standard.bool(forKey: "on") {
        didSet {
            UserDefaults.standard.set(isOn, forKey: "on")
            announce()
            check()
        }
    }

    func start() {
        center.addObserver(forName: commandName, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            switch note.object as? String {
            case "on": isOn = true
            case "off": isOn = false
            case "toggle": isOn.toggle()
            default: announce()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.check() }
        // The poll catches what no app switch announces: a new tab, or a page navigating to YouTube.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        // Without Accessibility, window titles read empty and only whole apps get blocked.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        announce()
        check()
    }

    private func announce() {
        center.postNotificationName(stateName, object: isOn ? "on" : "off", userInfo: nil, deliverImmediately: true)
    }

    private func check() {
        guard isOn, let app = NSWorkspace.shared.frontmostApplication else { return hide() }
        Blocklist.blocks(bundleID: app.bundleIdentifier, title: focusedTitle(app.processIdentifier)) ? show() : hide()
    }

    private func focusedTitle(_ pid: pid_t) -> String {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25) // a hung app must not freeze the poll
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return "" }
        var title: CFTypeRef?
        AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title)
        return title as? String ?? ""
    }

    private func show() {
        guard overlays.isEmpty else { return }
        overlays = NSScreen.screens.map(overlay)
    }

    private func hide() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    /// A blur over the whole screen that eats clicks but never takes the keyboard,
    /// so ⌘W, ⌘L and ⌘Tab still reach the app underneath to get out.
    private func overlay(on screen: NSScreen) -> NSPanel {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false

        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)

        let title = NSTextField(labelWithString: "Go back to locking in.")
        title.font = .systemFont(ofSize: 56, weight: .bold)
        let hint = NSTextField(labelWithString: "⌘W closes the tab  ·  ⌘Tab switches away")
        hint.font = .systemFont(ofSize: 18, weight: .medium)
        hint.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [title, hint])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: blur.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: blur.centerYAnchor),
        ])

        panel.contentView = blur
        panel.setFrame(screen.frame, display: false)
        panel.orderFrontRegardless()
        return panel
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let lockIn = LockIn()
lockIn.start()
app.run()
