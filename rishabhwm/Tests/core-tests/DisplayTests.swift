import RishabhWMCore

private let names = Keymap.workspaceNames
private let pins: [String: MonitorRole] = [World.otherWorkspaces: .builtin, "1": .main]

private let laptopAlone = Screen(id: "laptop", frame: Rect(x: 0, y: 25, width: 1000, height: 775), isMain: true, isBuiltin: true)
private let laptop = Screen(id: "laptop", frame: Rect(x: 0, y: 625, width: 1000, height: 775), isBuiltin: true)
private let big = Screen(id: "big", frame: Rect(x: 1000, y: 25, width: 3440, height: 1415), isMain: true)
private let bigMoved = Screen(id: "big", frame: Rect(x: 1000, y: 0, width: 3440, height: 1440), isMain: true)

/// Laptop alone on workspace 1 (window 1), with C (window 3) used just before.
private func laptopOnly() -> World {
    World(names: names, screens: [laptopAlone])
        .with(assignments: pins)
        .addingWindow(1, toWorkspace: nil, floating: false)
        .addingWindow(3, toWorkspace: "C", floating: false)
        .focusingWindow(3)
        .focusingWindow(1)
}

private func docked() -> World { laptopOnly().updatingMonitors([laptop, big]) }

func displayTests() {
    test("the * pin sends every other workspace to the laptop") {
        let world = docked()
        expectEqual(world.homeMonitor(for: "B"), 0)
        expectEqual(world.homeMonitor(for: "1"), 1)
        let switched = world.applying(.workspace("B"))
        expectEqual(switched.monitors.map(\.workspace), ["B", "1"])
        expectEqual(switched.focusedMonitor, 0)
    }

    test("a window focused on a hidden workspace opens on its pinned display") {
        let world = docked().addingWindow(4, toWorkspace: "D", floating: false).focusingWindow(4)
        expectEqual(world.monitors[0].workspace, "D")
        expectEqual(world.focusedMonitor, 0)
    }

    test("plugging in the main display moves workspace 1 there, the laptop takes the previous one") {
        let world = docked()
        expectEqual(world.monitors.map(\.workspace), ["C", "1"])
        expectEqual(world.focusedMonitor, 1)
        expectEqual(world.focused, 1)
    }

    test("unplugging and replugging puts every workspace back") {
        let unplugged = docked().applying(.workspace("C")).updatingMonitors([laptopAlone])
        expectEqual(unplugged.monitors.map(\.workspace), ["C"])
        let replugged = unplugged.updatingMonitors([laptop, big])
        expectEqual(replugged.monitors.map(\.workspace), ["C", "1"])
    }

    test("a display change that keeps the same displays never reshuffles workspaces") {
        let moved = docked().applying(.workspace("C")).applying(.moveWorkspaceToNextMonitor)
        expectEqual(moved.monitors[1].workspace, "C")
        let resized = moved.updatingMonitors([laptop, bigMoved])
        expectEqual(resized.monitors.map(\.workspace), moved.monitors.map(\.workspace))
        expectEqual(resized.monitors[1].frame, bigMoved.frame)
    }

    test("losing the focused display falls back to the main one") {
        let small = Screen(id: "small", frame: Rect(x: -800, y: 625, width: 800, height: 600))
        let world = World(names: names, screens: [small, laptop, big]).with(assignments: pins)
        expectEqual(world.focusedMonitor, 0)
        let unplugged = world.updatingMonitors([laptop, big])
        expectEqual(unplugged.focusedMonitor, 1)
    }

    test("without pins a new display gets a free empty workspace") {
        let world = World(names: names, screens: [laptopAlone])
            .addingWindow(1, toWorkspace: nil, floating: false)
            .updatingMonitors([laptop, big])
        expectEqual(world.monitors.map(\.workspace), ["1", "2"])
    }

    test("dropping a window on another display moves it to that display's workspace") {
        let world = docked().droppingWindow(3, onMonitor: 1)
        expectEqual(world.workspaceName(of: 3), "1")
        expectEqual(world.focused, 3)
        expectEqual(world.focusedMonitor, 1)
        expectEqual(docked().droppingWindow(1, onMonitor: 1), docked())
        expectEqual(docked().monitorIndex(containing: Rect(x: 2000, y: 100, width: 800, height: 600)), 1)
        expectEqual(docked().monitorIndex(containing: Rect(x: -900, y: 0, width: 800, height: 600)), nil)
    }
}
