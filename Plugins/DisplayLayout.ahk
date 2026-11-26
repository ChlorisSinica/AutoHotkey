; ==============================================================================
; DisplayLayout.ahk
; ドックの着脱などでモニター構成が変わったときに、ウィンドウの配置を整える。
;   - 外部モニターを含む構成: その構成で最後に記録した配置へ戻す
;   - 内蔵画面だけの構成:     はみ出したウィンドウを作業領域に収まるよう縮めて寄せる
; 配置は外部モニターを含む構成の間だけ数秒ごとに記録し、構成ごとに
; config\display_layout_state.tsv へ保存する（AHK を再読み込みしても使える）。
; 構成の変化は WM_DISPLAYCHANGE で受け取り、表示が落ち着くのを待ってから整える。
; 依存: WindowManager.ahk (MoveWindowPixel, GetVisibleWindowPos)
;       DebugUtil.ahk (Debug_CreateChannel, Debug_Log, Debug_OpenLog)
;       IndicatorManager.ahk (SUI_ConfigPath)
; ==============================================================================

global DisplayLayout_Enabled             := 1
global DisplayLayout_SettleMs            := 3000   ; 最後の構成変化から整えるまでの待ち
global DisplayLayout_VerifyMs            := 4000   ; 1 回目から確認の 2 回目までの待ち
global DisplayLayout_SnapshotMs          := 5000   ; 配置を記録する間隔
global DisplayLayout_DebugEnabled        := 1
global DisplayLayout_MaxConfigs          := 8      ; 記録を残すモニター構成の数
global DisplayLayout_Tolerance           := 2      ; この px 以内のずれは動かさない
global DisplayLayout_EdgeTolerance       := 8      ; 作業領域からこの px 以内のはみ出しは許す
global DisplayLayout_LogPath             := A_ScriptDir . "\.claude\display_layout.log"
global DisplayLayout_StatePath           := A_ScriptDir . "\config\display_layout_state.tsv"
global DisplayLayout_Snapshots           := {}     ; signature -> {Updated, Windows: {"h<hwnd>": record}, Body}
global DisplayLayout_CurrentSig          := ""
global DisplayLayout_CurrentInternalOnly := false
global DisplayLayout_Busy                := false  ; 構成変化の後、整え終わるまで記録を止める
global DisplayLayout_LastSavedText       := ""
global DisplayLayout_MenuToggle          := "ドック着脱でウィンドウを整える"
global DisplayLayout_MenuApply           := "ウィンドウ配置を今すぐ整える"
global DisplayLayout_MenuLog             := "画面配置ログを開く"
global DisplayLayout_ExcludedClasses     := "|Shell_TrayWnd|Shell_SecondaryTrayWnd|Progman|WorkerW|NotifyIconOverflowWindow|TopLevelWindowForOverflowXamlIsland|XamlExplorerHostIslandWindow|Windows.UI.Core.CoreWindow|ForegroundStaging|MultitaskingViewFrame|Windows.Internal.Shell.TabProxyWindow|"

; ==========================================================
; --- 初期化・設定 ---
; ==========================================================
DisplayLayout_Init() {
    global DisplayLayout_LogPath, DisplayLayout_DebugEnabled, DisplayLayout_SnapshotMs
    global DisplayLayout_MenuToggle, DisplayLayout_MenuApply, DisplayLayout_MenuLog
    global DisplayLayout_Enabled, DisplayLayout_CurrentSig, DisplayLayout_CurrentInternalOnly

    DisplayLayout_LoadConfig()
    Debug_CreateChannel("DisplayLayout", DisplayLayout_LogPath, 262144, DisplayLayout_DebugEnabled)
    DisplayLayout_LoadState()
    DisplayLayout_RefreshConfiguration()

    OnMessage(0x7E, "DisplayLayout_OnDisplayChange")   ; WM_DISPLAYCHANGE
    ; v1 の SetTimer は Func("...") のような式を受け付けないので、関数名で指定する。
    SetTimer, DisplayLayout_OnSnapshotTimer, %DisplayLayout_SnapshotMs%

    Menu, Tray, Add
    Menu, Tray, Add, %DisplayLayout_MenuToggle%, DisplayLayout_ToggleEnabled
    Menu, Tray, Add, %DisplayLayout_MenuApply%, DisplayLayout_ApplyNow
    Menu, Tray, Add, %DisplayLayout_MenuLog%, DisplayLayout_OpenLog
    DisplayLayout_UpdateTrayCheck()

    DisplayLayout_Log("startup", "enabled=" . DisplayLayout_Enabled
        . " sig=" . DisplayLayout_CurrentSig
        . " internalOnly=" . DisplayLayout_CurrentInternalOnly)
}

