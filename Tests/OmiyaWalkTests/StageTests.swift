import XCTest
import OmiyaWalkCore

final class StageTests: XCTestCase {
    func testStartsInOkinawaAndEndsInHokkaido() {
        XCTAssertEqual(JapanStages.all.count, 47)
        XCTAssertEqual(JapanStages.all.first?.name, "沖縄")
        XCTAssertEqual(JapanStages.all.first?.code, 47)
        XCTAssertEqual(JapanStages.all.last?.name, "北海道")
        XCTAssertEqual(Set(JapanStages.all.map(\.code)), Set(1...47))
    }

    func testLengthIsSquareRootOfAreaAtOneSixteenth() {
        // Osaka: √1905.26 / 16 ≈ 2.728 km ≈ 13,640 steps of 20 cm.
        let osaka = JapanStages.all.first { $0.name == "大阪" }!
        XCTAssertEqual(osaka.steps, 13_640)
        let hokkaido = JapanStages.all.last!
        XCTAssertEqual(Double(hokkaido.steps) / 5000, 18.05, accuracy: 0.01)
        XCTAssertEqual(JapanStages.all.max { $0.steps < $1.steps }, hokkaido, "Hokkaido is the longest")
    }

    func testPositionMovesOnAtEachStageEnd() {
        let okinawa = JapanStages.all[0].steps
        let start = JapanStages.position(steps: 0)
        XCTAssertEqual([start.index, start.stepsIn, start.cleared], [0, 0, 0])
        XCTAssertEqual(JapanStages.position(steps: okinawa - 1).index, 0)
        let next = JapanStages.position(steps: okinawa)
        XCTAssertEqual(next.stage.name, "鹿児島")
        XCTAssertEqual(next.stepsIn, 0)
        XCTAssertEqual(next.cleared, 1)
    }

    func testStaysInHokkaidoWhenEverythingIsWalked() {
        let total = JapanStages.all.reduce(0) { $0 + $1.steps }
        XCTAssertFalse(JapanStages.position(steps: total - 1).isAllCleared)
        let end = JapanStages.position(steps: total + 10_000)
        XCTAssertTrue(end.isAllCleared)
        XCTAssertEqual(end.stage.name, "北海道")
        XCTAssertEqual(end.fraction, 1)
    }
}
