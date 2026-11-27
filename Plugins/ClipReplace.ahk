; ==============================================================================
; ClipReplace.ahk
; クリップボードの文字列を辞書の対応関係で一括置換するGUI。ホットキーは main.ahk。
; 依存: Clipboard.ahk (ClipboardWrite), Application.ahk (CloseToolTip), Lib\MonitorDpi.ahk
; 辞書: config\ClipReplace\dict1～9.tsv (UTF-8, 1行1語「置換前<TAB>置換後」)
;       \t \n \r \\ はタブ・改行・円記号。行頭 # は設定/コメント行 (置換前の先頭 # は \#)。
; ==============================================================================

global ClipReplace_DictCount  := 9
global ClipReplace_ConfigDir  := A_ScriptDir . "\config\ClipReplace"
global ClipReplace_GuiHwnd    := 0
global ClipReplace_TargetHwnd := 0
global ClipReplace_DictNo     := 1
global ClipReplace_Dict       := ""
global ClipReplace_Names      := []
global ClipReplace_UseCRLF    := true
global ClipReplace_DictDDL, ClipReplace_NameEdit, ClipReplace_CaseCB, ClipReplace_WordCB
global ClipReplace_LV, ClipReplace_FromEdit, ClipReplace_ToEdit
global ClipReplace_SourceEdit, ClipReplace_ResultEdit, ClipReplace_Status

ClipReplace_Open(dictNo := 1) {
    if (ClipReplace_GuiHwnd && WinActive("ahk_id " . ClipReplace_GuiHwnd)) {
        ; 表示中は辞書だけ切り替え、編集中の本文は保持する。
        ClipReplace_SelectDict(dictNo)
        return
    }
    ClipReplace_TargetHwnd := WinExist("A")
    ; 閉じると破棄するので、開くたびに作業中のウィンドウがあるモニターの拡大率で作り、その中央に置く
    created := !ClipReplace_GuiHwnd
    if (created) {
        monitor := MonitorDpi_FromWindow(ClipReplace_TargetHwnd)
        ClipReplace_BuildGui(monitor.Dpi)
    }
    ClipReplace_SetSource(ClipReplace_ReadClipboardText())
    ClipReplace_SelectDict(dictNo)
    if (created)
        MonitorDpi_PlaceCentered("ClipReplace", ClipReplace_GuiHwnd, 765, 513, monitor)
    MonitorDpi_Show(ClipReplace_GuiHwnd)
}

