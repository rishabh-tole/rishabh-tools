import AppKit
import RishabhWMCore

/// Following keyboard focus that macOS moved.
extension Controller {
    /// Follows macOS focus, bringing up the window's workspace if it is hidden (like ⌘Tab in
    /// AeroSpace), except when macOS is only picking a stand-in for a window that went away.
    func handleFocusChange(confirmed: Bool = false) {
        noteActiveSpace()
        guard started, !paused, Spaces.isOnHome(), let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ownPID,
              let element = AX.focusedWindow(ofApp: appElement(app.processIdentifier)),
              let id = AX.windowID(element)
        else { return }
        collectGarbage()
        if windows[id] == nil { adopt(element, pid: app.processIdentifier) }
        recheckAutoFloat(id)
        guard windows[id] != nil, let name = world.workspaceName(of: id) else { return }
        if !world.isVisible(name) {
            if Date() < suppressFocusSwitchUntil || Date().timeIntervalSince(focusLostAt) < 0.6 {
                Log.debug("ignoring stray focus to hidden workspace \(name)")
                applyFocus(extendSuppression: false)
                return
            }
            if !confirmed, let previous = world.focused, previous != id {
                confirmFocusSwitch(from: previous)
                return
            }
        }
        let before = world
        world = world.focusingWindow(id)
        if world != before { scheduleLayout() }
    }

    /// Closing, minimizing or hiding the focused window makes macOS focus another one, often a
    /// window parked on a hidden workspace (parked windows keep 1pt on screen, so they stay in
    /// macOS's window order). The news that the old window left can arrive after the focus change,
    /// so look again shortly before switching workspaces.
    private func confirmFocusSwitch(from previous: WindowID) {
        pendingFocusSwitch?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingFocusSwitch = nil
            // Lets go of the old window if it left, which marks the focus as lost.
            if wentAway(previous) { refresh() }
            handleFocusChange(confirmed: true)
        }
        pendingFocusSwitch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// With a fullscreen app on one display and the home desktop on another, moving focus between
    /// them switches no display's Space, so macOS sends no "active Space changed". Rescan here
    /// when focus lands back on a home desktop, or windows opened or unhidden meanwhile stay
    /// untiled. Focus can arrive just before the active Space updates, so look once more shortly.
    private func noteActiveSpace() {
        guard started, !paused else { return }
        if rescanIfActiveSpaceChanged() { return }
        guard !Spaces.isOnHome(), !activeSpaceRecheckPending else { return }
        activeSpaceRecheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            activeSpaceRecheckPending = false
            if rescanIfActiveSpaceChanged() { handleFocusChange() }
        }
    }

    /// True if focus moved onto a home desktop since last time (and the rescan ran).
    private func rescanIfActiveSpaceChanged() -> Bool {
        let space = SkyLight.activeSpace()
        guard space != lastActiveSpace else { return false }
        lastActiveSpace = space
        guard Spaces.isOnHome() else { return false }
        refresh()
        return true
    }

    private func wentAway(_ id: WindowID) -> Bool {
        guard let window = windows[id] else { return true }
        let hidden = NSRunningApplication(processIdentifier: window.pid)?.isHidden ?? true
        return hidden || AX.isAway(window.element)
    }

    /// Takes the window macOS has focused as the World's focused window. Only windows on a visible
    /// workspace count: anything else is macOS's stand-in pick, which a hotkey must not act on.
    func syncFocusFromSystem() {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID,
              let element = AX.focusedWindow(ofApp: appElement(app.processIdentifier)),
              let id = AX.windowID(element), windows[id] != nil,
              let name = world.workspaceName(of: id), world.isVisible(name)
        else { return }
        world = world.focusingWindow(id)
    }
}
