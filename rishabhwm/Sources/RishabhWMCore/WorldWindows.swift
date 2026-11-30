/// Window lifecycle.
extension World {
    /// Adds a new window to `target` (validated) or to the focused monitor's workspace.
    public func addingWindow(_ id: WindowID, toWorkspace target: String?, floating: Bool) -> World {
        guard workspaceName(of: id) == nil else { return self }
        let name = target.flatMap { names.contains($0) ? $0 : nil } ?? focusedWorkspaceName
        let workspace = self.workspace(name).adding(id, floating: floating).with(lastFocused: id)
        return replacing(workspace)
    }

    /// Moves a floating window into its workspace's tiling (no-op for tiled or unknown windows).
    public func tilingWindow(_ id: WindowID) -> World {
        guard let name = workspaceName(of: id) else { return self }
        let workspace = self.workspace(name)
        guard workspace.isFloating(id) else { return self }
        return replacing(workspace.removing(id).adding(id, floating: false).with(lastFocused: workspace.lastFocused))
    }

    public func removingWindow(_ id: WindowID) -> World {
        guard let name = workspaceName(of: id) else { return self }
        let workspace = self.workspace(name).removing(id)
        let updated = replacing(workspace)
        guard focused == id else { return updated }
        return updated.with(focused: isVisible(name) ? workspace.lastFocused : nil)
    }

    /// Focus moved to `id` (by the user or macOS). If its workspace is hidden, bring it up on the
    /// focused monitor, like AeroSpace does when you ⌘Tab into a window on another workspace.
    public func focusingWindow(_ id: WindowID) -> World {
        guard let name = workspaceName(of: id) else { return self }
        let current = focusedWorkspaceName
        let shown = isVisible(name) ? self : showing(name, onMonitor: homeMonitor(for: name))
        guard let monitor = shown.monitorIndex(showing: name) else { return self }
        let previous = name == current ? previousWorkspace : current
        return shown
            .replacing(shown.workspace(name).with(lastFocused: id))
            .with(focusedMonitor: monitor, previousWorkspace: previous)
            .with(focused: id)
    }
}
