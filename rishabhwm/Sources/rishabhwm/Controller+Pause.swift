import AppKit
import RishabhWMCore

/// `pause-on-multiple-displays`: while docked, every window is left to macOS.
extension Controller {
    /// Pauses or resumes to match the setting and the number of connected displays.
    func updatePause() {
        let shouldPause = config.pauseOnMultipleDisplays && screens.count > 1
        guard shouldPause != paused else { return }
        if shouldPause { pause() } else { resume() }
    }

    /// Releases the hotkeys and brings every hidden window onto the main display once.
    private func pause() {
        Log.info("paused: \(screens.count) displays connected")
        paused = true
        HotKeys.shared.set([]) { _ in }
        bringParkedOnScreen()
        applied.removeAll()
        statusBar.paused = true
        statusBar.show(world, serviceMode: false)
    }

    /// Takes the windows back: rescans them and lays out the workspaces they were on.
    private func resume() {
        Log.info("resumed: \(screens.count) display(s) connected")
        paused = false
        statusBar.paused = false
        applied.removeAll()
        bindMain()
        refresh()
        syncFocusFromSystem()
        applyLayout()
    }
}
