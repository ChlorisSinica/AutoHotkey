; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\DisplayLayout.test.ahk
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Plugins\DisplayLayout.ahk

global TestChecks := 0
global TestLog := []

try {
    TestFitRect()
    TestSignature()
    TestInsideWorkAreas()
    TestPlanFit()
    TestPlanRestore()
    TestStatePersistence()
    TestPrune()
    TestLoadConfig()
    TestInternalTechnology()
    TestInitAndTimers()
    FileAppend, % "PASS: " . TestChecks . " display layout checks`n", *
    ExitApp, 0
} catch e {
    detail := IsObject(e) ? e.Message . " (what=" . e.What . " line=" . e.Line . ")" : e
    FileAppend, % "FAIL: " . detail . "`n", *
    ExitApp, 1
}

CloseToolTip:
return

; ----------------------------------------------------------------------------
; 構成: 4K (3840x2160, 150%) + 24 インチ (1920x1200) / 内蔵画面のみ (1920x1200)
; ----------------------------------------------------------------------------
DockedMonitors() {
    return [Mon(0, 0, 3840, 2160, 2088), Mon(3840, -8, 5760, 1192, 1144)]
}

LaptopMonitors() {
    return [Mon(0, 0, 1920, 1200, 1152)]
}

Mon(l, t, r, b, workBottom) {
    return {Left: l, Top: t, Right: r, Bottom: b, WorkLeft: l, WorkTop: t, WorkRight: r, WorkBottom: workBottom}
}

Box(x, y, w, h) {
    return {X: x, Y: y, W: w, H: h}
}

Rect(l, t, r, b) {
    return {Left: l, Top: t, Right: r, Bottom: b}
}

NormalWin(hwnd, visible, monitor) {
    return {Hwnd: hwnd, Exe: "app.exe", Class: "AppClass", MinMax: 0, Visible: visible, Monitor: monitor
        , Placement: {Flags: 0, Left: visible.X - 7, Top: visible.Y, Right: visible.X + visible.W + 7, Bottom: visible.Y + visible.H + 7}}
}

TestFitRect() {
    laptop := LaptopMonitors()[1]
    r := DisplayLayout_FitRect(100, 50, 2500, 1500, laptop)
    TestBox(r, Box(0, 0, 1920, 1152), "oversized window shrinks to the work area")
    r := DisplayLayout_FitRect(1500, 900, 800, 600, laptop)
    TestBox(r, Box(1120, 552, 800, 600), "window past the bottom-right edge moves inside")
    r := DisplayLayout_FitRect(-300, -40, 800, 600, laptop)
    TestBox(r, Box(0, 0, 800, 600), "window past the top-left edge moves inside")
    r := DisplayLayout_FitRect(200, 100, 800, 600, laptop)
    TestBox(r, Box(200, 100, 800, 600), "window that fits is unchanged")
}

TestSignature() {
    a := DisplayLayout_BuildSignature(DockedMonitors())
    m := DockedMonitors()
    b := DisplayLayout_BuildSignature([m[2], m[1]])
    TestEqualText(a, b, "signature does not depend on monitor order")
    TestEqualText(a, "1920x1200@3840,-8|3840x2160@0,0", "signature format")
    TestTrue(a != DisplayLayout_BuildSignature(LaptopMonitors()), "docked and laptop signatures differ")
    ; 24 インチ 1 枚だけ (外部) と内蔵画面だけは同じ 1920x1200@0,0 になるので区別できること
    externalOnly := DisplayLayout_BuildSignature(LaptopMonitors(), false)
    internalOnly := DisplayLayout_BuildSignature(LaptopMonitors(), true)
    TestEqualText(internalOnly, "1920x1200@0,0|internal", "internal-only signature is marked")
    TestTrue(externalOnly != internalOnly, "same-size external and internal screens differ")
}

