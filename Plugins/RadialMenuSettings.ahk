; ==========================================================
; --- ラジアルメニューの設定ウィンドウ ---
; ラジアルメニューの ↘「設定」から開く。8 方向の項目 (↘ は固定) と見た目を変更し、
; 保存すると config\RadialMenu.ini に書いてすぐ反映する。
; 拡大率の違うモニターでも同じ大きさで出るよう、座標と文字の大きさを表示先モニターの DPI で決める
; (AHK v1 の Gui は主モニターの拡大率で大きさを決めてしまうため)。
; 依存: RadialMenu.ahk
; ==========================================================

global RadialMenuSettings_Hwnd     := 0
global RadialMenuSettings_Dpi      := 0
global RadialMenuSettings_Scale    := 1
global RadialMenuSettings_Ctl      := ""
global RadialMenuSettings_Baseline := ""

RadialMenuSettings_ClientSize() {
    return {W: 608, H: 458}
}

RadialMenuSettings_ColorModes() {
    return [{Id: "Auto", Label: "自動（Windows の設定）"}, {Id: "Light", Label: "ライト"}, {Id: "Dark", Label: "ダーク"}]
}

; ラジアルメニューの ↘ から呼ぶ (target はメニューの共通引数で、ここでは使わない)
RadialMenu_OpenSettings(target := 0) {
    global RadialMenuSettings_Hwnd, RadialMenuSettings_Dpi, RadialMenuSettings_Ctl

    ; 開いたままなら入力途中の内容を残して前に出すだけ
    if (RadialMenuSettings_Hwnd && DllCall("IsWindowVisible", "Ptr", RadialMenuSettings_Hwnd)) {
        WinActivate, % "ahk_id " . RadialMenuSettings_Hwnd
        return
    }
    CoordMode, Mouse, Screen
    MouseGetPos, mx, my
    monitor := RadialMenu_MonitorFromPoint(mx, my)
    if (!RadialMenuSettings_Hwnd || monitor.Dpi != RadialMenuSettings_Dpi)
        RadialMenuSettings_Create(monitor.Dpi)
    RadialMenuSettings_Fill(RadialMenu_CurrentConfig(), true)
    RadialMenuSettings_SetStatus("")
    RadialMenuSettings_PlaceOnMonitor(monitor)
    ; Gui Show は主モニターの DPI で外枠の大きさを計算し直すため ShowWindow で出す
    DllCall("ShowWindow", "Ptr", RadialMenuSettings_Hwnd, "Int", 1) ; SW_SHOWNORMAL
    WinActivate, % "ahk_id " . RadialMenuSettings_Hwnd
    try GuiControl, RadialMenuSettings:Focus, % RadialMenuSettings_Ctl.Action[1]
}

