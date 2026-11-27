; ==============================================================================
; モニターごとの拡大率 (DPI) に合わせた Gui の大きさと位置
; main.ahk はスレッドを Per-Monitor v2 にしている (App_Init)。この状態の AHK v1 の Gui は
; 表示先に関係なく主モニターの拡大率 (A_ScreenDPI) で大きさを決めるため、拡大率の違う
; モニターに出すと大きすぎ / 小さすぎになる。表示先モニターの拡大率で作り、そのモニターに置く。
;
;   monitor := MonitorDpi_FromWindow(hwnd)              ; または MonitorDpi_FromPoint(x, y)
;   s := monitor.Dpi / 96
;   Gui, X:New, -DPIScale +HwndguiHwnd                  ; AHK による拡大をやめる
;   Gui, X:Font, % MonitorDpi_FontOption(9, monitor.Dpi), Segoe UI
;   Gui, X:Add, Edit, % MonitorDpi_ScaleOptions("x10 y10 w200 h22 vX", s)
;   MonitorDpi_PlaceCentered("X", guiHwnd, 380, 400, monitor)   ; 大きさは 100% 換算
;   MonitorDpi_Show(guiHwnd)
; ==============================================================================

; 点を含むモニター (無ければ一番近いモニター)
MonitorDpi_FromPoint(x, y) {
    hmon := (A_PtrSize = 8)
        ? DllCall("MonitorFromPoint", "Int64", (x & 0xFFFFFFFF) | (y << 32), "UInt", 2, "Ptr")
        : DllCall("MonitorFromPoint", "Int", x, "Int", y, "UInt", 2, "Ptr")
    return MonitorDpi_Info(hmon)
}

; ウィンドウが一番多く重なっているモニター。ウィンドウが無ければマウスのあるモニター
MonitorDpi_FromWindow(hwnd) {
    hmon := hwnd ? DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr") : 0
    if (!hmon) {
        CoordMode, Mouse, Screen
        MouseGetPos, x, y
        return MonitorDpi_FromPoint(x, y)
    }
    return MonitorDpi_Info(hmon)
}

; {Left, Top, Right, Bottom, WorkLeft, WorkTop, WorkRight, WorkBottom, Dpi} (物理座標)
MonitorDpi_Info(hmon) {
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

; "x12 y14 w32 ..." の座標と大きさだけを倍率で拡大する (ほかのオプションはそのまま)
MonitorDpi_ScaleOptions(options, scale) {
    result := ""
    Loop, Parse, options, %A_Space%
    {
        if RegExMatch(A_LoopField, "^([xywh])(\d+)$", m)
            result .= m1 . Round(m2 * scale) . " "
        else
            result .= A_LoopField . " "
    }
    return RTrim(result)
}

; フォントの pt は AHK が A_ScreenDPI で px に換算するので、その分を打ち消す
MonitorDpi_FontOption(points, dpi) {
    return "s" . Round(points * dpi / A_ScreenDPI)
}

; 作業領域の中央に、表示せずに置く。width / height は 100% 換算のクライアント領域の大きさ。
; 外枠は表示先モニターの DPI で求める (AHK 任せだと主モニターの DPI でタイトルバー分ずれる)
MonitorDpi_PlaceCentered(guiName, hwnd, width, height, monitor) {
    scale := monitor.Dpi / 96
    clientW := Round(width * scale)
    clientH := Round(height * scale)
    Gui, %guiName%:Show, Hide w%clientW% h%clientH%
    VarSetCapacity(rect, 16, 0)
    NumPut(clientW, rect, 8, "Int")
    NumPut(clientH, rect, 12, "Int")
    style := DllCall("GetWindowLong", "Ptr", hwnd, "Int", -16, "UInt")
    exStyle := DllCall("GetWindowLong", "Ptr", hwnd, "Int", -20, "UInt")
    DllCall("AdjustWindowRectExForDpi", "Ptr", &rect, "UInt", style, "Int", false, "UInt", exStyle, "UInt", monitor.Dpi)
    outerW := NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
    outerH := NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")
    x := Round(monitor.WorkLeft + Max(0, (monitor.WorkRight - monitor.WorkLeft - outerW) / 2))
    y := Round(monitor.WorkTop + Max(0, (monitor.WorkBottom - monitor.WorkTop - outerH) / 2))
    DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", x, "Int", y
        , "Int", outerW, "Int", outerH, "UInt", 0x14) ; SWP_NOZORDER | SWP_NOACTIVATE
}

; Gui Show は主モニターの DPI で外枠の大きさを計算し直すため、ShowWindow で出す
MonitorDpi_Show(hwnd) {
    DllCall("ShowWindow", "Ptr", hwnd, "Int", 1) ; SW_SHOWNORMAL
    WinActivate, ahk_id %hwnd%
}
