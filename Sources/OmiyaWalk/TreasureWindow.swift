import AppKit
import OmiyaWalkCore

/// The collection window opened from the chest icon. Two pages: treasures (found ones show their
/// picture, the rest a question mark) and prefectures walked through (2026-11-28 利用者の指定).
@MainActor
public final class TreasureWindowController {
    public static let shared = TreasureWindowController()

    private var window: NSWindow?
    private let file: WalkProgressFile
    /// The page last shown, kept while the app runs.
    private var page = CollectionView.Page.treasures

    public init(file: WalkProgressFile = WalkProgressFile()) {
        self.file = file
    }

    public func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        // Read the latest record every time it opens.
        let progress = file.load()
        let view = CollectionView(progress: progress, page: page)
        view.onPageChange = { [weak self, weak window] page, size in
            self?.page = page
            guard let window else { return }
            // Keep the top left corner where it is.
            var frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: size))
            frame.origin = CGPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
            window.setFrame(frame, display: true)
        }
        let wasVisible = window.isVisible
        window.setContentSize(view.frame.size)
        window.contentView = view
        if !wasVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "おみや君のたからもの"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        return window
    }

    /// For checking the look without showing the window.
    public static func snapshotPNG(found: [String: Int]) -> Data? {
        snapshot(of: CollectionView(progress: WalkProgress(found: found), page: .treasures))
    }

    /// The prefecture page after walking `steps`.
    public static func prefecturesSnapshotPNG(steps: Int) -> Data? {
        snapshot(of: CollectionView(progress: WalkProgress(steps: steps), page: .prefectures))
    }

    private static func snapshot(of view: NSView) -> Data? {
        view.appearance = NSAppearance(named: .darkAqua)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}

/// Tabs on top, the chosen page below.
@MainActor
final class CollectionView: NSView {
    enum Page: Int { case treasures, prefectures }

    var onPageChange: ((Page, CGSize) -> Void)?
    private let progress: WalkProgress
    private let tabs = NSSegmentedControl(labels: ["たからもの", "都道府県"], trackingMode: .selectOne,
                                          target: nil, action: nil)
    private var content: NSView?
    private let tabHeight: CGFloat = 44

    init(progress: WalkProgress, page: Page) {
        self.progress = progress
        super.init(frame: .zero)
        tabs.selectedSegment = page.rawValue
        tabs.target = self
        tabs.action = #selector(tabChanged)
        tabs.sizeToFit()
        addSubview(tabs)
        show(page)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    @objc private func tabChanged() {
        guard let page = Page(rawValue: tabs.selectedSegment) else { return }
        show(page)
        onPageChange?(page, frame.size)
    }

    private func show(_ page: Page) {
        content?.removeFromSuperview()
        let view: NSView = switch page {
        case .treasures: TreasureGridView(found: progress.found)
        case .prefectures: PrefectureGridView(steps: progress.steps)
        }
        setFrameSize(CGSize(width: view.frame.width, height: tabHeight + view.frame.height))
        view.setFrameOrigin(CGPoint(x: 0, y: tabHeight))
        addSubview(view)
        content = view
        tabs.setFrameOrigin(CGPoint(x: ((frame.width - tabs.frame.width) / 2).rounded(),
                                    y: ((tabHeight - tabs.frame.height) / 2).rounded() + 4))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1).setFill()
        bounds.fill()
    }
}

/// Prefectures in walking order: walked ones by name, the current one with how far along,
/// the rest as question marks.
@MainActor
final class PrefectureGridView: NSView {
    private let position: StagePosition
    private let columns = 6
    private let cell = CGSize(width: 96, height: 44)
    private let padding: CGFloat = 20
    private let header: CGFloat = 40

    init(steps: Int) {
        position = JapanStages.position(steps: steps)
        let rows = (JapanStages.all.count + columns - 1) / columns
        super.init(frame: CGRect(x: 0, y: 0, width: padding * 2 + cell.width * CGFloat(columns),
                                 height: header + padding + cell.height * CGFloat(rows) + padding))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1),
                   ending: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1))?
            .draw(in: bounds, angle: 90)
        let bold = NSFont(name: "HiraginoSans-W6", size: 13) ?? .boldSystemFont(ofSize: 13)
        NSAttributedString(string: "踏破した数  \(position.cleared) / \(JapanStages.all.count)", attributes: [
            .font: bold, .foregroundColor: NSColor(white: 1, alpha: 0.75)
        ]).draw(at: CGPoint(x: padding, y: padding))

        let small = NSFont(name: "HiraginoSans-W3", size: 10) ?? .systemFont(ofSize: 10)
        for (index, stage) in JapanStages.all.enumerated() {
            let rect = CGRect(x: padding + CGFloat(index % columns) * cell.width,
                              y: header + padding + CGFloat(index / columns) * cell.height,
                              width: cell.width, height: cell.height).insetBy(dx: 3, dy: 3)
            let walked = index < position.cleared
            let current = index == position.index && !position.isAllCleared
            let box = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
            NSColor(white: 1, alpha: walked ? 0.10 : 0.04).setFill()
            box.fill()
            if current {
                NSColor(srgbRed: 0.95, green: 0.75, blue: 0.3, alpha: 0.9).setStroke()
                box.lineWidth = 1.5
                box.stroke()
            }
            let name = walked || current ? stage.name : "？？？"
            let color = walked ? NSColor(white: 1, alpha: 0.9)
                : current ? NSColor(srgbRed: 1, green: 0.85, blue: 0.45, alpha: 1) : NSColor(white: 1, alpha: 0.25)
            let title = NSAttributedString(string: name, attributes: [.font: bold, .foregroundColor: color])
            let note = walked ? "踏破" : current ? "いま \(Int(position.fraction * 100))%" : nil
            let titleY = note == nil ? rect.midY - title.size().height / 2 : rect.minY + 5
            title.draw(at: CGPoint(x: rect.midX - title.size().width / 2, y: titleY))
            if let note {
                let text = NSAttributedString(string: note, attributes: [
                    .font: small, .foregroundColor: NSColor(white: 1, alpha: walked ? 0.45 : 0.7)
                ])
                text.draw(at: CGPoint(x: rect.midX - text.size().width / 2, y: rect.maxY - text.size().height - 4))
            }
        }
    }
}

