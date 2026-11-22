# AutoHotkey Tips

個人用の AutoHotkey v1.1 スクリプト集です．エントリポイントは `main.ahk` で，主要な処理は `Plugins` 配下にあります．

vk1c(変換キー) + F1の設定欄でON/OFFが可能です．

## プレーンテキストコピー

`Ctrl+Shift+C` は全アプリ共通で、選択内容をコピーしてHTML・RTFなどの書式を除去します。ブラウザ機能のON/OFFには依存しません。コピーできない場合やテキスト以外の場合は元のクリップボードを復元します。Windows Terminal・コンソール・minttyではアプリの `Ctrl+Shift+C` を、それ以外では `Ctrl+C` を使います。

## クリップボード辞書置換

`Ctrl+Shift+Alt+1～9` で、クリップボードのテキストを辞書1～9の対応関係で一括置換するGUIを開きます（PowerPoint機能ON時の `5`・`7` はPowerPoint側が優先）。

設定画面の「クリップボード辞書」でON/OFFできます。GUI上の `Ctrl+Enter` で元のウィンドウへ貼り付けます。

- 左の一覧で辞書を編集します。`置換前`・`置換後` を入力して `追加 / 更新`（Enter）、選択して `削除`（Delete）。置換前が同じ語は上書きされ、置換後を空にすると削除置換になります。
- 同じ位置では長い語を優先し、全語を一度に置換します（`A→B`・`B→A` で入れ替え可能）。辞書ごとに大文字/小文字の区別と英数字の単語単位一致を選べます。
- 右上の本文は編集でき、置換結果に即時反映されます。`コピー`（Enter）で結果をクリップボードへ、`貼り付け` で元のウィンドウへ貼り付けます。
- 辞書は `config/ClipReplace/dict1.tsv` ～ `dict9.tsv`（UTF-8、1行1語 `置換前<TAB>置換後`、`\t` `\n` `\\` でタブ・改行・円記号）に即時保存されます。

## 登録文字列のキー入力

`Ctrl+Shift+Alt+F1` で登録済みの文字列一覧を開き、選択した項目を貼り付けではなくキー入力で元のウィンドウへ打ち込みます。貼り付けを禁止しているパスワード欄向けです。

- 一覧で選択して `入力`（Enter・ダブルクリック）。前回入力した項目が選択された状態で開きます。
- `名前`・`内容` を入力して `追加 / 更新`（Enter）、選択して `削除`（Delete）。同じ名前は内容を上書きします。内容は `表示` にチェックしたときだけ見えます。
- 内容は `config/TypeText.tsv` にWindows DPAPI（現在のユーザー）で暗号化して保存します。別ユーザー・別PCでは復号できないため再登録が必要です。
- 実キーで入力するため、IMEがオンの場合は入力中だけオフにします。Enter等を押したまま3秒経つと誤送信防止のため入力を中止します。

## XButtonのチャタリング診断

診断ツールは [Tools/chatter-observer](Tools/chatter-observer/README.md) にあります。音ゲーのような合図に合わせて入力を記録し、ガードのオフライン試算ができます。測定ページではサイドボタンによるページ移動を防止できます。

## ウィンドウのグリッド操作

- `Ctrl+Win+G` で 2行×2列 / 3行×2列を切り替えます。選択はその都度 `config/indicator_settings.ini` の `[WindowGrid]` → `Mode` に保存し、AHKの再読み込み・PC再起動後も復元します。初回や保存値が無効な場合は2行×2列です。
- `Ctrl+Win+I/J/K/L` で移動、`Ctrl+Shift+Win+I/K` で高さを縮小・拡大、`J/L` で幅を縮小・拡大します。
- サイズ変更は、現在の実サイズから操作方向の次のグリッドサイズへ進みます。例えば3行×2列で右上1/4のウィンドウに `Ctrl+Shift+Win+K` を押すと、高さ2/3・幅1/2になります（余白設定時はその分を除きます）。整数マス付近の最大2ピクセルの差は丸め誤差として扱います。

## マウスジェスチャの補足

- ジェスチャが成立しなかった場合は，通常の右クリックを `Click, Right` で復帰します．
- `右クリック + スクロール` を行った場合，その押下中はジェスチャ認識を無効化します．
- ジェスチャ対象は Browser / Explorer / Editor / Office / PyCharm です．

## 右クリック不具合のデバッグ

右クリックしてもコンテキストメニューが開かなくなる不具合に備えて，軽量なデバッグログを実装しています．

ログ出力先:

