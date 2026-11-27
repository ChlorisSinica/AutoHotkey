; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\RadialMenu.test.ahk
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Plugins\Clipboard.ahk
#Include %A_ScriptDir%\..\Plugins\RadialMenu.ahk
#Include %A_ScriptDir%\..\Plugins\RadialMenuSettings.ahk

; main.ahk (App_Init) と同じく Per-Monitor v2 で動かす
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")

global TestChecks := 0
code := 0
try {
    TestHitTest()
    TestClampCenter()
    TestMix()
    TestAccentFromPalette()
    TestUriEncode()
    TestItems()
    TestCatalog()
    TestFeatureTargets()
    TestSlotLabel()
    TestNormalizeAndValidate()
    TestConfigRoundTrip()
    TestScaleOptions()
    TestMonitorFromPoint()
    TestRender()
    TestApplyConfigRebuildsSurface()
    TestShowOnTop()
    TestResetState()
    TestPressQueue()
    TestSettingsGui()
    FileAppend, % "PASS: " . TestChecks . " radial menu checks`n", *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . (e.What != "" ? " (" . e.What . " line " . e.Line . ")" : "") . "`n", *
} finally {
    if (RadialMenuSettings_Hwnd)
        Gui, RadialMenuSettings:Destroy
    RadialMenu_Dispose()
}
ExitApp, %code%

TestHitTest() {
    TestEqual(RadialMenu_HitTest(0, 0, 8, 46), 0, "center cancels")
    TestEqual(RadialMenu_HitTest(0, -46, 8, 46), 0, "inner radius edge cancels")
    TestEqual(RadialMenu_HitTest(0, -47, 8, 46), 1, "just outside inner radius")
    TestEqual(RadialMenu_HitTest(0, -100, 8, 46), 1, "up is item 1")
    TestEqual(RadialMenu_HitTest(70, -70, 8, 46), 2, "up-right is item 2")
    TestEqual(RadialMenu_HitTest(100, 0, 8, 46), 3, "right is item 3")
    TestEqual(RadialMenu_HitTest(0, 100, 8, 46), 5, "down is item 5")
    TestEqual(RadialMenu_HitTest(-100, 0, 8, 46), 7, "left is item 7")
    TestEqual(RadialMenu_HitTest(-100, -1, 8, 46), 7, "left just above axis")
    TestEqual(RadialMenu_HitTest(-100, 1, 8, 46), 7, "left just below axis")
    TestEqual(RadialMenu_HitTest(-70, -70, 8, 46), 8, "up-left is item 8")
    ; 区画の境目 (上から 22.5 度) の手前と先
    TestEqual(RadialMenu_HitTest(Sin(0.38) * 100, -Cos(0.38) * 100, 8, 46), 1, "before sector boundary")
    TestEqual(RadialMenu_HitTest(Sin(0.41) * 100, -Cos(0.41) * 100, 8, 46), 2, "after sector boundary")
    TestEqual(RadialMenu_HitTest(100, 0, 4, 46), 2, "4 items: right is item 2")
    TestEqual(RadialMenu_HitTest(0, 100, 4, 46), 3, "4 items: down is item 3")
    TestEqual(RadialMenu_HitTest(0, -100, 0, 46), 0, "no items")
}

TestClampCenter() {
    bounds := {Left: 0, Top: 0, Right: 1920, Bottom: 1200}
    p := RadialMenu_ClampCenter(900, 600, 128, bounds)
    TestEqual(p.X . "," . p.Y, "900,600", "inside stays")
    p := RadialMenu_ClampCenter(5, 3, 128, bounds)
    TestEqual(p.X . "," . p.Y, "128,128", "top-left corner")
    p := RadialMenu_ClampCenter(1919, 1199, 128, bounds)
    TestEqual(p.X . "," . p.Y, "1792,1072", "bottom-right corner")
    p := RadialMenu_ClampCenter(3850, 10, 192.5, {Left: 3840, Top: 0, Right: 5760, Bottom: 1200})
    TestEqual(p.X . "," . p.Y, "4033,193", "second monitor and fractional margin")
    p := RadialMenu_ClampCenter(-1910, -1000, 100, {Left: -1920, Top: -1080, Right: 0, Bottom: 0})
    TestEqual(p.X . "," . p.Y, "-1820,-980", "negative coordinates")
}

