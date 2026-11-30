import AppKit
import OmiyaInput

/// Candidate list shown below the focused segment.
/// IMKCandidates did not keep its highlight in sync with the selected candidate
/// (2026-11-27, macOS 26.5.2), so the list is drawn here from InputSession's state.
@MainActor
final class CandidateWindow {
    nonisolated static let pageSize = 9

    private let panel: NSPanel
    private let listView = CandidateListView()
    /// Called with the candidate text, and whether it is in the dictionary column, when the user clicks a row.
    var onSelect: ((String, Bool) -> Void)?

    var isVisible: Bool { panel.isVisible }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        background.addSubview(listView)
        panel.contentView = background
        listView.onClick = { [weak self] text, inDictionary in self?.onSelect?(text, inDictionary) }
    }

    /// `anchor` is the screen rectangle of the focused text; the list goes below it, or above near the screen bottom.
    func show(_ conversion: ConversionPresentation, anchor: NSRect) {
        let size = listView.update(conversion)
        panel.setContentSize(size)
        listView.frame = NSRect(origin: .zero, size: size)

        let screen = NSScreen.screens.first { $0.frame.contains(anchor.origin) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        var origin = NSPoint(x: anchor.minX, y: anchor.minY - size.height - 4)
        if origin.y < visible.minY { origin.y = anchor.maxY + 4 }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        panel.setFrameOrigin(origin)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        panel.orderOut(nil)
    }
}

