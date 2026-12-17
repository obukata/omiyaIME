public struct InputSession {
    public enum Mode {
        case japanese
        case english
    }

    public enum Key: Equatable {
        case text(String)
        case space
        case enter
        case escape
        case tab
        case delete
        case katakana
        case nextCandidate
        case previousCandidate
        case nextSegment
        case previousSegment
        case expandSegment
        case shrinkSegment
    }

    public enum Action: Equatable {
        case passThrough
        case mark(String)
        case markConversion(ConversionPresentation)
        case commit(String)
        /// Commits the first string, then starts a new marked composition with the second.
        case commitAndMark(String, String)
        /// Commits the string, then lets the application handle the key itself.
        case commitThenPassThrough(String)
        case requestConversion(String)
    }

    public private(set) var mode: Mode = .japanese
    private var romaji = Romaji()
    /// Characters at the start of the reading shown in katakana. Ctrl+K turns the text typed so far
    /// into katakana; later input stays hiragana (2026-12-08 user request).
    private var katakanaPrefix = 0
    private let converter: (any KanaKanjiConverter)?
    private var conversion: ActiveConversion?
    private let learning: (any CandidateLearning)?

    public init(converter: (any KanaKanjiConverter)? = nil, learning: (any CandidateLearning)? = nil) {
        self.converter = converter
        self.learning = learning
    }

    /// Mode change from the system (input menu, or keys macOS handles itself). Pending text is committed,
    /// not discarded: cancelling lost text typed before pressing かな (2026-11-27 report).
    public mutating func changeMode(to mode: Mode) -> Action {
        guard mode != self.mode else { return .passThrough }
        return switchModeByKey(to: mode)
    }

    /// Switches mode (JIS かな / 英数 keys, input menu). Like the standard IME, unconverted text stays
    /// marked so typing continues in the new mode (2026-11-27 user answer); an active conversion is committed.
    public mutating func switchModeByKey(to mode: Mode) -> Action {
        self.mode = mode
        if conversion != nil { return finishComposition() }
        guard !romaji.isEmpty else { return .passThrough }
        if mode == .english { romaji.finalizePending() }
        return .mark(display(romaji.markedText))
    }

    public mutating func finishComposition() -> Action {
        guard !romaji.isEmpty else { return .passThrough }
        let text = conversion?.text ?? display(romaji.resolvedText)
        if let learning, let conversion {
            for choice in conversion.choices {
                learning.record(reading: choice.reading, phrase: choice.phrase, wasFirst: choice.wasFirst)
            }
        }
        reset()
        return .commit(text)
    }

    public mutating func handle(_ key: Key) -> Action {
        guard mode == .japanese else { return romaji.isEmpty ? .passThrough : handleEnglishComposition(key) }

        // Like the macOS Japanese IME: Shift+letter switches to English and continues the marked text.
        if case .text(let text) = key, let scalar = Self.asciiInput(text), (0x41...0x5A).contains(scalar.value) {
            let committed = conversion != nil ? finishComposition() : .passThrough
            mode = .english
            romaji.appendLiteral(text)
            let marked = display(romaji.markedText)
            if case .commit(let previous) = committed { return .commitAndMark(previous, marked) }
            return .mark(marked)
        }

        if conversion != nil {
            switch key {
            case .enter:
                return finishComposition()
            case .escape:
                conversion = nil
                return .mark(display(romaji.markedText))
            case .text(let text):
                guard Self.asciiInput(text) != nil else { return .passThrough }
                // Like the standard IME: typing after a conversion commits it and starts new input.
                guard case .commit(let converted) = finishComposition() else { return .passThrough }
                guard case .mark(let marked) = type(text) else { return .commit(converted) }
                return .commitAndMark(converted, marked)
            case .delete, .katakana:
                conversion = nil
            default:
                return navigateConversion(key)
            }
        }

        switch key {
        case .text(let text):
            return type(text)
        case .space:
            if romaji.isEmpty { return .commit("　") }
            let reading = romaji.resolvedText
            conversion = ActiveConversion(converter?.convert(reading, segmentLengths: nil), reading: reading,
                                          preferred: preferred)
            return conversion.map { .markConversion($0.presentation) } ?? .requestConversion(reading)
        case .enter:
            return finishComposition()
        case .escape:
            return cancelComposition()
        case .delete:
            guard !romaji.isEmpty else { return .passThrough }
            romaji.deleteLast()
            trimKatakana()
            return .mark(display(romaji.markedText))
        case .katakana:
            guard !romaji.isEmpty else { return .passThrough }
            romaji.finalizePending()
            katakanaPrefix = romaji.resolvedText.count
            return .mark(display(romaji.markedText))
        case .tab, .nextCandidate, .previousCandidate, .nextSegment, .previousSegment, .expandSegment, .shrinkSegment:
            // Tab and the arrow keys do nothing while text is marked; passing them on let the app replace
            // or drop the marked text (2026-12-07 user reports: Tab, then ←).
            return romaji.isEmpty ? .passThrough : .mark(display(romaji.markedText))
        }
    }

    public mutating func selectCandidate(_ text: String, inDictionary: Bool = false, confirm: Bool) -> Action {
        guard conversion?.selectCandidate(text, inDictionary: inDictionary) == true else { return .passThrough }
        if confirm { return finishComposition() }
        return conversion.map { .markConversion($0.presentation) } ?? .passThrough
    }

    /// English mode while marked text remains (after Shift+letter or a mode switch mid-input).
    private mutating func handleEnglishComposition(_ key: Key) -> Action {
        switch key {
        case .text(let text) where Self.asciiInput(text) != nil:
            romaji.appendLiteral(text)
        case .space:
            romaji.appendLiteral(" ")
        case .enter:
            return finishComposition()
        case .delete:
            romaji.deleteLast()
            trimKatakana()
        case .escape:
            return cancelComposition()
        case .tab:
            break
        default:
            // Arrows confirm the English text and then move the cursor, so nothing is lost.
            guard case .commit(let text) = finishComposition() else { return .passThrough }
            return .commitThenPassThrough(text)
        }
        return .mark(display(romaji.markedText))
    }

    private mutating func navigateConversion(_ key: Key) -> Action {
        guard var active = conversion else { return .passThrough }
        switch key {
        case .space where !active.isListVisible: active.showList()
        case .space, .nextCandidate: active.moveCandidate(by: 1)
        case .previousCandidate: active.moveCandidate(by: -1)
        // Tab is kept while converting, even with no dictionary column, so no tab lands in the text.
        case .tab: active.switchColumn()
        case .nextSegment: active.moveSegment(by: 1)
        case .previousSegment: active.moveSegment(by: -1)
        case .expandSegment, .shrinkSegment:
            if let converter {
                active.resize(by: key == .expandSegment ? 1 : -1,
                              reading: romaji.resolvedText, converter: converter, preferred: preferred)
            }
        default: return .passThrough
        }
        conversion = active
        return .markConversion(active.presentation)
    }

    private var preferred: (String) -> [String] {
        { [learning] reading in learning?.preferred(for: reading) ?? [] }
    }

    private static func asciiInput(_ text: String) -> Unicode.Scalar? {
        guard text.unicodeScalars.count == 1, let scalar = text.unicodeScalars.first,
              (0x21...0x7E).contains(scalar.value) else { return nil }
        return scalar
    }

    private mutating func type(_ text: String) -> Action {
        guard let scalar = Self.asciiInput(text) else { return .passThrough }

        switch scalar.value {
        case 0x41...0x5A, 0x61...0x7A:
            romaji.appendLetter(Character(text.lowercased()))
        case 0x27 where romaji.pending == "n":
            romaji.appendLetter("'")
        default:
            romaji.appendSymbol(scalar)
        }
        return .mark(display(romaji.markedText))
    }

    private mutating func trimKatakana() {
        katakanaPrefix = min(katakanaPrefix, romaji.resolvedText.count)
    }

    private func display(_ text: String) -> String {
        let count = min(katakanaPrefix, text.count)
        guard count > 0 else { return text }
        let split = text.index(text.startIndex, offsetBy: count)
        return Self.toKatakana(String(text[..<split])) + text[split...]
    }

    private static func toKatakana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            if (0x3041...0x3096).contains(scalar.value),
               let converted = Unicode.Scalar(scalar.value + 0x60) {
                return converted
            }
            return scalar
        }))
    }

    private mutating func cancelComposition() -> Action {
        guard !romaji.isEmpty else { return .passThrough }
        reset()
        return .mark("")
    }

    private mutating func reset() {
        romaji = Romaji()
        katakanaPrefix = 0
        conversion = nil
    }
}
