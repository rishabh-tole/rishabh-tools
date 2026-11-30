import AppKit
import RishabhWMCore

/// Pushing the World onto real windows.
extension Controller {
    func scheduleLayout() {
        guard !layoutPending else { return }
        layoutPending = true
        DispatchQueue.main.async { [weak self] in
            self?.layoutPending = false
            self?.applyLayout()
        }
    }

    func scheduleRefresh() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.refreshPending = false
            self?.refresh()
        }
    }

    /// Pushes every placement to its window. Windows coming on screen go first (the focused one
    /// first of all) and windows being hidden last, so a switch never flashes an empty desktop.
    func applyLayout() {
        guard !paused else { return }
        let placements = world.placements(settings: config.layout)
        let ordered = placements.sorted { applyOrder($0.key, $0.value) < applyOrder($1.key, $1.value) }
        for (id, placement) in ordered {
            guard let window = windows[id] else { continue }
            apply(placement, to: window)
        }
        statusBar.show(world, serviceMode: serviceMode)
    }

    private func applyOrder(_ id: WindowID, _ placement: Placement) -> Int {
        if placement == .hidden { return 2 }
        return id == world.focused ? 0 : 1
    }

    private func apply(_ placement: Placement, to window: TrackedWindow) {
        let id = window.id
        switch placement {
        case .tiled(let rect):
            let target = rect.rounded
            let parkedFrame = parked.removeValue(forKey: id)
            let previous = parkedFrame ?? applied[id]
            guard parkedFrame != nil || previous?.isClose(to: target) != true else { return }
            applied[id] = target
            setFrame(window, target, from: previous, verify: true)

        case .floating:
            applied[id] = nil
            guard let parkedFrame = parked.removeValue(forKey: id) else { return }
            setFrame(window, floatingFrames[id] ?? parkedFrame, from: parkedFrame)

        case .hidden:
            guard parked[id] == nil else { return }
            let floating = isFloating(id)
            // Tiled windows are where we put them; only floating ones need asking.
            let known = floating ? nil : applied[id]
            let current = known ?? AX.frame(window.element) ?? Rect(x: 0, y: 0, width: 800, height: 600)
            if floating { floatingFrames[id] = current }
            let origin = Screens.parkingOrigin(for: current, size: current, in: screens)
            parked[id] = current
            applied[id] = nil
            setFrame(window, Rect(x: origin.x, y: origin.y, width: current.width, height: current.height), from: current)
        }
    }

    /// Moves a window on its app's queue. When the size is unchanged (always the case when parking
    /// and unparking) only the position is set: one AX call instead of four, and the app doesn't
    /// re-layout, so there's no redraw tearing.
    ///
    /// `verify` reads the frame back and retries once with a full frame. A size set while the
    /// window is still on a smaller display gets clamped to it, and the size we remember can be
    /// stale (macOS shrinks windows it pulls off an unplugged display), so a move onto a big
    /// display can otherwise leave the window at its old size.
    func setFrame(_ window: TrackedWindow, _ frame: Rect, from previous: Rect?, verify: Bool = false) {
        let id = window.id
        let element = window.element
        let app = appElement(window.pid)
        let keepsSize = previous.map { abs($0.width - frame.width) < 1 && abs($0.height - frame.height) < 1 } ?? false
        ignoreGeometryUntil[id] = Date().addingTimeInterval(0.5)
        mover.move(window) {
            if keepsSize {
                AX.setPosition(element, x: frame.x, y: frame.y)
            } else {
                AX.setFrame(element, app: app, frame)
            }
            guard verify, let actual = AX.frame(element), !actual.isClose(to: frame, tolerance: 2) else { return }
            AX.setFrame(element, app: app, frame)
            if let after = AX.frame(element), !after.isClose(to: frame, tolerance: 2) {
                Log.debug("window \(id) wants \(frame), stuck at \(after)")
            }
        }
    }

    /// Gives keyboard focus to the World's focused window, or to the display's anchor when the
    /// workspace is empty. Either way macOS switches back to the home desktop if needed.
    func applyFocus(extendSuppression: Bool = true) {
        guard !paused else { return }
        if extendSuppression { suppressFocusSwitchUntil = Date().addingTimeInterval(0.4) }
        let workspace = world.workspace(world.focusedWorkspaceName)
        let target = world.focused ?? workspace.lastFocused ?? workspace.windows.first
        guard let id = target, let window = windows[id] else {
            anchors.focus(monitor: world.focusedMonitor)
            return
        }
        if world.focused != id { world = world.focusingWindow(id) }
        if !SkyLight.focus(pid: window.pid, window: id) {
            NSRunningApplication(processIdentifier: window.pid)?.activate()
        }
        // Raise once the app has moved the window into place.
        let element = window.element
        mover.after(window.pid) { AX.raise(element) }
    }

    /// After displays change, a parked window can sit on a display that is gone (macOS pulls it
    /// back into view, often resized) or under a new one. Parks them again against the new displays.
    func reparkHidden() {
        for (id, saved) in parked {
            guard let window = windows[id] else { continue }
            let origin = Screens.parkingOrigin(for: saved, size: saved, in: screens)
            setFrame(window, Rect(x: origin.x, y: origin.y, width: saved.width, height: saved.height), from: nil)
        }
    }

    /// Moves every parked window onto the main display, at the same relative spot it had on its
    /// own display and shrunk to fit. Used when pausing and on quit.
    func bringParkedOnScreen() {
        guard let main = (screens.first { $0.isMain } ?? screens.first)?.visible else { return }
        for (id, saved) in parked {
            guard let window = windows[id] else { continue }
            let frame = floatingFrames[id] ?? saved
            let source = screens.first { $0.visible.contains(x: frame.midX, y: frame.midY) }?.visible ?? main
            setFrame(window, frame.moved(from: source, to: main).rounded, from: nil, verify: true)
        }
        parked.removeAll()
    }

    /// Puts every parked window back on screen. Runs on quit so nothing is left stranded.
    func restoreAll() {
        bringParkedOnScreen()
        mover.drain()
    }
}
