# How it works

## Core idea

macOS has no public API for Spaces. Window managers handle that in one of two ways:

- **yabai** drives real Spaces, which requires partly disabling System Integrity Protection.
- **AeroSpace** ignores Spaces and keeps everything on one. Windows on hidden workspaces are parked in a screen corner. That conflicts with native fullscreen, because each fullscreen app gets its own Space.

rishabhwm takes AeroSpace's approach, but only on each display's **home desktop** (its first normal Space):

- Windows on the home desktop are tiled. Windows on hidden workspaces are parked in a corner with 1pt left on screen.
- Native fullscreen windows and windows on other Spaces are never tracked. They are not tiled, moved or hidden.
- The home desktop and the current Space are identified with read-only private SkyLight calls (`SLSGetActiveSpace`, `SLSCopyManagedDisplaySpaces`, `SLSCopySpacesForWindows`). These work with SIP fully enabled. If Apple removes them, rishabhwm falls back to the Accessibility `AXFullScreen` attribute.

### Fullscreen flow

```
⌥C pressed
  │
  ├─ on home desktop? ── yes ─▶ show workspace C, focus its last window
  │
  └─ no (fullscreen app in front)
        │
        ├─ only workspace keys and ⌥Tab are allowed; everything else is ignored
        ├─ show workspace C on the home desktop
        └─ focus C's last window, or the invisible "anchor" window if C is empty
             └─▶ macOS switches to the Space holding that window: the home desktop
```

The **anchors** are 1×1 transparent windows, one on each display's home desktop. Focusing one is how rishabhwm gets you out of a fullscreen app when the target workspace has no windows. It also takes keyboard focus away from windows that were just hidden.

- When a window enters native fullscreen, rishabhwm sees the Space change and forgets the window. The rest of the workspace reflows.
- When it leaves fullscreen and returns to the home desktop, a rescan adopts it again, back on the workspace it left.

## Which windows are managed

Apps mark plenty of in-app banners and popups as standard windows, so the subrole alone isn't enough. `WindowRules` uses AeroSpace's heuristics:

| Window | What happens |
|---|---|
| Not a standard window (dialog, sheet, panel) | Left alone |
| Above the normal WindowServer layer (notification banners, toasts, always-on-top panels) | Left alone |
| No close, minimize, zoom or fullscreen button, and not focused | Left alone |
| No working fullscreen button (settings panes, About windows, copy progress) | Floats |
| Everything else | Tiles |

Terminals and editors that can hide their title bar (kitty, iTerm2, Alacritty, WezTerm, VS Code, Emacs…), Chrome and Activity Monitor tile even without a fullscreen button.

## Keeping track of windows

- A window that leaves for a while (minimized, app hidden with `⌘H`, native fullscreen, another Space) is forgotten, but its workspace is remembered. When it comes back it returns to that workspace, not the focused one.
- An app that doesn't answer a rescan (busy, launching) keeps its windows. A slow reply is not "no windows".
- Windows that no longer exist in the WindowServer list are dropped even if the app never sent "destroyed", so a closed window never leaves a dead tile behind.
- Closing, minimizing or hiding the focused window makes macOS focus some other window, often one parked on a hidden workspace. rishabhwm waits 0.15s to see whether the old window went away; if so it keeps you on the current workspace instead of jumping.
- If an app resizes its own window right after rishabhwm moved it (apps restore their saved frame while launching), the frame is checked again once the move's echoes are over and put back on its tile.

## Layout model

Each workspace holds a tree, like AeroSpace's:

- **Containers** have an orientation (horizontal/vertical) and a layout (tiles/accordion). Each child has a `weight` that sets its share of the container.
- **Leaves** are windows.
- Floating windows are kept in a separate list on the workspace.

After every edit, the tree is normalized:
- empty containers are dropped,
- single-child containers are flattened,
- a child container with the same orientation and layout as its parent is merged into the parent.

Commands are pure functions `World → World`:

| Command | What it does to the tree |
|---|---|
| move | Swaps with a sibling, steps into a sibling container, or pops out to the nearest ancestor running in that direction. If no ancestor runs that way, the root is wrapped in a new container. |
| focus | Climbs to the nearest ancestor with a neighbor in that direction, then picks that branch's window closest to the current one. |
| join-with | Wraps the window and its neighbor in a container of the opposite orientation. |
| resize | Changes the window's weight so its size changes by exactly N points. |

