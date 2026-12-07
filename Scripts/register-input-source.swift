import Carbon
import Foundation

// 使い方:
//   swift Scripts/register-input-source.swift [--install-path PATH] [--enable] [--check] [--remove]
//   --install-path  登録するアプリの場所（既定: ~/Library/Input Methods/omiyaIME.app）
//   --enable        まだ有効でない入力ソースだけを有効にする（すでに有効なら何もしない）
//   --check         登録・有効化の状態を表示するだけ（変更しない）
//   --remove        omiyaIME の入力ソースを無効にする（アプリ自体は削除しない）
//
// 有効化はmacOSの関数（TISEnableInputSource）に任せる。macOS 26 では他社製の入力ソースの有効化を
// com.apple.inputsources の AppleEnabledThirdPartyInputSources に記録している。以前はこのスクリプトが
// 古い場所（com.apple.HIToolbox の AppleEnabledInputSources）に直接書いていたため、入れ直すたびに
// 入力メニューに同じ入力ソースが重複して出ていた（2026-12-07 実機で確認）。古い場所に残った
// omiyaIME の記録は、実行のたびに取り除く。

let bundleID = "jp.omiyaime.inputmethod.omiyaIME"
let legacyDomain = "com.apple.HIToolbox" as CFString
let legacyKey = "AppleEnabledInputSources" as CFString

var arguments = Array(CommandLine.arguments.dropFirst())
var location = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Input Methods/omiyaIME.app", isDirectory: true)
var enable = false
var checkOnly = false
var remove = false
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    switch argument {
    case "--install-path":
        guard !arguments.isEmpty else { fail("--install-path にパスを指定してください") }
        location = URL(fileURLWithPath: arguments.removeFirst(), isDirectory: true)
    case "--enable": enable = true
    case "--check": checkOnly = true
    case "--remove": remove = true
    default: fail("使い方: swift Scripts/register-input-source.swift [--install-path PATH] [--enable] [--check] [--remove]")
    }
}

func fail(_ message: String) -> Never {
    print(message)
    exit(EXIT_FAILURE)
}

/// Removes omiyaIME entries this script used to write to the legacy enabled list.
/// Returns true when something was removed.
@discardableResult
func removeLegacyEntries() -> Bool {
    CFPreferencesAppSynchronize(legacyDomain)
    let entries = CFPreferencesCopyAppValue(legacyKey, legacyDomain) as? [[String: Any]] ?? []
    let kept = entries.filter { $0["Bundle ID"] as? String != bundleID }
    guard kept.count != entries.count else { return false }
    CFPreferencesSetAppValue(legacyKey, kept as CFArray, legacyDomain)
    guard CFPreferencesAppSynchronize(legacyDomain) else { fail("入力ソース設定を保存できませんでした") }
    return true
}

func string(_ source: TISInputSource, _ key: CFString) -> String? {
    guard let value = TISGetInputSourceProperty(source, key) else { return nil }
    return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
}

func flag(_ source: TISInputSource, _ key: CFString) -> Bool {
    guard let value = TISGetInputSourceProperty(source, key) else { return false }
    return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
}

func ourSources() -> [TISInputSource] {
    let filter = [kTISPropertyBundleID as String: bundleID] as CFDictionary
    return TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
}

if remove {
    removeLegacyEntries()
    for source in ourSources() where flag(source, kTISPropertyInputSourceIsEnabled) {
        TISDisableInputSource(source)
    }
    print("omiyaIME の入力ソースを無効にしました")
    exit(EXIT_SUCCESS)
}

if !checkOnly {
    guard Bundle(url: location)?.bundleIdentifier == bundleID else {
        fail("omiyaIME.app が見つかりません: \(location.path)")
    }
    if removeLegacyEntries() {
        print("古い場所に残っていた有効化の記録を取り除きました（入力メニューの重複の原因）")
    }
    let status = TISRegisterInputSource(location as CFURL)
    guard status == noErr else { fail("omiyaIME の登録に失敗しました（\(status)）") }
}

if enable {
    // Only sources not yet enabled; a reinstall finds them enabled and changes nothing.
    for source in ourSources() where !flag(source, kTISPropertyInputSourceIsEnabled) {
        let status = TISEnableInputSource(source)
        if status != noErr { print("有効にできませんでした: \(string(source, kTISPropertyInputSourceID) ?? "?")（\(status)）") }
    }
}

let sources = ourSources()
let ids = sources.compactMap { string($0, kTISPropertyInputSourceID) }
let enabled = sources.filter { flag($0, kTISPropertyInputSourceIsEnabled) }.count
print("omiyaIME 登録: \(ids.isEmpty ? "なし" : ids.sorted().joined(separator: ", "))")
print("omiyaIME 有効: \(enabled) 件")
if Set(ids).count != ids.count {
    print("同じ入力ソースが重複して見えています。ログアウトしてログインし直すと直ります")
}
if ids.isEmpty {
    print("macOS がまだ omiyaIME を認識していません。ログアウトしてログインし直してください")
    exit(checkOnly ? EXIT_FAILURE : EXIT_SUCCESS)
}
