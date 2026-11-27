; ==============================================================================
; TypeText.ahk
; 登録した文字列を貼り付けではなくキー入力で打ち込むGUI (貼り付け禁止のパスワード欄向け)。
; ホットキーは main.ahk。
; 依存: Hotstring.ahk (IME_*), Application.ahk (CloseToolTip), Lib\MonitorDpi.ahk
; 保存: config\TypeText.tsv (UTF-8, 1行1件「名前<TAB>内容」)。
;       内容は DPAPI で現在の Windows ユーザーに紐づけて暗号化し Base64 で保存する。
; ==============================================================================

global TypeText_Path          := A_ScriptDir . "\config\TypeText.tsv"
global TypeText_GuiHwnd       := 0
global TypeText_TargetHwnd    := 0
global TypeText_Entries       := []
global TypeText_LoadError     := false
global TypeText_LastIndex     := 1
global TypeText_KeyDelay      := 10
global TypeText_PressDuration := 10
global TypeText_LV, TypeText_NameEdit, TypeText_ValueEdit, TypeText_RevealCB, TypeText_Status

TypeText_Open() {
    if (TypeText_GuiHwnd && WinActive("ahk_id " . TypeText_GuiHwnd))
        return
    TypeText_TargetHwnd := WinExist("A")
    ; 閉じると破棄するので、開くたびに入力先のウィンドウがあるモニターの拡大率で作り、その中央に置く
    created := !TypeText_GuiHwnd
    if (created) {
        monitor := MonitorDpi_FromWindow(TypeText_TargetHwnd)
        TypeText_BuildGui(monitor.Dpi)
    }
    TypeText_Load()
    TypeText_UpdateList(TypeText_LastIndex)
    if (created)
        MonitorDpi_PlaceCentered("TypeText", TypeText_GuiHwnd, 380, 400, monitor)
    MonitorDpi_Show(TypeText_GuiHwnd)
    GuiControl, TypeText:Focus, TypeText_LV
}

TypeText_BuildGui(dpi := 96) {
    s := dpi / 96
    Gui, TypeText:New, +AlwaysOnTop +HwndhGui -DPIScale, 手打ち入力
    Gui, TypeText:Default
    TypeText_GuiHwnd := hGui
    Gui, TypeText:Font, % MonitorDpi_FontOption(9, dpi), Segoe UI
    Gui, TypeText:Add, ListView, % MonitorDpi_ScaleOptions("x10 y10 w360 h220 AltSubmit Grid -Multi NoSortHdr vTypeText_LV gTypeText_OnListEvent", s), 名前|内容
    LV_ModifyCol(1, Round(230 * s))
    LV_ModifyCol(2, Round(105 * s))
    Gui, TypeText:Add, Text, % MonitorDpi_ScaleOptions("x10 y243 w40", s), 名前
    Gui, TypeText:Add, Edit, % MonitorDpi_ScaleOptions("x52 y240 w318 h22 vTypeText_NameEdit", s)
    Gui, TypeText:Add, Text, % MonitorDpi_ScaleOptions("x10 y271 w40", s), 内容
    Gui, TypeText:Add, Edit, % MonitorDpi_ScaleOptions("x52 y268 w258 h22 Password vTypeText_ValueEdit", s)
    Gui, TypeText:Add, CheckBox, % MonitorDpi_ScaleOptions("x318 y271 w52 vTypeText_RevealCB gTypeText_OnRevealChange", s), 表示
    Gui, TypeText:Add, Button, % MonitorDpi_ScaleOptions("x52 y298 w154 h26 gTypeText_AddEntry", s), 追加 / 更新
    Gui, TypeText:Add, Button, % MonitorDpi_ScaleOptions("x216 y298 w154 h26 gTypeText_DeleteEntry", s), 削除
    Gui, TypeText:Add, Text, % MonitorDpi_ScaleOptions("x10 y340 w360 vTypeText_Status", s)
    Gui, TypeText:Add, Button, % MonitorDpi_ScaleOptions("x164 y362 w100 h28 gTypeText_TypeSelected", s), 入力(&T)
    Gui, TypeText:Add, Button, % MonitorDpi_ScaleOptions("x270 y362 w100 h28 gTypeText_Close", s), 閉じる
    ; Enter は名前/内容の入力中なら登録、それ以外は選択中の項目を入力する。
    Gui, TypeText:Add, Button, x0 y0 w0 h0 Hidden Default gTypeText_DefaultAction
}

