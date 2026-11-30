import AppKit
import RishabhWMCore

struct TrackedWindow {
    let id: WindowID
    let element: AXUIElement
    let pid: pid_t
    let bundleID: String?
}

struct Departure {
    let workspace: String
    let floating: Bool
    let pid: pid_t
    /// Set if it left while parked off-screen: the frame to bring it back to.
    let parkedFrame: Rect?
    let floatingFrame: Rect?
    /// Floating only because `WindowRules` guessed so: decided afresh when it comes back.
    let autoFloated: Bool
}

/// Owns the pure `World` and keeps the real windows in sync with it.
///
/// Fullscreen rule: rishabhwm only manages the home desktop of each display. Native-fullscreen
/// windows and other Spaces are never tracked, moved or hidden. From a fullscreen Space only
/// workspace switches work, and they pull you back to the home desktop.
final class Controller {
    var world: World
    var config: Config = .empty
    var screens: [ScreenInfo]
    var windows: [WindowID: TrackedWindow] = [:]
    var observers: [pid_t: AppObserver] = [:]
    /// Last frame we set for each tiled window, to skip redundant AX calls.
    var applied: [WindowID: Rect] = [:]
    /// Windows parked off-screen, with the frame they had before.
    var parked: [WindowID: Rect] = [:]
    /// Our own moves echo back as moved/resized notifications; those are ignored until this time.
    var ignoreGeometryUntil: [WindowID: Date] = [:]
    var floatingFrames: [WindowID: Rect] = [:]
    var lastSnap: [WindowID: Date] = [:]
    var serviceMode = false
    var layoutPending = false
    var refreshPending = false
    /// Windows waiting for the mouse to be released after a move or resize, and whether the mouse
    /// was down during it (a drag by the user, not macOS moving windows off an unplugged display).
    var settling: [WindowID: Bool] = [:]
    /// Docked with "pause on multiple displays": windows are left to macOS.
    var paused = false
    var pendingScreenChange: DispatchWorkItem?
    /// Displays changed while away from the home desktop: rebuild the anchors once back.
    var anchorsStale = false
    /// After we move focus ourselves, ignore macOS briefly focusing a window on a hidden workspace.
    var suppressFocusSwitchUntil = Date.distantPast
    /// When the focused window last went away (closed, minimized, app hidden or gone).
    var focusLostAt = Date.distantPast
    /// A focus change onto a hidden workspace waiting to be confirmed (see `handleFocusChange`).
    var pendingFocusSwitch: DispatchWorkItem?
    /// Where windows that left for a while (minimized, app hidden, native fullscreen, another
    /// Space) were, so they come back to the same workspace instead of the focused one.
    var departed: [WindowID: Departure] = [:]
    /// Windows whose frame gets checked again once our own move's echoes are over.
    var pendingRecheck: Set<WindowID> = []
    /// Windows floating only because they had no working fullscreen button when found. Electron
    /// apps (Granola, Slack...) can open a window before turning that button on, so these are
    /// checked again and tiled once it works. ⌥⇧F takes a window off this list.
    var autoFloated: Set<WindowID> = []
    /// Space that had keyboard focus last time we looked (see `noteActiveSpace`).
    var lastActiveSpace: UInt64?
    var activeSpaceRecheckPending = false
    var started = false

    let anchors = Anchors()
    let mover = WindowMover()
    let ownPID = ProcessInfo.processInfo.processIdentifier
    lazy var statusBar = StatusBar(
        onReload: { [weak self] in self?.reloadConfig() },
        onSettings: { [weak self] in self?.settingsWindow.show() },
        onQuit: { [weak self] in self?.quit() }
    )

    lazy var settingsWindow = SettingsWindow(
        current: { [weak self] in self?.config ?? .empty },
        onSave: { [weak self] config in
            guard let self else { return .success(()) }
            return ConfigStore.save(config).flatMap { self.reloadConfig() }.map { self.refresh() }
        }
    )

    init() {
        screens = Screens.current()
        world = World(names: Keymap.workspaceNames, screens: Screens.worldScreens(screens))
    }

    func showWaitingForPermission() {
        statusBar.show(world, serviceMode: false, trusted: false)
    }

    func start() {
        guard !started else { return }
        started = true
        Log.info("starting (SkyLight \(SkyLight.isAvailable ? "available" : "missing"), \(screens.count) display(s))")
        reloadConfig()
        HotKeys.shared.install()
        bindMain()
        observeSystem()
        NSWorkspace.shared.runningApplications.forEach(observe)
        if Spaces.isOnHome() { anchors.rebuild() }
        refresh()
        syncFocusFromSystem()
        applyLayout()
    }

