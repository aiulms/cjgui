package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func refreshStateOldAcceptedReceiptKeepsNewRequest(): Unit {
    let state = CjguiWindowRefreshState()
    state.requestRefresh()
    let consumedA = state.epoch
    @Assert(state.requested, true)
    state.recordReason("refresh_present_pending")
    state.retainViewportRefresh()
    @Assert(state.reason, "refresh_present_pending")
    let consumedB = state.epoch
    @Assert(consumedB > consumedA, true)
    state.settleAccepted(consumedA)
    @Assert(state.requested, true)
    @Assert(state.reason, "refresh_after_pending_settlement")
    state.settleAccepted(consumedB)
    @Assert(state.requested, false)
    @Assert(state.reason, "none")
}

@Test
func refreshStateOldReceiptDoesNotRevivePausedRequest(): Unit {
    let state = CjguiWindowRefreshState()
    state.requestRefresh()
    let consumedA = state.epoch
    state.requestRefresh()
    let current = state.epoch
    @Assert(current > consumedA, true)
    state.pause("refresh_refused")
    @Assert(state.requested, false)
    @Assert(state.epoch, current)
    state.settleAccepted(consumedA)
    @Assert(state.requested, false)
    @Assert(state.epoch, current)
    @Assert(state.reason, "refresh_after_pending_settlement")
}

@Test
func refreshStateSynchronousPaintSettlesOnlyTheInteractionRefusal(): Unit {
    let state = CjguiWindowRefreshState()
    state.retainFor("refresh_present_pending")
    @Assert(state.epoch, 0)
    state.settleSynchronousInteractionPaint()
    @Assert(state.reason, "refresh_present_pending")
    @Assert(state.requested, true)

    state.recordReason("interaction_paint_no_drawable")
    state.settleSynchronousInteractionPaint()
    @Assert(state.reason, "refresh_after_pending_settlement")
    @Assert(state.requested, true)
    state.pause("interaction_paint_no_drawable")
    state.settleSynchronousInteractionPaint()
    @Assert(state.reason, "none")
    @Assert(state.requested, false)
    @Assert(state.epoch, 0)
}
