import RishabhWMCore

private func traits(
    bundleID: String? = "com.example.app",
    subrole: String? = "AXStandardWindow",
    layer: Int? = 0,
    buttons: Bool = true,
    fullscreen: ButtonState = .enabled,
    focused: Bool = false
) -> WindowTraits {
    WindowTraits(
        bundleID: bundleID,
        subrole: subrole,
        layer: layer,
        hasCloseButton: buttons,
        hasMinimizeButton: buttons,
        hasZoomButton: buttons,
        fullscreenButton: fullscreen,
        isFocused: focused
    )
}

func windowRulesTests() {
    test("a normal window with a fullscreen button tiles") {
        expectEqual(WindowRules.kind(of: traits()), .tiled)
    }

    test("dialogs, sheets and unknown subroles are left alone") {
        expectEqual(WindowRules.kind(of: traits(subrole: "AXDialog")), .ignored)
        expectEqual(WindowRules.kind(of: traits(subrole: nil)), .ignored)
    }

    test("a standard window above the normal layer (banner, toast) is left alone") {
        expectEqual(WindowRules.kind(of: traits(layer: 3)), .ignored)
        expectEqual(WindowRules.kind(of: traits(layer: 101)), .ignored)
    }

    test("an unknown layer falls back to the Accessibility checks") {
        expectEqual(WindowRules.kind(of: traits(layer: nil)), .tiled)
    }

    test("a button-less standard window is left alone unless it has focus") {
        expectEqual(WindowRules.kind(of: traits(buttons: false, fullscreen: .missing)), .ignored)
        expectEqual(WindowRules.kind(of: traits(buttons: false, fullscreen: .missing, focused: true)), .floating)
    }

    test("a window without a working fullscreen button floats") {
        expectEqual(WindowRules.kind(of: traits(fullscreen: .missing)), .floating)
        expectEqual(WindowRules.kind(of: traits(fullscreen: .disabled)), .floating)
        expectEqual(WindowRules.kind(of: traits(bundleID: nil, fullscreen: .missing)), .floating)
    }

    test("terminals and editors with hidden title bars still tile") {
        expectEqual(WindowRules.kind(of: traits(bundleID: "net.kovidgoyal.kitty", fullscreen: .missing)), .tiled)
        expectEqual(WindowRules.kind(of: traits(bundleID: "com.microsoft.VSCode", fullscreen: .disabled)), .tiled)
        expectEqual(WindowRules.kind(of: traits(bundleID: "com.google.Chrome", fullscreen: .disabled)), .tiled)
    }

    test("Ghostty floats only its dialogs (close button, no fullscreen button)") {
        let ghostty = "com.mitchellh.ghostty"
        expectEqual(WindowRules.kind(of: traits(bundleID: ghostty, fullscreen: .missing)), .floating)
        let bare = WindowTraits(
            bundleID: ghostty, subrole: "AXStandardWindow", layer: 0, hasCloseButton: false,
            hasMinimizeButton: true, hasZoomButton: false, fullscreenButton: .missing, isFocused: false
        )
        expectEqual(WindowRules.kind(of: bare), .tiled)
    }
}
