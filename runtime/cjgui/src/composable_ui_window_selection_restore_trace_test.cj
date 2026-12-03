package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private func selectionRestoreTraceTestPublish(): Unit {}

private func selectionRestoreTraceTestRequest(id: Int64): CjguiPendingSelectionRestore {
    return CjguiPendingSelectionRestore(id, 1u64, CjguiTextSelectionTicket(1, 1, 1, 1, 1),
        9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "text", 0, 0, 0, 0, false,
        selectionRestoreTraceTestPublish)
}

@Test
func selectionRestoreTraceGateDeduplicatesAndStopsAtFortyEight(): Unit {
    let trace = CjguiWindowSelectionRestoreTrace(false)
    let restore = CjguiWindowSelectionRestoreState()
    @Assert(trace.admitGate(restore, "waiting", false).isNone(), true)
    @Assert(trace.admitGate(restore, "waiting", true).isNone(), true)
    restore.start(selectionRestoreTraceTestRequest(1))
    @Assert(trace.admitGate(restore, "waiting", false).isNone(), true)
    @Assert(trace.admitGate(restore, "waiting", true).isSome(), true)
    @Assert(trace.admitGate(restore, "waiting", true).isNone(), true)
    restore.start(selectionRestoreTraceTestRequest(2))
    @Assert(trace.admitGate(restore, "waiting", true).isSome(), true)
    @Assert(trace.admitGate(restore, "waiting", true).isNone(), true)
    var admitted: Int64 = 2
    for (index in 0..46) {
        if (trace.admitGate(restore, "reason-${index}", true).isSome()) { admitted += 1 }
    }
    @Assert(admitted, 48)
    @Assert(trace.admitGate(restore, "after-limit", true).isNone(), true)
    restore.start(selectionRestoreTraceTestRequest(3))
    @Assert(trace.admitGate(restore, "new-request-after-limit", true).isNone(), true)
}
