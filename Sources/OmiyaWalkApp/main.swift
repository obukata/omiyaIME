import AppKit
import OmiyaWalk

// おみや君のお散歩 (the released display). The input method starts it and counts the steps; this
// program only shows Omiya the way the settings say (W-27). It has no Dock icon and no main menu.

@MainActor
final class WalkAppDelegate: NSObject, NSApplicationDelegate {
    private var display: WalkDisplay?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let display = WalkDisplay()
        display.start()
        self.display = display
    }
}

let app = NSApplication.shared
let delegate = WalkAppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
