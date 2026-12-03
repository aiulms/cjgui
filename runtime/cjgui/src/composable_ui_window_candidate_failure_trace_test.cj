package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func candidateFailureTraceFreezesNewestRowsUntilANewHandoff(): Unit {
    let trace = CjguiWindowCandidateFailureTrace(enabled: true)
    @Assert(trace.isActive(), true)
    @Assert(trace.operationDetails(), "operation=startup")
    @Assert(trace.arm(0u64), false)
    @Assert(trace.arm(21u64), true)
    trace.beginOperation("operation=owner_after handoff=21", 41u64)
    for (index in 0..100) {
        @Assert(trace.append("CANDIDATE_FAILURE_PROBE row=${index}", false), false)
    }
    @Assert(trace.append("CANDIDATE_FAILURE_PROBE row=100", true), true)
    @Assert(trace.isLatched(), true)
    trace.exportFirstFailure(42u64, "submit", "first_failure")
    @Assert(trace.append("CANDIDATE_FAILURE_PROBE forbidden=late", true), false)
    @Assert(trace.arm(21u64), false)
    @Assert(trace.isActive(), false)
    @Assert(trace.arm(22u64), true)
    @Assert(trace.isActive(), true)
    trace.beginOperation("operation=owner_after handoff=22", 43u64)
    @Assert(trace.append("CANDIDATE_FAILURE_PROBE new_handoff=22", true), true)
    trace.exportFirstFailure(44u64, "prepare", "next_handoff")
}

@Test
func candidateFailureTraceDisabledNeverArmsOrLatches(): Unit {
    let trace = CjguiWindowCandidateFailureTrace(enabled: false)
    @Assert(trace.isEnabled(), false)
    @Assert(trace.isActive(), false)
    @Assert(trace.arm(21u64), false)
    @Assert(trace.append("CANDIDATE_FAILURE_PROBE forbidden=disabled", true), false)
    @Assert(trace.isLatched(), false)
}