    // MARK: - System notifications

    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.observe(app)
            self?.scheduleRefresh()
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.removeApp(app.processIdentifier)
        }
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleFocusChange()
        }
        center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleSpaceChange()
        }
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.scheduleRefresh() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.handleScreensChanged()
        }
    }

    func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != ownPID, observers[pid] == nil else { return }
        observers[pid] = AppObserver(app: app) { [weak self] pid, event in self?.handle(pid, event) }
    }

    private func removeApp(_ pid: pid_t) {
        windows.values.filter { $0.pid == pid }.forEach { forget($0.id, refocus: true, remember: false) }
        departed = departed.filter { $0.value.pid != pid }
        observers[pid] = nil
        mover.removeApp(pid)
    }

    // MARK: - Window events

    private func handle(_ pid: pid_t, _ event: WindowEvent) {
        guard !paused else { return }
        switch event {
        case .created(let element):
            adopt(element, pid: pid)
        case .focusChanged:
            handleFocusChange()
        case .destroyed(let id):
            forget(id, refocus: true, remember: false)
        case .minimized(let id):
            forget(id, refocus: true)
        case .geometryChanged(let id):
            handleGeometryChange(id)
        }
    }

    private func handleSpaceChange() {
        guard started, !paused else { return }
        lastActiveSpace = SkyLight.activeSpace()
        if Spaces.isOnHome() {
            if !anchors.isBuilt || anchorsStale {
                anchors.rebuild()
                anchorsStale = false
            }
            refresh()
            handleFocusChange()
        } else {
            // Left the home desktop: let go of anything that just turned native fullscreen.
            windows.values.filter { AX.isFullscreen($0.element) }.forEach { forget($0.id, refocus: false) }
        }
        statusBar.show(world, serviceMode: serviceMode)
    }

    /// macOS sends a burst of these while displays are plugged in, unplugged or waking up, with
    /// half-updated screen lists in between. Act once, after they settle.
    private func handleScreensChanged() {
        pendingScreenChange?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.applyScreenChange() }
        pendingScreenChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func applyScreenChange() {
        screens = Screens.current()
        world = world.updatingMonitors(Screens.worldScreens(screens))
        let displays = screens.map { "\($0.id)\($0.isMain ? " main" : "")\($0.isBuiltin ? " builtin" : "") \($0.frame)" }
        Log.info("displays: \(displays.joined(separator: ", ")) -> \(world.monitors.map(\.workspace).joined(separator: " · "))")
        if Spaces.isOnHome() { anchors.rebuild() } else { anchorsStale = true }
        updatePause()
        guard !paused else { return }
        applied.removeAll()
        applyLayout()
        reparkHidden()
    }

    private func handleGeometryChange(_ id: WindowID) {
        guard let window = windows[id] else { return }
        if AX.isFullscreen(window.element) {
            forget(id, refocus: false)
            return
        }
        if let until = ignoreGeometryUntil[id], Date() < until {
            // Could be our own move echoing back, or the app resizing itself right after it (apps
            // restore their saved frame while launching). Look again once the echoes are over.
            scheduleRecheck(id, at: until)
            return
        }
        guard parked[id] == nil, applied[id] != nil || isFloating(id) else { return }
        let mouseDown = NSEvent.pressedMouseButtons != 0
        if let dragged = settling[id] {
            settling[id] = dragged || mouseDown
            return
        }
        settling[id] = mouseDown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.settle(id) }
    }

    /// Once the mouse is released: a window dropped on another display joins the workspace shown
    /// there, and a tiled window dragged or resized anywhere else snaps back.
    private func settle(_ id: WindowID) {
        guard let window = windows[id], parked[id] == nil, !paused else {
            settling[id] = nil
            return
        }
        if NSEvent.pressedMouseButtons != 0 {
            settling[id] = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.settle(id) }
            return
        }
        let dragged = settling.removeValue(forKey: id) ?? false
        guard let actual = AX.frame(window.element), !(dragged && droppedOnOtherDisplay(id, at: actual)) else { return }
        snapBack(window, from: actual)
    }

    private func scheduleRecheck(_ id: WindowID, at until: Date) {
        guard pendingRecheck.insert(id).inserted else { return }
        let delay = max(until.timeIntervalSinceNow, 0) + 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            pendingRecheck.remove(id)
            guard let window = windows[id] else { return }
            // Read on the app's queue, after any move still queued for it.
            mover.after(window.pid) {
                let actual = AX.frame(window.element)
                DispatchQueue.main.async { [weak self] in
                    guard let self, let actual, windows[id] != nil, parked[id] == nil, settling[id] == nil,
                          !paused
                    else { return }
                    snapBack(window, from: actual)
                }
            }
        }
    }

    /// Puts a tiled window back on its tile if it isn't there.
    private func snapBack(_ window: TrackedWindow, from actual: Rect) {
        let id = window.id
        guard let target = applied[id], !actual.isClose(to: target, tolerance: 2) else { return }
        // Windows with a minimum size can't take the frame; don't fight them in a loop.
        if let last = lastSnap[id], Date().timeIntervalSince(last) < 1 { return }
        lastSnap[id] = Date()
        setFrame(window, target, from: actual, verify: true)
    }

    private func droppedOnOtherDisplay(_ id: WindowID, at frame: Rect) -> Bool {
        guard let name = world.workspaceName(of: id), let from = world.monitorIndex(showing: name),
              let to = world.monitorIndex(containing: frame), to != from
        else { return false }
        Log.debug("window \(id) dropped on display \(to) (workspace \(world.monitors[to].workspace))")
        applied[id] = frame
        world = world.droppingWindow(id, onMonitor: to)
        applyLayout()
        return true
    }

    func isFloating(_ id: WindowID) -> Bool {
        world.workspaceName(of: id).map { world.workspace($0).isFloating(id) } ?? false
    }

    func appElement(_ pid: pid_t) -> AXUIElement { observers[pid]?.app ?? AX.app(pid) }
}
