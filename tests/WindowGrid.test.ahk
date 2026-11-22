; Run: AutoHotkeyU64.exe /ErrorStdOut tests\WindowGrid.test.ahk
; Exercise production grid calculations with fake window/monitor I/O; no GUI changes.
#NoEnv
#NoTrayIcon
#Include %A_ScriptDir%\..\Plugins\WindowGrid.ahk

global TestChecks := 0
global TestMonitor := ""
global TestRect := ""
global TestMoved := ""
global TestIsland := false

try {
    TestResizeSpans()
    TestModeChange()
    FileAppend, % "PASS: " . TestChecks . " checks`n", *
    ExitApp, 0
} catch e {
    FileAppend, % "FAIL: " . e.Message . "`n", *
    ExitApp, 1
}

CloseToolTip:
return

TestResizeSpans() {
    ; Off-grid sizes must reach the next size in the requested direction.
    for _, raw in [1.1, 1.499, 1.5, 1.501, 1.9] {
        TestEqual(Grid_GetNextSpan(raw, 400, 1), 2, "off-grid grow " . raw)
        TestEqual(Grid_GetNextSpan(raw, 400, -1), 1, "off-grid shrink " . raw)
    }
    ; A previous placement rounded to pixels must still advance a whole cell.
    for _, pitch in [239.333, 346.667, 464, 700.333, 1080] {
        for _, span in [1, 2, 3] {
            for _, errorPx in [-2, -1, 0, 1, 2] {
                raw := span + errorPx / pitch
                TestEqual(Grid_GetNextSpan(raw, pitch, 1), span + 1, "aligned grow")
                TestEqual(Grid_GetNextSpan(raw, pitch, -1), span - 1, "aligned shrink")
            }
        }
    }
}

TestModeChange() {
    global GRID_ROWS, GRID_COLS, TestMonitor, TestRect, TestMoved, TestIsland
    monitors := [{Left: 0, Top: 0, Width: 1920, Height: 1040}
        , {Left: -2560, Top: -240, Width: 2560, Height: 1399}
        , {Left: 1920, Top: 0, Width: 3840, Height: 2119}
        , {Left: 0, Top: -1920, Width: 1080, Height: 1880}
        , {Left: -1366, Top: 40, Width: 1366, Height: 727}]
    for _, mon in monitors {
        mon.Right := mon.Left + mon.Width
        mon.Bottom := mon.Top + mon.Height
        TestMonitor := mon
        for _, island in [false, true] {
            TestIsland := island
            ; Test both axes; height reproduces the reported upper-right quarter.
            for _, axis in ["Height", "Width"] {
                for _, errorPx in [-2, -1, 0, 1, 2] {
                    GRID_ROWS := 2
                    GRID_COLS := 2
                    old := Grid_GetMonitorLayout(mon)
                    TestRect := {x: Round(old.AreaLeft + (axis = "Height" ? old.PitchW : 0))
                        , y: Round(old.AreaTop)
                        , w: Round(old.CellW) + (axis = "Width" ? errorPx : 0)
                        , h: Round(old.CellH) + (axis = "Height" ? errorPx : 0)}
                    if (axis = "Height")
                        GRID_ROWS := 3
                    else
                        GRID_COLS := 3
                    state := Grid_GetRawState(1)
                    layout := Grid_GetMonitorLayout(mon)
                    for _, delta in [-1, 1] {
                        target := Grid_GetResizeTarget(state, axis, delta)
                        expectedSpan := delta > 0 ? 2 : 1
                        TestEqual(target.gw, axis = "Width" ? expectedSpan : 1, "target width")
                        TestEqual(target.gh, axis = "Height" ? expectedSpan : 1, "target height")
                        Grid_SetWindow(1, state, state.gx, state.gy, target.gw, target.gh)
                        TestEqual(TestMoved.x, old.AreaLeft + (axis = "Height" ? old.PitchW : 0), "anchored left")
                        TestEqual(TestMoved.y, old.AreaTop, "anchored top")
                        expectedW := axis = "Width" ? expectedSpan * layout.PitchW - layout.InnerX : old.CellW
                        expectedH := axis = "Height" ? expectedSpan * layout.PitchH - layout.InnerY : old.CellH
                        TestEqual(TestMoved.w, expectedW, "visible width")
                        TestEqual(TestMoved.h, expectedH, "visible height")
                        ; The second resize must advance one cell, even after pixel rounding.
                        firstRect := TestRect
                        TestRect := {x: Round(TestMoved.x), y: Round(TestMoved.y)
                            , w: Round(TestMoved.w), h: Round(TestMoved.h)}
                        nextState := Grid_GetRawState(1)
                        next := Grid_GetResizeTarget(nextState, axis, delta)
                        TestEqual(axis = "Width" ? next.gw : next.gh, delta > 0 ? 3 : 1, "repeat and minimum")
                        TestRect := firstRect
                    }
                    ; Growing a right/bottom cell must remain within the work area.
                    edge := state.Clone()
                    edge.gx := GRID_COLS - 1
                    edge.gy := GRID_ROWS - 1
                    edge.gw := 1, edge.gh := 1, edge.rawW := 1, edge.rawH := 1
                    bounded := Grid_GetResizeTarget(edge, axis, 1)
                    TestEqual(bounded.gw, 1, "right boundary")
                    TestEqual(bounded.gh, 1, "bottom boundary")
                }
            }
        }
    }
}

TestEqual(actual, expected, label) {
    global TestChecks
    TestChecks += 1
    if (Abs(actual - expected) > 0.00001)
        throw Exception(label . ": expected " . expected . ", got " . actual)
}

GetVisibleWindowPos(ByRef x, ByRef y, ByRef w, ByRef h, title) {
    global TestRect
    x := TestRect.x, y := TestRect.y, w := TestRect.w, h := TestRect.h
}

GetMonitorWorkAreaInfoFromPoint(x, y) {
    global TestMonitor
    return TestMonitor
}

WindowIsland_Enabled() {
    global TestIsland
    return TestIsland
}

GetWindowIslandGaps(monitor) {
    shortEdge := Min(monitor.Width, monitor.Height)
    return {OuterX: Round(shortEdge * 0.006), OuterY: Round(shortEdge * 0.008)
        , InnerX: Round(shortEdge * 0.006), InnerY: Round(shortEdge * 0.008)}
}

GetAdjacentMonitorWorkAreaInfo(monitor, direction) {
    return ""
}

MoveWindowPixel(hwnd, x, y, w, h) {
    global TestMoved
    TestMoved := {x: x, y: y, w: w, h: h}
}