- `.claude\mouse_gesture_debug.log`

手動記録方法:

- `vk1C + F2`
  - その時点の状態を `snapshot` として記録します．
- トレイメニューの右クリック状態記録項目
  - 同じく `snapshot` を記録します．
- トレイメニューのログ表示項目
  - ログファイルをメモ帳で開きます．

主な記録内容:

- `RButton` ホットキーが発火したか
- `MG_IsActive`, `MG_CancelMenu`, `MG_WheelUsed`
- 右ボタンの物理状態と論理状態
- マウス下ウィンドウとアクティブウィンドウの `hwnd / exe / class / title`
- 最終分岐
  - 通常右クリック復帰
  - ホイール介入によるキャンセル
  - ジェスチャ実行

主なイベント名:

- `startup`
- `snapshot`
- `RButton_hotkey_start`
- `recognize_start`
- `gesture_dir_append`
- `recognize_disabled_by_wheel`
- `recognize_finish`
- `execute_passthrough_right_click`
- `execute_empty_gesture_cancelled`
- `execute_gesture`
- `scroll_action`

## デバッグ手順

1. 不具合が再発したら，まず `vk1C + F2` を押します．
2. `.claude\mouse_gesture_debug.log` を開きます．
3. 発生直前のログで次を確認します．
   - `RButton_hotkey_start` があるか
   - `recognize_finish` がどう終了しているか
   - `execute_passthrough_right_click` まで到達しているか
4. `execute_empty_gesture_cancelled` が出ていれば，ジェスチャ状態により右クリックが抑止されています．

## PowerPoint Source Manager

- Plugins/PowerPoint.ahkでは.pptx内の画像のソース管理を行っています．エクスプローラーでコピーした画像をCtrl+Vでペーストするとメタデータを挿入するホットキーが発火します．
- source manager の正式入口は `Ctrl+Alt+E` です。scan / re-scan / export / manual pick は manager 内から行います。
- 現行の source manager 本体は PowerShell 版です。旧 `ppt_scan.py` / `ppt_scan_gui.py` は `_tmp/` に退避しています。
- `Plugins/PowerPoint/ppt_extract_media.ps1` にも置き換えたため，PowerPoint source manager の Python 依存は外れました。[Everything](./docs/ppt_scan_setup.md) は引き続き有効です。

## UiaMonitor

BracketWrap 廃止に伴い、`Lib/UiaMonitor/` は repo から削除しました。
現行構成で使っている UI Automation 依存は `Lib/UIA_Interface.ahk` と `Lib/UIA_Browser.ahk` のみです。

## Appendix

- `Lib\UIA_Interface.ahk` and `Lib\UIA_Browser.ahk` are UI Automation dependency libraries.
- In `#Include` files, avoid top-level labels followed by a bare `return`.
- Included files are effectively inlined into `main.ahk`, so auto-execute can fall into that label body and stop early at `return`.
- Also avoid top-level hotkeys, hotstrings, and `#If` hotkey blocks in `#Include` files when later startup lines in `main.ahk` still need to run.
- A top-level hotkey definition in an included file can end the auto-execute section before later lines such as `TrayTip`, config load, or other initialization.
- Keep context-sensitive hotkeys in `main.ahk` after startup initialization, or register them later from functions.
- This can silently break later initialization and make unrelated hotkeys appear dead.
- Prefer function timers such as `SetTimer, % Func("MyHandler"), -10` instead of label timers in plugin files.


## 初めての方へ

- 必要インストール:
  - `AHKv1.1`: https://www.autohotkey.com/
  - `VSCode`: https://code.visualstudio.com/download (拡張機能はAHK++を推奨)
  - `git`: https://gitforwindows.org/
- 実行方法
  - インストール後，任意のフォルダで `git clone https://github.com/ChlorisSinica/AutoHotkey`
  - main.ahkを実行後，タスクバー右下のインジケータに常駐します
  - shell:startupに追加 (再起動しても自動実行) する場合は，インジケータから「スタートアップで実行する」を有効化してください
- プロジェクトを最新版にアップデートする場合は `git pull` を実行し, 追加要望があればIssueを投げてください. 
- 下記文献を参考に，.ahkファイルを試作することを推奨します


## Reference

- https://ahkwiki.net/KeyList
- https://qiita.com/draganmaistir/items/0bf4a2ff484523a2dee9
- https://qiita.com/ryoheiszk/items/092cc5d76838cb5a13f1
- https://qiita.com/riekure/items/49b941fa5159f9948313
