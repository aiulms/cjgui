package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func startupProgressLatchesTheFirstUnpublishedProjectionFailure(): Unit {
    let startup = CjguiWindowStartupProgress()
    startup.enterPhase("layout")
    startup.recordProjectionFailure("after_readback", 5)
    @Assert(startup.failure, "none")
    startup.recordProjectionFailure("refused", 0)
    @Assert(startup.failure, "layout_refused")
    startup.enterPhase("candidate_exception_after_layout")
    startup.recordProjectionFailure("exception", 0)
    startup.recordUnexplainedStartupFailure()
    @Assert(startup.failure, "layout_refused")
    startup.beginViewport()
    @Assert(startup.failure, "none")
    @Assert(startup.phase, "viewport")
    startup.recordUnexplainedStartupFailure()
    @Assert(startup.failure, "refresh_unknown_failure")
}

@Test
func startupProgressKeepsTheAdmittedFramePendingUntilItsAcceptance(): Unit {
    let startup = CjguiWindowStartupProgress()
    startup.recordStartFailure("first_attempt_failed")
    startup.acceptPendingFirstFrame()
    @Assert(startup.pending, true)
    @Assert(startup.phase, "starting_pending")
    @Assert(startup.failure, "none")
    startup.enterPhase("viewport")
    startup.recordProjectionFailure("query_refused", 0)
    @Assert(startup.pending, true)
    @Assert(startup.failure, "viewport_query_refused")
    startup.settleAcceptedFirstFrame()
    @Assert(startup.pending, false)
    @Assert(startup.failure, "viewport_query_refused")
}
