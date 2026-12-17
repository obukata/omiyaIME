import Foundation

public protocol KanaKanjiConverter {
    func convert(_ reading: String, segmentLengths: [Int]?) -> [ConversionSegment]?
}

public struct ConversionSegment: Decodable {
    public let reading: String
    public let candidates: [String]
    public let userCandidates: [String]

    public init(reading: String, candidates: [String], userCandidates: [String] = []) {
        self.reading = reading
        self.candidates = candidates
        self.userCandidates = userCandidates
    }

    private enum CodingKeys: String, CodingKey { case reading, candidates }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.container(keyedBy: CodingKeys.self)
        self.init(reading: try value.decode(String.self, forKey: .reading),
                  candidates: try value.decode([String].self, forKey: .candidates))
    }
}

public struct ConversionPresentation: Equatable, Sendable {
    public let text: String
    public let selection: Range<Int>
    /// The standard column (converter candidates); empty until the list is shown.
    public let visibleCandidates: [String]
    public let selectedCandidate: Int
    /// The dictionary column, shown beside the standard one; empty when no registered word matches.
    public let dictionaryCandidates: [String]
    public let selectedDictionaryCandidate: Int
    /// Whether Tab has moved the selection to the dictionary column.
    public let isDictionaryFocused: Bool

    public init(text: String, selection: Range<Int>, visibleCandidates: [String], selectedCandidate: Int,
                dictionaryCandidates: [String] = [], selectedDictionaryCandidate: Int = 0,
                isDictionaryFocused: Bool = false) {
        self.text = text
        self.selection = selection
        self.visibleCandidates = visibleCandidates
        self.selectedCandidate = selectedCandidate
        self.dictionaryCandidates = dictionaryCandidates
        self.selectedDictionaryCandidate = selectedDictionaryCandidate
        self.isDictionaryFocused = isDictionaryFocused
    }
}

enum CandidatePolicy {
    /// Registered words, shown in their own dictionary column (2026-11-30 user answer).
    static func dictionary(_ segment: ConversionSegment) -> [String] {
        var seen = Set<String>()
        return segment.userCandidates.filter { isAllowedUserPhrase($0) && seen.insert($0).inserted }
    }

    /// The standard column: the converter's candidates only. Registered words are not mixed in;
    /// they have their own column (2026-11-30 user answer).
    static func ranked(_ segment: ConversionSegment) -> [String] {
        var seen = Set<String>()
        let converted = segment.candidates.filter { isAllowed($0) && seen.insert($0).inserted }
        // The reading itself is what the user typed, English letters included (e.g. "IME" typed after Shift).
        // Then the reading itself and its full-/half-width forms, for the rare full-width English or
        // half-width digits (2026-11-27 user request). They come last and never lead.
        let readings = [segment.reading, Self.fullWidth(segment.reading), Self.halfWidth(segment.reading)]
            .filter { isAllowedUserPhrase($0) && seen.insert($0).inserted }
        // Digits typed in Japanese mode are full-width (2026-11-27 user answer), so a reading made only of
        // digits keeps that typed form first; the number forms (① 一 1,000 …) follow (2026-11-30).
        if !segment.reading.isEmpty, segment.reading.unicodeScalars.allSatisfy({ (0xFF10...0xFF19).contains($0.value) }) {
            let all = converted + readings
            return [segment.reading] + all.filter { $0 != segment.reading }
        }
        return converted + readings
    }

    /// ASCII letters, digits and symbols to their full-width forms.
    static func fullWidth(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0x21...0x7E).contains(scalar.value) ? Unicode.Scalar(scalar.value + 0xFEE0) ?? scalar : scalar
        }))
    }

    /// Full-width letters, digits and symbols to ASCII.
    static func halfWidth(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0xFF01...0xFF5E).contains(scalar.value) ? Unicode.Scalar(scalar.value - 0xFEE0) ?? scalar : scalar
        }))
    }

    /// Words the user registered: English text such as an e-mail address is the user's own choice and
    /// allowed (2026-11-27 user answer); emoji stay excluded (R-08).
    static func isAllowedUserPhrase(_ text: String) -> Bool {
        !text.isEmpty && !text.contains(where: isEmoji)
            && !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
    }

    static func isAllowed(_ text: String) -> Bool {
        guard isAllowedUserPhrase(text) else { return false }
        let hasLatin = text.range(of: #"\p{Latin}"#, options: .regularExpression) != nil
        let hasJapanese = text.range(of: #"[\p{Hiragana}\p{Katakana}\p{Han}]"#,
                                     options: .regularExpression) != nil
        return !hasLatin || hasJapanese
    }

    private static func isEmoji(_ character: Character) -> Bool {
        let scalars = Array(character.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            if scalar == "☺" || scalar == "☻" { return true }
            guard scalar.properties.isEmoji else { continue }

            let next = scalars.dropFirst(index + 1).first
            if next == "\u{FE0F}" || next == "\u{20E3}" { return true }
            if scalar.properties.isEmojiPresentation && next != "\u{FE0E}" { return true }
            if scalars.contains("\u{200D}") { return true }
        }
        return false
    }
}