TestInsideWorkAreas() {
    docked := DockedMonitors()
    TestTrue(DisplayLayout_BoxInsideWorkAreas(Box(3000, 100, 1500, 800), docked), "window spanning both monitors counts as inside")
    TestTrue(!DisplayLayout_BoxInsideWorkAreas(Box(5000, 100, 1500, 800), docked), "window past the right edge is outside")
    TestTrue(DisplayLayout_BoxInsideWorkAreas(Box(-5, 0, 800, 600), docked, 8), "small overhang within the tolerance is inside")
    TestTrue(!DisplayLayout_BoxInsideWorkAreas(Box(100, 100, 2500, 1500), LaptopMonitors()), "4K-sized window on the laptop is outside")
}

TestPlanFit() {
    laptop := LaptopMonitors()
    docked := DockedMonitors()

    w := NormalWin(1, Box(300, 200, 2400, 1400), laptop[1])
    plan := DisplayLayout_PlanFit(w, laptop)
    TestEqualText(plan.Action, "move", "oversized window on the laptop is fitted")
    TestBox(plan.Visible, Box(0, 0, 1920, 1152), "fitted to the laptop work area")

    w := NormalWin(2, Box(100, 100, 800, 600), laptop[1])
    TestEqualText(DisplayLayout_PlanFit(w, laptop).Action, "none", "window that fits is left alone")

    w := NormalWin(3, Box(3000, 100, 1500, 800), docked[1])
    TestEqualText(DisplayLayout_PlanFit(w, docked).Action, "none", "window spanning two monitors is left alone")

    w := NormalWin(4, Box(100, 100, 800, 600), laptop[1])
    w.MinMax := 1
    TestEqualText(DisplayLayout_PlanFit(w, laptop).Action, "none", "maximized window is left alone")

    w := {Hwnd: 5, MinMax: -1, NormalMonitor: laptop[1], Placement: {Flags: 2, Left: 2000, Top: 100, Right: 4500, Bottom: 1800}}
    plan := DisplayLayout_PlanFit(w, laptop)
    TestEqualText(plan.Action, "min-placement", "minimized window gets a fitted restore rect")
    TestRect(plan.Rect, Rect(0, 0, 1920, 1152), "restore rect fitted")
    TestEqual(plan.Flags, 2, "restore-to-maximized flag kept")
}

TestPlanRestore() {
    docked := DockedMonitors()
    laptop := LaptopMonitors()
    savedNormal := {State: "normal", RestoreMax: 0, Visible: Box(3900, 50, 1200, 900)
        , Normal: Rect(3893, 50, 5107, 957), Mon: Rect(3840, -8, 5760, 1192)}

    cur := NormalWin(1, Box(100, 50, 1200, 900), docked[1])
    plan := DisplayLayout_PlanRestore(savedNormal, cur)
    TestEqualText(plan.Action, "move", "normal window moves back to its recorded place")
    TestBox(plan.Visible, savedNormal.Visible, "recorded visible rect is the target")
    TestEqual(plan.Unmaximize, false, "normal window is not un-maximized")

    cur := NormalWin(1, Box(3901, 51, 1200, 900), docked[2])
    TestEqualText(DisplayLayout_PlanRestore(savedNormal, cur).Action, "none", "already in place within tolerance")

    cur := NormalWin(1, Box(0, 0, 1920, 1152), laptop[1])
    cur.MinMax := 1
    plan := DisplayLayout_PlanRestore(savedNormal, cur)
    TestEqualText(plan.Action, "move", "window maximized while undocked goes back to its docked size")
    TestEqual(plan.Unmaximize, true, "it is un-maximized first")

    savedMax := {State: "max", RestoreMax: 0, Visible: "", Normal: Rect(4000, 100, 5000, 900), Mon: Rect(3840, -8, 5760, 1192)}
    cur := NormalWin(2, Box(0, 0, 3840, 2088), docked[1])
    cur.MinMax := 1
    plan := DisplayLayout_PlanRestore(savedMax, cur)
    TestEqualText(plan.Action, "maximize", "maximized window on the wrong monitor is re-maximized")
    TestRect(plan.Rect, savedMax.Normal, "its normal rect selects the target monitor")
    TestEqual(plan.Unmaximize, true, "it is un-maximized first")

    cur.Monitor := docked[2]
    TestEqualText(DisplayLayout_PlanRestore(savedMax, cur).Action, "none", "maximized on the recorded monitor")

    cur := {Hwnd: 2, MinMax: -1, Placement: {Flags: 0, Left: 10, Top: 10, Right: 500, Bottom: 400}}
    plan := DisplayLayout_PlanRestore(savedMax, cur)
    TestEqualText(plan.Action, "min-placement", "minimized window keeps its state")
    TestEqual(plan.Flags, 2, "and restores maximized")
    TestRect(plan.Rect, savedMax.Normal, "on the recorded monitor")

    cur := {Hwnd: 2, MinMax: -1, Placement: {Flags: 2, Left: 4000, Top: 100, Right: 5000, Bottom: 900}}
    TestEqualText(DisplayLayout_PlanRestore(savedMax, cur).Action, "none", "minimized placement already correct")

    savedMinMax := {State: "min", RestoreMax: 1, Visible: "", Normal: Rect(100, 100, 900, 700), Mon: Rect(0, 0, 3840, 2160)}
    cur := NormalWin(3, Box(50, 50, 800, 600), laptop[1])
    TestEqualText(DisplayLayout_PlanRestore(savedMinMax, cur).Action, "maximize", "recorded minimized-from-maximized window is maximized")

    savedMin := {State: "min", RestoreMax: 0, Visible: "", Normal: Rect(100, 100, 900, 700), Mon: Rect(0, 0, 3840, 2160)}
    cur := NormalWin(4, Box(50, 50, 800, 600), laptop[1])
    plan := DisplayLayout_PlanRestore(savedMin, cur)
    TestEqualText(plan.Action, "move-raw", "recorded minimized window goes to its normal rect")
    TestRect(plan.Rect, savedMin.Normal, "normal rect is the target")
}