TypeText_Close() {
    Gui, TypeText:Destroy
    TypeText_GuiHwnd := 0
}

TypeTextGuiClose() {
    TypeText_Close()
}

TypeTextGuiEscape() {
    TypeText_Close()
}

TypeText_UpdateList(selectIndex := 0) {
    Gui, TypeText:Default
    Gui, TypeText:ListView, TypeText_LV
    GuiControl, TypeText:-Redraw, TypeText_LV
    LV_Delete()
    for _, entry in TypeText_Entries
        LV_Add("", entry.Name, "●●●●●●●●")
    GuiControl, TypeText:+Redraw, TypeText_LV
    count := TypeText_Entries.Length()
    if (count) {
        selectIndex := (selectIndex >= 1 && selectIndex <= count) ? selectIndex : 1
        LV_Modify(selectIndex, "Select Focus Vis")
    }
    if (TypeText_LoadError)
        TypeText_SetStatus("登録内容を読み込めません (編集は保存されません)")
    else
        TypeText_SetStatus(count ? count . "件 / Enter で選択中の項目を入力" : "名前と内容を入力して登録してください")
}

TypeText_SetStatus(text) {
    GuiControl, TypeText:, TypeText_Status, % text
}

TypeText_SelectedIndex() {
    Gui, TypeText:Default
    Gui, TypeText:ListView, TypeText_LV
    return LV_GetNext(0)
}

; ==========================================================
; --- GUI イベント ---
; ==========================================================
TypeText_OnListEvent(ctrlHwnd, guiEvent, eventInfo, errLevel := "") {
    if (guiEvent == "DoubleClick" && eventInfo) {
        TypeText_TypeSelected()
    } else if (guiEvent == "K" && eventInfo = 46) {  ; Delete
        TypeText_DeleteEntry()
    } else if (guiEvent == "I" && InStr(errLevel, "S", true)) {
        ; 内容は選択時には復号せず、名前だけ編集欄へ写す。
        entry := TypeText_Entries[eventInfo]
        if (IsObject(entry)) {
            GuiControl, TypeText:, TypeText_NameEdit, % entry.Name
            GuiControl, TypeText:, TypeText_ValueEdit
        }
    }
}

TypeText_OnRevealChange() {
    GuiControlGet, reveal, TypeText:, TypeText_RevealCB
    GuiControl, % "TypeText:" . (reveal ? "-" : "+") . "Password", TypeText_ValueEdit
}

TypeText_DefaultAction() {
    GuiControlGet, focused, TypeText:FocusV
    if (focused = "TypeText_NameEdit" || focused = "TypeText_ValueEdit")
        TypeText_AddEntry()
    else
        TypeText_TypeSelected()
}

TypeText_AddEntry() {
    GuiControlGet, name, TypeText:, TypeText_NameEdit
    GuiControlGet, value, TypeText:, TypeText_ValueEdit
    name := Trim(RegExReplace(name, "[\r\n\t]"))
    if (name = "" || value = "") {
        TypeText_SetStatus("名前と内容を入力してください")
        return false
    }
    if (TypeText_LoadError) {
        TypeText_SetStatus("登録内容を読み込めないため保存できません")
        return false
    }
    data := TypeText_Protect(value)
    value := ""
    if (data = "") {
        TypeText_SetStatus("暗号化できません")
        return false
    }
    index := TypeText_FindEntry(name)
    if (index)
        TypeText_Entries[index].Data := data
    else
        index := TypeText_Entries.Push({Name: name, Data: data})
    saved := TypeText_Save()
    GuiControl, TypeText:, TypeText_NameEdit
    GuiControl, TypeText:, TypeText_ValueEdit
    TypeText_UpdateList(index)
    if (!saved)
        TypeText_SetStatus("保存できません: " . TypeText_Path)
    GuiControl, TypeText:Focus, TypeText_LV
    return saved
}

