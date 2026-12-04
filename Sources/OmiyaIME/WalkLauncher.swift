import AppKit

/// Starts the program that shows Omiya (`Contents/Helpers/OmiyaWalk.app`, W-27). The input method
/// only counts steps; drawing him in a separate program keeps typing safe from anything that goes
/// wrong in the walk. Opening it again while it runs does nothing, so this is safe to call often.
@MainActor
enum WalkLauncher {
    static func launch(bundle: Bundle = .main) {
        let app = bundle.bundleURL.appendingPathComponent("Contents/Helpers/OmiyaWalk.app")
        guard FileManager.default.fileExists(atPath: app.path) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, _ in }
    }
}