TestMix() {
    TestEqual(RadialMenu_Mix(0xFFF9F9F9, 0xFFE6E6E6, 0), 0xFFF9F9F9, "t=0 keeps first")
    TestEqual(RadialMenu_Mix(0xFFF9F9F9, 0xFFE6E6E6, 1), 0xFFE6E6E6, "t=1 gives second")
    TestEqual(RadialMenu_Mix(0x00000000, 0xFF204060, 0.5), 0x80102030, "t=0.5 per channel")
    TestEqual(RadialMenu_Mix(0xFF000000, 0xFFFFFFFF, 2), 0xFFFFFFFF, "t clamped above")
    TestEqual(RadialMenu_Mix(0xFF000000, 0xFFFFFFFF, -1), 0xFF000000, "t clamped below")
}

TestAccentFromPalette() {
    ; Windows 既定の青
    hex := "99EBFF004CC2FF000091F8000078D400005A9E000042750000264200F7630C00"
    TestEqual(RadialMenu_AccentFromPalette(hex, true), 0x005A9E, "light uses 5th color")
    TestEqual(RadialMenu_AccentFromPalette(hex, false), 0x4CC2FF, "dark uses 2nd color")
    TestEqual(RadialMenu_AccentFromPalette("", true), 0x0067C0, "missing palette light fallback")
    TestEqual(RadialMenu_AccentFromPalette("1234", false), 0x4CC2FF, "short palette dark fallback")
    colors := RadialMenu_ReadColors()
    TestEqual(colors.Accent >= 0 && colors.Accent <= 0xFFFFFF, true, "registry accent is RGB")
    TestEqual(IsObject(colors.Palette) && colors.Palette.Disc != "", true, "palette chosen")
}

TestUriEncode() {
    TestSame(RadialMenu_UriEncode("abcXYZ019-_.~"), "abcXYZ019-_.~", "unreserved kept")
    TestSame(RadialMenu_UriEncode("a b&c=d/?"), "a%20b%26c%3Dd%2F%3F", "reserved encoded")
    TestSame(RadialMenu_UriEncode("日本"), "%E6%97%A5%E6%9C%AC", "UTF-8 bytes")
    TestSame(RadialMenu_UriEncode("line1`nline2"), "line1%0Aline2", "newline encoded")
    TestSame(RadialMenu_UriEncode(""), "", "empty")
}

TestItems() {
    global RadialMenu_Items
    TestEqual(RadialMenu_Items.Length(), 8, "8 default items")
    for index, item in RadialMenu_Items {
        TestEqual(item.Label != "", true, "item " . index . " has label")
        TestEqual(item.Icon != "" || item.Text != "", true, "item " . index . " has icon")
        TestEqual(IsObject(item.Action), true, "item " . index . " has action")
    }
    TestSame(RadialMenu_Items[1].Label, "OCR", "item 1 is OCR (up)")
    TestSame(RadialMenu_Items[2].Label, "書式なしコピー", "item 2 is plain copy (up-right)")
    TestSame(RadialMenu_Items[3].Label, "辞書置換", "item 3 is dictionary replace (right)")
    TestSame(RadialMenu_Items[5].Label, "スクショ", "item 5 is screenshot (down)")
    TestSame(RadialMenu_Items[6].Label, "クリップボード履歴", "item 6 is clipboard history (down-left)")
    TestSame(RadialMenu_Items[7].Label, "ダウンロード", "item 7 is downloads (left)")
    TestSame(RadialMenu_Items[8].Label, "登録文字列", "item 8 is registered text (up-left)")
    TestSame(RadialMenu_Items[4].Label, "設定", "item 4 is settings (down-right)")
    TestSame(RadialMenu_Items[4].Action.Name, "RadialMenu_OpenSettings", "settings opens the window")
    TestSame(RadialMenu_DirectionLabel(1, 8), "↑", "direction up")
    TestSame(RadialMenu_DirectionLabel(4, 8), "↘", "direction down-right")
    TestSame(RadialMenu_DirectionLabel(8, 8), "↖", "direction up-left")
    TestSame(RadialMenu_DirectionLabel(2, 6), "項目2", "non-8 label")
}

