global g_HoldN_Active := 0

global g_HoldN_AutoOffMs := 0
global g_HoldN_SourceLabel := ""

IME_GetTargetHwnd(ByRef activeHwnd := 0) {
    WinGet, activeHwnd, ID, A
    if !activeHwnd
        return 0

    focusHwnd := 0
    threadId := DllCall("GetWindowThreadProcessId", "Ptr", activeHwnd, "UInt*", 0, "UInt")
    if (threadId) {
        guiInfoSize := 8 + (A_PtrSize * 6) + 16
        VarSetCapacity(guiInfo, guiInfoSize, 0)
        NumPut(guiInfoSize, guiInfo, 0, "UInt")
        if DllCall("GetGUIThreadInfo", "UInt", threadId, "Ptr", &guiInfo)
            focusHwnd := NumGet(guiInfo, 8 + A_PtrSize, "Ptr")
    }

    if !focusHwnd {
        ControlGetFocus, focusedControl, ahk_id %activeHwnd%
        if (focusedControl != "")
            ControlGet, focusHwnd, Hwnd,, %focusedControl%, ahk_id %activeHwnd%
    }

    return focusHwnd ? focusHwnd : activeHwnd
}

IME_GetOpenStatusForHwnd(hwnd) {
    if !hwnd
        return ""

    hImc := DllCall("imm32\ImmGetContext", "Ptr", hwnd, "Ptr")
    if !hImc
        return ""

    isOpen := DllCall("imm32\ImmGetOpenStatus", "Ptr", hImc, "Int")
    DllCall("imm32\ImmReleaseContext", "Ptr", hwnd, "Ptr", hImc)
    return isOpen ? 1 : 0
}

IME_GetOpenStatusViaDefaultImeWindow(hwnd) {
    if !hwnd
        return ""
    imeHwnd := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr")
    if !imeHwnd
        return ""
    prevDetectHiddenWindows := A_DetectHiddenWindows
    DetectHiddenWindows, On
    SendMessage, 0x0283, 0x0005, 0,, ahk_id %imeHwnd%
    DetectHiddenWindows, %prevDetectHiddenWindows%
    if (ErrorLevel = "FAIL")
        return ""
    return ErrorLevel ? 1 : 0
}

IME_GetVerifiedOpenStatus(targetHwnd, activeHwnd := 0) {
    ; 1) ImmGetContext 方式 (Win32 アプリ)
    status := IME_GetOpenStatusForHwnd(targetHwnd)
    if (status != "")
        return status
    if (activeHwnd && activeHwnd != targetHwnd) {
        status := IME_GetOpenStatusForHwnd(activeHwnd)
        if (status != "")
            return status
    }
    ; 2) DefaultIMEWnd 方式 (UWP/ApplicationFrameHost 等)
    status := IME_GetOpenStatusViaDefaultImeWindow(targetHwnd)
    if (status != "")
        return status
    if (activeHwnd && activeHwnd != targetHwnd)
        return IME_GetOpenStatusViaDefaultImeWindow(activeHwnd)
    return ""
}

IME_TrySetOpenStatusForHwnd(hwnd, isOpen) {
    if !hwnd
        return false

    hImc := DllCall("imm32\ImmGetContext", "Ptr", hwnd, "Ptr")
    if !hImc
        return false

    DllCall("imm32\ImmSetOpenStatus", "Ptr", hImc, "Int", isOpen ? 1 : 0)
    DllCall("imm32\ImmReleaseContext", "Ptr", hwnd, "Ptr", hImc)
    Sleep, 10
    status := IME_GetOpenStatusForHwnd(hwnd)
    return (status != "" && status = (isOpen ? 1 : 0))
}

IME_TrySetOpenStatusViaDefaultImeWindow(hwnd, isOpen) {
    if !hwnd
        return false

    imeHwnd := DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr")
    if !imeHwnd
        return false

    prevDetectHiddenWindows := A_DetectHiddenWindows
    DetectHiddenWindows, On
    SendMessage, 0x0283, 0x0006, % isOpen ? 1 : 0,, ahk_id %imeHwnd%
    DetectHiddenWindows, %prevDetectHiddenWindows%
    Sleep, 10
    status := IME_GetOpenStatusForHwnd(hwnd)
    return (status != "" && status = (isOpen ? 1 : 0))
}

IME_SendKeyAndRestoreCapsState(keySpec) {
    capsWasOn := GetKeyState("CapsLock", "T")
    usesCapsLock := InStr(keySpec, "CapsLock") ? true : false

    SendInput, %keySpec%
    if (usesCapsLock && GetKeyState("CapsLock", "T") != capsWasOn)
        SetCapsLockState, % capsWasOn ? "On" : "Off"
}

