; ==========================================================
; Snipping Tool の切り取り画面 (Win+Shift+S) で、数字キーで切り取りモードを選ぶ
;   1 = 四角形 / 2 = ウィンドウ / 3 = 全画面表示 / 4 = フリーフォーム
;   (画面上部の「切り取りモード」ドロップダウンの、上からの並び順)
;
; UI Automation (Lib\UIA_Interface.ahk) でドロップダウン (AutomationId=SnippingModeComboBox) を開き、
; index 番目の項目を選ぶ。選ぶとドロップダウンは自動で閉じる。
; - キー操作 (Alt → A, ↓, Enter) は使わない。ドロップダウンが閉じた後もフォーカスが残り、
;   ↓ だけでモードが変わって全画面表示を通ると即撮影される。開閉の見分けも付かず、
;   取りこぼした Enter が今のモードでの撮影になることもあった。
; - 項目名は表示言語で変わるため、並び順 (index) で選ぶ。
; - 全画面表示は、選んだ時点で全モニターを撮影する (Snipping Tool 側の動作)。
; ==========================================================
GroupAdd, SnipOverlayGroup, Snipping Tool オーバーレイ ahk_class XamlWindow ahk_exe SnippingTool.exe
GroupAdd, SnipOverlayGroup, Snipping Tool Overlay ahk_class XamlWindow ahk_exe SnippingTool.exe

global SnipMode_ModeCount   := 4
global SnipMode_ItemWaitMs  := 600
global SnipMode_SendFn      := "SnipMode_SendKeys"   ; テストで差し替える
global SnipMode_FindComboFn := "SnipMode_FindCombo"  ; テストで差し替える

SnipMode_Select(index) {
    global EnableOthers
    if (!EnableOthers) {
        SnipMode_Send("{Blind}" . index)  ; 機能 OFF のときは数字をそのまま通す
        return false
    }
    if (index < 1 || index > SnipMode_ModeCount)
        return false

    combo := Func(SnipMode_FindComboFn).Call()
    if !IsObject(combo) {
        SnipMode_Tip("Snip mode menu not found")
        return false
    }
    try {
        expander := combo.GetCurrentPatternAs("ExpandCollapse")
        expander.Expand()
        items := SnipMode_WaitItems(combo, SnipMode_ItemWaitMs)
        if (items.Length() < index) {
            try expander.Collapse()
            SnipMode_Tip("Snip mode item not found")
            return false
        }
        items[index].GetCurrentPatternAs("SelectionItem").Select()
    } catch {
        SnipMode_Tip("Snip mode change failed")
        return false
    }
    return true
}

; 開いたドロップダウンの項目は少し遅れて現れるので、全モード分そろうまで待つ
SnipMode_WaitItems(combo, timeoutMs) {
    start := A_TickCount
    Loop {
        items := combo.FindAllBy("ControlType=ListItem")
        if (!IsObject(items))
            items := []
        if (items.Length() >= SnipMode_ModeCount || A_TickCount - start >= timeoutMs)
            return items
        Sleep, 15
    }
}

; 切り取り画面はモニターごとにウィンドウがあり、ツールバーはそのうち 1 つにだけある
SnipMode_FindCombo() {
    static uia := ""
    try {
        if !IsObject(uia)
            uia := Func("UIA_Interface").Call()  ; main.ahk が Lib\UIA_Interface.ahk を読み込む
        if !IsObject(uia)
            return ""
        WinGet, ids, List, ahk_group SnipOverlayGroup
        Loop, %ids% {
            root := uia.ElementFromHandle(ids%A_Index%, false)
            if (IsObject(root) && IsObject(combo := root.FindFirstBy("AutomationId=SnippingModeComboBox")))
                return combo
        }
    }
    return ""
}

SnipMode_Send(keys) {
    Func(SnipMode_SendFn).Call(keys)
}

SnipMode_SendKeys(keys) {
    SendInput, %keys%
}

SnipMode_Tip(text) {
    ToolTip, %text%
    SetTimer, SnipMode_HideTip, -1500
}

SnipMode_HideTip() {
    ToolTip
}
