import Foundation

/// Where the walk's pictures and sounds are. Inside the app made by `Scripts/build-app.sh` they sit in
/// Contents/Resources, because a bundle at the app's top level would break its code signature.
/// During development SwiftPM's own lookup finds them next to the build products.
enum WalkResources {
    static let bundleName = "omiyaIME_OmiyaWalk.bundle"

    static let bundle: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(bundleName), let bundle = Bundle(url: url) {
            return bundle
        }
        return Bundle.module
    }()
}
