import AppKit
import OmiyaInput
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class DictionaryPreferences: ObservableObject {
    static let shared = DictionaryPreferences()

    @Published private(set) var entries: [UserDictionaryEntry] = []
    @Published var errorMessage: String?
    /// Also convert with the macOS user dictionary, read in place (on unless turned off).
    @Published var usesSystemDictionary = UserDefaults.standard.object(forKey: "UsesSystemDictionary") as? Bool ?? true {
        didSet { UserDefaults.standard.set(usesSystemDictionary, forKey: "UsesSystemDictionary") }
    }
    let systemDictionary = SystemUserDictionary()
    /// Conversion learning (R-15): on unless turned off. Kept on this Mac only.
    let learning = ConversionLearningFile(
        location: URL.applicationSupportDirectory
            .appending(path: "omiyaIME", directoryHint: .isDirectory)
            .appending(path: "learning.json", directoryHint: .notDirectory),
        isEnabled: UserDefaults.standard.object(forKey: "UsesLearning") as? Bool ?? true)
    @Published var usesLearning = UserDefaults.standard.object(forKey: "UsesLearning") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(usesLearning, forKey: "UsesLearning")
            learning.isEnabled = usesLearning
        }
    }
    @Published private(set) var learnedCount = 0

    /// Entries used for conversion: this IME's own words first, then the macOS user dictionary.
    var conversionEntries: [UserDictionaryEntry] {
        usesSystemDictionary ? entries + systemDictionary.entries : entries
    }
    private var store: UserDictionaryFile?
    private var window: NSWindow?

    private init() {
        let location = URL.applicationSupportDirectory
            .appending(path: "omiyaIME", directoryHint: .isDirectory)
            .appending(path: "user-dictionary.json", directoryHint: .notDirectory)
        do {
            let store = try UserDictionaryFile(location: location)
            self.store = store
            entries = store.entries
        } catch {
            errorMessage = "ユーザ辞書を開けませんでした。"
        }
    }

    func refreshLearnedCount() {
        learnedCount = learning.learning.entries.count
    }

    func resetLearning() {
        do {
            try learning.reset()
        } catch {
            errorMessage = "学習内容を消せませんでした。"
        }
        refreshLearnedCount()
    }

    func exportLearning() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "おみやIME-学習内容.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try learning.exportData().write(to: url, options: .atomic)
        } catch {
            errorMessage = "学習内容を書き出せませんでした。"
        }
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "おみやIMEの設定"
            window.contentViewController = NSHostingController(rootView: SettingsView(model: self))
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.setActivationPolicy(.accessory)
        // The input method is never the frontmost app, so a cooperative activate() request is
        // ignored and the window opened behind the current app (2026-11-27, macOS 26.5.2).
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func saveSnapshot(to url: URL) {
        guard let view = window?.contentView?.superview ?? window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    @discardableResult
    func save(_ replacement: [UserDictionaryEntry]) -> Bool {
        guard var store else {
            errorMessage = "既存の辞書を確認できないため、保存できませんでした。"
            return false
        }
        do {
            try store.save(replacement)
            self.store = store
            entries = store.entries
            return true
        } catch UserDictionaryFile.ValidationError.invalidEntry {
            errorMessage = "読みと語句を入力してください。絵文字は登録できません。"
        } catch UserDictionaryFile.ValidationError.duplicateEntry {
            errorMessage = "同じ読みと語句がすでに登録されています。"
        } catch {
            errorMessage = "ユーザ辞書を保存できませんでした。"
        }
        return false
    }
}