struct ActiveConversion {
    struct Segment {
        let reading: String
        let candidates: [String]
        let dictionary: [String]
        var selected = 0
        var dictionarySelected = 0
        var isDictionaryFocused = false

        var text: String { isDictionaryFocused ? dictionary[dictionarySelected] : candidates[selected] }
        var length: Int { reading.unicodeScalars.count }

        /// Selects `text`, preferring the column that is focused now.
        mutating func select(_ text: String, inDictionary: Bool) -> Bool {
            if inDictionary {
                guard let index = dictionary.firstIndex(of: text) else { return false }
                dictionarySelected = index
            } else {
                guard let index = candidates.firstIndex(of: text) else { return false }
                selected = index
            }
            isDictionaryFocused = inDictionary
            return true
        }
    }

    private(set) var segments: [Segment]
    private(set) var focus = 0
    private(set) var isListVisible = false

    var text: String { segments.map(\.text).joined() }

    /// Choices to learn when committing: standard-column picks only; the dictionary column keeps
    /// its registered order (2026-11-30 user answer).
    var choices: [(reading: String, phrase: String, wasFirst: Bool)] {
        segments.filter { !$0.isDictionaryFocused }.map { ($0.reading, $0.text, $0.selected == 0) }
    }

    var presentation: ConversionPresentation {
        let start = segments[..<focus].reduce(0) { $0 + $1.text.utf16.count }
        let segment = segments[focus]
        return ConversionPresentation(text: text, selection: start..<(start + segment.text.utf16.count),
                                      visibleCandidates: isListVisible ? segment.candidates : [],
                                      selectedCandidate: segment.selected,
                                      dictionaryCandidates: isListVisible ? segment.dictionary : [],
                                      selectedDictionaryCandidate: segment.dictionarySelected,
                                      isDictionaryFocused: segment.isDictionaryFocused)
    }

    /// `preferred` gives learned phrases for a reading (R-15); they lead the standard column only.
    init?(_ result: [ConversionSegment]?, reading: String, lengths: [Int]? = nil,
          preferred: (String) -> [String] = { _ in [] }) {
        guard let result, !result.isEmpty, result.map(\.reading).joined() == reading else { return nil }
        segments = result.map {
            Segment(reading: $0.reading,
                    candidates: ConversionLearning.order(CandidatePolicy.ranked($0), preferred: preferred($0.reading)),
                    dictionary: CandidatePolicy.dictionary($0))
        }
        guard segments.allSatisfy({ !$0.reading.isEmpty && !$0.candidates.isEmpty }),
              lengths == nil || lengths == segments.map(\.length) else { return nil }
    }

    mutating func showList() {
        isListVisible = true
    }

    mutating func moveCandidate(by amount: Int) {
        let segment = segments[focus]
        if segment.isDictionaryFocused {
            let count = segment.dictionary.count
            segments[focus].dictionarySelected = (segment.dictionarySelected + amount + count) % count
        } else {
            let count = segment.candidates.count
            segments[focus].selected = (segment.selected + amount + count) % count
        }
        showList()
    }

    /// Tab: moves between the standard and dictionary columns. Each column keeps its own selection.
    mutating func switchColumn() {
        guard !segments[focus].dictionary.isEmpty else { return }
        segments[focus].isDictionaryFocused.toggle()
        showList()
    }

    mutating func selectCandidate(_ text: String, inDictionary: Bool) -> Bool {
        isListVisible && segments[focus].select(text, inDictionary: inDictionary)
    }

    mutating func moveSegment(by amount: Int) {
        focus = min(max(0, focus + amount), segments.count - 1)
    }

    mutating func resize(by amount: Int, reading: String, converter: any KanaKanjiConverter,
                         preferred: (String) -> [String] = { _ in [] }) {
        var lengths = segments.map(\.length)
        if amount == 1, focus + 1 < lengths.count {
            lengths[focus] += 1
            lengths[focus + 1] -= 1
            if lengths[focus + 1] == 0 { lengths.remove(at: focus + 1) }
        } else if amount == -1, lengths[focus] > 1 {
            lengths[focus] -= 1
            if focus + 1 == lengths.count {
                lengths.append(1)
            } else {
                lengths[focus + 1] += 1
            }
        } else {
            return
        }

        guard let result = Self(converter.convert(reading, segmentLengths: lengths),
                                reading: reading, lengths: lengths, preferred: preferred) else { return }
        var selections: [Int: Segment] = [:]
        var offset = 0
        for segment in segments {
            selections[offset] = segment
            offset += segment.length
        }

        segments = result.segments
        offset = 0
        for index in segments.indices {
            if let old = selections[offset], old.reading == segments[index].reading {
                _ = segments[index].select(old.text, inDictionary: old.isDictionaryFocused)
            }
            offset += segments[index].length
        }
    }
}