DisplayLayout_LoadConfig() {
    global SUI_ConfigPath, DisplayLayout_Enabled, DisplayLayout_DebugEnabled
    global DisplayLayout_SettleMs, DisplayLayout_VerifyMs, DisplayLayout_SnapshotMs

    if (SUI_ConfigPath = "")
        return false
    IniRead, enabledRaw,  %SUI_ConfigPath%, DisplayLayout, Enabled,    %DisplayLayout_Enabled%
    IniRead, settleRaw,   %SUI_ConfigPath%, DisplayLayout, SettleMs,   %DisplayLayout_SettleMs%
    IniRead, verifyRaw,   %SUI_ConfigPath%, DisplayLayout, VerifyMs,   %DisplayLayout_VerifyMs%
    IniRead, snapshotRaw, %SUI_ConfigPath%, DisplayLayout, SnapshotMs, %DisplayLayout_SnapshotMs%
    IniRead, debugRaw,    %SUI_ConfigPath%, Debug, DisplayLayout,      %DisplayLayout_DebugEnabled%

    DisplayLayout_Enabled      := DisplayLayout_ToBool(enabledRaw, DisplayLayout_Enabled)
    DisplayLayout_SettleMs     := DisplayLayout_ToInt(settleRaw, DisplayLayout_SettleMs, 500, 30000)
    DisplayLayout_VerifyMs     := DisplayLayout_ToInt(verifyRaw, DisplayLayout_VerifyMs, 500, 30000)
    DisplayLayout_SnapshotMs   := DisplayLayout_ToInt(snapshotRaw, DisplayLayout_SnapshotMs, 1000, 60000)
    DisplayLayout_DebugEnabled := DisplayLayout_ToBool(debugRaw, DisplayLayout_DebugEnabled)
    return true
}

DisplayLayout_SaveEnabled() {
    global SUI_ConfigPath, DisplayLayout_Enabled

    if (SUI_ConfigPath = "")
        return false
    IniWrite, % DisplayLayout_Enabled ? 1 : 0, %SUI_ConfigPath%, DisplayLayout, Enabled
    return !ErrorLevel
}

DisplayLayout_ToBool(raw, fallback) {
    raw := Trim(raw)
    if (raw = "1" || raw = "true" || raw = "on")
        return 1
    if (raw = "0" || raw = "false" || raw = "off")
        return 0
    return fallback ? 1 : 0
}

DisplayLayout_ToInt(raw, fallback, minValue, maxValue) {
    raw := Trim(raw)
    if raw is not integer
        return fallback
    raw += 0
    if (raw < minValue)
        return minValue
    if (raw > maxValue)
        return maxValue
    return raw
}

; ==========================================================
; --- トレイメニュー ---
; ==========================================================
DisplayLayout_ToggleEnabled() {
    global DisplayLayout_Enabled, DisplayLayout_Busy

    DisplayLayout_Enabled := !DisplayLayout_Enabled
    DisplayLayout_Busy := false
    if (DisplayLayout_Enabled)
        DisplayLayout_RefreshConfiguration()
    saved := DisplayLayout_SaveEnabled()
    DisplayLayout_UpdateTrayCheck()
    DisplayLayout_Log("toggle", "enabled=" . DisplayLayout_Enabled . " saved=" . saved)
    ToolTip, % "ドック着脱時のウィンドウ整列: " . (DisplayLayout_Enabled ? "ON" : "OFF")
    SetTimer, CloseToolTip, -1500
}

DisplayLayout_UpdateTrayCheck() {
    global DisplayLayout_Enabled, DisplayLayout_MenuToggle

    if (DisplayLayout_Enabled)
        Menu, Tray, Check, %DisplayLayout_MenuToggle%
    else
        Menu, Tray, Uncheck, %DisplayLayout_MenuToggle%
}

DisplayLayout_ApplyNow() {
    DisplayLayout_Apply("manual")
}

DisplayLayout_OpenLog() {
    Debug_OpenLog("DisplayLayout")
}

DisplayLayout_Log(event, extra := "") {
    Debug_Log("DisplayLayout", event, extra)
}

; ==========================================================
; --- 構成変化の検知と整列 ---
; ==========================================================
DisplayLayout_OnDisplayChange(wParam := 0, lParam := 0, msg := 0, hwnd := 0) {
    global DisplayLayout_Enabled, DisplayLayout_Busy, DisplayLayout_SettleMs

    if (!DisplayLayout_Enabled)
        return
    DisplayLayout_Log("display_change", "bpp=" . wParam
        . " res=" . (lParam & 0xFFFF) . "x" . ((lParam >> 16) & 0xFFFF)
        . " busy=" . DisplayLayout_Busy)
    DisplayLayout_Busy := true
    ; 変化が続く間は待ち直し、最後の変化から SettleMs 後に 1 回だけ整える。
    SetTimer, DisplayLayout_OnVerifyTimer, Off
    SetTimer, DisplayLayout_OnSettleTimer, % -DisplayLayout_SettleMs
}

; try で囲まない: AHK v1 では try の中（呼び出し先を含む）で ErrorLevel を立てるコマンドが
; 例外になり、ログ書き込みの失敗ひとつで整列全体が止まるため。
DisplayLayout_OnSettleTimer() {
    global DisplayLayout_VerifyMs

    ; Windows 自身の配置の復元が遅れて動くことがあるので、少し後にもう一度確認する。
    ; 1 回目が実行時エラーで止まっても記録が再開されるよう、先に予約しておく。
    SetTimer, DisplayLayout_OnVerifyTimer, % -DisplayLayout_VerifyMs
    DisplayLayout_Apply("settle")
}

DisplayLayout_OnVerifyTimer() {
    global DisplayLayout_Busy

    ; Apply は Critical なので、終わるまで記録のタイマーは割り込まない。
    DisplayLayout_Busy := false
    DisplayLayout_Apply("verify")
}