RadialMenuSettings_Create(dpi) {
    global RadialMenuSettings_Hwnd, RadialMenuSettings_Dpi, RadialMenuSettings_Scale, RadialMenuSettings_Ctl
    global RadialMenu_SettingsSlot

    if (RadialMenuSettings_Hwnd)
        Gui, RadialMenuSettings:Destroy
    RadialMenuSettings_Dpi := dpi
    RadialMenuSettings_Scale := dpi / 96
    Gui, RadialMenuSettings:New, +HwndguiHwnd +LabelRadialMenuSettings_Gui -DPIScale, ラジアルメニューの設定
    RadialMenuSettings_Hwnd := guiHwnd
    ; フォントの pt は A_ScreenDPI で px に換算されるので、その分を打ち消す
    Gui, RadialMenuSettings:Font, % "s" . Round(9 * dpi / A_ScreenDPI), Segoe UI
    Gui, RadialMenuSettings:Color, F3F3F3

    ctl := {Action: [], Name: [], Value: [], Browse: [], Row: {}}
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x16 y12 w40 h20 Center"), 方向
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x64 y12 w200 h20"), 動作
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x272 y12 w130 h20"), 名前（空欄で自動）
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x410 y12 w182 h20"), 内容（アプリ・ファイル / キー）

    actionList := ""
    for _, entry in RadialMenu_Catalog()
        actionList .= (actionList = "" ? "" : "|") . entry.Label

    Loop, 8 {
        y := 36 + (A_Index - 1) * 30
        Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x16 y" . (y + 3) . " w40 h20 Center")
            , % RadialMenu_DirectionLabel(A_Index, 8)
        if (A_Index = RadialMenu_SettingsSlot) {
            Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x64 y" . (y + 3) . " w528 h20 c606060")
                , 設定（この画面を開きます。変更できません）
            ctl.Action.Push(0), ctl.Name.Push(0), ctl.Value.Push(0), ctl.Browse.Push(0)
            continue
        }
        Gui, RadialMenuSettings:Add, DropDownList
            , % RadialMenuSettings_Pos("x64 y" . y . " w200 r16 AltSubmit HwndhAction gRadialMenuSettings_OnActionChange")
            , %actionList%
        Gui, RadialMenuSettings:Add, Edit, % RadialMenuSettings_Pos("x272 y" . y . " w130 h23 HwndhName")
        Gui, RadialMenuSettings:Add, Edit, % RadialMenuSettings_Pos("x410 y" . y . " w150 h23 HwndhValue")
        Gui, RadialMenuSettings:Add, Button
            , % RadialMenuSettings_Pos("x566 y" . y . " w26 h23 HwndhBrowse gRadialMenuSettings_OnBrowse"), …
        ctl.Action.Push(hAction), ctl.Name.Push(hName), ctl.Value.Push(hValue), ctl.Browse.Push(hBrowse)
        ctl.Row[hAction] := A_Index
        ctl.Row[hBrowse] := A_Index
    }

    colorList := ""
    for _, mode in RadialMenuSettings_ColorModes()
        colorList .= (colorList = "" ? "" : "|") . mode.Label
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x16 y291 w44 h20"), 配色
    Gui, RadialMenuSettings:Add, DropDownList, % RadialMenuSettings_Pos("x64 y288 w200 AltSubmit HwndhColor"), %colorList%
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x272 y291 w48 h20"), 大きさ
    Gui, RadialMenuSettings:Add, Edit, % RadialMenuSettings_Pos("x322 y288 w52 h23 Number HwndhRadius")
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x380 y291 w212 h20"), px（80～200）
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x16 y321 w44 h20"), 長押し
    Gui, RadialMenuSettings:Add, Edit, % RadialMenuSettings_Pos("x64 y318 w52 h23 Number HwndhPass")
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x122 y321 w470 h20")
        , ms（100～1000）。これより前に離すと通常の中クリックです

    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x16 y354 w576 h36 c606060")
        , 名前・内容は「アプリ・ファイルを開く」「キーを送る」で使います。キーは AutoHotkey の Send の書き方です（例: ^+t は Ctrl+Shift+T）。
    Gui, RadialMenuSettings:Add, Text, % RadialMenuSettings_Pos("x16 y394 w576 h20 HwndhStatus")
    Gui, RadialMenuSettings:Add, Button, % RadialMenuSettings_Pos("x16 y420 w110 h28 gRadialMenuSettings_ResetDefaults"), 既定に戻す
    Gui, RadialMenuSettings:Add, Button, % RadialMenuSettings_Pos("x376 y420 w104 h28 Default gRadialMenuSettings_Save"), 保存
    Gui, RadialMenuSettings:Add, Button, % RadialMenuSettings_Pos("x488 y420 w104 h28 gRadialMenuSettings_GuiClose"), 閉じる

    ctl.Color := hColor, ctl.Radius := hRadius, ctl.Pass := hPass, ctl.Status := hStatus
    RadialMenuSettings_Ctl := ctl
}

