; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\ClipReplace.test.ahk
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Lib\MonitorDpi.ahk
#Include %A_ScriptDir%\..\Plugins\Clipboard.ahk
#Include %A_ScriptDir%\..\Plugins\ClipReplace.ahk

; main.ahk (App_Init) と同じく Per-Monitor v2 で動かす
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

global TestChecks := 0
testDir := A_Temp . "\ClipReplace-test-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
saved := ClipboardAll
code := 0
try {
    TestEscape()
    TestApply()
    TestSaveLoad(testDir)
    TestGui(testDir)
    TestPlacement()
    FileAppend, % "PASS: " . TestChecks . " clip replace checks`n", *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . "`n", *
} finally {
    ClipReplace_Close()
    Gui, TestTarget:Destroy
    ToolTip
    FileRemoveDir, %testDir%, 1
    if !ClipboardWrite(saved) {
        code := 1
        FileAppend, FAIL: Unable to restore original clipboard`n, *
    }
}
ExitApp, %code%

CloseToolTip:
return

TestEscape() {
    for _, value in ["plain", "C:\new\Tab", "a`tb`r`nc", "#head", "\#", "\\t", "x\E\Q", "\T\N"] {
        TestEqual(ClipReplace_Unescape(ClipReplace_Escape(value, true)), value, "key round trip " . value)
        TestEqual(ClipReplace_Unescape(ClipReplace_Escape(value)), value, "value round trip " . value)
    }
    if (SubStr(ClipReplace_Escape("#head", true), 1, 1) = "#")
        throw Exception("leading # in key must be escaped")
    TestEqual(ClipReplace_Unescape("C:\Users"), "C:\Users", "unknown escape kept")
}

TestApply() {
    dict := TestDict([["New", "新"], ["New York", "NY"], ["A", "B"], ["B", "A"], [".*", "!"], ["x\Ey", "ok"]])
    result := ClipReplace_Apply("New York, New, AB, a.*b, x\Ey", dict, counts)
    TestEqual(result, "NY, 新, BA, a!b, ok", "longest first and simultaneous")
    TestEqual(counts[1], 1, "New count")
    TestEqual(counts[2], 1, "New York count")
    TestEqual(counts[5], 1, "literal regex metachar count")

    dict := TestDict([["cat", "猫"], ["Dog", "犬"]])
    TestEqual(ClipReplace_Apply("cat Cat dog Dog", dict), "猫 Cat dog 犬", "case sensitive")
    dict.CaseSense := false
    TestEqual(ClipReplace_Apply("cat Cat dog DOG", dict), "猫 猫 犬 犬", "case insensitive")

    dict := TestDict([["cat", "猫"], ["-x", "Y"]])
    dict.WholeWord := true
    TestEqual(ClipReplace_Apply("cat concatenate cat_1 (cat) あcatい catcat a-x", dict)
        , "猫 concatenate cat_1 (猫) あ猫い catcat aY", "whole word boundaries")

    TestEqual(ClipReplace_Apply("一行目`r`n二行目", TestDict([["行目", "line"]])), "一line`r`n二line", "CRLF kept")
    TestEqual(ClipReplace_Apply("abc", TestDict([["b", ""]])), "ac", "empty replacement deletes")
    TestEqual(ClipReplace_Apply("abc", ClipReplace_NewDict()), "abc", "empty dictionary")
}

TestSaveLoad(dir) {
    path := dir . "\dict1.tsv"
    dict := TestDict([["#tag", "タグ"], ["tab`there", "x`r`ny"], ["C:\new", "D:\old"], ["empty", ""]])
    dict.Name := "英→日"
    dict.CaseSense := false
    dict.WholeWord := true
    if !ClipReplace_SaveDict(path, dict)
        throw Exception("save failed")
    file := FileOpen(path, "r")
    TestEqual(file.Encoding, "UTF-8", "saved with UTF-8 BOM")
    file.Close()
    loaded := ClipReplace_LoadDict(path)
    TestEqual(loaded.Name, "英→日", "name")
    TestEqual(loaded.CaseSense, false, "case option")
    TestEqual(loaded.WholeWord, true, "word option")
    TestEqual(loaded.Entries.Length(), 4, "entry count")
    for index, entry in dict.Entries {
        TestEqual(loaded.Entries[index].From, entry.From, "from " . index)
        TestEqual(loaded.Entries[index].To, entry.To, "to " . index)
    }
    FileAppend, % "empty`tsecond`r`nno tab line`r`n", %path%, UTF-8
    TestEqual(ClipReplace_LoadDict(path).Entries.Length(), 4, "duplicate and tab-less lines ignored")
    missing := ClipReplace_LoadDict(dir . "\missing.tsv")
    TestEqual(missing.Entries.Length() . missing.CaseSense . missing.LoadError, "010", "missing file defaults")
}

