import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Accessory: lives in the menu bar, no Dock icon, can still become active
// so the Touch Bar surfaces on hardware that has one.
app.setActivationPolicy(.accessory)
app.run()
