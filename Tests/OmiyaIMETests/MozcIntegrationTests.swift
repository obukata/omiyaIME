import Foundation
import XCTest
import OmiyaInput
@testable import OmiyaIME

final class MozcIntegrationTests: XCTestCase {
    func testPackagedConverterHandlesConversionAndResize() throws {
        guard let path = ProcessInfo.processInfo.environment["OMIYAIME_TEST_BUNDLE"] else {
            throw XCTSkip("Set OMIYAIME_TEST_BUNDLE to a development app with Mozc.")
        }
        let bundle = try XCTUnwrap(Bundle(path: path))
        let converter = try XCTUnwrap(MozcConverter(bundle: bundle))
        let reading = "きょうはいいてんきです"
        let original = try XCTUnwrap(converter.convert(reading, segmentLengths: nil))
        XCTAssertGreaterThanOrEqual(original.count, 2)
        guard original.count >= 2 else { return }

        XCTAssertTrue(original.map(\.reading).joined() == reading)
        XCTAssertTrue(original.flatMap(\.candidates).contains { $0.contains("今日") })
        let repeated = try XCTUnwrap(converter.convert(reading, segmentLengths: nil))
        XCTAssertTrue(repeated.map(\.candidates) == original.map(\.candidates))

        var lengths = original.map { $0.reading.unicodeScalars.count }
        lengths[0] += 1
        lengths[1] -= 1
        lengths.removeAll { $0 == 0 }
        let resized = try XCTUnwrap(converter.convert(reading, segmentLengths: lengths))
        XCTAssertEqual(resized.map { $0.reading.unicodeScalars.count }, lengths)

        var session = InputSession(converter: converter)
        for letter in "kyouhaiitenkidesu" { _ = session.handle(.text(String(letter))) }
        guard case .markConversion(let first) = session.handle(.space) else {
            XCTFail("An explicit conversion should mark the text")
            return
        }
        XCTAssertTrue(first.visibleCandidates.isEmpty)
        guard case .markConversion(let listed) = session.handle(.space) else {
            XCTFail("A second Space should show candidates")
            return
        }
        XCTAssertFalse(listed.visibleCandidates.isEmpty)
        XCTAssertTrue(session.handle(.enter) == .commit(listed.text))

        let entry = UserDictionaryEntry(reading: reading, phrase: "検証用の優先語")
        let withDictionary = UserDictionaryConverter(base: converter, entries: { [entry] })
        var dictionarySession = InputSession(converter: withDictionary)
        for letter in "kyouhaiitenkidesu" { _ = dictionarySession.handle(.text(String(letter))) }
        guard case .markConversion(let registered) = dictionarySession.handle(.space) else {
            XCTFail("The registered entry should convert")
            return
        }
        // The whole reading stays one segment; the registered word waits in the dictionary column.
        XCTAssertTrue(registered.text != entry.phrase)
        XCTAssertEqual(registered.selection, 0..<registered.text.utf16.count)
        guard case .markConversion(let dictionary) = dictionarySession.handle(.tab) else {
            return XCTFail("Tab should move to the dictionary column")
        }
        XCTAssertTrue(dictionary.dictionaryCandidates == [entry.phrase])
        XCTAssertFalse(dictionary.visibleCandidates.contains(entry.phrase))
        XCTAssertTrue(dictionary.text == entry.phrase)
        XCTAssertTrue(dictionarySession.handle(.enter) == .commit(entry.phrase))
    }

    func testNumberFormsAreOfferedWithoutLatinForms() throws {
        guard let path = ProcessInfo.processInfo.environment["OMIYAIME_TEST_BUNDLE"] else {
            throw XCTSkip("Set OMIYAIME_TEST_BUNDLE to a development app with Mozc.")
        }
        let converter = try XCTUnwrap(MozcConverter(bundle: try XCTUnwrap(Bundle(path: path))))
        var session = InputSession(converter: converter)
        _ = session.handle(.text("1"))
        _ = session.handle(.space)
        guard case .markConversion(let one) = session.handle(.space) else {
            return XCTFail("A second Space should show candidates")
        }
        XCTAssertEqual(one.visibleCandidates.first, "１")
        for form in ["①", "一", "壱", "１", "1"] {
            XCTAssertTrue(one.visibleCandidates.contains(form), "\(form) in \(one.visibleCandidates)")
        }
        // Roman numerals count as Latin letters and stay out (2026-11-30 user answer).
        XCTAssertFalse(one.visibleCandidates.contains("Ⅰ"))
        XCTAssertFalse(one.visibleCandidates.contains("ⅰ"))
        XCTAssertFalse(one.visibleCandidates.contains { $0.range(of: #"\p{Latin}"#, options: .regularExpression) != nil })
    }

    func testSymbolsAreOfferedAfterRegularCandidatesWithoutEmoji() throws {
        guard let path = ProcessInfo.processInfo.environment["OMIYAIME_TEST_BUNDLE"] else {
            throw XCTSkip("Set OMIYAIME_TEST_BUNDLE to a development app with Mozc.")
        }
        let converter = try XCTUnwrap(MozcConverter(bundle: try XCTUnwrap(Bundle(path: path))))
        var session = InputSession(converter: converter)
        for letter in "enn" { _ = session.handle(.text(String(letter))) }
        _ = session.handle(.space)
        guard case .markConversion(let yen) = session.handle(.space) else {
            XCTFail("A second Space should show candidates")
            return
        }
        XCTAssertNotEqual(yen.visibleCandidates.first, "¥")
        XCTAssertTrue(yen.visibleCandidates.contains("¥"))

        var weather = InputSession(converter: converter)
        for letter in "tenki" { _ = weather.handle(.text(String(letter))) }
        _ = weather.handle(.space)
        guard case .markConversion(let listed) = weather.handle(.space) else {
            XCTFail("A second Space should show candidates")
            return
        }
        XCTAssertFalse(listed.visibleCandidates.contains("☔"))
    }

    func testMixedEnglishAndKanaReadingConverts() throws {
        guard let path = ProcessInfo.processInfo.environment["OMIYAIME_TEST_BUNDLE"] else {
            throw XCTSkip("Set OMIYAIME_TEST_BUNDLE to a development app with Mozc.")
        }
        let converter = try XCTUnwrap(MozcConverter(bundle: try XCTUnwrap(Bundle(path: path))))
        var session = InputSession(converter: converter)
        for key in "IME" { _ = session.handle(.text(String(key))) }
        _ = session.switchModeByKey(to: .japanese)
        for key in "nokikai" { _ = session.handle(.text(String(key))) }
        guard case .markConversion(let converted) = session.handle(.space) else {
            return XCTFail("Mixed text should convert")
        }
        XCTAssertTrue(converted.text.hasPrefix("IME"), converted.text)
        XCTAssertTrue(converted.text.contains("機会"), converted.text)
    }
}