ClipReplace_BuildGui(dpi := 96) {
    ClipReplace_Names := []
    Loop, %ClipReplace_DictCount%
        ClipReplace_Names[A_Index] := ClipReplace_LoadDict(ClipReplace_DictPath(A_Index)).Name

    s := dpi / 96
    Gui, ClipReplace:New, +AlwaysOnTop +HwndhGui -DPIScale, クリップボード置換
    Gui, ClipReplace:Default
    ClipReplace_GuiHwnd := hGui
    Gui, ClipReplace:Font, % MonitorDpi_FontOption(9, dpi), Segoe UI
    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x10 y13 w30", s), 辞書
    Gui, ClipReplace:Add, DropDownList, % MonitorDpi_ScaleOptions("x42 y10 w200 AltSubmit vClipReplace_DictDDL gClipReplace_OnDictChange", s), % ClipReplace_DictChoices()
    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x256 y13 w30", s), 名前
    Gui, ClipReplace:Add, Edit, % MonitorDpi_ScaleOptions("x288 y10 w150 h22 vClipReplace_NameEdit gClipReplace_OnNameChange", s)
    Gui, ClipReplace:Add, CheckBox, % MonitorDpi_ScaleOptions("x456 y13 w140 vClipReplace_CaseCB gClipReplace_OnOptionChange", s), 大文字/小文字を区別
    Gui, ClipReplace:Add, CheckBox, % MonitorDpi_ScaleOptions("x605 y13 w150 vClipReplace_WordCB gClipReplace_OnOptionChange", s), 英数字は単語単位

    Gui, ClipReplace:Add, ListView, % MonitorDpi_ScaleOptions("x10 y42 w340 h330 AltSubmit Grid -Multi NoSortHdr vClipReplace_LV gClipReplace_OnListEvent", s), 置換前|置換後|件数
    LV_ModifyCol(1, Round(135 * s))
    LV_ModifyCol(2, Round(135 * s))
    LV_ModifyCol(3, Round(45 * s) . " Integer")
    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x10 y384 w48", s), 置換前
    Gui, ClipReplace:Add, Edit, % MonitorDpi_ScaleOptions("x60 y381 w290 h22 vClipReplace_FromEdit", s)
    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x10 y412 w48", s), 置換後
    Gui, ClipReplace:Add, Edit, % MonitorDpi_ScaleOptions("x60 y409 w290 h22 vClipReplace_ToEdit", s)
    Gui, ClipReplace:Add, Button, % MonitorDpi_ScaleOptions("x60 y439 w140 h26 gClipReplace_AddEntry", s), 追加 / 更新
    Gui, ClipReplace:Add, Button, % MonitorDpi_ScaleOptions("x210 y439 w140 h26 gClipReplace_DeleteEntry", s), 削除

    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x365 y42 w390", s), クリップボード
    Gui, ClipReplace:Add, Edit, % MonitorDpi_ScaleOptions("x365 y60 w390 h180 Multi vClipReplace_SourceEdit gClipReplace_OnSourceChange", s)
    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x365 y250 w390", s), 置換結果
    Gui, ClipReplace:Add, Edit, % MonitorDpi_ScaleOptions("x365 y268 w390 h197 Multi vClipReplace_ResultEdit", s)

    Gui, ClipReplace:Add, Text, % MonitorDpi_ScaleOptions("x10 y481 w425 vClipReplace_Status", s)
    Gui, ClipReplace:Add, Button, % MonitorDpi_ScaleOptions("x445 y475 w100 h28 gClipReplace_Paste", s), 貼り付け(&P)
    Gui, ClipReplace:Add, Button, % MonitorDpi_ScaleOptions("x550 y475 w100 h28 gClipReplace_Copy", s), コピー(&C)
    Gui, ClipReplace:Add, Button, % MonitorDpi_ScaleOptions("x655 y475 w100 h28 gClipReplace_Close", s), 閉じる
    ; Enter は置換前/置換後の入力中なら登録、それ以外はコピーとして扱う。
    Gui, ClipReplace:Add, Button, x0 y0 w0 h0 Hidden Default gClipReplace_DefaultAction
}

ClipReplace_Close() {
    Gui, ClipReplace:Destroy
    ClipReplace_GuiHwnd := 0
}

ClipReplaceGuiClose() {
    ClipReplace_Close()
}

ClipReplaceGuiEscape() {
    ClipReplace_Close()
}

ClipReplace_SelectDict(dictNo) {
    if dictNo is not integer
        dictNo := 1
    if (dictNo < 1 || dictNo > ClipReplace_DictCount)
        dictNo := 1
    ClipReplace_DictNo := dictNo
    ClipReplace_Dict := ClipReplace_LoadDict(ClipReplace_DictPath(dictNo))
    GuiControl, ClipReplace:Choose, ClipReplace_DictDDL, %dictNo%
    GuiControl, ClipReplace:, ClipReplace_NameEdit, % ClipReplace_Dict.Name
    GuiControl, ClipReplace:, ClipReplace_CaseCB, % ClipReplace_Dict.CaseSense ? 1 : 0
    GuiControl, ClipReplace:, ClipReplace_WordCB, % ClipReplace_Dict.WholeWord ? 1 : 0
    ClipReplace_ClearEntryFields()
    ClipReplace_Refresh(true)
}

ClipReplace_Refresh(rebuildList := false) {
    source := ClipReplace_GetEditText("ClipReplace_SourceEdit")
    try {
        result := ClipReplace_Apply(source, ClipReplace_Dict, counts)
    } catch e {
        GuiControl, ClipReplace:, ClipReplace_ResultEdit, % source
        ClipReplace_SetStatus("置換できません: " . e.Message)
        return
    }
    GuiControl, ClipReplace:, ClipReplace_ResultEdit, % result
    ClipReplace_UpdateList(counts, rebuildList)

    total := 0, used := 0
    for _, count in counts
        total += count, used += (count > 0)
    status := "辞書" . ClipReplace_DictNo . ": " . ClipReplace_Dict.Entries.Length() . "語 / "
    if (ClipReplace_Dict.LoadError)
        status := "辞書" . ClipReplace_DictNo . "を読み込めません (編集は保存されません)"
    else if (source = "")
        status .= "クリップボードにテキストがありません"
    else
        status .= "置換 " . total . "箇所 (" . used . "語)"
    ClipReplace_SetStatus(status)
}