## Event handling

Nothing polls. Everything is driven by events:

| Source | Events |
|---|---|
| `AXObserver` per app | window created, focused window changed |
| `AXObserver` per window | destroyed, moved, resized, minimized |
| `NSWorkspace` | app launched / terminated / activated / hidden / unhidden, active Space changed |
| `NSApplication` | screen configuration changed |
| Carbon `RegisterEventHotKey` | hotkeys (no Input Monitoring, no event tap) |
| `CGWindowListCopyWindowInfo` (read on focus changes and rescans) | which windows still exist, and their layer |

Frames are only set when they differ from the last frame rishabhwm applied. Tiled windows dragged or resized by hand snap back once the mouse is released.

## Applying a layout fast

Every Accessibility call is a blocking round trip to the window's app, so `WindowMover` keeps them off the main thread:

- **One serial queue per app.** Apps move their windows in parallel. A slow or hung app only delays itself, never the other apps or the next hotkey.
- **Latest move wins.** A window's queued move is dropped if a newer one for the same window arrives first, so mashing workspace keys only applies the final layout.
- **Position-only moves.** Parking and unparking never change a window's size, so they set the position alone: one call instead of four, and the app doesn't re-layout or redraw.
- **Show before hide.** The focused window moves in first, then the rest of the new workspace, and the old workspace is parked last, so a switch never flashes an empty desktop.
- **No echo.** The moved/resized notifications our own moves trigger are ignored for 0.5s instead of each scheduling a snap-back check.

## Code map

```
Sources/RishabhWMCore/       pure Swift, no AppKit, immutable values
  Geometry.swift             Rect, Orientation, Direction
  Node.swift                 layout tree
  TreeEdit.swift             insert / remove / normalize
  TreeMoves.swift            move, join, layout toggles, resize, flatten
  TreeLayout.swift           tree -> frames (tiles, accordion, gaps)
  Navigation.swift           directional focus
  Workspace.swift            one workspace: tree + floating + focus memory
  World.swift                all workspaces + monitors
  WorldWindows.swift         window add/remove/focus
  WorldDisplays.swift        displays plugged in / unplugged, pins, drag between displays
  Command.swift              hotkey commands as World -> World
  WorldFocus.swift           directional focus, wrapping, display-to-display commands
  Placement.swift            World -> tiled / floating / hidden per window
  WindowRules.swift          tile / float / ignore a window (AeroSpace heuristics)
  Keymap.swift               AeroSpace default bindings
  Config.swift               TOML-subset parser
  ConfigWriter.swift         Config -> TOML (settings window)

Sources/rishabhwm/           macOS integration
  main.swift                 app delegate, permission wait, signal handling
  Controller*.swift          event handling, window tracking, focus, applying layout, hotkey actions
  AX.swift                   Accessibility wrappers
  WindowServer.swift         CoreGraphics window list (alive windows, layers)
  WindowMover.swift          per-app background queues for AX window moves
  AppObserver.swift          AXObserver per app
  SkyLight.swift             Space detection, window focus across Spaces
  HotKeys.swift              Carbon hotkeys
  Anchors.swift              invisible home-desktop windows
  Screens.swift              displays, coordinate conversion, parking spots
  StatusBar.swift            menu bar item
  SettingsWindow.swift       SwiftUI settings window
  SettingsModel.swift        editable config behind it
  ConfigStore.swift          config file location and defaults

Tests/core-tests/            unit tests for RishabhWMCore
scripts/                     build, install, uninstall, test
```

## Lifecycle

- `scripts/install.sh` builds `~/Applications/rishabhwm.app`, signed with a stable local certificate, as a menu-bar-only app. It also installs the LaunchAgent `com.rishabh.rishabhwm` with `RunAtLoad` and `KeepAlive { SuccessfulExit = false }`:
  - rishabhwm starts at login.
  - It restarts after a crash.
  - Quitting from the menu (a clean exit) keeps it off until next login.
- On quit, `SIGTERM`, `SIGINT` or `SIGHUP`, every parked window is moved back on screen.
- If it crashes instead, the relaunch adopts all windows again, so nothing stays lost.
