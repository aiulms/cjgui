package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func startupProgressLatchesTheFirstUnpublishedProjectionFailure(): Unit {
    let startup = CjguiWindowStartupProgress()
    startup.recordProjectionFailure("layout", "after_readback", 5)
    @Assert(startup.failure, "none")
    startup.recordProjectionFailure("layout", "refused", 0)
    @Assert(startup.failure, "layout_refused")
    startup.recordProjectionFailure("candidate_exception_after_layout", "exception", 0)
    startup.recordUnexplainedStartupFailure()
    @Assert(startup.failure, "layout_refused")
    startup.clearFailure()
    @Assert(startup.failure, "none")
    startup.recordUnexplainedStartupFailure()
    @Assert(startup.failure, "refresh_unknown_failure")
}

@Test
func startupProgressKeepsTheAdmittedFramePendingUntilItsAcceptance(): Unit {
    let startup = CjguiWindowStartupProgress()
    startup.recordStartFailure("first_attempt_failed")
    startup.acceptPendingFirstFrame()
    @Assert(startup.pending, true)
    @Assert(startup.failure, "first_attempt_failed")
    startup.clearFailure()
    @Assert(startup.failure, "none")
    startup.recordProjectionFailure("viewport", "query_refused", 0)
    @Assert(startup.pending, true)
    @Assert(startup.failure, "viewport_query_refused")
    startup.settleAcceptedFirstFrame()
    @Assert(startup.pending, false)
    @Assert(startup.failure, "viewport_query_refused")
}