DisplayLayout_OnSnapshotTimer() {
    global DisplayLayout_Enabled, DisplayLayout_Busy
    global DisplayLayout_CurrentSig, DisplayLayout_CurrentInternalOnly

    if (!DisplayLayout_Enabled || DisplayLayout_Busy)
        return
    sig := DisplayLayout_ReadConfiguration().Sig
    if (sig != DisplayLayout_CurrentSig) {
        ; WM_DISPLAYCHANGE を受け取る前に構成が変わっていた。今の配置は記録せずに整列へ回す。
        DisplayLayout_Log("signature_changed", "from=" . DisplayLayout_CurrentSig . " to=" . sig)
        DisplayLayout_OnDisplayChange()
        return
    }
    if (DisplayLayout_CurrentInternalOnly)
        return
    windows := DisplayLayout_ListWindows()
    ; 一覧を取る間に構成が変わった場合は、移動途中の配置かもしれないので捨てる。
    if (DisplayLayout_ReadConfiguration().Sig != sig)
        return
    DisplayLayout_StoreSnapshot(sig, windows)
}

DisplayLayout_Apply(reason) {
    global DisplayLayout_Snapshots, DisplayLayout_CurrentSig, DisplayLayout_CurrentInternalOnly
    global DisplayLayout_Tolerance, DisplayLayout_EdgeTolerance

    ; 途中で記録のタイマーや次の WM_DISPLAYCHANGE に割り込まれないようにする（終われば処理される）。
    Critical
    monitors := DisplayLayout_RefreshConfiguration()
    sig := DisplayLayout_CurrentSig
    activeBefore := WinExist("A")
    activated := false
    restoredKeys := {}
    restored := 0, fitted := 0, failed := 0

    hasSnapshot := !DisplayLayout_CurrentInternalOnly && DisplayLayout_Snapshots.HasKey(sig)
    if (hasSnapshot) {
        saved := DisplayLayout_Snapshots[sig].Windows
        for _, cur in DisplayLayout_ListWindows() {
            key := "h" . cur.Hwnd
            rec := saved[key]
            if (!IsObject(rec) || rec.Exe != cur.Exe || rec.Class != cur.Class)
                continue
            restoredKeys[key] := true
            plan := DisplayLayout_PlanRestore(rec, cur, DisplayLayout_Tolerance)
            if (plan.Action = "none")
                continue
            if (DisplayLayout_Execute(cur.Hwnd, plan)) {
                restored += 1
                if (plan.Action = "maximize")
                    activated := true
            } else {
                failed += 1
            }
            DisplayLayout_Log("restore", DisplayLayout_DescribeAction(cur, plan))
        }
    }

    ; 記録から戻したウィンドウ以外で、作業領域からはみ出しているものを収める。
    for _, cur in DisplayLayout_ListWindows() {
        if (restoredKeys.HasKey("h" . cur.Hwnd))
            continue
        plan := DisplayLayout_PlanFit(cur, monitors, DisplayLayout_Tolerance, DisplayLayout_EdgeTolerance)
        if (plan.Action = "none")
            continue
        if (DisplayLayout_Execute(cur.Hwnd, plan))
            fitted += 1
        else
            failed += 1
        DisplayLayout_Log("fit", DisplayLayout_DescribeAction(cur, plan))
    }

    ; 最大化の復元はウィンドウをアクティブにするので、元のウィンドウへ戻す。
    if (activated && activeBefore && WinExist("ahk_id " . activeBefore))
        WinActivate, ahk_id %activeBefore%

    DisplayLayout_Log("apply", "reason=" . reason . " sig=" . sig
        . " internalOnly=" . DisplayLayout_CurrentInternalOnly
        . " snapshot=" . (hasSnapshot ? 1 : 0)
        . " restored=" . restored . " fitted=" . fitted . " failed=" . failed)
    return {Restored: restored, Fitted: fitted, Failed: failed}
}

; ==========================================================
; --- 判断（ウィンドウを触らない純粋な関数。tests から呼ぶ） ---
; ==========================================================
; 記録した配置 saved へ戻すための操作を決める。cur は今の状態。
DisplayLayout_PlanRestore(saved, cur, tolerance := 2) {
    wantMax := (saved.State = "max") || (saved.State = "min" && saved.RestoreMax)

    if (cur.MinMax = -1) {
        ; 最小化中はそのままにし、元に戻したときの位置だけを記録の位置にする。
        p := cur.Placement
        flags := wantMax ? 2 : 0
        if (DisplayLayout_RectNear(p, saved.Normal, tolerance) && ((p.Flags & 2) ? 2 : 0) = flags)
            return {Action: "none"}
        return {Action: "min-placement", Flags: flags, Rect: saved.Normal}
    }
    if (wantMax) {
        if (cur.MinMax = 1 && DisplayLayout_RectNear(cur.Monitor, saved.Mon, tolerance))
            return {Action: "none"}
        return {Action: "maximize", Rect: saved.Normal, Unmaximize: (cur.MinMax = 1)}
    }
    if (saved.State = "normal" && IsObject(saved.Visible)) {
        if (cur.MinMax = 0 && DisplayLayout_BoxNear(cur.Visible, saved.Visible, tolerance))
            return {Action: "none"}
        return {Action: "move", Visible: saved.Visible, Unmaximize: (cur.MinMax = 1)}
    }
    ; 記録時は最小化だった（通常表示へ戻る）ウィンドウ: 記録した通常時の位置へ。
    if (cur.MinMax = 0 && DisplayLayout_RectNear(cur.Placement, saved.Normal, tolerance))
        return {Action: "none"}
    return {Action: "move-raw", Rect: saved.Normal, Unmaximize: (cur.MinMax = 1)}
}

