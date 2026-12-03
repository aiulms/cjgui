package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func textMeasurerOwnerReplacesInstanceForEachSessionWithoutWindow(): Unit {
    let state = CjguiWindowTextMeasurerState()
    let before = state.current
    state.resetForSession(37u64)
    let opened = state.current
    @Assert(refEq(before, opened), false)
    @Assert(refEq(state.current, opened), true)
    state.resetForSession(CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    let retired = state.current
    @Assert(refEq(opened, retired), false)
    @Assert(refEq(state.current, retired), true)
}