; "x12 y14 w32 ..." の座標と大きさだけを倍率で拡大する
RadialMenuSettings_ScaleOptions(options, scale) {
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

RadialMenuSettings_Pos(options) {
    global RadialMenuSettings_Scale
    return RadialMenuSettings_ScaleOptions(options, RadialMenuSettings_Scale)
}

; 作業領域の中央に置く。外枠は表示先モニターの DPI で求める (AHK 任せだと主モニターの DPI でずれる)
RadialMenuSettings_PlaceOnMonitor(monitor) {
    global RadialMenuSettings_Hwnd, RadialMenuSettings_Dpi, RadialMenuSettings_Scale

    size := RadialMenuSettings_ClientSize()
    clientW := Round(size.W * RadialMenuSettings_Scale)
    clientH := Round(size.H * RadialMenuSettings_Scale)
    Gui, RadialMenuSettings:Show, Hide w%clientW% h%clientH%
    VarSetCapacity(rect, 16, 0)
    NumPut(clientW, rect, 8, "Int")
    NumPut(clientH, rect, 12, "Int")
    style := DllCall("GetWindowLong", "Ptr", RadialMenuSettings_Hwnd, "Int", -16, "UInt")
    exStyle := DllCall("GetWindowLong", "Ptr", RadialMenuSettings_Hwnd, "Int", -20, "UInt")
    DllCall("AdjustWindowRectExForDpi", "Ptr", &rect, "UInt", style, "Int", false, "UInt", exStyle, "UInt", RadialMenuSettings_Dpi)
    outerW := NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
    outerH := NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")
    x := Round(monitor.WorkLeft + Max(0, (monitor.WorkRight - monitor.WorkLeft - outerW) / 2))
    y := Round(monitor.WorkTop + Max(0, (monitor.WorkBottom - monitor.WorkTop - outerH) / 2))
    DllCall("SetWindowPos", "Ptr", RadialMenuSettings_Hwnd, "Ptr", 0, "Int", x, "Int", y
        , "Int", outerW, "Int", outerH, "UInt", 0x14) ; SWP_NOZORDER | SWP_NOACTIVATE
}

; 設定を入力欄へ入れる。asSaved なら、閉じるときの「変更あり」判定の基準にする
RadialMenuSettings_Fill(config, asSaved) {
    global RadialMenuSettings_Ctl, RadialMenuSettings_Baseline
    ctl := RadialMenuSettings_Ctl
    config := RadialMenu_NormalizeConfig(config)
    for index, slot in config.Slots {
        if !ctl.Action[index]
            continue
        GuiControl, RadialMenuSettings:Choose, % ctl.Action[index], % RadialMenuSettings_CatalogIndex(slot.Id)
        GuiControl, RadialMenuSettings:, % ctl.Name[index], % slot.Name
        GuiControl, RadialMenuSettings:, % ctl.Value[index], % slot.Value
        RadialMenuSettings_UpdateRow(index)
    }
    for index, mode in RadialMenuSettings_ColorModes() {
        if (mode.Id = config.ColorMode)
            GuiControl, RadialMenuSettings:Choose, % ctl.Color, %index%
    }
    GuiControl, RadialMenuSettings:, % ctl.Radius, % config.OuterRadius
    GuiControl, RadialMenuSettings:, % ctl.Pass, % config.LongPressMs
    if (asSaved)
        RadialMenuSettings_Baseline := RadialMenuSettings_Serialize(RadialMenuSettings_Collect())
}

; 入力欄から設定を読み取る (検証・正規化はしない)
RadialMenuSettings_Collect() {
    global RadialMenuSettings_Ctl, RadialMenu_SettingsSlot
    ctl := RadialMenuSettings_Ctl
    catalog := RadialMenu_Catalog()
    config := {Slots: []}
    Loop, 8 {
        if (A_Index = RadialMenu_SettingsSlot) {
            config.Slots.Push({Id: "settings", Name: "", Value: ""})
            continue
        }
        GuiControlGet, choice, RadialMenuSettings:, % ctl.Action[A_Index]
        GuiControlGet, name, RadialMenuSettings:, % ctl.Name[A_Index]
        GuiControlGet, value, RadialMenuSettings:, % ctl.Value[A_Index]
        entry := catalog[choice]
        ; 名前と内容は自分で指定する動作のときだけ使う (切り替え前の入力は欄に残すが保存しない)
        config.Slots.Push({Id: entry.Id, Name: entry.Custom ? Trim(name) : ""
            , Value: entry.Custom ? Trim(value) : ""})
    }
    GuiControlGet, colorChoice, RadialMenuSettings:, % ctl.Color
    GuiControlGet, outerRadius, RadialMenuSettings:, % ctl.Radius
    GuiControlGet, longPressMs, RadialMenuSettings:, % ctl.Pass
    config.ColorMode := RadialMenuSettings_ColorModes()[colorChoice].Id
    config.OuterRadius := outerRadius
    config.LongPressMs := longPressMs
    return config
}

RadialMenuSettings_Serialize(config) {
    text := config.ColorMode . "|" . config.OuterRadius . "|" . config.LongPressMs
    for _, slot in config.Slots
        text .= "|" . slot.Id . "`t" . slot.Name . "`t" . slot.Value
    return text
}

RadialMenuSettings_IsDirty() {
    global RadialMenuSettings_Baseline
    return !(RadialMenuSettings_Serialize(RadialMenuSettings_Collect()) == RadialMenuSettings_Baseline)
}

RadialMenuSettings_CatalogIndex(id) {
    for index, entry in RadialMenu_Catalog() {
        if (entry.Id = id)
            return index
    }
    return RadialMenuSettings_CatalogIndex("none")
}

; 選んだ動作に合わせて名前・内容・参照ボタンの有効/無効と入力例を切り替える
RadialMenuSettings_UpdateRow(index) {
    global RadialMenuSettings_Ctl
    ctl := RadialMenuSettings_Ctl
    GuiControlGet, choice, RadialMenuSettings:, % ctl.Action[index]
    entry := RadialMenu_Catalog()[choice]
    custom := entry.Custom ? 1 : 0
    GuiControl, RadialMenuSettings:Enable%custom%, % ctl.Name[index]
    GuiControl, RadialMenuSettings:Enable%custom%, % ctl.Value[index]
    isPath := (entry.Custom = "path") ? 1 : 0
    GuiControl, RadialMenuSettings:Enable%isPath%, % ctl.Browse[index]
    valueHint := (entry.Custom = "path") ? "例: notepad.exe" : (entry.Custom = "keys") ? "例: ^+t" : ""
    RadialMenuSettings_SetCue(ctl.Name[index], custom ? "空欄で自動" : "")
    RadialMenuSettings_SetCue(ctl.Value[index], valueHint)
}

RadialMenuSettings_SetCue(hwnd, text) {
    DllCall("SendMessage", "Ptr", hwnd, "UInt", 0x1501, "Ptr", 1, "WStr", text) ; EM_SETCUEBANNER
}

RadialMenuSettings_SetStatus(text, isError := false) {
    global RadialMenuSettings_Ctl
    color := isError ? "C42B1C" : "1B1B1B"
    GuiControl, RadialMenuSettings:+c%color%, % RadialMenuSettings_Ctl.Status
    GuiControl, RadialMenuSettings:, % RadialMenuSettings_Ctl.Status, %text%
}

RadialMenuSettings_OnActionChange(ctrlHwnd := 0, guiEvent := "", eventInfo := "", errLevel := "") {
    global RadialMenuSettings_Ctl
    index := RadialMenuSettings_Ctl.Row[ctrlHwnd]
    if !index
        return
    RadialMenuSettings_UpdateRow(index)
    GuiControlGet, choice, RadialMenuSettings:, %ctrlHwnd%
    GuiControlGet, value, RadialMenuSettings:, % RadialMenuSettings_Ctl.Value[index]
    if (RadialMenu_Catalog()[choice].Custom && Trim(value) = "")
        try GuiControl, RadialMenuSettings:Focus, % RadialMenuSettings_Ctl.Value[index]
}

RadialMenuSettings_OnBrowse(ctrlHwnd := 0, guiEvent := "", eventInfo := "", errLevel := "") {
    global RadialMenuSettings_Ctl
    index := RadialMenuSettings_Ctl.Row[ctrlHwnd]
    if !index
        return
    Gui, RadialMenuSettings:+OwnDialogs
    FileSelectFile, path, 3,, 開くアプリ・ファイルを選択
    if (ErrorLevel || path = "")
        return
    ; 空白を含むパスは引数と区別できるよう引用符で囲む
    if InStr(path, " ")
        path := """" . path . """"
    GuiControl, RadialMenuSettings:, % RadialMenuSettings_Ctl.Value[index], %path%
}

RadialMenuSettings_Save() {
    global RadialMenuSettings_Ctl, RadialMenuSettings_Baseline, RadialMenu_ConfigPath
    config := RadialMenuSettings_Collect()
    problem := RadialMenu_ValidateConfig(config)
    if IsObject(problem) {
        RadialMenuSettings_SetStatus(problem.Message, true)
        ctl := RadialMenuSettings_Ctl
        target := (problem.Field = "Value") ? ctl.Value[problem.Slot]
            : (problem.Field = "OuterRadius") ? ctl.Radius : ctl.Pass
        try GuiControl, RadialMenuSettings:Focus, %target% ; 非表示のときは失敗するが続けてよい
        return false
    }
    if !RadialMenu_SaveConfig(RadialMenu_ConfigPath, config) {
        RadialMenuSettings_SetStatus("保存できませんでした: " . RadialMenu_ConfigPath, true)
        return false
    }
    RadialMenu_ApplyConfig(config)
    RadialMenuSettings_Baseline := RadialMenuSettings_Serialize(config)
    RadialMenuSettings_SetStatus("保存しました。次にメニューを開いたときから反映されます。")
    return true
}

RadialMenuSettings_ResetDefaults() {
    RadialMenuSettings_Fill(RadialMenu_DefaultConfig(), false)
    RadialMenuSettings_SetStatus("既定の内容にしました。保存すると反映されます。")
}

; 閉じるボタン・× ・Esc。未保存の変更があれば保存するか確かめる
RadialMenuSettings_GuiClose() {
    global RadialMenuSettings_Hwnd
    if RadialMenuSettings_IsDirty() {
        Gui, RadialMenuSettings:+OwnDialogs
        MsgBox, 0x23, ラジアルメニューの設定, 変更を保存しますか？
        IfMsgBox, Cancel
            return true
        IfMsgBox, Yes
        {
            if !RadialMenuSettings_Save()
                return true
        }
    }
    Gui, RadialMenuSettings:Hide
    return true
}

RadialMenuSettings_GuiEscape() {
    return RadialMenuSettings_GuiClose()
}