IME_TrySendOpenCloseKey(isOpen, targetHwnd, activeHwnd := 0) {
    keySpecs := isOpen ? ["{vk16}", "{vk15}"] : ["{vk1A}", "{vk15}"]
    desiredStatus := isOpen ? 1 : 0
    sawUnverified := false

    for _, keySpec in keySpecs {
        IME_SendKeyAndRestoreCapsState(keySpec)
        Sleep, 25
        status := IME_GetVerifiedOpenStatus(targetHwnd, activeHwnd)
        if (status = "") {
            sawUnverified := true
            continue
        }
        if (status != "" && status = desiredStatus)
            return true
    }
    return sawUnverified ? -1 : false
}

CapsLock_SetState(isOn, showTip := true) {
    desiredState := isOn ? 1 : 0
    currentState := GetKeyState("CapsLock", "T") ? 1 : 0

    if (currentState != desiredState) {
        DllCall("user32\keybd_event", "UChar", 0x14, "UChar", 0x45, "UInt", 0, "UPtr", 0)
        Sleep, 30
        DllCall("user32\keybd_event", "UChar", 0x14, "UChar", 0x45, "UInt", 2, "UPtr", 0)
        Sleep, 30
    }

    finalState := GetKeyState("CapsLock", "T") ? 1 : 0
    success := (finalState = desiredState)

    if (showTip) {
        if (success)
            ToolTip, % finalState ? "[CapsLock] ON" : "[CapsLock] OFF"
        else
            ToolTip, % "[CapsLock] 変更失敗"
        SetTimer, CloseToolTip, -1000
    }
    return success
}

CapsLock_ToggleState(showTip := true) {
    currentState := GetKeyState("CapsLock", "T") ? 1 : 0
    return CapsLock_SetState(!currentState, showTip)
}

IME_SetOpenStatus(isOpen, showTip := true) {
    desiredStatus := isOpen ? 1 : 0
    activeHwnd := 0
    targetHwnd := IME_GetTargetHwnd(activeHwnd)
    if !targetHwnd
        return false

    currentStatus := IME_GetVerifiedOpenStatus(targetHwnd, activeHwnd)
    success := (currentStatus != "" && currentStatus = desiredStatus)

    if (!success && currentStatus = "")
        success := IME_TrySendOpenCloseKey(isOpen, targetHwnd, activeHwnd)
    if !success
        success := IME_TrySetOpenStatusForHwnd(targetHwnd, isOpen)
    if (!success && activeHwnd && activeHwnd != targetHwnd)
        success := IME_TrySetOpenStatusForHwnd(activeHwnd, isOpen)
    if !success
        success := IME_TrySetOpenStatusViaDefaultImeWindow(targetHwnd, isOpen)
    if (!success && activeHwnd && activeHwnd != targetHwnd)
        success := IME_TrySetOpenStatusViaDefaultImeWindow(activeHwnd, isOpen)
    if !success
        success := IME_TrySendOpenCloseKey(isOpen, targetHwnd, activeHwnd)

    if (showTip) {
        if (success = true)
            ToolTip, % isOpen ? "[IME] かな" : "[IME] 英"
        else if (success = -1)
            ToolTip, % isOpen ? "[IME] かな" : "[IME] 英"
        else
            ToolTip, % isOpen ? "[IME] かな切替失敗" : "[IME] 英切替失敗"
        SetTimer, CloseToolTip, -1000
    }
    return success ? true : false
}

IME_ToEnglish() {
    return IME_SetOpenStatus(false)
}

IME_ToJapanese() {
    return IME_SetOpenStatus(true)
}

InsertDateTime(fmt) {
    FormatTime, TimeString,, %fmt%
    IME_SendTextDirect(TimeString)
}

