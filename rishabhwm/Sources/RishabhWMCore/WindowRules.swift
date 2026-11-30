/// What rishabhwm does with a window it finds.
public enum WindowKind: Equatable {
    case tiled
    case floating
    /// Left alone entirely: notification banners, toasts, popups, always-on-top panels.
    case ignored
}

public enum ButtonState: Equatable {
    case missing
    case disabled
    case enabled
}

/// What Accessibility and WindowServer say about a window.
public struct WindowTraits: Equatable {
    public let bundleID: String?
    public let subrole: String?
    /// WindowServer layer: 0 for normal windows. Banners, popups and floating panels sit higher.
    public let layer: Int?
    public let hasCloseButton: Bool
    public let hasMinimizeButton: Bool
    public let hasZoomButton: Bool
    public let fullscreenButton: ButtonState
    public let isFocused: Bool

    public init(
        bundleID: String?,
        subrole: String?,
        layer: Int?,
        hasCloseButton: Bool,
        hasMinimizeButton: Bool,
        hasZoomButton: Bool,
        fullscreenButton: ButtonState,
        isFocused: Bool
    ) {
        self.bundleID = bundleID
        self.subrole = subrole
        self.layer = layer
        self.hasCloseButton = hasCloseButton
        self.hasMinimizeButton = hasMinimizeButton
        self.hasZoomButton = hasZoomButton
        self.fullscreenButton = fullscreenButton
        self.isFocused = isFocused
    }
}

/// AeroSpace's window heuristics (`isWindowHeuristic` / `isDialogHeuristic`), trimmed to what
/// rishabhwm needs. Apps mark plenty of in-app banners and popups as standard windows, so the
/// subrole alone would tile them.
public enum WindowRules {
    static let standardSubrole = "AXStandardWindow"

    /// Apps whose real windows can lack a working fullscreen button (hidden title bars, or a
    /// fullscreen button that turns on late), so they are tiled anyway.
    static let tiledWithoutFullscreenButton: Set<String> = [
        "com.google.Chrome",
        "com.apple.ActivityMonitor",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "org.qutebrowser.qutebrowser",
        "com.googlecode.iterm2",
        "org.gnu.Emacs",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.vscodium",
        "com.valvesoftware.steam",
        "org.gimp.gimp-2.10",
    ]

    static let ghostty = "com.mitchellh.ghostty"

    public static func kind(of window: WindowTraits) -> WindowKind {
        guard window.subrole == standardSubrole else { return .ignored }
        // Banners and popups float above normal windows. Unknown layer (list unavailable): trust AX.
        if let layer = window.layer, layer != 0 { return .ignored }
        let hasButtons = window.hasCloseButton || window.hasMinimizeButton || window.hasZoomButton
            || window.fullscreenButton != .missing
        if !hasButtons, !window.isFocused { return .ignored }
        return isDialog(window) ? .floating : .tiled
    }

    /// Windows without a working fullscreen button aren't meant to be big: settings panes,
    /// copy-progress dialogs, About windows, calculators.
    private static func isDialog(_ window: WindowTraits) -> Bool {
        guard window.fullscreenButton != .enabled else { return false }
        guard let bundleID = window.bundleID else { return true }
        if bundleID == ghostty { return window.hasCloseButton }
        return !tiledWithoutFullscreenButton.contains(bundleID)
    }
}
