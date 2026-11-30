/// Displays plugged in, unplugged or rearranged, and windows dragged from one display to another.
extension World {
    /// New display list from macOS. With the same displays as before (Dock, resolution or
    /// arrangement changes) only the frames change. When displays come or go, each display keeps
    /// its workspace unless that workspace is pinned to another connected display, and the gaps
    /// are filled from the pins (`[monitors]`).
    public func updatingMonitors(_ screens: [Screen]) -> World {
        guard !screens.isEmpty else { return self }
        let oldByID = Dictionary(monitors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let fresh = screens.map { screen in
            Monitor(
                id: screen.id,
                frame: screen.frame,
                workspace: oldByID[screen.id]?.workspace ?? "",
                isMain: screen.isMain,
                isBuiltin: screen.isBuiltin
            )
        }
        let focusedID = monitors.indices.contains(focusedMonitor) ? monitors[focusedMonitor].id : nil
        let newFocus = fresh.firstIndex { $0.id == focusedID } ?? fresh.firstIndex(where: \.isMain) ?? 0
        let placed = with(monitors: fresh, focusedMonitor: newFocus)
        let sameDisplays = Set(screens.map(\.id)) == Set(oldByID.keys)
        let world = sameDisplays ? placed : placed.assigningWorkspaces(new: Set(screens.map(\.id)).subtracting(oldByID.keys))
        guard let id = focused, let name = world.workspaceName(of: id), let index = world.monitorIndex(showing: name) else {
            return world.with(focused: nil)
        }
        return world.with(focusedMonitor: index)
    }

    /// A window dragged by hand onto display `index` joins the workspace shown there.
    public func droppingWindow(_ id: WindowID, onMonitor index: Int) -> World {
        guard monitors.indices.contains(index), let name = workspaceName(of: id) else { return self }
        return movingWindow(id, from: name, toMonitor: index)
    }

    /// Display holding the center of `rect`.
    public func monitorIndex(containing rect: Rect) -> Int? {
        monitors.firstIndex { $0.frame.contains(x: rect.midX, y: rect.midY) }
    }

    /// Keeps what each display showed if it still belongs there, then fills the rest: a workspace
    /// pinned to that display, else (for a display that lost its workspace) the previous one,
    /// else a free empty one.
    private func assigningWorkspaces(new: Set<String>) -> World {
        let kept: [String?] = monitors.indices.map { index in
            let name = monitors[index].workspace
            return names.contains(name) && belongs(name, on: index) ? name : nil
        }
        let unique = kept.indices.map { index in
            kept[index].flatMap { kept[..<index].contains($0) ? nil : $0 }
        }
        let assigned = monitors.indices.reduce(into: unique) { result, index in
            guard result[index] == nil else { return }
            let taken = Set(result.compactMap { $0 })
            result[index] = filler(for: index, taken: taken, evicted: !new.contains(monitors[index].id))
        }
        let updated = monitors.indices.map { monitors[$0].with(workspace: assigned[$0] ?? names[0]) }
        return with(monitors: updated)
    }

    private func filler(for index: Int, taken: Set<String>, evicted: Bool) -> String? {
        let open = names.filter { !taken.contains($0) && belongs($0, on: index) }
        let pinned = open.filter { name in assignments[name].map { monitors[index].matches($0) } ?? false }
        let previous = evicted ? previousWorkspace.flatMap { open.contains($0) ? $0 : nil } : nil
        return pinned.first { !workspace($0).isEmpty } ?? pinned.first ?? previous
            ?? open.first { workspace($0).isEmpty } ?? open.first
            ?? names.first { !taken.contains($0) }
    }
}