@MainActor
private final class CandidateListView: NSView {
    private static let font = NSFont.systemFont(ofSize: 17)
    /// The dictionary column is rarely used, so it is a little quieter: smaller text and no numbers
    /// (2026-11-30 user request).
    private static let dictionaryFont = NSFont.systemFont(ofSize: 15)
    private static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let titleFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    private static let moreImage = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "次の候補あり")?
        .withSymbolConfiguration(.init(pointSize: 8, weight: .semibold))
    private static let footerHeight: CGFloat = 12
    private static let titleHeight: CGFloat = 20
    private static let rowHeight: CGFloat = 30
    private static let inset: CGFloat = 5
    private static let labelWidth: CGFloat = 16
    private static let columnGap: CGFloat = 9

    /// One list of candidates: the standard column, or the dictionary column beside it.
    @MainActor private struct Column {
        let title: String
        let isDictionary: Bool
        let rows: [String]
        /// nil when the other column has the selection.
        let selectedRow: Int?
        let hasMore: Bool
        let hasFooter: Bool
        var frame = NSRect.zero

        init(title: String, isDictionary: Bool, candidates: [String], selected: Int, isFocused: Bool) {
            let page = selected / CandidateWindow.pageSize
            let start = page * CandidateWindow.pageSize
            let pages = (candidates.count + CandidateWindow.pageSize - 1) / CandidateWindow.pageSize
            self.title = title
            self.isDictionary = isDictionary
            rows = Array(candidates[start..<min(start + CandidateWindow.pageSize, candidates.count)])
            selectedRow = isFocused ? selected - start : nil
            hasMore = page + 1 < pages
            hasFooter = pages > 1
        }

        var font: NSFont { isDictionary ? CandidateListView.dictionaryFont : CandidateListView.font }
        var showsNumbers: Bool { !isDictionary }

        var width: CGFloat {
            let textWidth = rows.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            let label = showsNumbers ? CandidateListView.labelWidth : 0
            return max(isDictionary ? 90 : 130, ceil(textWidth) + label + 28)
        }
    }

    var onClick: ((String, Bool) -> Void)?
    private var columns: [Column] = []
    private var rowsTop: CGFloat = 0

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(_ conversion: ConversionPresentation) -> NSSize {
        let focusedDictionary = conversion.isDictionaryFocused && !conversion.dictionaryCandidates.isEmpty
        columns = [Column(title: "標準", isDictionary: false, candidates: conversion.visibleCandidates,
                          selected: conversion.selectedCandidate, isFocused: !focusedDictionary)]
        if !conversion.dictionaryCandidates.isEmpty {
            columns.append(Column(title: "辞書", isDictionary: true, candidates: conversion.dictionaryCandidates,
                                  selected: conversion.selectedDictionaryCandidate, isFocused: focusedDictionary))
        }
        // Titles appear only when there are two columns to tell apart.
        rowsTop = Self.inset + (columns.count > 1 ? Self.titleHeight : 0)
        let rowCount = columns.map(\.rows.count).max() ?? 0
        let hasFooter = columns.contains(where: \.hasFooter)
        let height = rowsTop + CGFloat(rowCount) * Self.rowHeight + Self.inset + (hasFooter ? Self.footerHeight : 0)
        var x = Self.inset
        for index in columns.indices {
            let width = columns[index].width
            columns[index].frame = NSRect(x: x, y: 0, width: width, height: height)
            x += width + Self.columnGap
        }
        needsDisplay = true
        return NSSize(width: x - Self.columnGap + Self.inset, height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, column) in columns.enumerated() {
            if index > 0 {
                NSColor.tertiaryLabelColor.withAlphaComponent(0.6).setFill()
                NSRect(x: column.frame.minX - Self.columnGap / 2 - 0.25, y: Self.inset + 4,
                       width: 0.5, height: bounds.height - Self.inset * 2 - 8).fill()
            }
            draw(column, showsTitle: columns.count > 1)
        }
    }

    private func draw(_ column: Column, showsTitle: Bool) {
        if showsTitle {
            let color: NSColor = column.selectedRow != nil ? .secondaryLabelColor : .tertiaryLabelColor
            let title = NSAttributedString(string: column.title, attributes: [.font: Self.titleFont, .foregroundColor: color])
            title.draw(at: NSPoint(x: column.frame.minX + 9,
                                   y: Self.inset + (Self.titleHeight - title.size().height) / 2))
        }
        for (index, text) in column.rows.enumerated() {
            let row = NSRect(x: column.frame.minX, y: rowsTop + CGFloat(index) * Self.rowHeight,
                             width: column.frame.width, height: Self.rowHeight)
            let isSelected = index == column.selectedRow
            if isSelected {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: row, xRadius: 7, yRadius: 7).fill()
            }
            let textColor: NSColor = isSelected ? .alternateSelectedControlTextColor : .labelColor
            if index > 0, !isSelected, index - 1 != column.selectedRow {
                NSColor.tertiaryLabelColor.withAlphaComponent(0.6).setFill()
                NSRect(x: row.minX + 9, y: row.minY - 0.25, width: row.width - 18, height: 0.5).fill()
            }
            let labelColor: NSColor = isSelected
                ? .alternateSelectedControlTextColor.withAlphaComponent(0.7) : .tertiaryLabelColor
            if column.showsNumbers {
                let label = NSAttributedString(string: "\(index + 1)", attributes: [.font: Self.labelFont, .foregroundColor: labelColor])
                label.draw(at: NSPoint(x: row.minX + 9, y: row.midY - label.size().height / 2))
            }
            let candidate = NSAttributedString(string: text, attributes: [.font: column.font, .foregroundColor: textColor])
            let textX = row.minX + (column.showsNumbers ? Self.labelWidth : 0) + 9
            candidate.draw(at: NSPoint(x: textX, y: row.midY - candidate.size().height / 2))
        }
        if column.hasMore, let image = Self.moreImage {
            let tinted = NSImage(size: image.size, flipped: false) { rect in
                image.draw(in: rect)
                NSColor.tertiaryLabelColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: column.frame.maxX - 9 - image.size.width,
                                   y: bounds.height - Self.inset - Self.footerHeight / 2 - image.size.height / 2,
                                   width: image.size.width, height: image.size.height))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let column = columns.first(where: { $0.frame.minX <= point.x && point.x < $0.frame.maxX }) else { return }
        let index = Int((point.y - rowsTop) / Self.rowHeight)
        guard point.y >= rowsTop, column.rows.indices.contains(index) else { return }
        onClick?(column.rows[index], column.isDictionary)
    }
}