ClipReplace_UpdateList(counts, rebuild) {
    Gui, ClipReplace:Default
    Gui, ClipReplace:ListView, ClipReplace_LV
    entries := ClipReplace_Dict.Entries
    if (!rebuild && LV_GetCount() = entries.Length()) {
        for index in entries
            LV_Modify(index, "Col3", counts[index])
        return
    }
    GuiControl, ClipReplace:-Redraw, ClipReplace_LV
    LV_Delete()
    for index, entry in entries
        LV_Add("", ClipReplace_DisplayText(entry.From), ClipReplace_DisplayText(entry.To), counts[index])
    GuiControl, ClipReplace:+Redraw, ClipReplace_LV
}

ClipReplace_SetStatus(text) {
    GuiControl, ClipReplace:, ClipReplace_Status, % text
}

ClipReplace_SetSource(text) {
    ClipReplace_UseCRLF := InStr(text, "`r`n") || !InStr(text, "`n")
    GuiControl, ClipReplace:, ClipReplace_SourceEdit, % text
}

ClipReplace_GetEditText(control) {
    GuiControlGet, text, ClipReplace:, %control%
    ; Edit は改行を LF で返すため、元のクリップボードの改行形式に戻す。
    return ClipReplace_UseCRLF ? StrReplace(text, "`n", "`r`n") : text
}

ClipReplace_ReadClipboardText() {
    ; ファイル一覧や画像は文字列化せず、テキスト形式のみ扱う。
    if !(DllCall("IsClipboardFormatAvailable", "UInt", 13)
        || DllCall("IsClipboardFormatAvailable", "UInt", 1))
        return ""
    return Clipboard
}

ClipReplace_DictChoices() {
    choices := ""
    Loop, %ClipReplace_DictCount% {
        name := StrReplace(ClipReplace_Names[A_Index], "|", "｜")
        choices .= "|辞書" . A_Index . (name != "" ? " - " . name : "")
    }
    return SubStr(choices, 2)
}

ClipReplace_ClearEntryFields() {
    GuiControl, ClipReplace:, ClipReplace_FromEdit
    GuiControl, ClipReplace:, ClipReplace_ToEdit
}

; ==========================================================
; --- GUI イベント ---
; ==========================================================
ClipReplace_OnDictChange() {
    GuiControlGet, dictNo, ClipReplace:, ClipReplace_DictDDL
    ClipReplace_SelectDict(dictNo)
}

ClipReplace_OnNameChange() {
    GuiControlGet, name, ClipReplace:, ClipReplace_NameEdit
    ; GuiControl による設定でも呼ばれるため、変化がなければ保存しない。
    if (name == ClipReplace_Dict.Name)
        return
    ClipReplace_Dict.Name := name
    if (ClipReplace_SaveCurrent()) {
        ClipReplace_Names[ClipReplace_DictNo] := name
        GuiControl, ClipReplace:, ClipReplace_DictDDL, % "|" . ClipReplace_DictChoices()
        GuiControl, ClipReplace:Choose, ClipReplace_DictDDL, %ClipReplace_DictNo%
    }
}

ClipReplace_OnOptionChange() {
    GuiControlGet, caseSense, ClipReplace:, ClipReplace_CaseCB
    GuiControlGet, wholeWord, ClipReplace:, ClipReplace_WordCB
    ClipReplace_Dict.CaseSense := caseSense
    ClipReplace_Dict.WholeWord := wholeWord
    ClipReplace_Commit()
}

ClipReplace_OnSourceChange() {
    ClipReplace_Refresh()
}

ClipReplace_OnListEvent(ctrlHwnd, guiEvent, eventInfo, errLevel := "") {
    if (guiEvent == "I" && InStr(errLevel, "S", true)) {
        entry := ClipReplace_Dict.Entries[eventInfo]
        if (IsObject(entry)) {
            GuiControl, ClipReplace:, ClipReplace_FromEdit, % entry.From
            GuiControl, ClipReplace:, ClipReplace_ToEdit, % entry.To
        }
    } else if (guiEvent == "K" && eventInfo = 46) {  ; Delete
        ClipReplace_DeleteEntry()
    }
}

ClipReplace_DefaultAction() {
    GuiControlGet, focused, ClipReplace:FocusV
    if (focused = "ClipReplace_FromEdit" || focused = "ClipReplace_ToEdit")
        ClipReplace_AddEntry()
    else if (focused != "ClipReplace_NameEdit")
        ClipReplace_Copy()
}

