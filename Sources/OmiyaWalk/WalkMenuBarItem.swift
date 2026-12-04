import AppKit
import OmiyaWalkCore

/// The menu bar version of the walk (W-27): the input method's Shiba icon and the distance.
/// A find or a new prefecture replaces the distance for a few seconds, with the same sounds as on
/// the desktop. Clicking opens a small menu.
@MainActor
public final class WalkMenuBarItem: NSObject {
    /// How long a find or a new prefecture stays in place of the distance.
    public static let noticeSeconds: TimeInterval = 4

    private let item: NSStatusItem
    private let progressFile: WalkProgressFile
    private let sound: WalkSound
    private var watcher = WalkWatcher()
    private var progressDate: Date?
    private var progress = WalkProgress()
    private var noticeUntil: Date?
    private var timer: Timer?
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let soundItem = NSMenuItem(title: "音", action: nil, keyEquivalent: "")

    /// `extraItems` are added at the end of the menu, e.g. the display choice.
    public init(progressFile: WalkProgressFile = WalkProgressFile(), sound: WalkSound = .shared,
                extraItems: [NSMenuItem] = []) {
        self.progressFile = progressFile
        self.sound = sound
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let url = WalkResources.bundle.url(forResource: "menubar_icon", withExtension: "png"),
           let icon = NSImage(contentsOf: url) {
            icon.size = NSSize(width: 16, height: 16)
            icon.isTemplate = true
            item.button?.image = icon
            item.button?.imagePosition = .imageLeading
        }
        item.button?.toolTip = "おみや君のお散歩"

        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        let treasures = NSMenuItem(title: "たからもの…", action: #selector(showTreasures), keyEquivalent: "")
        treasures.target = self
        menu.addItem(treasures)
        soundItem.target = self
        soundItem.action = #selector(toggleSound)
        menu.addItem(soundItem)
        if !extraItems.isEmpty {
            menu.addItem(.separator())
            extraItems.forEach(menu.addItem)
        }
        item.menu = menu

        reload()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Takes the item out of the menu bar.
    public func remove() {
        timer?.invalidate()
        timer = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    /// What the menu bar shows right now; for tests and checks.
    public var title: String { item.button?.title ?? "" }

    private func reload() {
        let date = progressFile.modificationDate
        if date != progressDate {
            progressDate = date
            progress = progressFile.load()
            let changes = watcher.read(progress)
            if let find = changes.dug, let id = find, let treasure = TreasureCatalog.treasure(id: id) {
                sound.playFind()
                notice("\(treasure.name)を見つけた！")
            } else if let stage = changes.enteredStage {
                sound.playArea()
                notice("\(stage.name)に入った")
            }
        }
        let position = JapanStages.position(steps: progress.steps)
        statusLine.title = "距離 \(progress.distanceText)　場所 \(position.stage.name)"
        soundItem.state = sound.isOn ? .on : .off
        if let noticeUntil, Date() < noticeUntil { return }
        noticeUntil = nil
        setTitle(progress.distanceText)
    }

    private func notice(_ text: String) {
        noticeUntil = Date().addingTimeInterval(Self.noticeSeconds)
        setTitle(text)
    }

    private func setTitle(_ text: String) {
        guard item.button?.title != text else { return }
        item.button?.title = text
    }

    @objc private func showTreasures() { TreasureWindowController.shared.show() }

    @objc private func toggleSound() {
        sound.isOn.toggle()
        soundItem.state = sound.isOn ? .on : .off
    }
}

/// Shows the walk the way the settings say (W-27) and follows changes, including ones made from the
/// input method's menu. Checks about once a second.
@MainActor
public final class WalkDisplay: NSObject {
    private var settings: WalkSettings
    private let makeMenu: () -> NSMenu
    private var shown: WalkDisplayMode?
    private var panel: WalkPanel?
    private var panelOrigin: CGPoint?
    private var menuBar: WalkMenuBarItem?
    private var timer: Timer?
    private var modeItems: [NSMenuItem] = []

    /// `makeMenu` builds the menu for the gear and right-click; the display choice is added to it.
    public init(settings: WalkSettings = WalkSettings(), makeMenu: @escaping () -> NSMenu = { NSMenu() }) {
        self.settings = settings
        self.makeMenu = makeMenu
        super.init()
    }

    public func start() {
        apply()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Menu items to choose the display, checked for the current one.
    public func displayItems() -> [NSMenuItem] {
        let header = NSMenuItem(title: "おみや君の表示", action: nil, keyEquivalent: "")
        header.isEnabled = false
        let items = WalkDisplayMode.allCases.map { mode in
            let item = NSMenuItem(title: mode.title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = mode == settings.displayMode ? .on : .off
            item.indentationLevel = 1
            return item
        }
        modeItems += items
        return [header] + items
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = WalkDisplayMode(rawValue: raw) else { return }
        settings.displayMode = mode
        apply()
    }

    private func apply() {
        let mode = settings.displayMode
        modeItems.forEach { $0.state = ($0.representedObject as? String) == mode.rawValue ? .on : .off }
        guard mode != shown else { return }
        shown = mode
        modeItems = []
        if mode != .pet, let panel {
            panelOrigin = panel.frame.origin
            panel.contentView = nil
            panel.isReleasedWhenClosed = false
            panel.close()
            self.panel = nil
        }
        if mode != .menuBar {
            menuBar?.remove()
            menuBar = nil
        }
        switch mode {
        case .pet:
            let panel = WalkPanel()
            let menu = makeMenu()
            menu.autoenablesItems = false
            if !menu.items.isEmpty { menu.insertItem(.separator(), at: 0) }
            displayItems().reversed().forEach { menu.insertItem($0, at: 0) }
            panel.walkView?.menu = menu
            panel.walkView?.gearMenu = menu
            panel.walkView?.onTreasure = { TreasureWindowController.shared.show() }
            if let panelOrigin { panel.setFrameOrigin(panelOrigin) } else { panel.placeAtLowerRight() }
            panel.orderFrontRegardless()
            self.panel = panel
        case .menuBar:
            let extra = makeMenu().items
            extra.forEach { $0.menu?.removeItem($0) }
            menuBar = WalkMenuBarItem(extraItems: displayItems() + (extra.isEmpty ? [] : [.separator()] + extra))
        case .hidden:
            break
        }
    }
}
