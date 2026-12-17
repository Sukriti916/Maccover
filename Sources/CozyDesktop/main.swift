import AppKit

// LSUIElement keeps CozyDesktop out of the Dock. The delegate is retained for
// the lifetime of NSApplication.run().
let cozyApplication = NSApplication.shared
let cozyDelegate = AppDelegate()
cozyApplication.delegate = cozyDelegate
cozyApplication.setActivationPolicy(.accessory)
cozyApplication.run()
