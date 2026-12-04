import XCTest
import OmiyaWalkCore

final class WalkDisplayTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "omiya-walk-test-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func testDisplayModeDefaultsToThePetAndIsRemembered() {
        let defaults = freshDefaults()
        XCTAssertEqual(WalkSettings(defaults: defaults).displayMode, .pet)
        WalkSettings(defaults: defaults).displayMode = .menuBar
        XCTAssertEqual(WalkSettings(defaults: defaults).displayMode, .menuBar)
        WalkSettings(defaults: defaults).displayMode = .hidden
        XCTAssertEqual(WalkSettings(defaults: defaults).displayMode, .hidden)
        defaults.set("something else", forKey: "displayMode")
        XCTAssertEqual(WalkSettings(defaults: defaults).displayMode, .pet)
    }

    func testFirstReadingOnlySetsTheStartingPoint() {
        var watcher = WalkWatcher()
        let changes = watcher.read(WalkProgress(steps: 50_000, digCount: 3, lastFind: "treasure_1"))
        XCTAssertEqual(changes, WalkWatcher.Changes())
    }

    func testNoticesStepsDigsAndTheNextPrefecture() {
        var watcher = WalkWatcher()
        let okinawa = JapanStages.all[0].steps
        _ = watcher.read(WalkProgress(steps: okinawa - 1))
        XCTAssertEqual(watcher.read(WalkProgress(steps: okinawa - 1)), WalkWatcher.Changes())

        let next = watcher.read(WalkProgress(steps: okinawa, digCount: 1, lastFind: nil))
        XCTAssertTrue(next.walked)
        XCTAssertEqual(next.dug, .some(nil), "Dug and found nothing")
        XCTAssertEqual(next.enteredStage?.name, "鹿児島")

        let find = watcher.read(WalkProgress(steps: okinawa + 10, digCount: 2, lastFind: "treasure_23"))
        XCTAssertEqual(find.dug, .some("treasure_23"))
        XCTAssertNil(find.enteredStage)
    }
}