TestGui(dir) {
    ClipReplace_ConfigDir := dir
    if !ClipReplace_SaveDict(ClipReplace_DictPath(2), TestDict([["apple", "りんご"]]))
        throw Exception("gui fixture save failed")
    text := "apple pie`r`nbanana"
    if !ClipboardWrite(text)
        throw Exception("clipboard fixture failed")
    ClipReplace_Open(2)
    TestEqual(ClipReplace_DictNo, 2, "dictionary selected")
    TestEqual(ClipReplace_GetEditText("ClipReplace_ResultEdit"), "りんご pie`r`nbanana", "initial result")
    GuiControl, ClipReplace:, ClipReplace_FromEdit, banana
    GuiControl, ClipReplace:, ClipReplace_ToEdit, バナナ
    if !ClipReplace_AddEntry()
        throw Exception("add entry failed")
    TestEqual(ClipReplace_GetEditText("ClipReplace_ResultEdit"), "りんご pie`r`nバナナ", "result after add")
    TestEqual(ClipReplace_LoadDict(ClipReplace_DictPath(2)).Entries[2].To, "バナナ", "added entry persisted")
    Gui, ClipReplace:ListView, ClipReplace_LV
    LV_GetText(hits, 1, 3)
    TestEqual(hits, 1, "hit count column")
    LV_Modify(1, "Select")
    if !ClipReplace_DeleteEntry()
        throw Exception("delete entry failed")
    TestEqual(ClipReplace_LoadDict(ClipReplace_DictPath(2)).Entries.Length(), 1, "deleted entry persisted")
    if !ClipReplace_Copy()
        throw Exception("copy failed")
    TestEqual(Clipboard, "apple pie`r`nバナナ", "copied result keeps CRLF")
    TestEqual(ClipReplace_GuiHwnd, 0, "gui closed after copy")
}

TestDict(pairs) {
    dict := ClipReplace_NewDict()
    for _, pair in pairs
        dict.Entries.Push({From: pair[1], To: pair[2]})
    return dict
}

; 作業中のウィンドウがあるモニターの中央に、そのモニターの拡大率の大きさで開く
; (テスト用ウィンドウが各モニターで一瞬前面に出ます)
TestPlacement() {
    Gui, TestTarget:New, +AlwaysOnTop +HwndtargetHwnd, ClipReplace target
    Gui, TestTarget:Add, Edit, w300
    Gui, TestTarget:Show, w320 h60
    SysGet, count, MonitorCount
    Loop, %count% {
        SysGet, area, Monitor, %A_Index%
        WinMove, ahk_id %targetHwnd%,, % (areaLeft + areaRight) // 2 - 150, % (areaTop + areaBottom) // 2 - 50
        WinActivate, ahk_id %targetHwnd%
        WinWaitActive, ahk_id %targetHwnd%,, 2
        monitor := MonitorDpi_FromWindow(targetHwnd)
        ClipReplace_Open(1)
        TestEqual(ClipReplace_TargetHwnd, targetHwnd, "target on monitor " . A_Index)
        TestPlacedOn(ClipReplace_GuiHwnd, monitor, 765, 513, "clip replace on monitor " . A_Index)
        ClipReplace_Close()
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

TestEqual(actual, expected, label) {
    TestChecks += 1
    if !(actual == expected)
        throw Exception(label . ": expected <" . expected . "> got <" . actual . ">")
}
