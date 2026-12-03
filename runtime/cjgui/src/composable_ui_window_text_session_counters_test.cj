package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func textSessionCountersRetainTheReleasedBinding(): Unit {
    let counters = CjguiWindowTextSessionCounters()
    let edit = CjguiTextSessionEdit(1, 7, true, 4, 3, 2, "accepted")
    counters.recordDecision(edit)
    counters.recordZeroWriteDecision()
    counters.recordRefusedDecision()
    counters.noteRestore()
    counters.noteRestoreFailure()
    @Assert(counters.lastDecisionValue().getOrThrow().ticket, 7)
    counters.captureTerminal(11, 12u32, 13, 14u64, 2, 1)
    counters.reset()

    @Assert(counters.rangeDecisionCount(), 0)
    @Assert(counters.acceptedCount(), 0)
    @Assert(counters.refusedCount(), 0)
    @Assert(counters.zeroWriteSelectionCount(), 0)
    @Assert(counters.restoreCount(), 0)
    @Assert(counters.restoreFailureCount(), 0)
    @Assert(counters.lastDecisionValue().isNone(), true)

    counters.recordRefusedDecision()
    let prior = counters.terminalCounters().getOrThrow()
    @Assert(prior.bindingNodeId, 11)
    @Assert(prior.bindingResourceId, 12u32)
    @Assert(prior.bindingNodeKind, 13)
    @Assert(prior.bindingEpoch, 14u64)
    @Assert(prior.rangeDecisions, 3)
    @Assert(prior.acceptedEdits, 1)
    @Assert(prior.zeroWriteSelections, 1)
    @Assert(prior.refusedEdits, 1)
    @Assert(prior.restores, 1)
    @Assert(prior.restoreFailures, 1)
    @Assert(prior.compositionDecisions, 2)
    @Assert(prior.compositionRefusals, 1)
    @Assert(counters.rangeDecisionCount(), 1)
}