TestStatePersistence() {
    global DisplayLayout_StatePath, DisplayLayout_Snapshots, DisplayLayout_LastSavedText
    originalPath := DisplayLayout_StatePath
    testPath := A_Temp . "\DisplayLayout-test-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . ".tsv"
    try {
        DisplayLayout_StatePath := testPath
        DisplayLayout_Snapshots := {}
        DisplayLayout_LastSavedText := ""
        docked := DockedMonitors()
        sig := DisplayLayout_BuildSignature(docked)
        w1 := NormalWin(1001, Box(3900, 50, 1200, 900), docked[2])
        w1.Exe := "Code.exe", w1.Class := "Chrome_WidgetWin_1"
        w2 := NormalWin(1002, Box(0, 0, 3840, 2088), docked[1])
        w2.MinMax := 1
        w3 := {Hwnd: 1003, Exe: "explorer.exe", Class: "CabinetWClass", MinMax: -1, Monitor: docked[1]
            , Placement: {Flags: 2, Left: 10, Top: 20, Right: 810, Bottom: 620}}

        TestTrue(DisplayLayout_StoreSnapshot(sig, [w1, w2, w3]), "first snapshot is stored")
        TestTrue(FileExist(testPath) != "", "state file is written")
        FileGetTime, firstWrite, %testPath%, M
        TestTrue(!DisplayLayout_StoreSnapshot(sig, [w1, w2, w3]), "unchanged snapshot is not rewritten")

        FileRead, text, %testPath%
        parsed := DisplayLayout_ParseState(text)
        TestTrue(parsed.HasKey(sig), "signature survives a reload")
        recs := parsed[sig].Windows
        TestEqual(recs.Count(), 3, "three windows recorded")
        TestEqualText(recs["h1001"].Exe, "Code.exe", "exe recorded")
        TestEqualText(recs["h1001"].State, "normal", "normal state recorded")
        TestBox(recs["h1001"].Visible, Box(3900, 50, 1200, 900), "visible rect recorded")
        TestEqualText(recs["h1002"].State, "max", "maximized state recorded")
        TestRect(recs["h1002"].Mon, Rect(0, 0, 3840, 2160), "maximized monitor recorded")
        TestEqualText(recs["h1003"].State, "min", "minimized state recorded")
        TestEqual(recs["h1003"].RestoreMax, 1, "restore-to-maximized recorded")
        TestEqualText(DisplayLayout_BoxText(recs["h1003"].Visible), "-", "minimized window has no visible rect")
        TestEqualText(parsed[sig].Body, DisplayLayout_Snapshots[sig].Body, "body round-trips")

        bad := "# DisplayLayout state v1`n@`t" . sig . "`t20261126000000`nnot-a-number`ta`tb`tnormal`t0`t1,2,3,4`t-`t-`n"
            . "77`ta.exe`tC`tweird`t0`t1,2,3,4`t-`t-`n78`ta.exe`tC`tnormal`t0`t1,2,3`t-`t-`n79`ta.exe`tC`tnormal`t0`t1,2,3,4`t-`t-`n"
        parsed := DisplayLayout_ParseState(bad)
        TestEqual(parsed[sig].Windows.Count(), 1, "malformed lines are skipped")
        TestTrue(parsed[sig].Windows.HasKey("h79"), "valid line kept")
    } finally {
        DisplayLayout_StatePath := originalPath
        DisplayLayout_Snapshots := {}
        DisplayLayout_LastSavedText := ""
        ; try の中では失敗した FileDelete が例外になるので、あるときだけ消す。
        if FileExist(testPath)
            FileDelete, %testPath%
        if FileExist(testPath . ".tmp")
            FileDelete, %testPath%.tmp
    }
}

