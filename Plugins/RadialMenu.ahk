; ==========================================================
; --- ラジアルメニュー (中ボタン長押しの円形メニュー) ---
; 中ボタンを長押しするとメニューを表示し、項目の方向へ動かして離すと実行する。
; 中央で離すとキャンセル。長押しの時間より前に離せば通常の中クリックとして送る。
; 配色は Windows のライト / ダーク設定とアクセントカラーに従う。
; ホットキーは main.ahk。押下状態は Moonlight 等の注入入力でも追えるよう
; 押した / 離したホットキーで通し番号を記録して判断する。
; 項目と見た目は ↘ の「設定」(RadialMenuSettings.ahk) で変更し、config\RadialMenu.ini に保存する。
; 依存: Clipboard.ahk (ClipboardWrite, Clipboard_CopyKeys), RadialMenuSettings.ahk (RadialMenu_OpenSettings)
; ==========================================================

; マウス下がこのグループのウィンドウなら開かず、中ボタンをそのまま渡す
GroupAdd, RadialMenuExcludeGroup, ahk_exe Moonlight.exe

; 見た目と項目は設定ウィンドウ (RadialMenuSettings.ahk) で変更し、config\RadialMenu.ini に保存する。
; ここの値は設定ファイルが無いときの既定値。
global RadialMenu_ColorMode     := "Auto"   ; Auto = Windows の設定に従う / Light / Dark
global RadialMenu_AccentColor   := "Auto"   ; Auto = Windows のアクセントカラー / 0xRRGGBB で固定
global RadialMenu_OuterRadius   := 120      ; 円盤の半径 (px, 100% 換算)
global RadialMenu_InnerRadius   := 46       ; 中央の円の半径 (= キャンセル範囲)
global RadialMenu_LongPressMs   := 250      ; この時間押し続けるとメニューを開く (それより前に離せば通常の中クリック)
global RadialMenu_SettingsSlot  := 4        ; ↘ は設定ウィンドウを開く項目で固定
global RadialMenu_ConfigPath    := A_ScriptDir . "\config\RadialMenu.ini"
global RadialMenu_Slots         := RadialMenu_DefaultSlots()
global RadialMenu_Items         := RadialMenu_BuildItems(RadialMenu_Slots)

global RadialMenu_Presses         := []     ; 処理待ちの押下 {No, X, Y, Target, Time}
global RadialMenu_EventNo         := 0      ; 押した / 離したの通し番号
global RadialMenu_LastUpNo        := 0      ; 最後に離したときの通し番号
global RadialMenu_ClickFn         := Func("RadialMenu_SendMiddleClick") ; テストでは差し替える
global RadialMenu_Active          := false
global RadialMenu_CancelRequested := false
global RadialMenu_Hwnd            := 0
global RadialMenu_Surface         := ""
global RadialMenu_GdipToken       := 0

; ---------- 項目に割り当てられる動作 ----------
;  Id     : 設定ファイルに保存する名前
;  Label  : 選択中に中央へ表示する名前 / 設定ウィンドウの一覧に出す名前
;  Icon   : Segoe Fluent Icons / Segoe MDL2 Assets のコードポイント
;  Custom : "path" = 内容にアプリやファイルを指定 / "keys" = 内容に送るキーを指定
RadialMenu_Catalog() {
    static catalog := ""
    if IsObject(catalog)
        return catalog
    catalog := []
    ; このスクリプトの機能 (キーを送る では自分のホットキーを呼べないため専用の項目にする)
    catalog.Push({Id: "ocr",         Label: "OCR",                    Icon: 0xE8D2})
    catalog.Push({Id: "plaincopy",   Label: "書式なしコピー",         Icon: 0xE8D3})
    catalog.Push({Id: "clipreplace", Label: "辞書置換",               Icon: 0xE8AB})
    catalog.Push({Id: "typetext",    Label: "登録文字列",             Icon: 0xE92E})
    catalog.Push({Id: "downloads",   Label: "ダウンロード",           Icon: 0xE896})
    ; Windows とアプリの操作
    catalog.Push({Id: "clipboardhistory", Label: "クリップボード履歴", Icon: 0xE81C})
    catalog.Push({Id: "copy",        Label: "コピー",                 Icon: 0xE8C8})
    catalog.Push({Id: "paste",       Label: "貼り付け",               Icon: 0xE77F})
    catalog.Push({Id: "cut",         Label: "切り取り",               Icon: 0xE8C6})
    catalog.Push({Id: "undo",        Label: "元に戻す",               Icon: 0xE7A7})
    catalog.Push({Id: "redo",        Label: "やり直し",               Icon: 0xE7A6})
    catalog.Push({Id: "selectall",   Label: "すべて選択",             Icon: 0xE8B3})
    catalog.Push({Id: "search",      Label: "検索",                   Icon: 0xE721})
    catalog.Push({Id: "screenshot",  Label: "スクショ",               Icon: 0xE722})
    catalog.Push({Id: "explorer",    Label: "フォルダ",               Icon: 0xE8B7})
    catalog.Push({Id: "back",        Label: "戻る",                   Icon: 0xE72B})
    catalog.Push({Id: "forward",     Label: "進む",                   Icon: 0xE72A})
    catalog.Push({Id: "refresh",     Label: "更新",                   Icon: 0xE72C})
    catalog.Push({Id: "newtab",      Label: "新しいタブ",             Icon: 0xE710})
    catalog.Push({Id: "closetab",    Label: "タブを閉じる",           Icon: 0xE711})
    catalog.Push({Id: "save",        Label: "保存",                   Icon: 0xE74E})
    catalog.Push({Id: "minimize",    Label: "最小化",                 Icon: 0xE921})
    catalog.Push({Id: "maximize",    Label: "最大化 / 元に戻す",      Icon: 0xE922})
    catalog.Push({Id: "closewindow", Label: "ウィンドウを閉じる",     Icon: 0xE8BB})
    catalog.Push({Id: "taskview",    Label: "タスクビュー",           Icon: 0xE7C4})
    catalog.Push({Id: "playpause",   Label: "再生 / 一時停止",        Icon: 0xE768})
    catalog.Push({Id: "mute",        Label: "ミュート",               Icon: 0xE74F})
    catalog.Push({Id: "run",         Label: "アプリ・ファイルを開く", Icon: 0xE8E5, Custom: "path"})
    catalog.Push({Id: "keys",        Label: "キーを送る",             Icon: 0xE765, Custom: "keys"})
    catalog.Push({Id: "none",        Label: "(なし)",                 Icon: ""})
    return catalog
}

