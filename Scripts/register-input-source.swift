import Carbon
import Foundation

// 使い方:
//   swift Scripts/register-input-source.swift [--install-path PATH] [--enable] [--check] [--remove]
//   --install-path  登録するアプリの場所（既定: ~/Library/Input Methods/omiyaIME.app）
//   --enable        有効になっていない入力ソースがあれば、キーボード設定から追加するよう案内する
//   --check         登録・有効化の状態を表示するだけ（変更しない）
//   --remove        古い場所に残った有効化の記録を取り除き、無効にする方法を案内する（アプリ自体は削除しない）
//
// 有効・無効の記録には書き込まない。macOS 26 では他社製の入力ソースの有効化を com.apple.inputsources の
// AppleEnabledThirdPartyInputSources に記録している。以前はこのスクリプトが古い場所
// （com.apple.HIToolbox の AppleEnabledInputSources）に直接書いていたため、入れ直すたびに入力メニューに
// 同じ入力ソースが重複して出ていた。スクリプトから呼んだ TISEnableInputSource / TISDisableInputSource は
// 成功を返しても状態が変わらなかった（2026-12-07 macOS 26.5.2 で確認）。このため有効化は、
// キーボード設定からの追加（macOS自身の手順）に任せる。古い場所に残った omiyaIME の記録は、見つけたら取り除く。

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
    // Tell the input menu and other apps that the enabled list changed, so they reload it.
    if let name = kTISNotifyEnabledKeyboardInputSourcesChanged {
        DistributedNotificationCenter.default().postNotificationName(.init(name as String), object: nil,
                                                                     userInfo: nil, deliverImmediately: true)
    }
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
    print("入力ソースを外すには、キーボード設定の「入力ソース」→「編集…」で「ひらがな（おみや）」「英字（おみや）」を選んで「−」を押してください")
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
    // A reinstall finds the modes enabled and changes nothing. A first install is enabled by the user
    // in Keyboard Settings, the way macOS records it itself.
    let modes = ourSources().filter { flag($0, kTISPropertyInputSourceIsSelectCapable) }
    if modes.contains(where: { !flag($0, kTISPropertyInputSourceIsEnabled) }) {
        print("キーボード設定の「入力ソース」→「編集…」→「＋」→「日本語」から「ひらがな（おみや）」と「英字（おみや）」を追加してください")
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
