; Run: AutoHotkeyU64.exe /ErrorStdOut /CP65001 tests\SnipMode.test.ahk
; 切り取り画面は開かず、ドロップダウン (UI Automation の要素) を偽物に差し替えて動きを確かめる。
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Plugins\SnipMode.ahk

global EnableOthers := 1
global TestChecks := 0
global TestLog := []        ; 偽ドロップダウンへの操作と送ったキーの記録
global TestCombo := ""      ; TestFindCombo が返すもの
SnipMode_SendFn := "TestRecordSend"
SnipMode_FindComboFn := "TestFindCombo"
SnipMode_ItemWaitMs := 50

code := 0
try {
    TestSelectsByIndex()
    TestWaitsForItems()
    TestComboNotFound()
    TestTooFewItems()
    TestUiaError()
    TestInvalidIndex()
    TestPassThroughWhenDisabled()
    FileAppend, % "PASS: " . TestChecks . " snip mode checks`n", *
} catch e {
    code := 1
    FileAppend, % "FAIL: " . e.Message . "`n", *
} finally {
    ToolTip
}
ExitApp, %code%

TestSelectsByIndex() {
    Loop, 4 {
        TestReset(new FakeCombo(4))
        TestEqual(SnipMode_Select(A_Index), true, "select " . A_Index)
        TestEqual(Join(TestLog), "expand select:" . A_Index, "expands, then selects item " . A_Index)
    }
}

TestWaitsForItems() {
    ; 開いた直後は項目がまだ無く、3 回目の問い合わせで出てくる
    TestReset(new FakeCombo(4, 2))
    TestEqual(SnipMode_Select(3), true, "select after items appear")
    TestEqual(Join(TestLog), "expand select:3", "waited for items")
}

TestComboNotFound() {
    TestReset("")
    TestEqual(SnipMode_Select(1), false, "no combo")
    TestEqual(Join(TestLog), "", "nothing done without combo")
}

TestTooFewItems() {
    TestReset(new FakeCombo(2))
    TestEqual(SnipMode_Select(3), false, "too few items")
    TestEqual(Join(TestLog), "expand collapse", "closes the menu and selects nothing")
}

TestUiaError() {
    combo := new FakeCombo(4)
    combo.FailSelect := true
    TestReset(combo)
    TestEqual(SnipMode_Select(2), false, "UIA error is caught")
}

TestInvalidIndex() {
    for _, index in [0, 5, -1] {
        TestReset(new FakeCombo(4))
        TestEqual(SnipMode_Select(index), false, "invalid index " . index)
        TestEqual(Join(TestLog), "", "nothing done for index " . index)
    }
}

TestPassThroughWhenDisabled() {
    TestReset(new FakeCombo(4))
    EnableOthers := 0
    try {
        TestEqual(SnipMode_Select(2), false, "disabled returns false")
        TestEqual(Join(TestLog), "send:{Blind}2", "digit passes through when disabled")
    } finally {
        EnableOthers := 1
    }
}

class FakeCombo {
    __New(count, emptyPolls := 0) {
        this.ItemCount := count
        this.EmptyPolls := emptyPolls
        this.FailSelect := false
    }
    GetCurrentPatternAs(name) {
        if (name = "ExpandCollapse")
            return new FakeExpander()
        throw Exception("unexpected pattern " . name)
    }
    FindAllBy(expr) {
        if (expr != "ControlType=ListItem")
            throw Exception("unexpected query " . expr)
        if (this.EmptyPolls > 0) {
            this.EmptyPolls -= 1
            return []
        }
        items := []
        Loop, % this.ItemCount
            items.Push(new FakeItem(A_Index, this))
        return items
    }
}

class FakeExpander {
    Expand() {
        TestLog.Push("expand")
    }
    Collapse() {
        TestLog.Push("collapse")
    }
}

class FakeItem {
    __New(index, combo) {
        this.Index := index
        this.Combo := combo
    }
    GetCurrentPatternAs(name) {
        if (name != "SelectionItem")
            throw Exception("unexpected pattern " . name)
        return this
    }
    Select() {
        if (this.Combo.FailSelect)
            throw Exception("select failed")
        TestLog.Push("select:" . this.Index)
    }
}

TestReset(combo) {
    TestLog := []
    TestCombo := combo
}

TestFindCombo() {
    return TestCombo
}

TestRecordSend(keys) {
    TestLog.Push("send:" . keys)
}

Join(list) {
    out := ""
    for _, item in list
        out .= (out = "" ? "" : " ") . item
    return out
}

TestEqual(actual, expected, label) {
    TestChecks += 1
    if !(actual == expected)
        throw Exception(label . ": expected <" . expected . "> got <" . actual . ">")
}