ClipReplace_AddEntry() {
    GuiControlGet, from, ClipReplace:, ClipReplace_FromEdit
    GuiControlGet, to, ClipReplace:, ClipReplace_ToEdit
    if (from = "") {
        ClipReplace_SetStatus("置換前の文字列を入力してください")
        return false
    }
    entries := ClipReplace_Dict.Entries
    index := ClipReplace_FindEntry(entries, from)
    if (index)
        entries[index].To := to
    else
        index := entries.Push({From: from, To: to})
    saved := ClipReplace_Commit()
    ClipReplace_ClearEntryFields()
    GuiControl, ClipReplace:Focus, ClipReplace_FromEdit
    LV_Modify(index, "Vis")
    return saved
}

ClipReplace_DeleteEntry() {
    Gui, ClipReplace:Default
    Gui, ClipReplace:ListView, ClipReplace_LV
    index := LV_GetNext(0)
    if (!index) {
        GuiControlGet, from, ClipReplace:, ClipReplace_FromEdit
        index := ClipReplace_FindEntry(ClipReplace_Dict.Entries, from)
    }
    if (!index) {
        ClipReplace_SetStatus("削除する語を一覧で選択してください")
        return false
    }
    ClipReplace_Dict.Entries.RemoveAt(index)
    ClipReplace_ClearEntryFields()
    return ClipReplace_Commit()
}

ClipReplace_Copy() {
    text := ClipReplace_GetEditText("ClipReplace_ResultEdit")
    if (text = "") {
        ClipReplace_SetStatus("置換結果が空です")
        return false
    }
    if (!ClipboardWrite(text)) {
        ClipReplace_SetStatus("クリップボードに書き込めません")
        return false
    }
    ClipReplace_Close()
    ToolTip, 置換結果をコピーしました
    SetTimer, CloseToolTip, -1500
    return true
}

ClipReplace_Paste() {
    target := ClipReplace_TargetHwnd
    if (!ClipReplace_Copy())
        return false
    if (!target || !WinExist("ahk_id " . target))
        return false
    WinActivate, ahk_id %target%
    WinWaitActive, ahk_id %target%,, 1
    if (ErrorLevel)
        return false
    SendInput, % WinActive("ahk_exe mintty.exe") ? "+{Insert}" : "^v"
    return true
}

; ==========================================================
; --- 辞書の保存・置換処理 ---
; ==========================================================
ClipReplace_Commit() {
    saved := ClipReplace_SaveCurrent()
    ClipReplace_Refresh(true)
    if (!saved)
        ClipReplace_SetStatus("辞書を保存できません: " . ClipReplace_DictPath(ClipReplace_DictNo))
    return saved
}

ClipReplace_SaveCurrent() {
    ; 読み込みに失敗した辞書を空の内容で上書きしない。
    if (ClipReplace_Dict.LoadError)
        return false
    return ClipReplace_SaveDict(ClipReplace_DictPath(ClipReplace_DictNo), ClipReplace_Dict)
}

ClipReplace_DictPath(dictNo) {
    return ClipReplace_ConfigDir . "\dict" . dictNo . ".tsv"
}

ClipReplace_NewDict() {
    return {Name: "", CaseSense: true, WholeWord: false, Entries: [], LoadError: false}
}

ClipReplace_LoadDict(path) {
    dict := ClipReplace_NewDict()
    if (!FileExist(path))
        return dict
    file := FileOpen(path, "r", "UTF-8")
    if (!IsObject(file)) {
        dict.LoadError := true
        return dict
    }
    content := file.Read()
    file.Close()
    Loop, Parse, content, `n, `r
    {
        line := A_LoopField
        if (SubStr(line, 1, 1) = "#") {
            if (RegExMatch(line, "^#(name|case|word):(.*)$", m)) {
                if (m1 = "name")
                    dict.Name := m2
                else if (m1 = "case")
                    dict.CaseSense := (m2 != "0")
                else
                    dict.WholeWord := (m2 = "1")
            }
            continue
        }
        tab := InStr(line, "`t")
        if (!tab)
            continue
        from := ClipReplace_Unescape(SubStr(line, 1, tab - 1))
        if (from != "" && !ClipReplace_FindEntry(dict.Entries, from))
            dict.Entries.Push({From: from, To: ClipReplace_Unescape(SubStr(line, tab + 1))})
    }
    return dict
}

