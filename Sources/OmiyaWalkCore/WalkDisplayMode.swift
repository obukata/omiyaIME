import Foundation

/// How Omiya shows on screen (W-27). The input method keeps counting steps and digging in every mode,
/// so switching back later picks the walk up where it is.
public enum WalkDisplayMode: String, CaseIterable, Sendable {
    /// Omiya on the desktop, as the walk was designed.
    case pet
    /// Only a small icon and the distance in the menu bar.
    case menuBar
    /// Nothing on screen.
    case hidden

    public var title: String {
        switch self {
        case .pet: "おみや君を出す"
        case .menuBar: "メニューバーだけに出す"
        case .hidden: "出さない"
        }
    }
}

/// The walk settings shared by the input method (which offers the choice in its input menu) and the
/// program that shows Omiya. Both run as the same user, so one preferences domain serves both.
public struct WalkSettings {
    public static let suiteName = "jp.omiyaime.walk"
    private static let displayModeKey = "displayMode"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults? = UserDefaults(suiteName: WalkSettings.suiteName)) {
        self.defaults = defaults ?? .standard
    }

    /// Omiya on the desktop unless chosen otherwise.
    public var displayMode: WalkDisplayMode {
        get { defaults.string(forKey: Self.displayModeKey).flatMap(WalkDisplayMode.init(rawValue:)) ?? .pet }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.displayModeKey) }
    }
}

/// Compares one reading of the walk with the one before, so every display reacts to the same things.
/// The first reading only sets the starting point: nothing plays for what happened while nobody watched.
public struct WalkWatcher: Sendable {
    public struct Changes: Equatable, Sendable {
        /// Omiya took steps since the last reading.
        public var walked = false
        /// He dug; the treasure id, or nil inside when nothing turned up.
        public var dug: String?? = nil
        /// He walked into the next prefecture.
        public var enteredStage: Stage?
        public init(walked: Bool = false, dug: String?? = nil, enteredStage: Stage? = nil) {
            self.walked = walked
            self.dug = dug
            self.enteredStage = enteredStage
        }
    }

    private var last: WalkProgress?

    public init() {}

    public mutating func read(_ progress: WalkProgress) -> Changes {
        defer { last = progress }
        guard let last else { return Changes() }
        var changes = Changes()
        changes.walked = progress.steps > last.steps
        if progress.digCount > last.digCount { changes.dug = .some(progress.lastFind) }
        let stage = JapanStages.position(steps: progress.steps)
        if stage.index > JapanStages.position(steps: last.steps).index { changes.enteredStage = stage.stage }
        return changes
    }
}
