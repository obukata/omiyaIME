import Foundation

/// Conversion learning (R-15, 2026-12-01 user answer): candidates the user chose and committed come
/// first in the standard column the next time the same reading is converted.
public protocol CandidateLearning: AnyObject {
    /// Learned phrases for a reading, most recently chosen first.
    func preferred(for reading: String) -> [String]
    /// Records a committed choice. `wasFirst` tells that the phrase already led the unlearned order.
    func record(reading: String, phrase: String, wasFirst: Bool)
}

/// What has been learned, most recently used reading first. Kept apart from the converter.
public struct ConversionLearning: Equatable, Sendable {
    public static let maxReadings = 2000
    public static let maxPhrasesPerReading = 5

    public struct Entry: Codable, Equatable, Sendable {
        public let reading: String
        public var phrases: [String]

        public init(reading: String, phrases: [String]) {
            self.reading = reading
            self.phrases = phrases
        }
    }

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = Array(entries.filter { !$0.reading.isEmpty && !$0.phrases.isEmpty }
            .prefix(Self.maxReadings))
    }

    public func preferred(for reading: String) -> [String] {
        entries.first { $0.reading == reading }?.phrases ?? []
    }

    /// Returns whether anything changed. A reading with nothing learned is not stored when the user
    /// kept the first candidate, so only real choices are kept.
    @discardableResult
    public mutating func record(reading: String, phrase: String, wasFirst: Bool) -> Bool {
        guard !reading.isEmpty, !phrase.isEmpty else { return false }
        let index = entries.firstIndex { $0.reading == reading }
        if index == nil, wasFirst { return false }
        var entry = index.map { entries.remove(at: $0) } ?? Entry(reading: reading, phrases: [])
        entry.phrases.removeAll { $0 == phrase }
        entry.phrases.insert(phrase, at: 0)
        entry.phrases = Array(entry.phrases.prefix(Self.maxPhrasesPerReading))
        entries.insert(entry, at: 0)
        if entries.count > Self.maxReadings { entries.removeLast(entries.count - Self.maxReadings) }
        return true
    }

    public mutating func removeAll() {
        entries = []
    }

    /// Puts learned phrases first, keeping only phrases the converter offered.
    static func order(_ candidates: [String], preferred: [String]) -> [String] {
        let learned = preferred.filter(candidates.contains)
        return learned + candidates.filter { !learned.contains($0) }
    }
}

/// Learning kept on this Mac only, in a file readable by the user alone. Never logged or sent.
/// Used from AppKit's main thread only (InputMethodKit callbacks and the settings window).
public final class ConversionLearningFile: CandidateLearning, @unchecked Sendable {
    public private(set) var learning: ConversionLearning
    /// When off, nothing is used or recorded; what was learned is kept.
    public var isEnabled: Bool
    public let location: URL

    public init(location: URL, isEnabled: Bool = true) {
        self.location = location
        self.isEnabled = isEnabled
        let entries = (try? Data(contentsOf: location))
            .flatMap { try? JSONDecoder().decode([ConversionLearning.Entry].self, from: $0) }
        learning = ConversionLearning(entries: entries ?? [])
    }

    public func preferred(for reading: String) -> [String] {
        isEnabled ? learning.preferred(for: reading) : []
    }

    public func record(reading: String, phrase: String, wasFirst: Bool) {
        guard isEnabled, learning.record(reading: reading, phrase: phrase, wasFirst: wasFirst) else { return }
        try? save()
    }

    public func reset() throws {
        learning.removeAll()
        try? FileManager.default.removeItem(at: location)
    }

    /// The learned entries as JSON, for the user's own export.
    public func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(learning.entries)
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(learning.entries).write(to: location, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: location.path)
    }
}