ClipReplace_SaveDict(path, dict) {
    name := RegExReplace(dict.Name, "[\r\n\t]")
    text := "# ClipReplace dictionary: 置換前<TAB>置換後 (\t \n \r \\ はタブ・改行・円記号)`r`n"
        . "#name:" . name . "`r`n"
        . "#case:" . (dict.CaseSense ? 1 : 0) . "`r`n"
        . "#word:" . (dict.WholeWord ? 1 : 0) . "`r`n"
    for _, entry in dict.Entries
        text .= ClipReplace_Escape(entry.From, true) . "`t" . ClipReplace_Escape(entry.To) . "`r`n"
    try {
        SplitPath, path,, dir
        if (dir != "" && !InStr(FileExist(dir), "D")) {
            FileCreateDir, %dir%
            if (ErrorLevel)
                return false
        }
        ; 書き込み途中で失敗しても既存の辞書を壊さないよう一時ファイル経由で置き換える。
        tmp := path . ".tmp"
        file := FileOpen(tmp, "w", "UTF-8")
        if (!IsObject(file))
            return false
        file.Write(text)
        file.Close()
        FileMove, %tmp%, %path%, 1
        return !ErrorLevel
    } catch {
        return false
    }
}

ClipReplace_Escape(text, isKey := false) {
    text := StrReplace(text, "\", "\\")
    text := StrReplace(text, "`t", "\t")
    text := StrReplace(text, "`r", "\r")
    text := StrReplace(text, "`n", "\n")
    if (isKey && SubStr(text, 1, 1) = "#")
        text := "\" . text
    return text
}

ClipReplace_Unescape(text) {
    if (!InStr(text, "\"))
        return text
    ; StrReplace は大文字小文字を区別しないため、英字の escape は RegExReplace で戻す。
    marker := Chr(1)
    text := StrReplace(text, "\\", marker)
    text := RegExReplace(text, "\\t", "`t")
    text := RegExReplace(text, "\\r", "`r")
    text := RegExReplace(text, "\\n", "`n")
    text := StrReplace(text, "\#", "#")
    return StrReplace(text, marker, "\")
}

ClipReplace_DisplayText(text) {
    return StrReplace(StrReplace(StrReplace(text, "`r`n", "\n"), "`n", "\n"), "`t", "\t")
}

ClipReplace_FindEntry(entries, from) {
    for index, entry in entries {
        if (entry.From == from)
            return index
    }
    return 0
}

ClipReplace_Apply(text, dict, ByRef counts := "") {
    ; 全語を1つの正規表現にまとめて一度に走査し、置換結果の再置換を防ぐ。
    counts := []
    for index in dict.Entries
        counts[index] := 0
    pattern := ClipReplace_BuildPattern(dict)
    if (pattern = "" || text = "")
        return text
    out := "", pos := 1
    while (found := RegExMatch(text, pattern, m, pos)) {
        index := m.Mark + 0
        out .= SubStr(text, pos, found - pos) . dict.Entries[index].To
        counts[index] += 1
        pos := found + m.Len(0)
    }
    if (ErrorLevel)
        throw Exception(ErrorLevel)
    return out . SubStr(text, pos)
}

ClipReplace_BuildPattern(dict) {
    ; 同じ位置では長い語を優先する (同じ長さは登録順)。
    order := ""
    for index, entry in dict.Entries
        order .= Format("{:06}{:06}", 999999 - StrLen(entry.From), index) . "`n"
    if (order = "")
        return ""
    Sort, order
    wordChar := "[A-Za-z0-9_]"
    pattern := ""
    Loop, Parse, order, `n
    {
        if (A_LoopField = "")
            continue
        index := SubStr(A_LoopField, 7) + 0
        from := dict.Entries[index].From
        alt := "(*MARK:" . index . ")"
        if (dict.WholeWord && RegExMatch(from, "^" . wordChar))
            alt .= "(?<!" . wordChar . ")"
        alt .= "\Q" . RegExReplace(from, "\\E", "\E\\E\Q") . "\E"
        if (dict.WholeWord && RegExMatch(from, wordChar . "$"))
            alt .= "(?!" . wordChar . ")"
        pattern .= (pattern = "" ? "" : "|") . alt
    }
    return (dict.CaseSense ? "O)" : "iO)") . pattern
}
