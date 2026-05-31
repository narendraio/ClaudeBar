import AppKit

/// Thin wrapper around the private DFRFoundation / NSTouchBar SPI that lets a
/// third-party app place a persistent item in the Touch Bar Control Strip
/// (the right-hand region next to volume/brightness) and present a
/// system-modal Touch Bar. Same approach used by Pock / MTMR / BetterTouchTool.
///
/// All of these were probed at runtime on macOS 26 (MacBookPro17,1) and exist.
/// Calls degrade to no-ops if a symbol/selector is ever missing.
enum ControlStrip {
    private static let dfr = dlopen(
        "/System/Library/PrivateFrameworks/DFRFoundation.framework/Versions/A/DFRFoundation",
        RTLD_NOW)

    private typealias SetPresenceFn = @convention(c) (CFString, ObjCBool) -> Void
    private typealias CloseBoxFn = @convention(c) (ObjCBool) -> Void

    /// Show/hide a registered item in the Control Strip.
    static func setPresence(_ id: NSTouchBarItem.Identifier, visible: Bool) {
        guard let dfr, let sym = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier")
        else { return }
        unsafeBitCast(sym, to: SetPresenceFn.self)(id.rawValue as CFString, ObjCBool(visible))
    }

    /// Whether the system-modal Touch Bar draws a close (✕) box on the left.
    static func showsCloseBox(_ visible: Bool) {
        guard let dfr, let sym = dlsym(dfr, "DFRSystemModalShowsCloseBoxWhenFrontMost")
        else { return }
        unsafeBitCast(sym, to: CloseBoxFn.self)(ObjCBool(visible))
    }

    /// Register an item so it can live in the Control Strip.
    static func addSystemTrayItem(_ item: NSTouchBarItem) {
        _ = (NSTouchBarItem.self as AnyObject)
            .perform(NSSelectorFromString("addSystemTrayItem:"), with: item)
    }

    /// Present `bar` as a system-modal Touch Bar, anchored to the tray item.
    static func presentModal(_ bar: NSTouchBar, for id: NSTouchBarItem.Identifier) {
        let sel = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
        _ = (NSTouchBar.self as AnyObject).perform(sel, with: bar, with: id.rawValue)
    }

    /// Tear down a presented system-modal Touch Bar.
    static func dismissModal(_ bar: NSTouchBar) {
        _ = (NSTouchBar.self as AnyObject)
            .perform(NSSelectorFromString("dismissSystemModalTouchBar:"), with: bar)
    }
}