; 文字列を IME に変換させずに入力する (IME が全角入力でも半角のまま入る)。
; {Text} は文字を Unicode のまま送るが、アプリによっては IME オン時に全角や未確定文字になるため、
; IME がオンなら送る間だけオフにする (Ctrl+Shift+Alt+P の TypeText_Send と同じ考え方)。
;  - オフはウィンドウメッセージで送る。入力先が処理してから戻るので、文字より先に必ず効く
;  - オンは IME オンキー (vk16) を文字の後ろに並べて送る。メッセージで戻すと、入力先が
;    文字を処理する前に IME が戻って変換されることがある
;  - Microsoft IME はオンキーでひらがなに戻るので、オンになったのを確かめてから元の入力モード
;    (全角英数など) に戻す。オンになった時点で、先に並べた文字の処理も終わっている
IME_SendTextDirect(text) {
    activeHwnd := 0
    hwnd := IME_GetTargetHwnd(activeHwnd)
    if (IME_GetVerifiedOpenStatus(hwnd, activeHwnd) != 1) {
        SendInput, {Text}%text%
        return
    }
    convMode := IME_SendControl(hwnd, 0x0001)         ; IMC_GETCONVERSIONMODE
    IME_SendControl(hwnd, 0x0006, 0)                  ; IMC_SETOPENSTATUS: オフ
    if (IME_GetVerifiedOpenStatus(hwnd, activeHwnd) = 1)
        SendInput, {vk1A}                             ; メッセージでオフにならない入力先向け
    SendInput, {Text}%text%
    SendInput, {vk16}
    ; Microsoft IME は数十 ms でオンになる。Mozc はオンキーが効かないため、文字の処理が
    ; 終わる時間を見込んで待ってからメッセージでオンにする
    deadline := A_TickCount + 300
    while (IME_GetVerifiedOpenStatus(hwnd, activeHwnd) != 1) {
        if (A_TickCount >= deadline) {
            IME_SendControl(hwnd, 0x0006, 1)          ; オンキーが効かない IME 向け
            break
        }
        Sleep, 10
    }
    if (convMode != "")
        IME_SendControl(hwnd, 0x0002, convMode)       ; IMC_SETCONVERSIONMODE
}

; 入力先の既定 IME ウィンドウに WM_IME_CONTROL を送り、結果を返す (送れなければ "")
IME_SendControl(hwnd, command, value := 0) {
    imeHwnd := hwnd ? DllCall("imm32\ImmGetDefaultIMEWnd", "Ptr", hwnd, "Ptr") : 0
    if !imeHwnd
        return ""
    prevDetectHiddenWindows := A_DetectHiddenWindows
    DetectHiddenWindows, On
    SendMessage, 0x0283, %command%, %value%,, ahk_id %imeHwnd%
    result := ErrorLevel
    DetectHiddenWindows, %prevDetectHiddenWindows%
    return (result = "FAIL") ? "" : result
}

Manage_N_Hold(Command, autoOffMs := 0, sourceLabel := "") {
    ; グローバル変数を参照・変更することを宣言
    global g_HoldN_Active, g_HoldN_AutoOffMs, g_HoldN_SourceLabel
    static autoOffFn := Func("Manage_N_Hold_AutoOff")

    autoOffMs := autoOffMs + 0
    if (autoOffMs < 0)
        autoOffMs := 0

    ; --- 強制停止 (Off) の処理 ---
    if (Command = "Off") {
        SetTimer, %autoOffFn%, Off
        g_HoldN_AutoOffMs := 0
        g_HoldN_SourceLabel := sourceLabel
        if (g_HoldN_Active) {
            Send, {n up}
            g_HoldN_Active := 0
            ToolTip, [停止] N長押し解除
            SetTimer, CloseToolTip, -1000
        }
        return
    }

    ; --- トグル切り替え (Toggle) の処理 ---
    if (Command = "Toggle") {
        g_HoldN_Active := !g_HoldN_Active ; 反転

        if (g_HoldN_Active) {
            g_HoldN_AutoOffMs := autoOffMs
            g_HoldN_SourceLabel := sourceLabel
            Send, {n down}
            SetTimer, %autoOffFn%, Off
            if (g_HoldN_AutoOffMs > 0)
                SetTimer, %autoOffFn%, % -g_HoldN_AutoOffMs

            tooltipText := "[自動] N長押し中..."
            if (g_HoldN_AutoOffMs > 0)
                tooltipText .= " (" . Round(g_HoldN_AutoOffMs / 60000) . "分で自動停止)"
            ToolTip, %tooltipText%
            SetTimer, CloseToolTip, -1000
        } else {
            SetTimer, %autoOffFn%, Off
            g_HoldN_AutoOffMs := 0
            Send, {n up}
            ToolTip, [解除] Nキーを離しました
            SetTimer, CloseToolTip, -1000
        }
    }
}

Manage_N_Hold_AutoOff() {
    global g_HoldN_Active, g_HoldN_SourceLabel

    if (!g_HoldN_Active)
        return

    Manage_N_Hold("Off", 0, g_HoldN_SourceLabel)
    label := (g_HoldN_SourceLabel != "") ? g_HoldN_SourceLabel . " " : ""
    ToolTip, [自動停止] %label%N長押し解除
    SetTimer, CloseToolTip, -1500
}