; 作業領域からはみ出したウィンドウを、いちばん近いモニターの作業領域へ収める操作を決める。
DisplayLayout_PlanFit(cur, monitors, tolerance := 2, edgeTolerance := 8) {
    if (cur.MinMax = 1)
        return {Action: "none"}   ; 最大化中はモニターに合っている

    if (cur.MinMax = -1) {
        p := cur.Placement
        box := {X: p.Left, Y: p.Top, W: p.Right - p.Left, H: p.Bottom - p.Top}
        target := cur.NormalMonitor
    } else {
        box := cur.Visible
        target := cur.Monitor
    }
    if (!IsObject(box) || !IsObject(target) || box.W <= 0 || box.H <= 0)
        return {Action: "none"}
    ; 複数のモニターにまたがっていても、四隅がどれかの作業領域にあれば動かさない。
    if (DisplayLayout_BoxInsideWorkAreas(box, monitors, edgeTolerance))
        return {Action: "none"}

    fit := DisplayLayout_FitRect(box.X, box.Y, box.W, box.H, target)
    if (DisplayLayout_BoxNear(fit, box, tolerance))
        return {Action: "none"}
    if (cur.MinMax = -1) {
        return {Action: "min-placement", Flags: (p.Flags & 2) ? 2 : 0
            , Rect: {Left: fit.X, Top: fit.Y, Right: fit.X + fit.W, Bottom: fit.Y + fit.H}}
    }
    return {Action: "move", Visible: fit, Unmaximize: false}
}

; 大きすぎれば作業領域の大きさまで縮め、はみ出していれば内側へ寄せる。
DisplayLayout_FitRect(x, y, w, h, monitor) {
    workW := monitor.WorkRight - monitor.WorkLeft
    workH := monitor.WorkBottom - monitor.WorkTop
    if (w > workW)
        w := workW
    if (h > workH)
        h := workH
    if (x + w > monitor.WorkRight)
        x := monitor.WorkRight - w
    if (y + h > monitor.WorkBottom)
        y := monitor.WorkBottom - h
    if (x < monitor.WorkLeft)
        x := monitor.WorkLeft
    if (y < monitor.WorkTop)
        y := monitor.WorkTop
    return {X: x, Y: y, W: w, H: h}
}

DisplayLayout_BoxInsideWorkAreas(box, monitors, edgeTolerance := 8) {
    right := box.X + box.W
    bottom := box.Y + box.H
    points := [[box.X + edgeTolerance, box.Y + edgeTolerance]
        , [right - edgeTolerance, box.Y + edgeTolerance]
        , [box.X + edgeTolerance, bottom - edgeTolerance]
        , [right - edgeTolerance, bottom - edgeTolerance]]
    for _, pt in points {
        if (!DisplayLayout_PointInWorkAreas(pt[1], pt[2], monitors))
            return false
    }
    return true
}

DisplayLayout_PointInWorkAreas(x, y, monitors) {
    for _, m in monitors {
        if (x >= m.WorkLeft && x < m.WorkRight && y >= m.WorkTop && y < m.WorkBottom)
            return true
    }
    return false
}

DisplayLayout_RectNear(a, b, tolerance := 2) {
    if (!IsObject(a) || !IsObject(b))
        return false
    return Abs(a.Left - b.Left) <= tolerance && Abs(a.Top - b.Top) <= tolerance
        && Abs(a.Right - b.Right) <= tolerance && Abs(a.Bottom - b.Bottom) <= tolerance
}

DisplayLayout_BoxNear(a, b, tolerance := 2) {
    if (!IsObject(a) || !IsObject(b))
        return false
    return Abs(a.X - b.X) <= tolerance && Abs(a.Y - b.Y) <= tolerance
        && Abs(a.W - b.W) <= tolerance && Abs(a.H - b.H) <= tolerance
}

; モニター構成の識別子。各モニターの大きさと位置を並べる（並び順に依存しないよう整列）。
; 内蔵画面だけの構成には "|internal" を付ける。同じ解像度の外部モニター 1 枚だけの構成
; （例: 24 インチ 1920x1200 だけ）と区別するため。
DisplayLayout_BuildSignature(monitors, internalOnly := false) {
    joined := ""
    for _, m in monitors {
        key := (m.Right - m.Left) . "x" . (m.Bottom - m.Top) . "@" . m.Left . "," . m.Top
        joined .= (joined = "" ? "" : "`n") . key
    }
    Sort, joined
    sig := StrReplace(joined, "`n", "|")
    return internalOnly ? sig . "|internal" : sig
}

DisplayLayout_IsInternalTechnology(tech) {
    ; DISPLAYCONFIG_OUTPUT_TECHNOLOGY_: INTERNAL, DISPLAYPORT_EMBEDDED, UDI_EMBEDDED, LVDS
    return (tech = 0x80000000 || tech = 11 || tech = 13 || tech = 6)
}