TestCatalog() {
    seen := {}
    for _, entry in RadialMenu_Catalog() {
        TestEqual(seen.HasKey(entry.Id), false, "unique id " . entry.Id)
        seen[entry.Id] := true
        TestEqual(entry.Label != "", true, "catalog label " . entry.Id)
        if (entry.Id = "none" || entry.Custom)
            continue
        TestEqual(IsObject(RadialMenu_CreateAction({Id: entry.Id})), true, "action for " . entry.Id)
        TestEqual(entry.Icon != "", true, "icon for " . entry.Id)
    }
    TestEqual(seen.HasKey("settings"), false, "settings is not selectable")
    TestEqual(RadialMenu_CreateAction({Id: "none"}), "", "none has no action")
    TestEqual(RadialMenu_CreateAction({Id: "run", Value: ""}), "", "run without target has no action")
    TestEqual(IsObject(RadialMenu_CreateAction({Id: "run", Value: "notepad.exe"})), true, "run action")
    TestEqual(IsObject(RadialMenu_CreateAction({Id: "keys", Value: "^+t"})), true, "keys action")
    TestEqual(RadialMenu_CreateAction({Id: "unknown"}), "", "unknown id")
    TestSame(RadialMenu_CatalogEntry("settings").Label, "設定", "settings entry")
}

; このスクリプトの機能を呼ぶ項目: 呼び先の関数が Plugins に定義されていること (名前の打ち間違い防止)
TestFeatureTargets() {
    defined := ""
    Loop, Files, %A_ScriptDir%\..\Plugins\*.ahk
    {
        FileRead, source, %A_LoopFileFullPath%
        defined .= source . "`n"
    }
    for _, name in ["OCR_CaptureAndRead", "CopyPlainText", "ClipReplace_Open", "TypeText_Open", "OpenDownloadsExplorer"]
        TestEqual(RegExMatch(defined, "m)^" . name . "\(") > 0, true, "feature function defined: " . name)

    ; 呼び先が無いときは知らせるだけで例外にしない / 有るときは引数を渡して呼ぶ
    TestEqual(RadialMenu_CallFeature("NoSuchFeature_ForTest", false, []), false, "missing feature is reported")
    ToolTip
    global TestFeatureArgs := ""
    TestEqual(RadialMenu_CallFeature("TestFeatureStub", false, [7, "x"]), true, "feature called")
    TestSame(TestFeatureArgs, "7|x", "feature receives bound arguments")
    action := RadialMenu_CreateAction({Id: "clipreplace"})
    TestEqual(IsObject(action), true, "clipreplace action exists")
}

TestFeatureStub(a, b) {
    global TestFeatureArgs
    TestFeatureArgs := a . "|" . b
}