; 設定ウィンドウを開く項目 (↘ に固定。一覧からは選べない)
RadialMenu_SettingsEntry() {
    return {Id: "settings", Label: "設定", Icon: 0xE713}
}

RadialMenu_CatalogEntry(id) {
    if (id = "settings")
        return RadialMenu_SettingsEntry()
    for _, entry in RadialMenu_Catalog() {
        if (entry.Id = id)
            return entry
    }
    return ""
}

; 既定の割り当て (上から時計回り)
RadialMenu_DefaultSlots() {
    slots := []
    for _, id in ["ocr", "plaincopy", "clipreplace", "settings", "screenshot", "clipboardhistory", "downloads", "typetext"]
        slots.Push({Id: id, Name: "", Value: ""})
    return slots
}

; 割り当てから実行用の項目を作る
;  Label  : 選択中に中央へ表示する名前
;  Icon   : アイコンのコードポイント (空なら何も描かない)
;  Action : 実行する関数。最後の引数に押下時にマウス下にあったウィンドウを渡す (空なら何もしない)
RadialMenu_BuildItems(slots) {
    items := []
    for _, slot in slots {
        entry := RadialMenu_CatalogEntry(slot.Id)
        if !IsObject(entry)
            entry := RadialMenu_CatalogEntry("none")
        items.Push({Id: entry.Id, Label: RadialMenu_SlotLabel(slot), Icon: entry.Icon
            , Action: RadialMenu_CreateAction(slot)})
    }
    return items
}

; 名前が空なら、開くものはファイル名、送るキーはそのキーを表示名にする
RadialMenu_SlotLabel(slot) {
    entry := RadialMenu_CatalogEntry(slot.Id)
    if !IsObject(entry) || (entry.Id = "none")
        return ""
    if !entry.Custom
        return entry.Label
    if (slot.Name != "")
        return slot.Name
    if (slot.Value = "")
        return entry.Label
    if (entry.Custom = "keys")
        return slot.Value
    target := slot.Value
    if RegExMatch(target, "^\s*""([^""]+)""", quoted)
        target := quoted1
    else if !FileExist(target)
        target := RegExReplace(target, "\s.*$") ; 引数を除く
    SplitPath, target, fileName,,, nameNoExt
    return (nameNoExt != "") ? nameNoExt : (fileName != "" ? fileName : slot.Value)
}

RadialMenu_CreateAction(slot) {
    value := slot.Value
    switch slot.Id {
    ; 押したときマウスの下にあったウィンドウを対象にする機能は、先にそのウィンドウをアクティブにする
    case "ocr":         return Func("RadialMenu_CallFeature").Bind("OCR_CaptureAndRead", true, [])
    case "plaincopy":   return Func("RadialMenu_CallFeature").Bind("CopyPlainText", true, [])
    case "clipreplace": return Func("RadialMenu_CallFeature").Bind("ClipReplace_Open", true, [1])
    case "typetext":    return Func("RadialMenu_CallFeature").Bind("TypeText_Open", true, [])
    case "downloads":   return Func("RadialMenu_CallFeature").Bind("OpenDownloadsExplorer", false, [])
    case "clipboardhistory": return Func("RadialMenu_SendToTarget").Bind("#v")
    case "copy":        return Func("RadialMenu_Copy")
    case "paste":       return Func("RadialMenu_SendToTarget").Bind("^v")
    case "cut":         return Func("RadialMenu_SendToTarget").Bind("^x")
    case "undo":        return Func("RadialMenu_SendToTarget").Bind("^z")
    case "redo":        return Func("RadialMenu_SendToTarget").Bind("^y")
    case "selectall":   return Func("RadialMenu_SendToTarget").Bind("^a")
    case "search":      return Func("RadialMenu_SearchSelection")
    case "screenshot":  return Func("RadialMenu_SendKeys").Bind("#+s")
    case "explorer":    return Func("RadialMenu_Run").Bind("explorer.exe")
    case "back":        return Func("RadialMenu_SendToTarget").Bind("!{Left}")
    case "forward":     return Func("RadialMenu_SendToTarget").Bind("!{Right}")
    case "refresh":     return Func("RadialMenu_SendToTarget").Bind("{F5}")
    case "newtab":      return Func("RadialMenu_SendToTarget").Bind("^t")
    case "closetab":    return Func("RadialMenu_SendToTarget").Bind("^w")
    case "save":        return Func("RadialMenu_SendToTarget").Bind("^s")
    case "minimize":    return Func("RadialMenu_MinimizeTarget")
    case "maximize":    return Func("RadialMenu_ToggleMaximizeTarget")
    case "closewindow": return Func("RadialMenu_SendToTarget").Bind("!{F4}")
    case "taskview":    return Func("RadialMenu_SendKeys").Bind("#{Tab}")
    case "playpause":   return Func("RadialMenu_SendKeys").Bind("{Media_Play_Pause}")
    case "mute":        return Func("RadialMenu_SendKeys").Bind("{Volume_Mute}")
    case "settings":    return Func("RadialMenu_OpenSettings")
    case "run":         return (value != "") ? Func("RadialMenu_Run").Bind(value) : ""
    case "keys":        return (value != "") ? Func("RadialMenu_SendToTarget").Bind(value) : ""
    }
    return ""
}

