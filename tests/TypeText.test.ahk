; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\TypeText.test.ahk
; 入力テストのため、テスト用ウィンドウが一瞬前面に出ます。
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Lib\MonitorDpi.ahk
#Include %A_ScriptDir%\..\Plugins\Hotstring.ahk
#Include %A_ScriptDir%\..\Plugins\TypeText.ahk

; main.ahk (App_Init) と同じく Per-Monitor v2 で動かす
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

global TestChecks := 0
global TestTargetEdit
testDir := A_Temp . "\TypeText-test-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
code := 0
try {
    TestProtect()
    TestSaveLoad(testDir)
    TestGuiAndTyping(testDir)
    TestPlacement()
    FileAppend, % "PASS: " . TestChecks . " type text checks`n", *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . "`n", *
} finally {
    TypeText_Close()
    Gui, TestTarget:Destroy
    ToolTip
    FileRemoveDir, %testDir%, 1
}
ExitApp, %code%

CloseToolTip:
return

TestProtect() {
    for _, value in ["a", "P@ss w0rd!", "日本語とEmoji😀", TestSymbols()] {
        data := TypeText_Protect(value)
        if (data = "" || (StrLen(value) >= 4 && InStr(data, value, true)))
            throw Exception("protect must return encrypted text for " . value)
        if !TypeText_Unprotect(data, plain)
            throw Exception("unprotect failed for " . value)
        TestEqual(plain, value, "round trip")
    }
    TestEqual(TypeText_Unprotect("not base64!", plain), false, "invalid base64 rejected")
    TestEqual(plain, "", "invalid base64 clears output")
    data := TypeText_Protect("secret")
    tampered := SubStr(data, 1, 40) . (SubStr(data, 41, 1) = "A" ? "B" : "A") . SubStr(data, 42)
    TestEqual(TypeText_Unprotect(tampered, plain), false, "tampered data rejected")
}

TestSaveLoad(dir) {
    TypeText_Path := dir . "\TypeText.tsv"
    TypeText_Entries := [{Name: "#社内", Data: TypeText_Protect("first")}, {Name: "mail", Data: TypeText_Protect("second")}]
    if !TypeText_Save()
        throw Exception("save failed")
    FileRead, raw, %TypeText_Path%
    if (InStr(raw, "first") || InStr(raw, "second"))
        throw Exception("plain text was written to file")
    FileAppend, % "mail`tduplicate`r`nno tab line`r`n", %TypeText_Path%, UTF-8
    TypeText_Entries := []
    TestEqual(TypeText_Load(), true, "load")
    TestEqual(TypeText_Entries.Length(), 2, "duplicate and tab-less lines ignored")
    TestEqual(TypeText_Entries[1].Name, "#社内", "unicode name with leading #")
    TypeText_Unprotect(TypeText_Entries[2].Data, plain)
    TestEqual(plain, "second", "loaded value")
    TypeText_Path := dir . "\missing\TypeText.tsv"
    TestEqual(TypeText_Load() . TypeText_Entries.Length(), "10", "missing file is empty")
}

TestGuiAndTyping(dir) {
    TypeText_Path := dir . "\gui\TypeText.tsv"
    Gui, TestTarget:New, +AlwaysOnTop +HwndtargetHwnd, TypeText target
    Gui, TestTarget:Add, Edit, w400 vTestTargetEdit
    Gui, TestTarget:Show
    WinActivate, ahk_id %targetHwnd%
    WinWaitActive, ahk_id %targetHwnd%,, 2
    if (ErrorLevel)
        throw Exception("test target could not be activated")

    TypeText_Open()
    TestEqual(TypeText_TargetHwnd, targetHwnd, "target captured")
    expected := TestSymbols()
    for _, pair in [["user", "someone@example.com"], ["pass", expected], ["user", "updated@example.com"]] {
        GuiControl, TypeText:, TypeText_NameEdit, % pair[1]
        GuiControl, TypeText:, TypeText_ValueEdit, % pair[2]
        if !TypeText_AddEntry()
            throw Exception("add entry failed: " . pair[1])
    }
    TestEqual(TypeText_Entries.Length(), 2, "same name updates")
    TypeText_Load()
    TypeText_Unprotect(TypeText_Entries[1].Data, plain)
    TestEqual(plain, "updated@example.com", "update persisted")

    Gui, TypeText:ListView, TypeText_LV
    LV_Modify(1, "Select")
    if !TypeText_DeleteEntry()
        throw Exception("delete failed")
    TypeText_Load()
    TestEqual(TypeText_Entries.Length() . TypeText_Entries[1].Name, "1pass", "delete persisted")

    TypeText_UpdateList(1)
    if !TypeText_TypeSelected()
        throw Exception("typing failed")
    TestEqual(TypeText_GuiHwnd, 0, "gui closed before typing")
    GuiControlGet, typed, TestTarget:, TestTargetEdit
    TestEqual(typed, expected, "typed text")
    TestEqual(TestToolTipText(), "Typing complete", "completion tooltip after typing")
}

; 作業中のウィンドウがあるモニターの中央に、そのモニターの拡大率の大きさで開く
TestPlacement() {
    targetHwnd := WinExist("TypeText target ahk_class AutoHotkeyGUI")
    SysGet, count, MonitorCount
    Loop, %count% {
        SysGet, area, Monitor, %A_Index%
        WinMove, ahk_id %targetHwnd%,, % (areaLeft + areaRight) // 2 - 150, % (areaTop + areaBottom) // 2 - 50
        WinActivate, ahk_id %targetHwnd%
        WinWaitActive, ahk_id %targetHwnd%,, 2
        monitor := MonitorDpi_FromWindow(targetHwnd)
        TypeText_Open()
        TestEqual(TypeText_TargetHwnd, targetHwnd, "target on monitor " . A_Index)
        TestPlacedOn(TypeText_GuiHwnd, monitor, 380, 400, "type text on monitor " . A_Index)
        TypeText_Close()
    }
}

TestPlacedOn(hwnd, monitor, width, height, label) {
    VarSetCapacity(rc, 16, 0), VarSetCapacity(cr, 16, 0)
    DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", &rc)
    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &cr)
    scale := monitor.Dpi / 96
    TestEqual(NumGet(cr, 8, "Int") . "x" . NumGet(cr, 12, "Int")
        , Round(width * scale) . "x" . Round(height * scale), label . " client size")
    TestEqual(DllCall("GetDpiForWindow", "Ptr", hwnd, "UInt") . "", monitor.Dpi . "", label . " window dpi")
    centerX := (NumGet(rc, 0, "Int") + NumGet(rc, 8, "Int")) / 2
    centerY := (NumGet(rc, 4, "Int") + NumGet(rc, 12, "Int")) / 2
    centered := Abs(centerX - (monitor.WorkLeft + monitor.WorkRight) / 2) <= 1
        && Abs(centerY - (monitor.WorkTop + monitor.WorkBottom) / 2) <= 1
    TestEqual(centered ? "yes" : "no", "yes", label . " centered in work area")
}

TestToolTipText() {
    DetectHiddenWindows, Off
    WinGetTitle, text, % "ahk_class tooltips_class32 ahk_pid " . DllCall("GetCurrentProcessId")
    return text
}

TestSymbols() {
    return "Ab1!@#$%^&*()_+-=[]{}\|;:'"",.<>/?``~ é日本"
}

TestEqual(actual, expected, label) {
    TestChecks += 1
    if !(actual == expected)
        throw Exception(label . ": expected <" . expected . "> got <" . actual . ">")
}