TypeText_DeleteEntry() {
    index := TypeText_SelectedIndex()
    if (!index) {
        TypeText_SetStatus("削除する項目を選択してください")
        return false
    }
    if (TypeText_LoadError) {
        TypeText_SetStatus("登録内容を読み込めないため保存できません")
        return false
    }
    TypeText_Entries.RemoveAt(index)
    saved := TypeText_Save()
    GuiControl, TypeText:, TypeText_NameEdit
    GuiControl, TypeText:, TypeText_ValueEdit
    TypeText_UpdateList(index)
    if (!saved)
        TypeText_SetStatus("保存できません: " . TypeText_Path)
    return saved
}

TypeText_TypeSelected() {
    index := TypeText_SelectedIndex()
    entry := TypeText_Entries[index]
    if (!IsObject(entry)) {
        TypeText_SetStatus("入力する項目を選択してください")
        return false
    }
    if (!TypeText_Unprotect(entry.Data, text)) {
        TypeText_SetStatus("復号できません (別のユーザー/PCで登録した可能性があります)")
        return false
    }
    target := TypeText_TargetHwnd
    TypeText_LastIndex := index
    TypeText_Close()
    ; Enter やクリックを押したまま入力先へ戻ると、そのキーが送信操作になり得る。
    for _, key in ["Enter", "NumpadEnter", "LButton", "Ctrl", "Shift", "Alt"] {
        KeyWait, %key%, T3
        if (ErrorLevel) {
            TypeText_ShowTip("キーが押されたままのため入力を中止しました")
            return false
        }
    }
    if (!target || !WinExist("ahk_id " . target)) {
        TypeText_ShowTip("入力先のウィンドウがありません")
        return false
    }
    WinActivate, ahk_id %target%
    WinWaitActive, ahk_id %target%,, 1
    if (ErrorLevel) {
        TypeText_ShowTip("入力先のウィンドウを前面にできません")
        return false
    }
    ; 打ち終わる前に Enter を押すと途中で送信されるため、入力中と完了を知らせる (中身や文字数は出さない)
    SetTimer, CloseToolTip, Off
    ToolTip, Typing...
    TypeText_Send(text)
    text := ""
    TypeText_ShowTip("Typing complete")
    return true
}

TypeText_Send(text) {
    ; 実キーで打つため、IME がオンだと変換されてしまう。入力中だけオフにする。
    activeHwnd := 0
    imeHwnd := IME_GetTargetHwnd(activeHwnd)
    imeWasOpen := (IME_GetVerifiedOpenStatus(imeHwnd, activeHwnd) = 1)
    if (imeWasOpen)
        IME_SetOpenStatus(false, false)
    SetKeyDelay, %TypeText_KeyDelay%, %TypeText_PressDuration%
    SendEvent, % "{Raw}" . text
    if (imeWasOpen)
        IME_SetOpenStatus(true, false)
}

TypeText_ShowTip(text) {
    ToolTip, %text%
    SetTimer, CloseToolTip, -2000
}

; ==========================================================
; --- 保存・暗号化 ---
; ==========================================================
TypeText_FindEntry(name) {
    for index, entry in TypeText_Entries {
        if (entry.Name == name)
            return index
    }
    return 0
}