; ==========================================================
; --- 設定の読み書き ---
; ==========================================================
RadialMenu_DefaultConfig() {
    return {Slots: RadialMenu_DefaultSlots(), ColorMode: "Auto", OuterRadius: 120, LongPressMs: 250}
}

RadialMenu_CurrentConfig() {
    global RadialMenu_Slots, RadialMenu_ColorMode, RadialMenu_OuterRadius, RadialMenu_LongPressMs
    slots := []
    for _, slot in RadialMenu_Slots
        slots.Push({Id: slot.Id, Name: slot.Name, Value: slot.Value})
    return {Slots: slots, ColorMode: RadialMenu_ColorMode, OuterRadius: RadialMenu_OuterRadius
        , LongPressMs: RadialMenu_LongPressMs}
}

; 範囲外や不明な値を既定値に直す。↘ は常に設定項目
RadialMenu_NormalizeConfig(config) {
    global RadialMenu_SettingsSlot
    defaults := RadialMenu_DefaultConfig()
    slots := []
    for index, def in defaults.Slots {
        slot := IsObject(config.Slots) ? config.Slots[index] : ""
        if (index = RadialMenu_SettingsSlot)
            slots.Push({Id: "settings", Name: "", Value: ""})
        else if (IsObject(slot) && slot.Id != "settings" && IsObject(RadialMenu_CatalogEntry(slot.Id)))
            slots.Push({Id: RadialMenu_CatalogEntry(slot.Id).Id, Name: slot.Name, Value: slot.Value})
        else
            slots.Push(def)
    }
    colorMode := "Auto"
    for _, mode in ["Light", "Dark"] {
        if (config.ColorMode = mode)
            colorMode := mode
    }
    return {Slots: slots, ColorMode: colorMode
        , OuterRadius: RadialMenu_ClampInt(config.OuterRadius, 80, 200, defaults.OuterRadius)
        , LongPressMs: RadialMenu_ClampInt(config.LongPressMs, 100, 1000, defaults.LongPressMs)}
}

RadialMenu_ClampInt(value, low, high, fallback) {
    value := Trim(value)
    if value is not integer
        return fallback
    return Max(low, Min(high, Round(value)))
}

; 保存前の確認。問題があれば {Message, Slot, Field} を返す (Field: Value / OuterRadius / LongPressMs)
RadialMenu_ValidateConfig(config) {
    global RadialMenu_SettingsSlot
    for index, slot in config.Slots {
        if (index = RadialMenu_SettingsSlot)
            continue
        entry := RadialMenu_CatalogEntry(slot.Id)
        if (IsObject(entry) && entry.Custom && Trim(slot.Value) = "") {
            what := (entry.Custom = "path") ? "開くアプリ・ファイル" : "送るキー"
            return {Message: RadialMenu_DirectionLabel(index, config.Slots.Length()) . " の" . what . "を入力してください"
                , Slot: index, Field: "Value"}
        }
    }
    for _, spec in [{Field: "OuterRadius", Name: "大きさ", Low: 80, High: 200}
            , {Field: "LongPressMs", Name: "長押し", Low: 100, High: 1000}] {
        value := Trim(config[spec.Field])
        if value is not integer
            return {Message: spec.Name . "は " . spec.Low . "～" . spec.High . " の整数で入力してください", Field: spec.Field}
        if (value < spec.Low || value > spec.High)
            return {Message: spec.Name . "は " . spec.Low . "～" . spec.High . " の範囲で入力してください", Field: spec.Field}
    }
    return ""
}

; 設定ファイルが無い・壊れている項目は既定値になる
RadialMenu_LoadConfig(path) {
    global RadialMenu_ConfigPath
    RadialMenu_ConfigPath := path
    config := {Slots: []}
    Loop, 8 {
        IniRead, id, %path%, RadialMenu, Slot%A_Index%, %A_Space%
        IniRead, name, %path%, RadialMenu, Slot%A_Index%Name, %A_Space%
        IniRead, value, %path%, RadialMenu, Slot%A_Index%Value, %A_Space%
        ; キーが無いときの既定値 (半角空白 1 つ) は空として扱う
        config.Slots.Push({Id: Trim(id), Name: Trim(name), Value: (value = " ") ? "" : value})
    }
    IniRead, colorMode, %path%, RadialMenu, ColorMode, Auto
    IniRead, outerRadius, %path%, RadialMenu, OuterRadius, 120
    IniRead, longPressMs, %path%, RadialMenu, LongPressMs, 250
    config.ColorMode := Trim(colorMode)
    config.OuterRadius := outerRadius
    config.LongPressMs := longPressMs
    RadialMenu_ApplyConfig(config)
}

; 名前と内容は前後を " で囲んで書く (INI の読み込みが外側の引用符と前後の空白を落とすため)。
; 新しく作るファイルは UTF-16 になり、日本語や絵文字もそのまま保存できる。
RadialMenu_SaveConfig(path, config) {
    global RadialMenu_SettingsSlot
    config := RadialMenu_NormalizeConfig(config)
    try {
        SplitPath, path,, dir
        if (dir != "" && !InStr(FileExist(dir), "D")) {
            FileCreateDir, %dir%
            if (ErrorLevel)
                return false
        }
        for index, slot in config.Slots {
            if (index = RadialMenu_SettingsSlot)
                continue
            IniWrite, % slot.Id, %path%, RadialMenu, Slot%index%
            if (ErrorLevel)
                return false
            IniWrite, % """" . slot.Name . """", %path%, RadialMenu, Slot%index%Name
            IniWrite, % """" . slot.Value . """", %path%, RadialMenu, Slot%index%Value
        }
        IniWrite, % config.ColorMode, %path%, RadialMenu, ColorMode
        IniWrite, % config.OuterRadius, %path%, RadialMenu, OuterRadius
        IniWrite, % config.LongPressMs, %path%, RadialMenu, LongPressMs
        return !ErrorLevel
    } catch e {
        return false
    }
}

