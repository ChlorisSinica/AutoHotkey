; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\HotkeyKeys.test.ahk
; main.ahk のホットキーで、同じ物理キーをスキャンコード (sc034) と文字 / 仮想キー (. や vkBE) の
; 両方で書いていないかを調べる。混ざっていると、AutoHotkey はそのキーをスキャンコードで照合し、
; 文字で書いた方 (例: ^!.) が反応しないことがある (変換+. と Ctrl+Alt+. で実際に起きた)。
#NoEnv
#NoTrayIcon

global TestChecks := 0
code := 0
try {
    TestNoMixedKeyForms(A_ScriptDir . "\..\main.ahk")
    FileAppend, % "PASS: " . TestChecks . " hotkey key-form checks`n", *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . "`n", *
}
ExitApp, %code%

TestNoMixedKeyForms(path) {
    FileRead, source, %path%
    bySc := {}     ; スキャンコードで書いたキー
    byName := {}   ; 文字・キー名・仮想キーで書いたキー (scancode -> 例)
    Loop, Parse, source, `n, `r
    {
        line := A_LoopField
        if !RegExMatch(line, "^\s*([^;\s][^:]*?)::", m)
            continue
        hotkey := m1
        ; ホットストリング (:*:abc::) は対象外
        if (SubStr(hotkey, 1, 1) = ":")
            continue
        for _, part in StrSplit(hotkey, " & ") {
            key := RegExReplace(Trim(part), "i)\s+Up$")
            key := RegExReplace(key, "^[~*$<>^!+#]+")
            if (key = "")
                continue
            sc := GetKeySC(key)
            if (!sc)
                continue
            if RegExMatch(key, "i)^sc[0-9a-f]+$")
                bySc[sc] := key
            else if (!byName.HasKey(sc))
                byName[sc] := hotkey
        }
    }
    mixed := ""
    for sc, scKey in bySc {
        if byName.HasKey(sc)
            mixed .= scKey . " と [" . byName[sc] . "]; "
    }
    TestEqual(mixed, "", "same key written both as scan code and as name")
}

TestEqual(actual, expected, label) {
    global TestChecks
    TestChecks += 1
    if !(actual == expected)
        throw Exception(label . ": expected <" . expected . "> got <" . actual . ">")
}
