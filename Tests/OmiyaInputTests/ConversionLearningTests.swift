import Foundation
import XCTest
@testable import OmiyaInput

final class ConversionLearningTests: XCTestCase {
    func testChosenCandidateLeadsTheNextConversion() {
        let learning = MemoryLearning()
        var session = typed("kyoutenki", learning: learning)
        _ = session.handle(.space)
        _ = session.handle(.space)
        _ = session.handle(.nextCandidate)   // 京
        XCTAssertTrue(session.handle(.enter) == .commit("京天気"))

        var next = typed("kyoutenki", learning: learning)
        let first = presentation(next.handle(.space))
        XCTAssertTrue(first?.text == "京天気")
        XCTAssertTrue(presentation(next.handle(.space))?.visibleCandidates == ["京", "今日", "きょう"])
    }

    func testSymbolsAreLearnedLikeKanji() {
        let learning = MemoryLearning()
        var session = typed("/", learning: learning)
        _ = session.handle(.space)
        _ = session.handle(.space)
        XCTAssertTrue(session.selectCandidate("…", confirm: true) == .commit("…"))

        var next = typed("/", learning: learning)
        XCTAssertTrue(presentation(next.handle(.space))?.text == "…")
    }

    func testKeepingTheFirstCandidateStoresNothingNew() {
        let learning = MemoryLearning()
        var session = typed("kyoutenki", learning: learning)
        _ = session.handle(.space)
        _ = session.handle(.enter)
        XCTAssertEqual(learning.data.entries, [])
    }

    func testDictionaryColumnPicksAreNotLearned() {
        let learning = MemoryLearning()
        var session = typed("kyoutenki", learning: learning, dictionary: ["登録語"])
        _ = session.handle(.space)
        _ = session.handle(.tab)
        XCTAssertTrue(session.handle(.enter) == .commit("登録語天気"))
        XCTAssertEqual(learning.data.preferred(for: "きょう"), [])
    }

    func testCancelledConversionIsNotLearned() {
        let learning = MemoryLearning()
        var session = typed("kyoutenki", learning: learning)
        _ = session.handle(.space)
        _ = session.handle(.space)
        _ = session.handle(.nextCandidate)
        _ = session.handle(.escape)
        _ = session.handle(.escape)
        XCTAssertEqual(learning.data.entries, [])
    }

    func testRecencyAndLimits() {
        var data = ConversionLearning()
        XCTAssertFalse(data.record(reading: "よみ", phrase: "読み", wasFirst: true))
        XCTAssertTrue(data.record(reading: "よみ", phrase: "黄泉", wasFirst: false))
        XCTAssertTrue(data.record(reading: "よみ", phrase: "読み", wasFirst: true))
        XCTAssertEqual(data.preferred(for: "よみ"), ["読み", "黄泉"])
        for index in 0..<(ConversionLearning.maxPhrasesPerReading + 2) {
            data.record(reading: "よみ", phrase: "語\(index)", wasFirst: false)
        }
        XCTAssertEqual(data.preferred(for: "よみ").count, ConversionLearning.maxPhrasesPerReading)
        XCTAssertEqual(data.preferred(for: "よみ").first, "語6")

        for index in 0..<ConversionLearning.maxReadings {
            data.record(reading: "かな\(index)", phrase: "仮名", wasFirst: false)
        }
        XCTAssertEqual(data.entries.count, ConversionLearning.maxReadings)
        XCTAssertEqual(data.preferred(for: "よみ"), [], "The least recently used reading is forgotten")
        XCTAssertEqual(ConversionLearning.order(["a", "b", "c"], preferred: ["x", "c"]), ["c", "a", "b"])
    }

    func testFileKeepsLearningAndHonoursOffResetAndExport() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "learning.json")

        let file = ConversionLearningFile(location: url)
        file.record(reading: "てすと", phrase: "試験", wasFirst: false)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(ConversionLearningFile(location: url).preferred(for: "てすと"), ["試験"])

        let exported = try JSONDecoder().decode([ConversionLearning.Entry].self, from: file.exportData())
        XCTAssertEqual(exported, [ConversionLearning.Entry(reading: "てすと", phrases: ["試験"])])

        file.isEnabled = false
        XCTAssertEqual(file.preferred(for: "てすと"), [])
        file.record(reading: "べつ", phrase: "別", wasFirst: false)
        file.isEnabled = true
        XCTAssertEqual(file.preferred(for: "てすと"), ["試験"], "Turning learning off keeps what was learned")
        XCTAssertEqual(file.preferred(for: "べつ"), [])

        try file.reset()
        XCTAssertEqual(file.preferred(for: "てすと"), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(ConversionLearningFile(location: url).learning.entries, [])
    }

    private func typed(_ text: String, learning: MemoryLearning, dictionary: [String] = []) -> InputSession {
        var session = InputSession(converter: LearningFixture(dictionary: dictionary), learning: learning)
        for letter in text { _ = session.handle(.text(String(letter))) }
        return session
    }

    private func presentation(_ action: InputSession.Action) -> ConversionPresentation? {
        guard case .markConversion(let value) = action else {
            XCTFail("Expected marked conversion")
            return nil
        }
        return value
    }
}

private final class MemoryLearning: CandidateLearning {
    var data = ConversionLearning()
    func preferred(for reading: String) -> [String] { data.preferred(for: reading) }
    func record(reading: String, phrase: String, wasFirst: Bool) {
        data.record(reading: reading, phrase: phrase, wasFirst: wasFirst)
    }
}

private struct LearningFixture: KanaKanjiConverter {
    let dictionary: [String]

    func convert(_ reading: String, segmentLengths: [Int]?) -> [ConversionSegment]? {
        if reading == "・" { return [ConversionSegment(reading: "・", candidates: ["・", "！？", "…"])] }
        return [ConversionSegment(reading: "きょう", candidates: ["今日", "京"], userCandidates: dictionary),
                ConversionSegment(reading: "てんき", candidates: ["天気", "転機"])]
    }
}