RadialMenu_ApplyConfig(config) {
    global RadialMenu_Slots, RadialMenu_Items, RadialMenu_ColorMode
    global RadialMenu_OuterRadius, RadialMenu_InnerRadius, RadialMenu_LongPressMs

    config := RadialMenu_NormalizeConfig(config)
    RadialMenu_Slots := config.Slots
    RadialMenu_Items := RadialMenu_BuildItems(config.Slots)
    RadialMenu_ColorMode := config.ColorMode
    RadialMenu_OuterRadius := config.OuterRadius
    ; 中央の円は既定 (120 に対して 46) と同じ比率で大きさに合わせる
    RadialMenu_InnerRadius := Round(config.OuterRadius * 46 / 120)
    RadialMenu_LongPressMs := config.LongPressMs
    ; 機能設定のホットキー一覧に新しい割り当てを反映する
    if (rebuildHelp := Func("SUI_InitHelpData"))
        rebuildHelp.Call()
}

; Windows 11 のメニューに合わせた配色 (ARGB)
RadialMenu_Palette(light) {
    if (light)
        return {Disc: 0xFFF9F9F9, Hover: 0xFFE6E6E6, Border: 0xFFC4C4C4
            , Center: 0xFFFFFFFF, CBorder: 0xFFDCDCDC, Text: 0xFF1B1B1B, Sub: 0xFF8A8A8A}
    return {Disc: 0xFF2C2C2C, Hover: 0xFF3D3D3D, Border: 0xFF4A4A4A
        , Center: 0xFF242424, CBorder: 0xFF3A3A3A, Text: 0xFFFFFFFF, Sub: 0xFF9A9A9A}
}

; ==========================================================
; --- アクション ---
; ==========================================================
RadialMenu_Copy(target := 0) {
    RadialMenu_ActivateTarget(target)
    SendInput, % Clipboard_CopyKeys()
}

; このスクリプトの他の機能を呼ぶ。名前で探すので、その機能を読み込んでいないとき (テストなど) は知らせるだけ
RadialMenu_CallFeature(name, activate, args, target := 0) {
    if (activate)
        RadialMenu_ActivateTarget(target)
    feature := Func(name)
    if !IsObject(feature) {
        RadialMenu_Notify("機能が見つかりません: " . name)
        return false
    }
    feature.Call(args*)
    return true
}

RadialMenu_SendToTarget(keys, target := 0) {
    RadialMenu_ActivateTarget(target)
    SendInput, %keys%
}

RadialMenu_SendKeys(keys, target := 0) {
    SendInput, %keys%
}

RadialMenu_Run(command, target := 0) {
    try {
        Run, %command%
    } catch {
        RadialMenu_Notify("開けませんでした: " . command)
        return false
    }
    return true
}

RadialMenu_MinimizeTarget(target := 0) {
    if RadialMenu_IsWindowTarget(target)
        WinMinimize, ahk_id %target%
}

RadialMenu_ToggleMaximizeTarget(target := 0) {
    if !RadialMenu_IsWindowTarget(target)
        return
    WinGet, state, MinMax, ahk_id %target%
    if (state = 1)
        WinRestore, ahk_id %target%
    else
        WinMaximize, ahk_id %target%
}

; タスクバーやデスクトップは最小化・最大化の対象にしない
RadialMenu_IsWindowTarget(target) {
    if (!target || !WinExist("ahk_id " . target))
        return false
    WinGetClass, targetClass, ahk_id %target%
    return !(targetClass ~= "^(Shell_TrayWnd|Shell_SecondaryTrayWnd|Progman|WorkerW)$")
}

RadialMenu_Notify(message) {
    ToolTip, %message%
    SetTimer, RadialMenu_ClearNotify, -3000
}

RadialMenu_ClearNotify() {
    ToolTip
}

; 選択中のテキストを Google 検索する。クリップボードは元に戻す。
RadialMenu_SearchSelection(target := 0) {
    RadialMenu_ActivateTarget(target)
    saved := ClipboardAll
    empty := ""
    if !ClipboardWrite(empty)
        return false
    SendInput, % Clipboard_CopyKeys()
    ClipWait, 0.4
    query := ErrorLevel ? "" : Trim(Clipboard, " `t`r`n")
    ClipboardWrite(saved)
    if (query = "")
        return false
    Run, % "https://www.google.com/search?q=" . RadialMenu_UriEncode(query)
    return true
}

; 中ボタンの押下はウィンドウをアクティブにしないため、キー送信前にマウス下のウィンドウへ切り替える
RadialMenu_ActivateTarget(target) {
    if (!target || !WinExist("ahk_id " . target))
        return false
    WinGetClass, targetClass, ahk_id %target%
    if targetClass in Shell_TrayWnd,Shell_SecondaryTrayWnd
        return false
    if !WinActive("ahk_id " . target) {
        WinActivate, ahk_id %target%
        WinWaitActive, ahk_id %target%, , 0.2
    }
    return true
}

RadialMenu_UriEncode(str) {
    size := StrPut(str, "UTF-8")
    VarSetCapacity(buf, size, 0)
    StrPut(str, &buf, "UTF-8")
    out := ""
    count := size - 1 ; 末尾の NUL を除く
    Loop, %count% {
        code := NumGet(buf, A_Index - 1, "UChar")
        ch := Chr(code)
        out .= (code < 0x80 && RegExMatch(ch, "^[A-Za-z0-9\-_.~]$")) ? ch : Format("%{:02X}", code)
    }
    return out
}

; ==========================================================
; --- ホットキーから呼ぶ入口 ---
; ==========================================================
RadialMenu_CanOpen() {
    MouseGetPos, , , hwnd
    return !(hwnd && WinExist("ahk_id " . hwnd . " ahk_group RadialMenuExcludeGroup"))
}