; ==========================================================
; --- 記録の作成・保存・読み込み ---
; ==========================================================
DisplayLayout_MakeRecord(w) {
    state := (w.MinMax = 1) ? "max" : (w.MinMax = -1) ? "min" : "normal"
    p := w.Placement
    mon := ""
    if (IsObject(w.Monitor))
        mon := {Left: w.Monitor.Left, Top: w.Monitor.Top, Right: w.Monitor.Right, Bottom: w.Monitor.Bottom}
    return {Hwnd: w.Hwnd, Exe: w.Exe, Class: w.Class, State: state
        , RestoreMax: (w.MinMax = -1 && (p.Flags & 2)) ? 1 : 0
        , Normal: {Left: p.Left, Top: p.Top, Right: p.Right, Bottom: p.Bottom}
        , Visible: (w.MinMax = 0 && IsObject(w.Visible)) ? w.Visible : ""
        , Mon: mon}
}

DisplayLayout_StoreSnapshot(sig, windows) {
    global DisplayLayout_Snapshots, DisplayLayout_MaxConfigs

    records := {}
    for _, w in windows
        records["h" . w.Hwnd] := DisplayLayout_MakeRecord(w)
    body := DisplayLayout_SerializeRecords(records)
    if (DisplayLayout_Snapshots.HasKey(sig) && DisplayLayout_Snapshots[sig].Body == body)
        return false
    FormatTime, stamp,, yyyyMMddHHmmss
    DisplayLayout_Snapshots[sig] := {Updated: stamp, Windows: records, Body: body}
    DisplayLayout_PruneSnapshots(DisplayLayout_Snapshots, DisplayLayout_MaxConfigs)
    DisplayLayout_SaveState()
    return true
}

DisplayLayout_PruneSnapshots(snapshots, maxCount) {
    while (snapshots.Count() > maxCount) {
        oldestSig := ""
        oldest := ""
        for sig, snap in snapshots {
            if (oldestSig = "" || snap.Updated < oldest) {
                oldestSig := sig
                oldest := snap.Updated
            }
        }
        snapshots.Delete(oldestSig)
    }
}

DisplayLayout_SaveState() {
    global DisplayLayout_StatePath, DisplayLayout_Snapshots, DisplayLayout_LastSavedText

    text := DisplayLayout_SerializeState(DisplayLayout_Snapshots)
    if (text == DisplayLayout_LastSavedText)
        return true
    tmpPath := DisplayLayout_StatePath . ".tmp"
    try {
        SplitPath, DisplayLayout_StatePath,, stateDir
        if (stateDir != "" && !InStr(FileExist(stateDir), "D"))
            FileCreateDir, %stateDir%
        f := FileOpen(tmpPath, "w", "UTF-8")
        if (!IsObject(f))
            throw Exception("cannot open " . tmpPath)
        f.Write(text)
        f.Close()
        FileMove, %tmpPath%, %DisplayLayout_StatePath%, 1
        if (ErrorLevel)
            throw Exception("cannot replace " . DisplayLayout_StatePath)
    } catch e {
        DisplayLayout_Log("save_error", Debug_Sanitize(e.Message))
        return false
    }
    DisplayLayout_LastSavedText := text
    return true
}

DisplayLayout_LoadState() {
    global DisplayLayout_StatePath, DisplayLayout_Snapshots, DisplayLayout_LastSavedText

    if (!FileExist(DisplayLayout_StatePath))
        return false
    FileRead, text, %DisplayLayout_StatePath%
    if (ErrorLevel)
        return false
    DisplayLayout_Snapshots := DisplayLayout_ParseState(text)
    DisplayLayout_LastSavedText := DisplayLayout_SerializeState(DisplayLayout_Snapshots)
    return true
}

; 形式: "@<TAB>構成<TAB>更新時刻" の行に続けて、1 ウィンドウ 1 行
;   hwnd, exe, class, state(normal/max/min), restoreMax, 通常時の矩形 L,T,R,B,
;   見た目の矩形 X,Y,W,H（通常表示のみ）, モニター L,T,R,B（無い値は "-"）
DisplayLayout_SerializeState(snapshots) {
    text := "# DisplayLayout state v1`n"
    for sig, snap in snapshots
        text .= "@`t" . sig . "`t" . snap.Updated . "`n" . snap.Body
    return text
}

DisplayLayout_SerializeRecords(records) {
    text := ""
    for _, r in records
        text .= DisplayLayout_RecordToLine(r) . "`n"
    return text
}

DisplayLayout_RecordToLine(r) {
    return r.Hwnd . "`t" . r.Exe . "`t" . r.Class . "`t" . r.State . "`t" . r.RestoreMax
        . "`t" . DisplayLayout_RectText(r.Normal)
        . "`t" . DisplayLayout_BoxText(r.Visible)
        . "`t" . DisplayLayout_RectText(r.Mon)
}

DisplayLayout_ParseState(text) {
    snapshots := {}
    current := ""
    Loop, Parse, text, `n, `r
    {
        line := A_LoopField
        if (line = "" || SubStr(line, 1, 1) = "#")
            continue
        fields := StrSplit(line, "`t")
        if (fields[1] = "@") {
            current := ""
            if (fields.Length() >= 3 && fields[2] != "") {
                current := fields[2]
                snapshots[current] := {Updated: fields[3], Windows: {}}
            }
            continue
        }
        if (current = "")
            continue
        rec := DisplayLayout_LineToRecord(fields)
        if (IsObject(rec))
            snapshots[current].Windows["h" . rec.Hwnd] := rec
    }
    for sig, snap in snapshots
        snap.Body := DisplayLayout_SerializeRecords(snap.Windows)
    return snapshots
}

