# 学習機能の調査

ゆるい学習機能（`ROADMAP.md`）の仕様を決めるための調査記録。ここに書いたことは確定仕様ではない。仕様は利用者と決めてから `REQUIREMENTS.md` などに書く。

- 確認日: 2026-11-30
- 確認環境: macOS 26.5.2（Apple Silicon）
- 確認の種類は、各項目に「公式資料」「ソース確認」「実機観測」と書いて区別する。

## 1. Mac標準の日本語入力（日本語入力プログラム）

種類: 公式資料（Appleサポートの検索結果の要約で確認。ページ本文と実機の画面はまだ見ていない）

- 「変換学習」の設定がある。変換で選んだ候補の傾向を覚え、よく使う変換を候補の先頭に出す。
- 学習がうまくいかなくなったら、設定画面の「リセット」で変換履歴を消してやり直せる。
- 「プライベートモード」にすると、選んだ候補を学習しない。
- 何件まで覚えるか、どのくらいで忘れるか、学習データの保存場所は、公式資料には書かれていない（未確認）。

出典:
- [Change Japanese input source settings on Mac](https://support.apple.com/guide/japanese-input-method/change-japanese-settings-jpim662a12b9/mac)
- [Improve conversion accuracy using a Japanese input source on Mac](https://support.apple.com/guide/japanese-input-method/improve-conversion-accuracy-jpim10257/mac)
- [Use Private Mode for a Japanese input method on Mac](https://support.apple.com/guide/japanese-input-method/private-mode-a-japanese-input-method-mac-jpime16330d9/mac)

## 2. Mozc（おみやIMEの変換エンジン）

種類: ソース確認。手元のMozc `04d909a1a4a3`（2026-11-25）を読んだ。

Mozcの学習は3種類あり、それぞれ別のファイルに保存する。

| 種類 | 何を覚えるか | 保存先 | 上限 |
|---|---|---|---|
| 候補の学習（`rewriter/user_segment_history_rewriter.cc`） | 文節で選んだ候補。次に同じ読みを変換すると、その候補を上に出す | `segment.db` | 20000件（LRU） |
| 区切りの学習（`rewriter/user_boundary_history_rewriter.cc`） | 利用者が直した文節の区切り | `boundary.db` | 5000件（LRU） |
| 入力履歴からの予測（`prediction/user_history_predictor.cc`） | 確定した文。予測候補に出す | 予測用の履歴ファイル | 1件1024バイトまで |

- LRUは、上限を超えると、いちばん長く使っていないものから消す方式。時間で自動的に忘れる仕組みではない。
- 学習の強さは設定 `history_learning_level` で選べる。値は「学習する」「読むだけ」「学習しない」の3つ（`protocol/config.proto`）。
- 候補を選んだあとに取り消すと、その学習を戻す仕組み（`Revert`）がある。

### おみやIMEの今の状態

種類: ソース確認（`Mozc/worker.cc`）

- `history_learning_level` を `NO_HISTORY` にしている。
- `enable_user_history_for_conversion` を `false` にしている。
- 変換で使うリライターは `SymbolRewriter` だけ。Mozcの学習用リライターは入っていない。
- そのため、今のおみやIMEは何も学習しない（R-15どおり）。

## 3. 仕様を決めるときの論点

- **どこで学習するか**
  - A: Mozcの学習を有効にする。作る量は少ない。ただし、覚える内容と忘れ方はMozc任せになり、Mozcのファイル形式でユーザー入力が保存される。
  - B: おみやIME側で「読み → 選んだ候補」だけを覚え、並べ替えも自分で行う。R-15の「変換器・順位制御と学習を分離できる設計」に合う。中身を設定画面で見せたり消したりしやすい。
- **並べ替えの範囲**
  - IME本体側（ブランチ `feature/dictionary-column`、未リリース）で、ユーザ辞書の語は「辞書」の列に分け、登録順で固定にした。
  - 学習で並べ替えるのは「標準」の列だけにするのが自然。
- **予測変換は対象外**: 予測変換はAGENTS.mdで追加しないとしている。Mozcの「入力履歴からの予測」は使わない。
- **ゆるさの決め方**
  - 1回選んだら上げるのか、何回か選んだら上げるのか。
  - 先頭まで上げるのか、少し上げるだけにするのか。
  - 上限は何件か。
- **利用者が操作できること**
  - ON/OFF（R-15で必須）
  - 学習のリセット
  - 一時的に学習しない入力（標準IMEのプライベートモードに当たるもの）
- **データの扱い**
  - このMacの中だけに保存し、ログ、テレメトリ、ネットワークに出さない（AGENTS.md）。
  - パスワード欄など、安全な入力欄では学習しない。

## 4. 決まったこと（2026-12-01 利用者回答）

- 記号も漢字も同じように学習する（案A）。きっかけは「・」で「…」、「＼」で「¥」をすぐ出したいという希望。Mozcの記号データでは、どちらも候補に入っているが後ろのほう（「…」は「・」の10番目）。
- 設定でON/OFFできる。リセットとエクスポートができる。学習内容はこのMacだけに保存する。
- 学習はおみやIME側で持つ（論点の B）。詳しい動きは `INPUT_SPEC.md` の「学習」、要件は `REQUIREMENTS.md` のR-15。