TypeText_Load() {
    TypeText_Entries := []
    TypeText_LoadError := false
    if (!FileExist(TypeText_Path))
        return true
    file := FileOpen(TypeText_Path, "r", "UTF-8")
    if (!IsObject(file)) {
        TypeText_LoadError := true
        return false
    }
    content := file.Read()
    file.Close()
    Loop, Parse, content, `n, `r
    {
        tab := InStr(A_LoopField, "`t")
        if (!tab)
            continue
        name := SubStr(A_LoopField, 1, tab - 1)
        if (name != "" && !TypeText_FindEntry(name))
            TypeText_Entries.Push({Name: name, Data: SubStr(A_LoopField, tab + 1)})
    }
    return true
}

TypeText_Save() {
    text := ""
    for _, entry in TypeText_Entries
        text .= entry.Name . "`t" . entry.Data . "`r`n"
    try {
        SplitPath, TypeText_Path,, dir
        if (dir != "" && !InStr(FileExist(dir), "D")) {
            FileCreateDir, %dir%
            if (ErrorLevel)
                return false
        }
        tmp := TypeText_Path . ".tmp"
        file := FileOpen(tmp, "w", "UTF-8")
        if (!IsObject(file))
            return false
        file.Write(text)
        file.Close()
        FileMove, %tmp%, %TypeText_Path%, 1
        return !ErrorLevel
    } catch {
        return false
    }
}

TypeText_Protect(text) {
    ; DATA_BLOB {DWORD cbData; BYTE* pbData} は x86/x64 とも A_PtrSize 境界に揃う。
    VarSetCapacity(inBlob, A_PtrSize * 2, 0)
    NumPut(StrLen(text) * 2, inBlob, 0, "UInt")
    NumPut(&text, inBlob, A_PtrSize, "Ptr")
    VarSetCapacity(outBlob, A_PtrSize * 2, 0)
    if (!DllCall("crypt32\CryptProtectData", "Ptr", &inBlob, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0
        , "UInt", 0x1, "Ptr", &outBlob))  ; CRYPTPROTECT_UI_FORBIDDEN
        return ""
    size := NumGet(outBlob, 0, "UInt")
    ptr := NumGet(outBlob, A_PtrSize, "Ptr")
    flags := 0x40000001  ; CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF
    chars := 0
    DllCall("crypt32\CryptBinaryToStringW", "Ptr", ptr, "UInt", size, "UInt", flags, "Ptr", 0, "UInt*", chars)
    VarSetCapacity(base64, chars * 2, 0)
    ok := DllCall("crypt32\CryptBinaryToStringW", "Ptr", ptr, "UInt", size, "UInt", flags, "Ptr", &base64, "UInt*", chars)
    VarSetCapacity(base64, -1)
    DllCall("LocalFree", "Ptr", ptr)
    return ok ? base64 : ""
}

TypeText_Unprotect(base64, ByRef text) {
    text := ""
    size := 0
    if (base64 = "" || !DllCall("crypt32\CryptStringToBinaryW", "Str", base64, "UInt", 0, "UInt", 0x1
        , "Ptr", 0, "UInt*", size, "Ptr", 0, "Ptr", 0))
        return false
    VarSetCapacity(data, size, 0)
    if (!DllCall("crypt32\CryptStringToBinaryW", "Str", base64, "UInt", 0, "UInt", 0x1
        , "Ptr", &data, "UInt*", size, "Ptr", 0, "Ptr", 0))
        return false
    VarSetCapacity(inBlob, A_PtrSize * 2, 0)
    NumPut(size, inBlob, 0, "UInt")
    NumPut(&data, inBlob, A_PtrSize, "Ptr")
    VarSetCapacity(outBlob, A_PtrSize * 2, 0)
    if (!DllCall("crypt32\CryptUnprotectData", "Ptr", &inBlob, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0
        , "UInt", 0x1, "Ptr", &outBlob))
        return false
    size := NumGet(outBlob, 0, "UInt")
    ptr := NumGet(outBlob, A_PtrSize, "Ptr")
    text := StrGet(ptr, size // 2, "UTF-16")
    DllCall("RtlZeroMemory", "Ptr", ptr, "UPtr", size)
    DllCall("LocalFree", "Ptr", ptr)
    return true
}