; 押した / 離したホットキーは記録だけしてすぐ終える。
; ・ホットキーのスレッドが長く続くと、連打した次の押下が捨てられる (#MaxThreadsPerHotkey 1)
; ・押した処理の開始が遅れても、離した記録の番号と比べれば離したかどうかが分かる
; メニューの表示や通常クリックの送信はタイマー (RadialMenu_ProcessPresses) で順に行う。
RadialMenu_OnButtonDown() {
    global RadialMenu_Presses, RadialMenu_EventNo
    CoordMode, Mouse, Screen
    MouseGetPos, x, y, target
    RadialMenu_EventNo += 1
    RadialMenu_Presses.Push({No: RadialMenu_EventNo, X: x, Y: y, Target: target, Time: A_TickCount})
    SetTimer, RadialMenu_ProcessPresses, -1
}

RadialMenu_OnButtonUp() {
    global RadialMenu_EventNo, RadialMenu_LastUpNo
    RadialMenu_EventNo += 1
    RadialMenu_LastUpNo := RadialMenu_EventNo
}

; 全入力解除 (Ctrl+Shift+Alt+Esc) 用: 待っている押下を捨て、開いていれば何も実行せずに閉じる
RadialMenu_ResetState() {
    global RadialMenu_Presses, RadialMenu_EventNo, RadialMenu_LastUpNo
    global RadialMenu_CancelRequested, RadialMenu_Active
    RadialMenu_Presses := []
    RadialMenu_LastUpNo := RadialMenu_EventNo
    if (RadialMenu_Active)
        RadialMenu_CancelRequested := true
}

RadialMenu_ProcessPresses() {
    global RadialMenu_Presses, RadialMenu_Active
    if (RadialMenu_Active) ; 処理中に押された分は、この後の while で続けて処理される
        return
    RadialMenu_Active := true
    try {
        while (RadialMenu_Presses.Length())
            RadialMenu_HandlePress(RadialMenu_Presses.RemoveAt(1))
    } finally {
        RadialMenu_Active := false
    }
}

RadialMenu_HandlePress(press) {
    global RadialMenu_Items, RadialMenu_ClickFn
    try {
        result := RadialMenu_Track(press)
    } finally {
        RadialMenu_Hide()
    }
    ; 画面端で中心を寄せるためにカーソルを動かした場合は元の位置へ戻す
    if (result.Moved)
        DllCall("SetCursorPos", "Int", press.X, "Int", press.Y)
    if (result.Cancelled)
        return
    if (!result.Shown) {
        ; 長押しの時間より前に離した = 通常の中クリック
        RadialMenu_ClickFn.Call()
        return
    }
    if (result.Sel) {
        action := RadialMenu_Items[result.Sel].Action
        if IsObject(action) ; (なし) の方向は何もしない
            action.Call(press.Target)
    }
}

; SendInput は送る間に待ち時間を入れないので、本体を塞がない (Click は既定で 1 回ごとに 10ms 待つ)
RadialMenu_SendMiddleClick() {
    SendInput, {MButton}
}

; 長押しの時間に達するまでは何も表示せず、カーソルも動かさずに待つ。
; 達したら押した位置にメニューを出し、離したときの選択を返す
RadialMenu_Track(press) {
    global RadialMenu_LastUpNo, RadialMenu_CancelRequested, RadialMenu_Items
    global RadialMenu_Hwnd, RadialMenu_LongPressMs

    n := RadialMenu_Items.Length()
    hover := []
    Loop, %n%
        hover.Push(0.0)
    sel := 0
    shown := false
    moved := false
    sawPhysical := false

    Loop {
        if (RadialMenu_CancelRequested || RadialMenu_LastUpNo > press.No)
            break
        ; 実マウスは物理状態でも離したことが分かる (離した記録が届かなかったときの保険)。
        ; Sunshine/Moonlight 経由の注入入力は物理状態に出ないため、記録だけで判断する
        if GetKeyState("MButton", "P")
            sawPhysical := true
        else if (sawPhysical)
            break
        if (!shown) {
            if (A_TickCount - press.Time < RadialMenu_LongPressMs) {
                Sleep, 10
                continue
            }
            ; 長押しになった。表示の準備をし、画面端ならメニューが収まるよう中心とカーソルを内側へ寄せる
            monitor := RadialMenu_MonitorFromPoint(press.X, press.Y)
            S := RadialMenu_EnsureSurface(monitor.Dpi / 96)
            colors := RadialMenu_ReadColors()
            center := RadialMenu_ClampCenter(press.X, press.Y, S.ROut + 8 * S.Scale, monitor)
            cx := center.X, cy := center.Y
            moved := (cx != press.X || cy != press.Y)
            if (moved)
                DllCall("SetCursorPos", "Int", cx, "Int", cy)
            x := cx - S.W // 2
            y := cy - S.W // 2
            shownAt := A_TickCount
        }
        MouseGetPos, mx, my
        sel := RadialMenu_HitTest(mx - cx, my - cy, n, S.RIn)
        Loop, %n%
            hover[A_Index] += ((A_Index = sel) - hover[A_Index]) * 0.5

        RadialMenu_Draw(S, colors, hover, sel)
        RadialMenu_Present(S, x, y, Round(255 * Min(1, (A_TickCount - shownAt) / 90)))
        if (!shown) {
            RadialMenu_ShowOnTop()
            shown := true
        }
        Sleep, 10
    }
    held := A_TickCount - press.Time
    cancelled := RadialMenu_CancelRequested
    RadialMenu_CancelRequested := false

    if (shown && !cancelled) {
        Loop, 4 { ; 短いフェードアウト
            RadialMenu_Present(S, x, y, Round(255 * (1 - A_Index / 4)))
            Sleep, 12
        }
    }
    return {Sel: (shown && !cancelled) ? sel : 0, Held: held, Shown: shown, Moved: moved, Cancelled: cancelled}
}

; 最前面グループの一番上に、アクティブにせずに出す。隠していたウィンドウを ShowWindow で出すと
; 前回の重なり順のままになり、後から前に出た他の最前面ウィンドウ (常に手前に表示するアプリ等) の下に隠れる
RadialMenu_ShowOnTop() {
    global RadialMenu_Hwnd
    DllCall("SetWindowPos", "Ptr", RadialMenu_Hwnd, "Ptr", -1 ; HWND_TOPMOST
        , "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x53) ; NOSIZE | NOMOVE | NOACTIVATE | SHOWWINDOW
}

RadialMenu_Hide() {
    global RadialMenu_Hwnd
    if (RadialMenu_Hwnd)
        DllCall("ShowWindow", "Ptr", RadialMenu_Hwnd, "Int", 0)
}

; ==========================================================
; --- 計算 (描画に依存しない部分) ---
; ==========================================================

; 中心からの差分 (dx, dy) がどの項目を指すか。中央の円の内側は 0
RadialMenu_HitTest(dx, dy, count, innerRadius) {
    if (count < 1 || Sqrt(dx * dx + dy * dy) <= innerRadius)
        return 0
    step := 360 / count
    angle := DllCall("msvcrt\atan2", "Double", dy, "Double", dx, "CDECL Double") * 57.29577951308232
    index := Mod(Round((angle + 90) / step), count)
    return (index < 0 ? index + count : index) + 1
}

; 画面端でメニューがはみ出さないよう中心を寄せる
RadialMenu_ClampCenter(x, y, margin, bounds) {
    return {X: Round(Max(bounds.Left + margin, Min(bounds.Right - margin, x)))
        , Y: Round(Max(bounds.Top + margin, Min(bounds.Bottom - margin, y)))}
}

; 2 つの ARGB 色を t (0..1) で混ぜる
RadialMenu_Mix(c1, c2, t) {
    t := Max(0, Min(1, t))
    result := 0
    Loop, 4 {
        shift := (A_Index - 1) * 8
        a := (c1 >> shift) & 0xFF
        b := (c2 >> shift) & 0xFF
        result |= Round(a + (b - a) * t) << shift
    }
    return result
}

; AccentPalette = 明るい順に 8 色 (各 RGBA 4 バイト)。
; ライトでは 5 番目、ダークでは 2 番目を Windows 自身が使う
RadialMenu_AccentFromPalette(hex, light) {
    if !RegExMatch(hex, "^[0-9A-Fa-f]{64}$")
        return light ? 0x0067C0 : 0x4CC2FF
    ; v1 は式の途中の文字列 "0x.." を数値にしないため、変数に入れてから変換する
    value := "0x" . SubStr(hex, light ? 33 : 9, 6)
    return value + 0
}

RadialMenu_DirectionLabel(index, count) {
    static arrows := ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]
    return (count = 8) ? arrows[index] : "項目" . index
}

RadialMenu_ReadColors() {
    global RadialMenu_ColorMode, RadialMenu_AccentColor

    light := true
    if (RadialMenu_ColorMode = "Dark") {
        light := false
    } else if (RadialMenu_ColorMode != "Light") {
        RegRead, appsLight, HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize, AppsUseLightTheme
        if (!ErrorLevel)
            light := (appsLight != 0)
    }

    accent := RadialMenu_AccentColor
    if accent is not integer
    {
        RegRead, palette, HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent, AccentPalette
        accent := RadialMenu_AccentFromPalette(ErrorLevel ? "" : palette, light)
    }
    return {Light: light, Palette: RadialMenu_Palette(light), Accent: accent & 0xFFFFFF}
}

; 点を含むモニターの範囲と DPI。main.ahk はスレッドを Per-Monitor v2 にしているため物理座標で扱う
RadialMenu_MonitorFromPoint(x, y) {
    hmon := (A_PtrSize = 8)
        ? DllCall("MonitorFromPoint", "Int64", (x & 0xFFFFFFFF) | (y << 32), "UInt", 2, "Ptr")
        : DllCall("MonitorFromPoint", "Int", x, "Int", y, "UInt", 2, "Ptr")
    VarSetCapacity(info, 40, 0)
    NumPut(40, info, 0, "UInt")
    if (hmon && DllCall("GetMonitorInfoW", "Ptr", hmon, "Ptr", &info)) {
        monitor := {Left: NumGet(info, 4, "Int"), Top: NumGet(info, 8, "Int")
            , Right: NumGet(info, 12, "Int"), Bottom: NumGet(info, 16, "Int")
            , WorkLeft: NumGet(info, 20, "Int"), WorkTop: NumGet(info, 24, "Int")
            , WorkRight: NumGet(info, 28, "Int"), WorkBottom: NumGet(info, 32, "Int")}
    } else {
        monitor := {Left: 0, Top: 0, Right: A_ScreenWidth, Bottom: A_ScreenHeight
            , WorkLeft: 0, WorkTop: 0, WorkRight: A_ScreenWidth, WorkBottom: A_ScreenHeight}
    }
    dpiX := 0, dpiY := 0
    if (hmon)
        DllCall("shcore\GetDpiForMonitor", "Ptr", hmon, "Int", 0, "UInt*", dpiX, "UInt*", dpiY)
    monitor.Dpi := (dpiX > 0) ? dpiX : A_ScreenDPI
    return monitor
}

; ==========================================================
; --- 描画 ---
; ==========================================================
RadialMenu_Draw(S, colors, hover, sel) {
    global RadialMenu_Items

    P := colors.Palette
    G := S.G
    k := S.Scale ; 倍率。v1 の変数名は大文字小文字を区別しないので s にすると S を上書きする
    c := S.W / 2
    rIn := S.RIn
    rOut := S.ROut
    n := RadialMenu_Items.Length()
    step := 360 / n

    DllCall("gdiplus\GdipGraphicsClear", "Ptr", G, "UInt", 0)

    ; 影 (Windows のメニューと同じくらい控えめに)
    Loop, 6
        RadialMenu_Ring(G, 0x06000000, c, c + 4 * k, rOut - 6 * k, (12 + A_Index * 3) * k)

    RadialMenu_Disc(G, P.Disc, c, c, rOut)

    ; 選択中の区画
    for i, item in RadialMenu_Items {
        if (hover[i] < 0.01)
            continue
        mid := -90 + (i - 1) * step
        RadialMenu_Wedge(G, RadialMenu_Mix(P.Disc, P.Hover, hover[i]), c, c, rIn, rOut, mid - step / 2, step)
    }

    RadialMenu_Ring(G, P.Border, c, c, rOut - k / 2, k)

    ; 選択中を示すアクセントカラーの線
    for i, item in RadialMenu_Items {
        if (hover[i] < 0.01)
            continue
        mid := -90 + (i - 1) * step
        color := colors.Accent | (Round(255 * hover[i]) << 24)
        RadialMenu_Arc(G, color, c, c, rOut - 4.5 * k, 3 * k, mid - step / 3, step * 2 / 3)
    }

    ; アイコン
    rr := (rIn + rOut) / 2
    for i, item in RadialMenu_Items {
        rad := (-90 + (i - 1) * step) * 0.017453292519943295
        px := c + rr * Cos(rad)
        py := c + rr * Sin(rad)
        if (item.Icon != "")
            RadialMenu_Text(S, Chr(item.Icon), S.FontIcon, P.Text, px, py)
    }

    ; 中央の円: 選択中は項目名、それ以外は ×
    RadialMenu_Disc(G, P.Center, c, c, rIn)
    RadialMenu_Ring(G, P.CBorder, c, c, rIn - k / 2, k)
    if (sel) {
        DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", G, "Int", 3)
        RadialMenu_Text(S, RadialMenu_Items[sel].Label, S.FontLabel, P.Text, c, c, S.FmtWrap, 2 * rIn - 10 * k)
        DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", G, "Int", 4)
    } else {
        RadialMenu_Text(S, Chr(0xE711), S.FontIconS, P.Sub, c, c)
    }
}

; 扇形 (rIn から rOut、start から sweep 度)
RadialMenu_Wedge(G, color, cx, cy, rIn, rOut, start, sweep) {
    path := 0, brush := 0
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", path)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path
        , "Float", cx - rOut, "Float", cy - rOut, "Float", 2 * rOut, "Float", 2 * rOut
        , "Float", start, "Float", sweep)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path
        , "Float", cx - rIn, "Float", cy - rIn, "Float", 2 * rIn, "Float", 2 * rIn
        , "Float", start + sweep, "Float", -sweep)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", brush)
    DllCall("gdiplus\GdipFillPath", "Ptr", G, "Ptr", brush, "Ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
}