TestPrune() {
    snaps := {}
    Loop, 5
        snaps["sig" . A_Index] := {Updated: 20261126000000 + A_Index, Windows: {}, Body: ""}
    DisplayLayout_PruneSnapshots(snaps, 3)
    TestEqual(snaps.Count(), 3, "pruned to the limit")
    TestTrue(!snaps.HasKey("sig1") && !snaps.HasKey("sig2"), "oldest configurations dropped")
    TestTrue(snaps.HasKey("sig5"), "newest configuration kept")
}

TestLoadConfig() {
    global SUI_ConfigPath, DisplayLayout_Enabled, DisplayLayout_SettleMs, DisplayLayout_SnapshotMs, DisplayLayout_DebugEnabled
    originalPath := SUI_ConfigPath
    testPath := A_Temp . "\DisplayLayout-config-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . ".ini"
    try {
        SUI_ConfigPath := testPath
        DisplayLayout_Enabled := 1, DisplayLayout_SettleMs := 3000, DisplayLayout_SnapshotMs := 5000
        DisplayLayout_LoadConfig()
        TestEqual(DisplayLayout_Enabled, 1, "missing config keeps enabled")
        TestEqual(DisplayLayout_SettleMs, 3000, "missing config keeps settle delay")
        IniWrite, 0, %testPath%, DisplayLayout, Enabled
        IniWrite, 50, %testPath%, DisplayLayout, SettleMs
        IniWrite, abc, %testPath%, DisplayLayout, SnapshotMs
        IniWrite, 0, %testPath%, Debug, DisplayLayout
        DisplayLayout_LoadConfig()
        TestEqual(DisplayLayout_Enabled, 0, "disabled from config")
        TestEqual(DisplayLayout_SettleMs, 500, "settle delay clamped to the minimum")
        TestEqual(DisplayLayout_SnapshotMs, 5000, "invalid interval falls back")
        TestEqual(DisplayLayout_DebugEnabled, 0, "debug flag read")
        DisplayLayout_Enabled := 1
        TestTrue(DisplayLayout_SaveEnabled(), "enabled flag saved")
        IniRead, saved, %testPath%, DisplayLayout, Enabled
        TestEqual(saved, 1, "enabled flag persisted")
        SUI_ConfigPath := ""
        TestTrue(!DisplayLayout_LoadConfig(), "no config path is a no-op")
    } finally {
        SUI_ConfigPath := originalPath
        DisplayLayout_Enabled := 1, DisplayLayout_SettleMs := 3000, DisplayLayout_SnapshotMs := 5000, DisplayLayout_DebugEnabled := 1
        if FileExist(testPath)
            FileDelete, %testPath%
    }
}

