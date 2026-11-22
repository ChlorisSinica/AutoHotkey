; ==============================================================================
; ChatterDiag — XButton チャタリング診断ツール (観測専用・一切ブロックしない)
;
; 実行方法:
;   main.ahk を起動した後に、このスクリプトを直接ダブルクリックで起動する。
;   後からインストールしたフックが先に生イベントを受け取るため、
;   ChatterGuard がブロックする前の物理イベントをそのまま記録できる。
;
; 出力:
;   リポジトリ直下 .claude\chatter_diag.log に 1 イベント 1 行で追記
;     tick=<ms> XB<1|2> <DOWN|UP> dt=<同ボタン前イベントからのms> inj=<0|1>
;   画面右下の OSD に累計と直近デルタを表示 (250ms 更新)
;
; 終了: Ctrl+Alt+Q またはトレイアイコンから Exit
; ==============================================================================

#SingleInstance Force
#NoEnv
#Persistent
SetBatchLines, -1

global Diag_LogPath      := A_ScriptDir . "\..\.claude\chatter_diag.log"
global Diag_Buf          := ""
global Diag_HookHandle   := 0
global Diag_CallbackPtr  := 0
; フック内で更新する統計 (単純グローバルのみ)
global Diag_XB1_Count    := 0
global Diag_XB2_Count    := 0
global Diag_XB1_LastTick := 0
global Diag_XB2_LastTick := 0
global Diag_XB1_LastDelta := -1
global Diag_XB2_LastDelta := -1
global Diag_XB1_Suspect  := 0   ; 同ボタン間隔 < 100ms のイベント数 (チャタ疑い)
global Diag_XB2_Suspect  := 0
global Diag_MinDelta1    := 999999
global Diag_MinDelta2    := 999999

Diag_Init()
return

^!q::ExitApp

Diag_Init() {
    global Diag_HookHandle, Diag_CallbackPtr, Diag_LogPath

    header := "===== ChatterDiag start " . A_YYYY . "-" . A_MM . "-" . A_DD . " "
        . A_Hour . ":" . A_Min . ":" . A_Sec . " ====="
    FileAppend, % header . "`r`n", % Diag_LogPath

    Diag_CallbackPtr := RegisterCallback("Diag_MouseProc")
    Diag_HookHandle := DllCall("SetWindowsHookEx"
        , "Int",  14
        , "Ptr",  Diag_CallbackPtr
        , "Ptr",  DllCall("GetModuleHandle", "Ptr", 0, "Ptr")
        , "UInt", 0
        , "Ptr")

    OnExit("Diag_Cleanup")
    SetTimer, Diag_Flush, 250
    SetTimer, Diag_Osd, 250
}

Diag_Cleanup(ExitReason := "", ExitCode := 0) {
    global Diag_HookHandle
    if (Diag_HookHandle) {
        DllCall("UnhookWindowsHookEx", "Ptr", Diag_HookHandle)
        Diag_HookHandle := 0
    }
    Diag_FlushNow()
}

; フックコールバック: 観測して必ず素通しする (単純グローバル代入 + DllCall のみ)
Diag_MouseProc(nCode, wParam, lParam) {
    Critical

    global Diag_Buf
    global Diag_XB1_Count, Diag_XB2_Count
    global Diag_XB1_LastTick, Diag_XB2_LastTick
    global Diag_XB1_LastDelta, Diag_XB2_LastDelta
    global Diag_XB1_Suspect, Diag_XB2_Suspect
    global Diag_MinDelta1, Diag_MinDelta2

    if (nCode < 0 || (wParam != 0x20B && wParam != 0x20C))
        return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "UInt", wParam, "Ptr", lParam)

    mouseData := NumGet(lParam + 0, 8, "UInt")
    xButton := (mouseData >> 16) & 0xFFFF
    if (xButton != 1 && xButton != 2)
        return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "UInt", wParam, "Ptr", lParam)

    flags := NumGet(lParam + 0, 12, "UInt")
    eventTime := NumGet(lParam + 0, 16, "UInt")
    injected := (flags & 0x01) ? 1 : 0
    dir := (wParam = 0x20B) ? "DOWN" : "UP"

    if (xButton = 1) {
        delta := Diag_XB1_LastTick ? (eventTime - Diag_XB1_LastTick) : -1
        Diag_XB1_LastTick := eventTime
        Diag_XB1_LastDelta := delta
        Diag_XB1_Count += 1
        if (!injected && delta >= 0 && delta < 100) {
            Diag_XB1_Suspect += 1
            if (delta < Diag_MinDelta1)
                Diag_MinDelta1 := delta
        }
    } else {
        delta := Diag_XB2_LastTick ? (eventTime - Diag_XB2_LastTick) : -1
        Diag_XB2_LastTick := eventTime
        Diag_XB2_LastDelta := delta
        Diag_XB2_Count += 1
        if (!injected && delta >= 0 && delta < 100) {
            Diag_XB2_Suspect += 1
            if (delta < Diag_MinDelta2)
                Diag_MinDelta2 := delta
        }
    }

    Diag_Buf := Diag_Buf . "tick=" . eventTime . " XB" . xButton . " " . dir
        . " dt=" . delta . " inj=" . injected . "`r`n"

    return DllCall("CallNextHookEx", "Ptr", 0, "Int", nCode, "UInt", wParam, "Ptr", lParam)
}

Diag_Flush() {
    Diag_FlushNow()
}

Diag_FlushNow() {
    global Diag_Buf, Diag_LogPath
    if (Diag_Buf = "")
        return
    chunk := Diag_Buf
    Diag_Buf := ""
    FileAppend, % chunk, % Diag_LogPath
}

Diag_Osd() {
    global Diag_XB1_Count, Diag_XB2_Count
    global Diag_XB1_LastDelta, Diag_XB2_LastDelta
    global Diag_XB1_Suspect, Diag_XB2_Suspect
    global Diag_MinDelta1, Diag_MinDelta2

    min1 := (Diag_MinDelta1 = 999999) ? "-" : Diag_MinDelta1
    min2 := (Diag_MinDelta2 = 999999) ? "-" : Diag_MinDelta2
    text := "ChatterDiag (Ctrl+Alt+Q で終了)`n"
        . "XB1: " . Diag_XB1_Count . " 件  直近dt=" . Diag_XB1_LastDelta
        . "ms  チャタ疑い(<100ms)=" . Diag_XB1_Suspect . "  最短=" . min1 . "ms`n"
        . "XB2: " . Diag_XB2_Count . " 件  直近dt=" . Diag_XB2_LastDelta
        . "ms  チャタ疑い(<100ms)=" . Diag_XB2_Suspect . "  最短=" . min2 . "ms"
    CoordMode, ToolTip, Screen
    ToolTip, % text, % A_ScreenWidth - 480, % A_ScreenHeight - 140, 20
}