/// A dark grid of treasure slots, like an achievements screen.
@MainActor
final class TreasureGridView: NSView, NSViewToolTipOwner {
    private let treasures = TreasureCatalog.all
    private let found: [String: Int]
    private var images: [String: CGImage] = [:]
    /// Tool tip text by the tag AppKit returns for each cell.
    private var tips: [NSView.ToolTipTag: String] = [:]
    private let columns = 12
    private let cell: CGFloat = 48
    private let padding: CGFloat = 20
    private let header: CGFloat = 40
    private let mark = PixelArt.questionMark(color: PixelArt.RGBA(r: 120, g: 32, b: 32, a: 255))
    private let markShadow = PixelArt.questionMark(color: PixelArt.RGBA(r: 20, g: 6, b: 6, a: 255))

    init(found: [String: Int]) {
        self.found = found
        let rows = (treasures.count + columns - 1) / columns
        super.init(frame: CGRect(x: 0, y: 0, width: padding * 2 + cell * CGFloat(columns),
                                 height: header + padding + cell * CGFloat(rows) + padding))
        for (index, treasure) in treasures.enumerated() {
            let isFound = (found[treasure.id] ?? 0) > 0
            if isFound { images[treasure.id] = WalkArt.image(named: treasure.id) }
            let tip = isFound ? treasure.name : "？？？（まだ見つけていない）"
            // The view answers for its tool tips; a temporary string as owner is not kept alive.
            tips[addToolTip(cellRect(index), owner: self, userData: nil)] = tip
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    nonisolated func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
                          userData data: UnsafeMutableRawPointer?) -> String {
        MainActor.assumeIsolated { tips[tag] ?? "" }
    }

    private func cellRect(_ index: Int) -> CGRect {
        CGRect(x: padding + CGFloat(index % columns) * cell, y: header + padding + CGFloat(index / columns) * cell,
               width: cell, height: cell)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1),
                   ending: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1))?
            .draw(in: bounds, angle: 90)

        let foundKinds = treasures.filter { (found[$0.id] ?? 0) > 0 }.count
        let title = NSAttributedString(string: "見つけた数  \(foundKinds) / \(treasures.count)", attributes: [
            .font: NSFont(name: "HiraginoSans-W6", size: 13) ?? .boldSystemFont(ofSize: 13),
            .foregroundColor: NSColor(white: 1, alpha: 0.75)
        ])
        title.draw(at: CGPoint(x: padding, y: padding))

        context.interpolationQuality = .none
        let dot: CGFloat = 4
        let size = CGSize(width: 5 * dot, height: 7 * dot)
        for (index, treasure) in treasures.enumerated() {
            let rect = cellRect(index)
            if let image = images[treasure.id] {
                let side: CGFloat = 32
                context.saveGState()
                context.translateBy(x: rect.midX - side / 2, y: rect.midY + side / 2)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
                context.restoreGState()
                if let count = found[treasure.id], count > 1 {
                    NSAttributedString(string: "×\(count)", attributes: [
                        .font: NSFont.boldSystemFont(ofSize: 9), .foregroundColor: NSColor(white: 1, alpha: 0.7)
                    ]).draw(at: CGPoint(x: rect.maxX - 16, y: rect.maxY - 14))
                }
                continue
            }
            let origin = CGPoint(x: (rect.midX - size.width / 2).rounded(), y: (rect.midY - size.height / 2).rounded())
            // Flip each image back upright inside the flipped view.
            for (image, offset) in [(markShadow, CGFloat(2)), (mark, CGFloat(0))] {
                guard let image else { continue }
                context.saveGState()
                context.translateBy(x: origin.x + offset, y: origin.y + offset + size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(origin: .zero, size: size))
                context.restoreGState()
            }
        }
    }
}