DisplayLayout_LineToRecord(fields) {
    if (fields.Length() < 8)
        return ""
    hwnd := fields[1]
    if hwnd is not integer
        return ""
    state := fields[4]
    if state not in normal,max,min
        return ""
    normal := DisplayLayout_ParseRect(fields[6])
    if (!IsObject(normal))
        return ""
    return {Hwnd: hwnd + 0, Exe: fields[2], Class: fields[3], State: state
        , RestoreMax: (fields[5] = "1") ? 1 : 0
        , Normal: normal
        , Visible: DisplayLayout_ParseBox(fields[7])
        , Mon: DisplayLayout_ParseRect(fields[8])}
}

DisplayLayout_ParseNumbers(text) {
    parts := StrSplit(text, ",")
    if (parts.Length() != 4)
        return ""
    for _, part in parts {
        if part is not integer
            return ""
    }
    return parts
}

DisplayLayout_ParseRect(text) {
    n := DisplayLayout_ParseNumbers(text)
    if (!IsObject(n))
        return ""
    return {Left: n[1] + 0, Top: n[2] + 0, Right: n[3] + 0, Bottom: n[4] + 0}
}

DisplayLayout_ParseBox(text) {
    n := DisplayLayout_ParseNumbers(text)
    if (!IsObject(n))
        return ""
    return {X: n[1] + 0, Y: n[2] + 0, W: n[3] + 0, H: n[4] + 0}
}

DisplayLayout_RectText(r) {
    if (!IsObject(r))
        return "-"
    return r.Left . "," . r.Top . "," . r.Right . "," . r.Bottom
}

DisplayLayout_BoxText(b) {
    if (!IsObject(b))
        return "-"
    return b.X . "," . b.Y . "," . b.W . "," . b.H
}

DisplayLayout_DescribeAction(cur, plan) {
    text := "exe=" . cur.Exe . " class=" . cur.Class . " hwnd=" . cur.Hwnd
        . " minmax=" . cur.MinMax . " action=" . plan.Action
    if (IsObject(cur.Visible))
        text .= " from=" . DisplayLayout_BoxText(cur.Visible)
    if (IsObject(plan.Visible))
        text .= " to=" . DisplayLayout_BoxText(plan.Visible)
    if (IsObject(plan.Rect))
        text .= " rect=" . DisplayLayout_RectText(plan.Rect)
    return text
}

; ==========================================================
; --- Windows との受け渡し ---
; ==========================================================
DisplayLayout_RefreshConfiguration() {
    global DisplayLayout_CurrentSig, DisplayLayout_CurrentInternalOnly

    config := DisplayLayout_ReadConfiguration()
    DisplayLayout_CurrentSig := config.Sig
    DisplayLayout_CurrentInternalOnly := config.InternalOnly
    return config.Monitors
}

DisplayLayout_ReadConfiguration() {
    monitors := DisplayLayout_GetMonitors()
    internalOnly := DisplayLayout_IsInternalOnly(monitors.Length())
    return {Monitors: monitors, InternalOnly: internalOnly
        , Sig: DisplayLayout_BuildSignature(monitors, internalOnly)}
}

DisplayLayout_GetMonitors() {
    monitors := []
    SysGet, monCount, MonitorCount
    Loop, %monCount% {
        SysGet, mon, Monitor, %A_Index%
        SysGet, work, MonitorWorkArea, %A_Index%
        monitors.Push({Left: monLeft, Top: monTop, Right: monRight, Bottom: monBottom
            , WorkLeft: workLeft, WorkTop: workTop, WorkRight: workRight, WorkBottom: workBottom})
    }
    return monitors
}

; 有効な表示先がすべて内蔵パネルなら true（ドックを外した状態）。
DisplayLayout_IsInternalOnly(monitorCount) {
    numPaths := 0
    numModes := 0
    ; QDC_ONLY_ACTIVE_PATHS = 2
    if (DllCall("GetDisplayConfigBufferSizes", "UInt", 2, "UInt*", numPaths, "UInt*", numModes) != 0 || numPaths < 1)
        return (monitorCount = 1)
    VarSetCapacity(paths, numPaths * 72, 0)   ; DISPLAYCONFIG_PATH_INFO
    VarSetCapacity(modes, numModes * 64, 0)   ; DISPLAYCONFIG_MODE_INFO
    if (DllCall("QueryDisplayConfig", "UInt", 2, "UInt*", numPaths, "Ptr", &paths, "UInt*", numModes, "Ptr", &modes, "Ptr", 0) != 0)
        return (monitorCount = 1)
    Loop, %numPaths% {
        ; targetInfo.outputTechnology: sourceInfo(20) + adapterId(8) + id(4) + modeInfoIdx(4)
        tech := NumGet(paths, (A_Index - 1) * 72 + 36, "UInt")
        if (!DisplayLayout_IsInternalTechnology(tech))
            return false
    }
    return true
}

DisplayLayout_ListWindows() {
    DetectHiddenWindows, Off
    ownPid := DllCall("GetCurrentProcessId", "UInt")
    offset := DisplayLayout_GetWorkspaceOffset()
    windows := []
    WinGet, ids, List
    Loop, %ids% {
        info := DisplayLayout_GetWindowInfo(ids%A_Index% + 0, ownPid, offset)
        if (IsObject(info))
            windows.Push(info)
    }
    return windows
}