/// Sidebar layout modelled on macOS System Settings.
private struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general, dictionary
        var id: Self { self }
        var title: String { self == .general ? "一般" : "ユーザ辞書" }
        var symbol: String { self == .general ? "gearshape" : "book.closed" }
        var tint: Color { self == .general ? .gray : .orange }
    }

    @ObservedObject var model: DictionaryPreferences
    @State private var pane: Pane? = .general

    var body: some View {
        // A hand-made sidebar: NavigationSplitView inside this AppKit-hosted window drew only
        // placeholder rows on macOS 26.5.2 (2026-11-27 report).
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Pane.allCases) { item in
                    Button { pane = item } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(item.tint.gradient, in: RoundedRectangle(cornerRadius: 5))
                            Text(item.title)
                                .foregroundStyle(pane == item ? Color.white : Color.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(pane == item ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 200)
            .background(.background.secondary)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text((pane ?? .general).title)
                    .font(.title2.bold())
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                switch pane ?? .general {
                case .general: GeneralSettings(model: model)
                case .dictionary: DictionarySettings(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 640, minHeight: 420)
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: DictionaryPreferences
    @State private var icon = MenuIconInstaller.current
    @State private var confirmsReset = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    ForEach(MenuIcon.allCases) { option in
                        IconOption(icon: option, isSelected: icon == option) { icon = option }
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            } header: {
                Text("入力メニューのアイコン")
            } footer: {
                Text("メニューバーと、カーソル下の入力モード表示に使われます。反映まで数秒かかることがあります。")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("選んだ候補を覚える", isOn: $model.usesLearning)
                LabeledContent("覚えている読み", value: "\(model.learnedCount)件")
                HStack {
                    Spacer()
                    Button("書き出す…") { model.exportLearning() }
                        .disabled(model.learnedCount == 0)
                    Button("リセット…") { confirmsReset = true }
                        .disabled(model.learnedCount == 0)
                }
            } header: {
                Text("変換の学習")
            } footer: {
                Text("変換で選んだ候補を、次に同じ読みを変換したとき先頭に出します。ユーザ辞書の列の順番は変わりません。学習内容はこのMacの中だけに保存します。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: icon) { _, newValue in MenuIconInstaller.apply(newValue) }
        .onAppear { model.refreshLearnedCount() }
        .confirmationDialog("学習内容をすべて消しますか？", isPresented: $confirmsReset) {
            Button("消す", role: .destructive) { model.resetLearning() }
        } message: {
            Text("消した内容は元に戻せません。候補の順番は、学習する前に戻ります。")
        }
    }
}

private struct IconOption: View {
    let icon: MenuIcon
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Group {
                    if let image = icon.preview {
                        Image(nsImage: image).renderingMode(.template).resizable().interpolation(.none)
                    } else {
                        Color.clear
                    }
                }
                .foregroundStyle(.primary)
                .frame(width: 48, height: 48)
                .padding(14)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
                }
                Text(icon.title)
                    .font(.callout)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DictionarySettings: View {
    @ObservedObject var model: DictionaryPreferences
    @State private var selection: UserDictionaryEntry?
    @State private var reading = ""
    @State private var phrase = ""
    @State private var importDraft: AppleDictionaryImport?
    @State private var showsImportReview = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Mac標準のユーザ辞書も使う", isOn: $model.usesSystemDictionary)
                    Text(model.usesSystemDictionary
                         ? "標準の日本語入力で登録した単語（\(model.systemDictionary.entries.count)件）を、取り込まずにそのまま変換に使います。標準側で変更すると自動で反映されます。"
                         : "標準の日本語入力で登録した単語は使いません。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            Text("おみやIMEの単語")
                .font(.headline)
                .padding(.top, 4)
            Table(model.entries.map(DictionaryRow.init), selection: $selection) {
                TableColumn("読み", value: \.entry.reading)
                TableColumn("語句", value: \.entry.phrase)
            }
            .onChange(of: selection) { _, entry in
                reading = entry?.reading ?? ""
                phrase = entry?.phrase ?? ""
            }

            Form {
                TextField("読み", text: $reading)
                TextField("語句", text: $phrase)
            }
            HStack {
                Button("インポート…", action: chooseImport)
                Spacer()
                if selectedIndex != nil {
                    Button("新規") { selection = nil }
                    Button("削除", action: deleteSelection)
                }
                Button(selectedIndex == nil ? "追加" : "変更", action: saveEntry)
                    .keyboardShortcut(.defaultAction)
                    .disabled(reading.isEmpty || phrase.isEmpty)
            }
        }
        .padding(20)
        .alert("ユーザ辞書", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(isPresented: $showsImportReview) {
            if let draft = importDraft {
                let additions = draft.entries.filter { !model.entries.contains($0) }
                VStack(alignment: .leading, spacing: 14) {
                    Text("インポートの確認").font(.headline)
                    Text("追加 \(additions.count) 件、除外 \(draft.issues.count + draft.entries.count - additions.count) 件")
                    HStack {
                        Spacer()
                        Button("キャンセル") { showsImportReview = false }
                            .keyboardShortcut(.cancelAction)
                        Button("インポート") {
                            showsImportReview = false
                            model.save(model.entries + additions)
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(additions.isEmpty)
                    }
                }
                .padding(20)
                .frame(minWidth: 320)
            }
        }
    }

    private var selectedIndex: Int? {
        selection.flatMap { model.entries.firstIndex(of: $0) }
    }

    private func saveEntry() {
        let entry = UserDictionaryEntry(reading: reading, phrase: phrase)
        var replacement = model.entries
        if let index = selectedIndex {
            replacement[index] = entry
        } else {
            replacement.append(entry)
        }
        if model.save(replacement) { selection = entry }
    }

    private func deleteSelection() {
        guard let index = selectedIndex else { return }
        var replacement = model.entries
        replacement.remove(at: index)
        if model.save(replacement) { selection = nil }
    }

    private func chooseImport() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.propertyList]
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let location = picker.url else { return }
        let hasAccess = location.startAccessingSecurityScopedResource()
        defer { if hasAccess { location.stopAccessingSecurityScopedResource() } }
        do {
            importDraft = try AppleDictionaryImport(data: Data(contentsOf: location))
            showsImportReview = true
        } catch {
            model.errorMessage = "Apple標準IMEのユーザ辞書ファイルを読み込めませんでした。"
        }
    }
}

private struct DictionaryRow: Identifiable {
    let entry: UserDictionaryEntry
    var id: UserDictionaryEntry { entry }
}