RadialMenu_Disc(G, color, cx, cy, r) {
    brush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", brush)
    DllCall("gdiplus\GdipFillEllipse", "Ptr", G, "Ptr", brush
        , "Float", cx - r, "Float", cy - r, "Float", 2 * r, "Float", 2 * r)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

RadialMenu_Ring(G, color, cx, cy, r, width) {
    pen := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", pen)
    DllCall("gdiplus\GdipDrawEllipse", "Ptr", G, "Ptr", pen
        , "Float", cx - r, "Float", cy - r, "Float", 2 * r, "Float", 2 * r)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}

RadialMenu_Arc(G, color, cx, cy, r, width, start, sweep) {
    pen := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", pen)
    DllCall("gdiplus\GdipSetPenStartCap", "Ptr", pen, "Int", 2)
    DllCall("gdiplus\GdipSetPenEndCap", "Ptr", pen, "Int", 2)
    DllCall("gdiplus\GdipDrawArc", "Ptr", G, "Ptr", pen
        , "Float", cx - r, "Float", cy - r, "Float", 2 * r, "Float", 2 * r
        , "Float", start, "Float", sweep)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}

; (cx, cy) を中心に文字を描く。fmt と width を渡すと幅内で折り返す
RadialMenu_Text(S, str, font, color, cx, cy, fmt := 0, width := 0) {
    if (!font || str = "")
        return
    if (width <= 0)
        width := 400 * S.Scale
    height := 120 * S.Scale
    VarSetCapacity(rect, 16, 0)
    NumPut(cx - width / 2, rect, 0, "Float")
    NumPut(cy - height / 2, rect, 4, "Float")
    NumPut(width, rect, 8, "Float")
    NumPut(height, rect, 12, "Float")
    brush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", brush)
    DllCall("gdiplus\GdipDrawString", "Ptr", S.G, "WStr", str, "Int", -1
        , "Ptr", font, "Ptr", &rect, "Ptr", fmt ? fmt : S.Fmt, "Ptr", brush)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

; 描いた内容をウィンドウへ反映する (alpha = 全体の不透明度)
RadialMenu_Present(S, x, y, alpha) {
    global RadialMenu_Hwnd
    VarSetCapacity(pt, 8, 0), VarSetCapacity(size, 8, 0), VarSetCapacity(src, 8, 0)
    NumPut(x, pt, 0, "Int"), NumPut(y, pt, 4, "Int")
    NumPut(S.W, size, 0, "Int"), NumPut(S.W, size, 4, "Int")
    blend := (Max(0, Min(255, alpha)) << 16) | (1 << 24) ; AC_SRC_ALPHA
    return DllCall("UpdateLayeredWindow", "Ptr", RadialMenu_Hwnd, "Ptr", 0, "Ptr", &pt, "Ptr", &size
        , "Ptr", S.Hdc, "Ptr", &src, "UInt", 0, "UInt*", blend, "UInt", 2) ; ULW_ALPHA
}

; ==========================================================
; --- 描画先の準備 / 後始末 ---
; ==========================================================

; 倍率ごとに描画先とフォントを作る。モニターをまたいで倍率が変わったら作り直す
RadialMenu_EnsureSurface(scale) {
    global RadialMenu_Surface, RadialMenu_Hwnd, RadialMenu_OuterRadius, RadialMenu_InnerRadius

    ; 倍率か大きさの設定が変わったら作り直す
    if (IsObject(RadialMenu_Surface) && RadialMenu_Surface.Scale = scale
        && RadialMenu_Surface.Outer = RadialMenu_OuterRadius && RadialMenu_Surface.Inner = RadialMenu_InnerRadius)
        return RadialMenu_Surface

    if !RadialMenu_StartGdip()
        throw Exception("GDI+ を開始できません")
    if (!RadialMenu_Hwnd) {
        ; クリック透過 + フォーカスを奪わないレイヤードウィンドウ
        Gui, RadialMenu:New, -Caption +AlwaysOnTop +ToolWindow -DPIScale +E0x80000 +E0x8000000 +E0x20 +HwndmenuHwnd
        RadialMenu_Hwnd := menuHwnd
    }
    RadialMenu_DestroySurface()

    S := {Scale: scale, Outer: RadialMenu_OuterRadius, Inner: RadialMenu_InnerRadius}
    S.ROut := RadialMenu_OuterRadius * scale
    S.RIn := RadialMenu_InnerRadius * scale
    S.W := Round(S.ROut * 2 + 48 * scale)

    ; 上から下へ並ぶ 32bit DIB (高さを負にする)
    VarSetCapacity(bi, 40, 0)
    NumPut(40, bi, 0, "UInt")
    NumPut(S.W, bi, 4, "Int")
    NumPut(-S.W, bi, 8, "Int")
    NumPut(1, bi, 12, "UShort")
    NumPut(32, bi, 14, "UShort")
    bits := 0
    S.Hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
    S.Hbm := DllCall("CreateDIBSection", "Ptr", S.Hdc, "Ptr", &bi, "UInt", 0, "Ptr*", bits, "Ptr", 0, "UInt", 0, "Ptr")
    S.Bits := bits
    S.Obm := DllCall("SelectObject", "Ptr", S.Hdc, "Ptr", S.Hbm, "Ptr")

    graphics := 0
    DllCall("gdiplus\GdipCreateFromHDC", "Ptr", S.Hdc, "Ptr*", graphics)
    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4)
    DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", graphics, "Int", 4)
    S.G := graphics

    ; Fmt = 1 行で中央揃え (NoWrap | NoClip) / FmtWrap = 幅内で折り返して中央揃え
    fmt := 0, fmtWrap := 0
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0x5000, "Int", 0, "Ptr*", fmt)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", 1)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "Int", 0, "Ptr*", fmtWrap)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmtWrap, "Int", 1)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmtWrap, "Int", 1)
    S.Fmt := fmt
    S.FmtWrap := fmtWrap

    iconFonts := ["Segoe Fluent Icons", "Segoe MDL2 Assets"]
    textFonts := ["Yu Gothic UI", "Meiryo UI", "Segoe UI"]
    S.FontIcon  := RadialMenu_CreateFont(iconFonts, 18 * scale)
    S.FontIconS := RadialMenu_CreateFont(iconFonts, 11 * scale)
    S.FontLabel := RadialMenu_CreateFont(textFonts, 13 * scale)

    RadialMenu_Surface := S
    return S
}