; Alt+Tab に出る種類のウィンドウだけを対象にする。
DisplayLayout_GetWindowInfo(hwnd, ownPid, offset) {
    global DisplayLayout_ExcludedClasses

    WinGet, pid, PID, ahk_id %hwnd%
    if (!pid || pid = ownPid)
        return ""
    WinGetClass, cls, ahk_id %hwnd%
    if (cls = "" || InStr(DisplayLayout_ExcludedClasses, "|" . cls . "|"))
        return ""
    WinGetTitle, title, ahk_id %hwnd%
    if (title = "")
        return ""
    WinGet, style, Style, ahk_id %hwnd%
    WinGet, exStyle, ExStyle, ahk_id %hwnd%
    isAppWindow := (exStyle & 0x40000) ? true : false          ; WS_EX_APPWINDOW
    if (!isAppWindow && (exStyle & 0x8000080))                  ; WS_EX_TOOLWINDOW / WS_EX_NOACTIVATE
        return ""
    if (!isAppWindow && DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr"))   ; GW_OWNER: ダイアログは親に付いて動く
        return ""
    if (DisplayLayout_GetCloaked(hwnd) & 0x5)   ; DWM_CLOAKED_APP / INHERITED（SHELL = 別の仮想デスクトップは対象）
        return ""
    if (DllCall("IsHungAppWindow", "Ptr", hwnd))
        return ""
    ; ツールウィンドウの rcNormalPosition はスクリーン座標
    placement := DisplayLayout_GetPlacement(hwnd, (exStyle & 0x80) ? {X: 0, Y: 0} : offset)
    if (!IsObject(placement))
        return ""
    WinGet, minMax, MinMax, ahk_id %hwnd%
    WinGet, exe, ProcessName, ahk_id %hwnd%

    info := {Hwnd: hwnd, Exe: exe, Class: cls, MinMax: minMax, Placement: placement}
    if (minMax = -1) {
        info.NormalMonitor := DisplayLayout_MonitorFromRect(placement)
        info.Monitor := info.NormalMonitor
    } else {
        info.Monitor := DisplayLayout_MonitorFromWindow(hwnd)
    }
    if (minMax = 0) {
        GetVisibleWindowPos(vx, vy, vw, vh, "ahk_id " . hwnd)
        info.Visible := {X: vx, Y: vy, W: vw, H: vh}
        ; 枠の無い全画面（Moonlight、ゲーム、動画）はアプリ自身が大きさを合わせるので触らない。
        if (!(style & 0xC00000) && IsObject(info.Monitor)
            && DisplayLayout_RectNear({Left: vx, Top: vy, Right: vx + vw, Bottom: vy + vh}, info.Monitor, 2))
            return ""
    }
    return info
}

DisplayLayout_GetCloaked(hwnd) {
    VarSetCapacity(buf, 4, 0)
    if (DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14, "Ptr", &buf, "UInt", 4) != 0)
        return 0
    return NumGet(buf, 0, "UInt")
}

; WINDOWPLACEMENT の rcNormalPosition はワークスペース座標
; （メインモニターの作業領域の左上が原点）なので、スクリーン座標との差を返す。
DisplayLayout_GetWorkspaceOffset() {
    SysGet, primaryIndex, MonitorPrimary
    SysGet, work, MonitorWorkArea, %primaryIndex%
    SysGet, mon, Monitor, %primaryIndex%
    return {X: workLeft - monLeft, Y: workTop - monTop}
}

DisplayLayout_OffsetForWindow(hwnd) {
    WinGet, exStyle, ExStyle, ahk_id %hwnd%
    if (exStyle & 0x80)
        return {X: 0, Y: 0}
    return DisplayLayout_GetWorkspaceOffset()
}

; 通常時の矩形はスクリーン座標で返す。
DisplayLayout_GetPlacement(hwnd, offset) {
    VarSetCapacity(wp, 44, 0)
    NumPut(44, wp, 0, "UInt")
    if (!DllCall("GetWindowPlacement", "Ptr", hwnd, "Ptr", &wp))
        return ""
    return {Flags: NumGet(wp, 4, "UInt"), ShowCmd: NumGet(wp, 8, "UInt")
        , Left: NumGet(wp, 28, "Int") + offset.X, Top: NumGet(wp, 32, "Int") + offset.Y
        , Right: NumGet(wp, 36, "Int") + offset.X, Bottom: NumGet(wp, 40, "Int") + offset.Y}
}

DisplayLayout_SetPlacement(hwnd, showCmd, restoreToMax, rect) {
    VarSetCapacity(wp, 44, 0)
    NumPut(44, wp, 0, "UInt")
    if (!DllCall("GetWindowPlacement", "Ptr", hwnd, "Ptr", &wp))
        return false
    offset := DisplayLayout_OffsetForWindow(hwnd)
    NumPut(restoreToMax ? 2 : 0, wp, 4, "UInt")   ; WPF_RESTORETOMAXIMIZED
    NumPut(showCmd, wp, 8, "UInt")
    NumPut(rect.Left - offset.X, wp, 28, "Int")
    NumPut(rect.Top - offset.Y, wp, 32, "Int")
    NumPut(rect.Right - offset.X, wp, 36, "Int")
    NumPut(rect.Bottom - offset.Y, wp, 40, "Int")
    return DllCall("SetWindowPlacement", "Ptr", hwnd, "Ptr", &wp) ? true : false
}

DisplayLayout_MonitorFromWindow(hwnd) {
    hMon := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")   ; MONITOR_DEFAULTTONEAREST
    return DisplayLayout_GetMonitorInfo(hMon)
}