TestSlotLabel() {
    TestSame(RadialMenu_SlotLabel({Id: "copy", Name: "無視"}), "コピー", "built-in ignores name")
    TestSame(RadialMenu_SlotLabel({Id: "run", Name: "メモ", Value: "notepad.exe"}), "メモ", "custom name")
    TestSame(RadialMenu_SlotLabel({Id: "run", Value: "notepad.exe"}), "notepad", "file name without extension")
    TestSame(RadialMenu_SlotLabel({Id: "run", Value: """C:\a b\メモ帳.exe"" /x"}), "メモ帳", "quoted path with args")
    TestSame(RadialMenu_SlotLabel({Id: "run", Value: "C:\tools\app.exe --flag"}), "app", "unquoted path with args")
    TestSame(RadialMenu_SlotLabel({Id: "keys", Value: "^+t"}), "^+t", "keys fall back to keys")
    TestSame(RadialMenu_SlotLabel({Id: "keys", Value: ""}), "キーを送る", "empty keys use catalog label")
    TestSame(RadialMenu_SlotLabel({Id: "none"}), "", "none has no label")
    items := RadialMenu_BuildItems([{Id: "none"}, {Id: "bogus"}])
    TestEqual(items[1].Icon, "", "none draws nothing")
    TestSame(items[2].Id, "none", "unknown id becomes none")
}

TestNormalizeAndValidate() {
    config := {Slots: [{Id: "keys", Value: "^a"}, {Id: "bogus"}, "", {Id: "copy"}, {Id: "settings"}, {Id: "SEARCH"}]
        , ColorMode: "dark", OuterRadius: "999", LongPressMs: "abc"}
    n := RadialMenu_NormalizeConfig(config)
    TestEqual(n.Slots.Length(), 8, "always 8 slots")
    TestSame(n.Slots[1].Id . "|" . n.Slots[1].Value, "keys|^a", "valid slot kept")
    TestSame(n.Slots[2].Id, "plaincopy", "unknown id uses default")
    TestSame(n.Slots[3].Id, "clipreplace", "missing slot uses default")
    TestSame(n.Slots[4].Id, "settings", "slot 4 is always settings")
    TestSame(n.Slots[5].Id, "screenshot", "settings elsewhere uses default")
    TestSame(n.Slots[6].Id, "search", "id case normalized")
    TestSame(n.Slots[8].Id, "typetext", "trailing defaults")
    TestSame(n.ColorMode, "Dark", "color mode case normalized")
    TestEqual(n.OuterRadius, 200, "radius clamped")
    TestEqual(n.LongPressMs, 250, "invalid ms uses default")
    TestSame(RadialMenu_NormalizeConfig({ColorMode: "purple"}).ColorMode, "Auto", "unknown color mode")
    TestEqual(RadialMenu_NormalizeConfig({OuterRadius: "10"}).OuterRadius, 80, "radius lower bound")

    ok := RadialMenu_DefaultConfig()
    TestEqual(RadialMenu_ValidateConfig(ok), "", "defaults are valid")
    bad := RadialMenu_DefaultConfig()
    bad.Slots[2] := {Id: "run", Name: "x", Value: "  "}
    problem := RadialMenu_ValidateConfig(bad)
    TestSame(problem.Message, "↗ の開くアプリ・ファイルを入力してください", "empty run target")
    TestEqual(problem.Slot . problem.Field, "2Value", "problem location")
    bad.Slots[2] := {Id: "keys", Value: ""}
    TestSame(RadialMenu_ValidateConfig(bad).Message, "↗ の送るキーを入力してください", "empty keys")
    for _, case in [{Field: "OuterRadius", Value: "79"}, {Field: "OuterRadius", Value: "1.5"}
            , {Field: "LongPressMs", Value: "1001"}, {Field: "LongPressMs", Value: "99"}
            , {Field: "LongPressMs", Value: ""}] {
        bad := RadialMenu_DefaultConfig()
        bad[case.Field] := case.Value
        TestSame(RadialMenu_ValidateConfig(bad).Field, case.Field, "invalid " . case.Field . "=" . case.Value)
    }
}

TestConfigRoundTrip() {
    global RadialMenu_ConfigPath
    original := RadialMenu_ConfigPath
    dir := A_Temp . "\RadialMenu-test-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
    path := dir . "\sub\RadialMenu.ini"
    try {
        RadialMenu_LoadConfig(path)
        TestSame(RadialMenuSettings_Serialize(RadialMenu_CurrentConfig())
            , RadialMenuSettings_Serialize(RadialMenu_DefaultConfig()), "missing file loads defaults")

        config := RadialMenu_DefaultConfig()
        config.Slots[1] := {Id: "run", Name: "メモ帳 😀 'x'", Value: """C:\a b\x.exe"" ""arg; y"""}
        config.Slots[2] := {Id: "keys", Name: "", Value: "  {Text}a  "}
        config.Slots[3] := {Id: "none", Name: "", Value: ""}
        config.Slots[4] := {Id: "copy", Name: "", Value: ""}
        config.ColorMode := "Light", config.OuterRadius := 150, config.LongPressMs := 400
        TestEqual(RadialMenu_SaveConfig(path, config), true, "save creates directories")
        FileRead, raw, *c %path%
        TestEqual(NumGet(raw, 0, "UShort"), 0xFEFF, "new file is UTF-16")

        RadialMenu_LoadConfig(path)
        loaded := RadialMenu_CurrentConfig()
        TestSame(loaded.Slots[1].Name, "メモ帳 😀 'x'", "unicode name round trip")
        TestSame(loaded.Slots[1].Value, """C:\a b\x.exe"" ""arg; y""", "quoted value round trip")
        TestSame(loaded.Slots[2].Value, "  {Text}a  ", "spaces in keys round trip")
        TestSame(loaded.Slots[3].Id, "none", "none round trip")
        TestSame(loaded.Slots[4].Id, "settings", "slot 4 stays settings")
        TestSame(loaded.ColorMode . "|" . loaded.OuterRadius . "|" . loaded.LongPressMs, "Light|150|400", "appearance round trip")
        TestEqual(RadialMenu_LongPressMs, 400, "long press time applied")
        TestEqual(RadialMenu_NormalizeConfig({LongPressMs: "50"}).LongPressMs, 100, "long press lower bound")
        TestSame(RadialMenu_Items[1].Label, "メモ帳 😀 'x'", "items rebuilt from config")
        TestSame(RadialMenu_Items[1].Action.Name, "", "bound action")
        TestEqual(RadialMenu_InnerRadius, Round(150 * 46 / 120), "inner radius follows size")

        IniWrite, bogus, %path%, RadialMenu, Slot5
        IniWrite, abc, %path%, RadialMenu, OuterRadius
        RadialMenu_LoadConfig(path)
        TestSame(RadialMenu_Slots[5].Id, "screenshot", "broken slot falls back")
        TestEqual(RadialMenu_OuterRadius, 120, "broken radius falls back")
    } finally {
        RadialMenu_ApplyConfig(RadialMenu_DefaultConfig())
        RadialMenu_ConfigPath := original
        try FileRemoveDir, %dir%, 1
    }
}

TestScaleOptions() {
    TestSame(RadialMenuSettings_ScaleOptions("x16 y12 w40 h20 Center HwndhX c606060 r16", 1.5)
        , "x24 y18 w60 h30 Center HwndhX c606060 r16", "only coordinates scaled")
    TestSame(RadialMenuSettings_ScaleOptions("x16 y12", 1), "x16 y12", "scale 1 keeps values")
}

TestApplyConfigRebuildsSurface() {
    S := RadialMenu_EnsureSurface(1)
    width := S.W
    config := RadialMenu_DefaultConfig()
    config.OuterRadius := 160
    RadialMenu_ApplyConfig(config)
    S := RadialMenu_EnsureSurface(1)
    TestEqual(S.W, Round(160 * 2 + 48), "surface rebuilt for new size")
    TestEqual(S.RIn, Round(160 * 46 / 120), "inner radius in surface")
    RadialMenu_ApplyConfig(RadialMenu_DefaultConfig())
    TestEqual(RadialMenu_EnsureSurface(1).W, width, "surface back to default size")
}

TestSettingsGui() {
    global RadialMenuSettings_Ctl, RadialMenu_ConfigPath, RadialMenu_Items
    original := RadialMenu_ConfigPath
    dir := A_Temp . "\RadialMenu-gui-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
    try {
        RadialMenu_ConfigPath := dir . "\RadialMenu.ini"
        for _, dpi in [144, 96] {
            RadialMenuSettings_Create(dpi)
            RadialMenuSettings_Fill(RadialMenu_CurrentConfig(), true)
            ctl := RadialMenuSettings_Ctl
            TestEqual(ctl.Action[4], 0, "slot 4 has no controls at " . dpi)
            TestEqual(RadialMenuSettings_IsDirty(), false, "freshly filled is clean at " . dpi)
            TestSame(RadialMenuSettings_Serialize(RadialMenuSettings_Collect())
                , RadialMenuSettings_Serialize(RadialMenu_DefaultConfig()), "fill/collect round trip at " . dpi)
            TestEqual(DllCall("IsWindowEnabled", "Ptr", ctl.Value[1]), 0, "built-in disables value at " . dpi)
        }

        ; ↗ を「アプリ・ファイルを開く」にする
        GuiControl, RadialMenuSettings:Choose, % ctl.Action[2], % RadialMenuSettings_CatalogIndex("run")
        RadialMenuSettings_UpdateRow(2)
        TestEqual(DllCall("IsWindowEnabled", "Ptr", ctl.Value[2]), 1, "run enables value")
        TestEqual(DllCall("IsWindowEnabled", "Ptr", ctl.Browse[2]), 1, "run enables browse")
        TestEqual(RadialMenuSettings_IsDirty(), true, "changed action is dirty")
        TestEqual(RadialMenuSettings_Save(), false, "empty run target is rejected")
        GuiControlGet, status, RadialMenuSettings:, % ctl.Status
        TestSame(status, "↗ の開くアプリ・ファイルを入力してください", "validation message")

        GuiControl, RadialMenuSettings:, % ctl.Value[2], %A_Space%notepad.exe%A_Space%
        GuiControl, RadialMenuSettings:Choose, % ctl.Action[3], % RadialMenuSettings_CatalogIndex("keys")
        RadialMenuSettings_UpdateRow(3)
        TestEqual(DllCall("IsWindowEnabled", "Ptr", ctl.Browse[3]), 0, "keys disables browse")
        GuiControl, RadialMenuSettings:, % ctl.Value[3], ^+t
        GuiControl, RadialMenuSettings:, % ctl.Radius, 999
        TestEqual(RadialMenuSettings_Save(), false, "out-of-range size is rejected")
        GuiControl, RadialMenuSettings:, % ctl.Radius, 140
        TestEqual(RadialMenuSettings_Save(), true, "valid settings save")
        TestEqual(RadialMenuSettings_IsDirty(), false, "clean after save")
        TestSame(RadialMenu_Items[2].Label, "notepad", "saved run is applied")
        TestSame(RadialMenu_Items[3].Label, "^+t", "saved keys are applied")
        TestEqual(RadialMenu_OuterRadius, 140, "saved size is applied")
        IniRead, savedValue, % RadialMenu_ConfigPath, RadialMenu, Slot2Value
        TestSame(savedValue, "notepad.exe", "value trimmed and saved")

        RadialMenuSettings_ResetDefaults()
        TestSame(RadialMenuSettings_Serialize(RadialMenuSettings_Collect())
            , RadialMenuSettings_Serialize(RadialMenu_DefaultConfig()), "reset fills defaults")
        TestEqual(RadialMenuSettings_IsDirty(), true, "reset is unsaved")
        TestEqual(DllCall("IsWindowEnabled", "Ptr", ctl.Value[2]), 0, "reset updates row state")
    } finally {
        Gui, RadialMenuSettings:Destroy
        RadialMenuSettings_Hwnd := 0
        RadialMenu_ApplyConfig(RadialMenu_DefaultConfig())
        RadialMenu_ConfigPath := original
        try FileRemoveDir, %dir%, 1
    }
}

TestMonitorFromPoint() {
    SysGet, primary, MonitorPrimary
    SysGet, area, Monitor, %primary%
    m := RadialMenu_MonitorFromPoint(areaLeft + 10, areaTop + 10)
    TestEqual(m.Left . "," . m.Top . "," . m.Right . "," . m.Bottom
        , areaLeft . "," . areaTop . "," . areaRight . "," . areaBottom, "primary monitor bounds")
    TestEqual(m.Dpi >= 96, true, "monitor DPI")
    SysGet, count, MonitorCount
    Loop, %count% {
        SysGet, area, Monitor, %A_Index%
        m := RadialMenu_MonitorFromPoint(areaRight - 1, areaBottom - 1)
        TestEqual(m.Left . "," . m.Top, areaLeft . "," . areaTop, "monitor " . A_Index . " found from its corner")
    }
}

TestRender() {
    global RadialMenu_Hwnd, RadialMenu_Items
    DetectHiddenWindows, On

    for _, scale in [1, 1.5] {
        S := RadialMenu_EnsureSurface(scale)
        TestEqual(S.W, Round((120 * 2 + 48) * scale), "surface width at " . scale)
        TestEqual(S.FontIcon != 0 && S.FontLabel != 0, true, "fonts at " . scale)
        TestEqual(RadialMenu_EnsureSurface(scale) = S, true, "same scale reuses surface")

        colors := {Palette: RadialMenu_Palette(true), Accent: 0x0067C0}
        hover := []
        Loop, 8
            hover.Push(A_Index = 1 ? 1.0 : 0.0)
        RadialMenu_Draw(S, colors, hover, 1)

        c := S.W // 2
        probe := Round(S.RIn + 8 * scale)
        TestPixel(S, 0, 0, 0x00000000, "corner transparent at " . scale)
        ; 中央は項目名の文字と重なるので、文字より下の中央円で確かめる
        TestPixel(S, c, c + Round(S.RIn * 0.7), 0xFFFFFFFF, "center disc at " . scale)
        TestPixel(S, c, c - probe, 0xFFE6E6E6, "selected sector at " . scale)
        TestPixel(S, c, c + probe, 0xFFF9F9F9, "unselected sector at " . scale)
        TestPixel(S, c, Round(c - S.ROut + 4.5 * scale), 0xFF0067C0, "accent arc at " . scale, 40)

        TestEqual(RadialMenu_Present(S, 40, 50, 255) != 0, true, "UpdateLayeredWindow at " . scale)
        WinGetPos, wx, wy, ww, wh, % "ahk_id " . RadialMenu_Hwnd
        TestEqual(wx . "," . wy . " " . ww . "x" . wh, "40,50 " . S.W . "x" . S.W, "window rect at " . scale)
        WinGet, exStyle, ExStyle, % "ahk_id " . RadialMenu_Hwnd
        TestEqual((exStyle & 0x8080020) = 0x8080020, true, "layered, no-activate, click-through")
        TestEqual(DllCall("IsWindowVisible", "Ptr", RadialMenu_Hwnd), 0, "stays hidden until shown")
    }
}

; 後から出た他の最前面ウィンドウより上に出ること (ウィンドウは画面外に置き、画面には何も出さない)
TestShowOnTop() {
    global RadialMenu_Hwnd
    S := RadialMenu_EnsureSurface(1)
    RadialMenu_Present(S, -30000, -30000, 255)
    Gui, TestBlocker:New, +AlwaysOnTop +ToolWindow -Caption +HwndblockerHwnd
    try {
        Gui, TestBlocker:Show, NA x-30000 y-30000 w50 h50
        active := WinExist("A")
        ; 旧方式 (ShowWindow) では前回の重なり順のままで、後から出た最前面ウィンドウの下になる
        DllCall("ShowWindow", "Ptr", RadialMenu_Hwnd, "Int", 4)
        TestEqual(TestIsAbove(blockerHwnd, RadialMenu_Hwnd), true, "setup: later topmost window covers ShowWindow")
        RadialMenu_Hide()

        RadialMenu_ShowOnTop()
        TestEqual(DllCall("IsWindowVisible", "Ptr", RadialMenu_Hwnd), 1, "shown")
        TestEqual(TestIsAbove(RadialMenu_Hwnd, blockerHwnd), true, "menu raised above other topmost windows")
        TestEqual(WinExist("A"), active, "showing does not activate the menu")
    } finally {
        RadialMenu_Hide()
        Gui, TestBlocker:Destroy
    }
}

; a が b より手前 (上) にあるか
TestIsAbove(a, b) {
    h := b
    while (h := DllCall("GetWindow", "Ptr", h, "UInt", 3, "Ptr")) ; GW_HWNDPREV
    {
        if (h = a)
            return true
    }
    return false
}

TestResetState() {
    global RadialMenu_Presses, RadialMenu_Active, RadialMenu_CancelRequested
    global RadialMenu_EventNo, RadialMenu_LastUpNo
    RadialMenu_Presses.Push({No: RadialMenu_EventNo + 1})
    RadialMenu_Active := false
    RadialMenu_ResetState()
    TestEqual(RadialMenu_Presses.Length(), 0, "reset drops queued presses")
    TestEqual(RadialMenu_LastUpNo, RadialMenu_EventNo, "reset marks everything released")
    TestEqual(RadialMenu_CancelRequested, false, "no cancel when idle")
    RadialMenu_Active := true
    RadialMenu_ResetState()
    TestEqual(RadialMenu_CancelRequested, true, "cancel while open")
    RadialMenu_Active := false
    RadialMenu_CancelRequested := false
}

; 通常クリックは数えるだけにして、実際には送らない
global TestClicks := 0
TestCountClick() {
    global TestClicks
    TestClicks += 1
}

TestRelease() {
    RadialMenu_OnButtonUp()
}

TestEmergency() {
    RadialMenu_ResetState()
}

; 押した / 離したの記録と、遅れて始まる処理の組み合わせ (メニューは出さない範囲)
TestPressQueue() {
    global RadialMenu_ClickFn, TestClicks, RadialMenu_Presses, RadialMenu_Active
    original := RadialMenu_ClickFn
    RadialMenu_ClickFn := Func("TestCountClick")
    try {
        ; 本体が忙しく、離した後で押下の処理が始まった場合 (旧方式ではメニューが出たままになった)
        TestClicks := 0
        Critical, On ; 押した・離したの記録の間に、予約したタイマーが割り込まないようにする
        RadialMenu_OnButtonDown()
        RadialMenu_OnButtonUp()
        Critical, Off
        start := A_TickCount
        RadialMenu_ProcessPresses()
        TestEqual(TestClicks, 1, "late start still sends one click")
        TestEqual(A_TickCount - start < 200, true, "late start does not wait for long press")
        TestEqual(RadialMenu_Presses.Length(), 0, "queue drained")

        ; 連打: 処理前に 3 回押して離しても、全部通常クリックになる (旧方式では取りこぼした)
        TestClicks := 0
        Critical, On
        Loop, 3 {
            RadialMenu_OnButtonDown()
            RadialMenu_OnButtonUp()
        }
        Critical, Off
        RadialMenu_ProcessPresses()
        TestEqual(TestClicks, 3, "rapid clicks are all passed through")

        ; 押している途中で離す (100ms) → 通常クリック 1 回
        TestClicks := 0
        RadialMenu_OnButtonDown()
        SetTimer, TestRelease, -100
        RadialMenu_ProcessPresses()
        TestEqual(TestClicks, 1, "short press while processing")

        ; 押下の記録が無い離した入力 (組み合わせキー等) は次の押下に影響しない
        TestClicks := 0
        RadialMenu_OnButtonUp()
        RadialMenu_OnButtonDown()
        SetTimer, TestRelease, -80
        RadialMenu_ProcessPresses()
        TestEqual(TestClicks, 1, "stray release ignored")

        ; 長押しになる前に全入力解除 → 何も送らない
        TestClicks := 0
        RadialMenu_OnButtonDown()
        SetTimer, TestEmergency, -100
        RadialMenu_ProcessPresses()
        TestEqual(TestClicks, 0, "emergency reset sends nothing")
        TestEqual(RadialMenu_Active, false, "processing finished")
        Sleep, 50 ; 予約済みのタイマーが空の待ち行列で終わることを確かめる
        TestEqual(RadialMenu_Presses.Length(), 0, "nothing left queued")
    } finally {
        RadialMenu_ClickFn := original
    }
}

; DIB は上から下へ並ぶ BGRA (乗算済みアルファ)
TestPixel(S, x, y, expected, label, tolerance := 2) {
    global TestChecks
    TestChecks += 1
    ; 描画は GDI 側で溜められるため、ビットを読む前に書き出させる
    DllCall("gdiplus\GdipFlush", "Ptr", S.G, "Int", 1)
    DllCall("GdiFlush")
    actual := NumGet(S.Bits + 0, (y * S.W + x) * 4, "UInt")
    Loop, 4 {
        shift := (A_Index - 1) * 8
        if (Abs(((actual >> shift) & 0xFF) - ((expected >> shift) & 0xFF)) > tolerance)
            throw Exception(label . ": expected " . Format("0x{:08X}", expected) . ", got " . Format("0x{:08X}", actual))
    }
}

TestEqual(actual, expected, label) {
    global TestChecks
    TestChecks += 1
    if (actual != expected)
        throw Exception(label . ": expected " . expected . ", got " . actual)
}

TestSame(actual, expected, label) {
    global TestChecks
    TestChecks += 1
    if !(actual == expected)
        throw Exception(label . ": expected [" . expected . "], got [" . actual . "]")
}
