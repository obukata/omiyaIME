#!/bin/sh
# omiyaIME を ~/Library/Input Methods に導入し、入力ソースとして有効化する。
# Developer ID 署名・公証なし（ad-hoc 署名）のローカルビルドを、このMacだけで使うための手順。
# 管理者パスワードは不要。
# 使い方: ./Scripts/install.sh [path/to/omiyaIME.app]
#   引数を省略すると .build/omiyaIME.app を使う。
set -eu

project=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
app=${1:-"$project/.build/omiyaIME.app"}
dest_dir="$HOME/Library/Input Methods"
dest="$dest_dir/omiyaIME.app"

if [ ! -d "$app" ]; then
    echo "アプリが見つかりません: $app" >&2
    echo "先に ./Scripts/build-app.sh でビルドしてください" >&2
    exit 1
fi
codesign --verify --strict "$app"

# 動作中の旧版を止める（次の入力時に macOS が新しい版を起動する）
pkill -x omiyaIME 2>/dev/null || true
# おみや君の表示も止める（IMEが起動するときに新しい版を起動し直す）。開発用の試作アプリも止める
pkill -x omiya-walk 2>/dev/null || true
pkill -x omiya-walk-preview 2>/dev/null || true

mkdir -p "$dest_dir"
if [ -d "$dest" ]; then
    # 入れ直し（更新）: アプリのフォルダは消さずに、中身だけを置き換える。
    # フォルダを消してから置き直すと、入力メニューがおみやIMEを見失い、
    # キーボード設定から追加し直すまで出なくなった（2026-12-07 macOS 26.5.2）。
    first_install=false
    chmod -R u+w "$dest"
    rsync -a --delete "$app/" "$dest/"
else
    first_install=true
    ditto "$app" "$dest"
fi
chmod -R u+w "$dest"
xattr -cr "$dest"

if $first_install; then
    # 入力ソース一覧のキャッシュを作り直させる（再生成される一時データ）
    cache=$(getconf DARWIN_USER_CACHE_DIR)
    find "$cache" -maxdepth 1 -name 'com.apple.IntlDataCache.le*' -delete 2>/dev/null || true
fi

# 登録する。有効・無効の記録には書き込まず、有効でなければキーボード設定からの追加を案内する
swift "$project/Scripts/register-input-source.swift" --install-path "$dest" --enable
if $first_install; then
    killall TextInputMenuAgent 2>/dev/null || true
    # カーソル下の入力モード表示（青い丸）は古い表示内容を持ち続けるため再起動する（必要時に自動で起動し直す）
    killall -9 CursorUIViewService TextInputSwitcher 2>/dev/null || true
fi
echo "完了しました。メニューバーの入力メニューから「ひらがな（おみや）」を選んでください。"
echo "表示されない場合は一度ログアウトしてログインし直してください。"
