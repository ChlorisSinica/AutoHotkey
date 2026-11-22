#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Plugins\Clipboard.ahk

saved := ClipboardAll
code := 0
try {
    expected := "日本語とEnglish`t<literal HTML>`r`n次の行"
    if !ClipboardWrite(expected)
        throw Exception("Unable to prepare text fixture")
    html := DllCall("RegisterClipboardFormat", "Str", "HTML Format", "UInt")
    rtf := DllCall("RegisterClipboardFormat", "Str", "Rich Text Format", "UInt")
    Test_AddFormat(html, "<b>fixture</b>")
    Test_AddFormat(rtf, "{\rtf1 fixture}")
    rich := ClipboardAll
    if !Clipboard_KeepText()
        throw Exception("Text conversion failed")
    if (Clipboard != expected)
        throw Exception("Unicode text, newlines or literal angle brackets changed")
    if (DllCall("IsClipboardFormatAvailable", "UInt", html) || DllCall("IsClipboardFormatAvailable", "UInt", rtf))
        throw Exception("HTML or RTF survived conversion")
    if !ClipboardWrite(rich)
        throw Exception("ClipboardAll restore failed")
    if !(DllCall("IsClipboardFormatAvailable", "UInt", html) && DllCall("IsClipboardFormatAvailable", "UInt", rtf))
        throw Exception("Restoration lost rich formats")
    Clipboard := ""
    Test_AddFormat(html, "<b>no text format</b>")
    if Clipboard_KeepText()
        throw Exception("Non-text clipboard was accepted")
    if !DllCall("IsClipboardFormatAvailable", "UInt", html)
        throw Exception("Non-text clipboard was modified")
    FileAppend, PASS: Unicode and newlines preserved; HTML/RTF removed; rich restore and non-text checks passed`n, *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . "`n", *
} finally {
    if !ClipboardWrite(saved) {
        code := 1
        FileAppend, FAIL: Unable to restore original clipboard`n, *
    }
}
ExitApp, %code%

Test_AddFormat(format, value) {
    size := StrPut(value, "UTF-8")
    handle := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", size, "Ptr")
    if !handle
        throw Exception("GlobalAlloc failed")
    pointer := DllCall("GlobalLock", "Ptr", handle, "Ptr")
    StrPut(value, pointer, size, "UTF-8")
    DllCall("GlobalUnlock", "Ptr", handle)
    if !DllCall("OpenClipboard", "Ptr", A_ScriptHwnd) {
        DllCall("GlobalFree", "Ptr", handle)
        throw Exception("OpenClipboard failed")
    }
    result := DllCall("SetClipboardData", "UInt", format, "Ptr", handle, "Ptr")
    DllCall("CloseClipboard")
    if !result {
        DllCall("GlobalFree", "Ptr", handle)
        throw Exception("SetClipboardData failed")
    }
}
