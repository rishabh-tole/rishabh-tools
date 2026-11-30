import AppKit
import RishabhWMCore

/// Which windows rishabhwm manages, and where they go.
extension Controller {
    /// Starts managing a window, unless `WindowRules` says it's a banner, popup or dialog-like
    /// window. A window coming back (unminimized, app unhidden, out of native fullscreen) returns
    /// to the workspace it left; a new one goes to its app's workspace or the focused one.
    @discardableResult
    func adopt(_ element: AXUIElement, pid: pid_t, layers: [WindowID: Int]? = nil) -> Bool {
        guard pid != ownPID, let id = AX.windowID(element), windows[id] == nil,
              AX.isManageable(element), Spaces.isOnHome(window: id),
              SkyLight.isAvailable || Spaces.isOnHome()
        else { return false }
        let bundleID = observers[pid]?.bundleID ?? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        let layer = (layers ?? WindowServer.layers())?[id]
        let kind = WindowRules.kind(of: AX.traits(element, app: appElement(pid), bundleID: bundleID, layer: layer))
        guard kind != .ignored else {
            Log.debug("ignoring \(id) \(bundleID ?? "?") (layer \(layer.map(String.init) ?? "?"))")
            return false
        }
        windows[id] = TrackedWindow(id: id, element: element, pid: pid, bundleID: bundleID)
        observers[pid]?.watch(element, id: id)
        let back = departed.removeValue(forKey: id)
        // A window that left while parked is still off-screen: parked again, it can come back.
        // (Unless macOS pulled it into view meanwhile, e.g. after a display change.)
        let onScreen = AX.frame(element).map { frame in
            screens.contains { $0.visible.contains(x: frame.midX, y: frame.midY) }
        } ?? false
        parked[id] = onScreen ? nil : back?.parkedFrame
        floatingFrames[id] = back?.floatingFrame
        let target = back?.workspace ?? bundleID.flatMap { config.appWorkspaces[$0] }
        let configFloating = bundleID.map { config.floatingApps.contains($0) } ?? false
        let chosen = back.flatMap { $0.autoFloated ? nil : $0.floating }
        let floating = chosen ?? (kind == .floating || configFloating)
        if chosen == nil, kind == .floating, !configFloating {
            autoFloated.insert(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.recheckAutoFloat(id) }
        }
        world = world.addingWindow(id, toWorkspace: target, floating: floating)
        Log.debug("adopted \(id) \(bundleID ?? "?") \(kind) -> \(world.workspaceName(of: id) ?? "?")")
        scheduleLayout()
        return true
    }

    /// Tiles an auto-floated window once it has a working fullscreen button after all.
    func recheckAutoFloat(_ id: WindowID) {
        guard autoFloated.contains(id), let window = windows[id] else { return }
        let traits = AX.traits(window.element, app: appElement(window.pid), bundleID: window.bundleID, layer: 0)
        guard WindowRules.kind(of: traits) == .tiled else { return }
        autoFloated.remove(id)
        floatingFrames[id] = nil
        world = world.tilingWindow(id)
        Log.debug("tiling \(id) \(window.bundleID ?? "?"): its fullscreen button turned on")
        scheduleLayout()
    }

    /// Stops managing a window. `remember` keeps its workspace for when it comes back; pass false
    /// when it is gone for good (closed, app quit).
    func forget(_ id: WindowID, refocus: Bool, remember: Bool = true) {
        guard let window = windows[id] else { return }
        if remember, let name = world.workspaceName(of: id) {
            departed[id] = Departure(
                workspace: name,
                floating: world.workspace(name).isFloating(id),
                pid: window.pid,
                parkedFrame: parked[id],
                floatingFrame: floatingFrames[id],
                autoFloated: autoFloated.contains(id)
            )
        }
        autoFloated.remove(id)
        observers[window.pid]?.unwatch(id)
        windows[id] = nil
        applied[id] = nil
        parked[id] = nil
        ignoreGeometryUntil[id] = nil
        mover.cancel(id)
        floatingFrames[id] = nil
        lastSnap[id] = nil
        settling[id] = nil
        let wasFocused = world.focused == id
        if wasFocused { focusLostAt = Date() }
        world = world.removingWindow(id)
        scheduleLayout()
        if refocus, wasFocused, Spaces.isOnHome() {
            DispatchQueue.main.async { [weak self] in self?.applyFocus() }
        }
    }

    /// Drops windows that no longer exist. Their "destroyed" notification can be missed (the app
    /// was busy when we subscribed), which would leave a dead tile and the others squeezed beside it.
    func collectGarbage(layers: [WindowID: Int]? = nil) {
        guard let alive = layers ?? WindowServer.layers() else { return }
        windows.keys.filter { alive[$0] == nil }.forEach { forget($0, refocus: true, remember: false) }
    }

    /// Re-scans every app's windows on the home desktop: adopts new ones, lets go of ones that
    /// left (closed, minimized, hidden app, native fullscreen, another Space). An app that doesn't
    /// answer keeps its windows: a busy app is not an app without windows.
    func refresh() {
        guard started, !paused, Spaces.isOnHome() else { return }
        Log.debug("rescan")
        let layers = WindowServer.layers()
        collectGarbage(layers: layers)
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }
        apps.forEach(observe)
        var present: Set<WindowID> = []
        var unanswered: Set<pid_t> = []
        var found: [(AXUIElement, pid_t)] = []
        for app in apps where !app.isHidden {
            let pid = app.processIdentifier
            guard let elements = AX.windows(ofApp: appElement(pid)) else {
                unanswered.insert(pid)
                continue
            }
            for element in elements {
                guard let id = AX.windowID(element) else { continue }
                if windows[id] == nil {
                    found.append((element, pid))
                } else if !AX.isAway(element), Spaces.isOnHome(window: id) {
                    present.insert(id)
                }
            }
        }
        windows.values
            .filter { !present.contains($0.id) && !unanswered.contains($0.pid) }
            .forEach { forget($0.id, refocus: false) }
        found.forEach { adopt($0.0, pid: $0.1, layers: layers) }
        scheduleLayout()
    }
}