; names の中で最初に見つかったフォントを作る (サイズはピクセル単位)
RadialMenu_CreateFont(names, size) {
    for _, name in names {
        family := 0
        if (DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", name, "Ptr", 0, "Ptr*", family) || !family)
            continue
        font := 0
        DllCall("gdiplus\GdipCreateFont", "Ptr", family, "Float", size, "Int", 0, "Int", 2, "Ptr*", font)
        DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", family)
        if (font)
            return font
    }
    return 0
}

RadialMenu_StartGdip() {
    global RadialMenu_GdipToken
    if (RadialMenu_GdipToken)
        return true
    if !DllCall("GetModuleHandle", "Str", "gdiplus", "Ptr")
        DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
    VarSetCapacity(startupInput, A_PtrSize = 8 ? 24 : 16, 0)
    NumPut(1, startupInput, 0, "UInt") ; GdiplusVersion
    token := 0
    DllCall("gdiplus\GdiplusStartup", "Ptr*", token, "Ptr", &startupInput, "Ptr", 0)
    RadialMenu_GdipToken := token
    return token != 0
}

RadialMenu_DestroySurface() {
    global RadialMenu_Surface
    S := RadialMenu_Surface
    if !IsObject(S)
        return
    for _, key in ["FontIcon", "FontIconS", "FontLabel"] {
        if (S[key])
            DllCall("gdiplus\GdipDeleteFont", "Ptr", S[key])
    }
    for _, key in ["Fmt", "FmtWrap"] {
        if (S[key])
            DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", S[key])
    }
    if (S.G)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", S.G)
    if (S.Hdc) {
        DllCall("SelectObject", "Ptr", S.Hdc, "Ptr", S.Obm)
        DllCall("DeleteObject", "Ptr", S.Hbm)
        DllCall("DeleteDC", "Ptr", S.Hdc)
    }
    RadialMenu_Surface := ""
}

; テストと再読み込み前の後始末用
RadialMenu_Dispose() {
    global RadialMenu_Hwnd, RadialMenu_GdipToken
    RadialMenu_DestroySurface()
    if (RadialMenu_Hwnd) {
        Gui, RadialMenu:Destroy
        RadialMenu_Hwnd := 0
    }
    if (RadialMenu_GdipToken) {
        DllCall("gdiplus\GdiplusShutdown", "Ptr", RadialMenu_GdipToken)
        RadialMenu_GdipToken := 0
    }
}