DisplayLayout_MonitorFromRect(rect) {
    VarSetCapacity(rc, 16, 0)
    NumPut(rect.Left, rc, 0, "Int")
    NumPut(rect.Top, rc, 4, "Int")
    NumPut(rect.Right, rc, 8, "Int")
    NumPut(rect.Bottom, rc, 12, "Int")
    hMon := DllCall("MonitorFromRect", "Ptr", &rc, "UInt", 2, "Ptr")
    return DisplayLayout_GetMonitorInfo(hMon)
}

DisplayLayout_GetMonitorInfo(hMon) {
    if (!hMon)
        return ""
    VarSetCapacity(mi, 40, 0)
    NumPut(40, mi, 0, "UInt")
    if (!DllCall("GetMonitorInfoW", "Ptr", hMon, "Ptr", &mi))
        return ""
    return {Left: NumGet(mi, 4, "Int"), Top: NumGet(mi, 8, "Int")
        , Right: NumGet(mi, 12, "Int"), Bottom: NumGet(mi, 16, "Int")
        , WorkLeft: NumGet(mi, 20, "Int"), WorkTop: NumGet(mi, 24, "Int")
        , WorkRight: NumGet(mi, 28, "Int"), WorkBottom: NumGet(mi, 32, "Int")}
}

DisplayLayout_IsPerMonitorAware(hwnd) {
    ctx := DllCall("GetWindowDpiAwarenessContext", "Ptr", hwnd, "Ptr")
    return ctx && DllCall("GetAwarenessFromDpiAwarenessContext", "Ptr", ctx, "Int") = 2
}

; 見た目の矩形 box（DWM の枠で測った位置と大きさ）へ動かす。
DisplayLayout_MoveVisible(hwnd, box) {
    if (DisplayLayout_IsPerMonitorAware(hwnd)) {
        MoveWindowPixel(hwnd, box.X, box.Y, box.W, box.H)
        return
    }
    ; システム DPI 対応・非対応のウィンドウ（古いアプリ）は、指定した矩形の各角を
    ; その角があるモニターの拡大率で換算されるため、見えない枠（約 7px）を含めた矩形が
    ; 拡大率の違う隣のモニターにかかると大きさが崩れる（150% と 100% の境目で 1934px が 3212px に）。
    ; 枠ごと 1 枚のモニターに収めて動かす。
    monitor := DisplayLayout_MonitorFromRect({Left: box.X, Top: box.Y, Right: box.X + box.W, Bottom: box.Y + box.H})
    Loop, 2 {
        ; 2 回目は、移動で拡大率が変わった後の枠の幅で合わせ直す。
        WinGetPos, lx, ly, lw, lh, ahk_id %hwnd%
        GetVisibleWindowPos(vx, vy, vw, vh, "ahk_id " . hwnd)
        rect := {Left: box.X - (vx - lx), Top: box.Y - (vy - ly)
            , Right: box.X + box.W + ((lx + lw) - (vx + vw)), Bottom: box.Y + box.H + ((ly + lh) - (vy + vh))}
        DisplayLayout_SetWindowRectOnMonitor(hwnd, rect, monitor)
    }
}

; 通常時の矩形（見えない枠を含む）へ動かす。古いアプリは 1 枚のモニターに収める。
DisplayLayout_MoveRaw(hwnd, rect) {
    monitor := ""
    if (!DisplayLayout_IsPerMonitorAware(hwnd))
        monitor := DisplayLayout_MonitorFromRect(rect)
    DisplayLayout_SetWindowRectOnMonitor(hwnd, rect, monitor)
}

DisplayLayout_SetWindowRectOnMonitor(hwnd, rect, monitor := "") {
    left := rect.Left, top := rect.Top, right := rect.Right, bottom := rect.Bottom
    if (IsObject(monitor)) {
        left := Max(left, monitor.Left), top := Max(top, monitor.Top)
        right := Min(right, monitor.Right), bottom := Min(bottom, monitor.Bottom)
    }
    return DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", left, "Int", top
        , "Int", right - left, "Int", bottom - top, "UInt", 0x14)   ; SWP_NOZORDER | SWP_NOACTIVATE
}

DisplayLayout_Execute(hwnd, plan) {
    switch plan.Action {
    case "move":
        if (plan.Unmaximize)
            DllCall("ShowWindow", "Ptr", hwnd, "Int", 4)   ; SW_SHOWNOACTIVATE: アクティブにせず通常表示へ
        DisplayLayout_MoveVisible(hwnd, plan.Visible)
        return true
    case "move-raw":
        if (plan.Unmaximize)
            DllCall("ShowWindow", "Ptr", hwnd, "Int", 4)
        DisplayLayout_MoveRaw(hwnd, plan.Rect)
        return true
    case "maximize":
        if (plan.Unmaximize)
            DllCall("ShowWindow", "Ptr", hwnd, "Int", 4)
        ; 通常時の矩形があるモニターで最大化される（SW_SHOWMAXIMIZED はアクティブにもなる）。
        return DisplayLayout_SetPlacement(hwnd, 3, false, plan.Rect)
    case "min-placement":
        ; SW_SHOWMINNOACTIVE: 最小化のまま、元に戻したときの位置だけを変える。
        return DisplayLayout_SetPlacement(hwnd, 7, plan.Flags & 2, plan.Rect)
    }
    return false
}
