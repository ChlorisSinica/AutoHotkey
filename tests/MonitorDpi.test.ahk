; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\MonitorDpi.test.ahk
; ウィンドウは表示しない (置く位置と大きさだけ確かめる)。
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Lib\MonitorDpi.ahk

; main.ahk (App_Init) と同じく Per-Monitor v2 で動かす
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
DetectHiddenWindows, On

global TestChecks := 0
code := 0
try {
    TestScaleOptions()
    TestFontOption()
    TestFromPoint()
    TestFromWindowAndPlace()
    FileAppend, % "PASS: " . TestChecks . " monitor dpi checks`n", *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . (e.What != "" ? " (" . e.What . " line " . e.Line . ")" : "") . "`n", *
} finally {
    Gui, TestPlace:Destroy
}
ExitApp, %code%

TestScaleOptions() {
    TestSame(MonitorDpi_ScaleOptions("x16 y12 w40 h20 Center HwndhX c606060 r16 vName gLabel", 1.5)
        , "x24 y18 w60 h30 Center HwndhX c606060 r16 vName gLabel", "only coordinates scaled")
    TestSame(MonitorDpi_ScaleOptions("x16 y12", 1), "x16 y12", "scale 1 keeps values")
    TestSame(MonitorDpi_ScaleOptions("x0 y0 w0 h0 Hidden", 1.5), "x0 y0 w0 h0 Hidden", "zero stays zero")
    TestSame(MonitorDpi_ScaleOptions("w45", 1.25), "w56", "rounded")
}

TestFontOption() {
    TestSame(MonitorDpi_FontOption(9, A_ScreenDPI), "s9", "same DPI as system keeps size")
    TestSame(MonitorDpi_FontOption(9, A_ScreenDPI * 2 / 3), "s6", "smaller monitor shrinks font")
}

TestFromPoint() {
    SysGet, count, MonitorCount
    Loop, %count% {
        SysGet, area, Monitor, %A_Index%
        SysGet, work, MonitorWorkArea, %A_Index%
        m := MonitorDpi_FromPoint(areaRight - 1, areaBottom - 1)
        TestEqual(m.Left . "," . m.Top . "," . m.Right . "," . m.Bottom
            , areaLeft . "," . areaTop . "," . areaRight . "," . areaBottom, "monitor " . A_Index . " bounds")
        TestEqual(m.WorkLeft . "," . m.WorkTop . "," . m.WorkRight . "," . m.WorkBottom
            , workLeft . "," . workTop . "," . workRight . "," . workBottom, "monitor " . A_Index . " work area")
        TestEqual(m.Dpi >= 96, true, "monitor " . A_Index . " dpi")
    }
}

; ウィンドウのあるモニターを選び、そのモニターの拡大率の大きさで作業領域の中央に置く
TestFromWindowAndPlace() {
    Gui, TestPlace:New, +HwndplaceHwnd -DPIScale, MonitorDpi test
    Gui, TestPlace:Add, Text, x10 y10 w100 h20, test
    SysGet, count, MonitorCount
    Loop, %count% {
        SysGet, area, Monitor, %A_Index%
        cx := (areaLeft + areaRight) // 2, cy := (areaTop + areaBottom) // 2
        ; 対象ウィンドウ代わりに、このモニターの中央へ小さく置く
        DllCall("SetWindowPos", "Ptr", placeHwnd, "Ptr", 0, "Int", cx - 50, "Int", cy - 50, "Int", 100, "Int", 100, "UInt", 0x14)
        m := MonitorDpi_FromWindow(placeHwnd)
        TestEqual(m.Left . "," . m.Top, areaLeft . "," . areaTop, "window on monitor " . A_Index)

        MonitorDpi_PlaceCentered("TestPlace", placeHwnd, 380, 400, m)
        TestPlacedOn(placeHwnd, m, 380, 400, "monitor " . A_Index)
        TestEqual(DllCall("IsWindowVisible", "Ptr", placeHwnd), 0, "placing does not show the window")
    }
    ; ウィンドウが無いときはマウスのあるモニター
    CoordMode, Mouse, Screen
    MouseGetPos, mx, my
    TestEqual(MonitorDpi_FromWindow(0).Left, MonitorDpi_FromPoint(mx, my).Left, "no window uses mouse monitor")
}

TestPlacedOn(hwnd, monitor, width, height, label) {
    VarSetCapacity(rc, 16, 0), VarSetCapacity(cr, 16, 0)
    DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", &rc)
    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", &cr)
    scale := monitor.Dpi / 96
    TestEqual(NumGet(cr, 8, "Int") . "x" . NumGet(cr, 12, "Int")
        , Round(width * scale) . "x" . Round(height * scale), label . " client size")
    TestEqual(DllCall("GetDpiForWindow", "Ptr", hwnd, "UInt"), monitor.Dpi, label . " window dpi")
    centerX := (NumGet(rc, 0, "Int") + NumGet(rc, 8, "Int")) / 2
    centerY := (NumGet(rc, 4, "Int") + NumGet(rc, 12, "Int")) / 2
    TestEqual(Abs(centerX - (monitor.WorkLeft + monitor.WorkRight) / 2) <= 1
        && Abs(centerY - (monitor.WorkTop + monitor.WorkBottom) / 2) <= 1, true, label . " centered in work area")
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