TestInternalTechnology() {
    TestTrue(DisplayLayout_IsInternalTechnology(0x80000000), "INTERNAL is internal")
    TestTrue(DisplayLayout_IsInternalTechnology(11), "DISPLAYPORT_EMBEDDED is internal")
    TestTrue(!DisplayLayout_IsInternalTechnology(10), "DISPLAYPORT_EXTERNAL is external")
    TestTrue(!DisplayLayout_IsInternalTechnology(5), "HDMI is external")
}

; Init / WM_DISPLAYCHANGE / tray toggle run the SetTimer, OnMessage and Menu commands for real,
; so invalid command parameters fail here instead of in main.ahk.
TestInitAndTimers() {
    global SUI_ConfigPath, DisplayLayout_StatePath, DisplayLayout_Busy, DisplayLayout_Enabled, DisplayLayout_CurrentSig
    originalConfig := SUI_ConfigPath
    originalState := DisplayLayout_StatePath
    stamp := DllCall("GetCurrentProcessId") . "-" . A_TickCount
    SUI_ConfigPath := A_Temp . "\DisplayLayout-init-" . stamp . ".ini"
    DisplayLayout_StatePath := A_Temp . "\DisplayLayout-init-" . stamp . ".tsv"
    try {
        DisplayLayout_Init()
        TestTrue(DisplayLayout_CurrentSig != "", "init reads the monitor configuration")
        DisplayLayout_Busy := false
        DisplayLayout_OnDisplayChange(32, (1200 << 16) | 1920)
        TestTrue(DisplayLayout_Busy, "a display change pauses recording")
        DisplayLayout_ToggleEnabled()
        TestEqual(DisplayLayout_Enabled, 0, "tray toggle turns it off")
        IniRead, saved, %SUI_ConfigPath%, DisplayLayout, Enabled
        TestEqual(saved, 0, "off is saved")
        DisplayLayout_ToggleEnabled()
        TestEqual(DisplayLayout_Enabled, 1, "tray toggle turns it back on")
        TestTrue(!DisplayLayout_Busy, "toggling clears the pause")
    } finally {
        ToolTip
        SetTimer, DisplayLayout_OnSnapshotTimer, Off
        SetTimer, DisplayLayout_OnSettleTimer, Off
        SetTimer, DisplayLayout_OnVerifyTimer, Off
        OnMessage(0x7E, "DisplayLayout_OnDisplayChange", 0)
        SUI_ConfigPath := originalConfig
        DisplayLayout_StatePath := originalState
        DisplayLayout_Enabled := 1
        DisplayLayout_Busy := false
        if FileExist(A_Temp . "\DisplayLayout-init-" . stamp . ".ini")
            FileDelete, % A_Temp . "\DisplayLayout-init-" . stamp . ".ini"
    }
}

; ----------------------------------------------------------------------------
TestEqual(actual, expected, label) {
    global TestChecks
    TestChecks += 1
    if (Abs(actual - expected) > 0.00001)
        throw Exception(label . ": expected " . expected . ", got " . actual)
}

TestEqualText(actual, expected, label) {
    global TestChecks
    TestChecks += 1
    if !(actual == expected)
        throw Exception(label . ": expected [" . expected . "], got [" . actual . "]")
}

TestTrue(value, label) {
    global TestChecks
    TestChecks += 1
    if (!value)
        throw Exception(label)
}

TestBox(actual, expected, label) {
    TestEqualText(DisplayLayout_BoxText(actual), DisplayLayout_BoxText(expected), label)
}

TestRect(actual, expected, label) {
    TestEqualText(DisplayLayout_RectText(actual), DisplayLayout_RectText(expected), label)
}

; ---- stubs for the plugin's dependencies ----
MoveWindowPixel(hwnd, x, y, w, h) {
}

GetVisibleWindowPos(ByRef x, ByRef y, ByRef w, ByRef h, title := "A") {
}

Debug_CreateChannel(name, logPath, maxBytes, enabled) {
}

Debug_Log(channel, event, extra := "") {
    global TestLog
    TestLog.Push(event . " " . extra)
}

Debug_OpenLog(channel) {
}

Debug_Sanitize(text) {
    return text . ""
}
