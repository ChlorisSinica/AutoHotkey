; Common clipboard operations; hotkeys live in main.ahk.
; ClipboardWrite also accepts ClipboardAll binary snapshots.

CopyPlainText() {
    static busy := false
    if (busy)
        return false
    busy := true
    cleared := false
    succeeded := false
    try {
        ; Avoid key repeat while the triggering C key is held down.
        target := WinExist("A")
        KeyWait, c
        if (!target || !WinActive("ahk_id " . target))
            return false
        saved := ClipboardAll
        empty := ""
        if !ClipboardWrite(empty)
            return false
        cleared := true
        SendInput, % Clipboard_CopyKeys()
        ClipWait, 1
        if (ErrorLevel)
            return false
        succeeded := Clipboard_KeepText()
        return succeeded
    } catch {
        return false
    } finally {
        ; No selection, non-text clipboard, or failed conversion: restore all formats.
        if (cleared && !succeeded)
            ClipboardWrite(saved)
        busy := false
    }
}

; Terminal copy uses Ctrl+Shift+C; never send Ctrl+C as an interrupt there.
Clipboard_CopyKeys() {
    return (WinActive("ahk_exe WindowsTerminal.exe") || WinActive("ahk_class ConsoleWindowClass")
        || WinActive("ahk_exe mintty.exe")) ? "^+c" : "^c"
}

Clipboard_KeepText() {
    ; Do not convert file lists or images merely because AHK can stringify them.
    if !(DllCall("IsClipboardFormatAvailable", "UInt", 13)
        || DllCall("IsClipboardFormatAvailable", "UInt", 1))
        return false
    text := Clipboard
    ; A string assignment replaces HTML/RTF/etc. with text formats only.
    return ClipboardWrite(text)
}

; ==========================================================
; --- クリップボード安全書き込み ---
; --- SetClipboardData 競合時にリトライ。ClipboardAll バイナリ対応。
; ==========================================================
ClipboardWrite(ByRef data, retries := 5) {
    Loop, %retries% {
        try {
            Clipboard := data
            return true
        } catch {
            if (A_Index < retries)
                Sleep, 30
        }
    }
    return false
}
