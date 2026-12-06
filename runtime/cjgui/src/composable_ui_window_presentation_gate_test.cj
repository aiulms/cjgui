package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func firstFrameGateCoalescesOnlyUntilMatchingPresentedTerminal(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 1_000_000_000)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(41u64, 0u32, 1_000), true)
    @Assert(gate.shouldCoalesce(41u64, 0u32, 2_000), true)
    // The matching drawable reports a real presented time.
    @Assert(gate.shouldCoalesce(41u64, 1u32, 3_000), false)
    @Assert(gate.shouldCoalesce(41u64, 1u32, 3_001), false)
}

@Test
func firstFrameGateResumesWhenPresentedTimeIsUnavailable(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 1_000_000_000)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(7u64, 0u32, 10), true)
    // The drawable was replaced before display (zero presented time). This is
    // still a terminal fact: the follow-up frame must not stay deferred.
    @Assert(gate.shouldCoalesce(7u64, 2u32, 20), false)
}

@Test
func firstFrameGateMissingDrawableFailureInvalidatesItsRequest(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 1_000_000_000)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(3u64, 0u32, 100), true)
    // Present failed (for example METAL_DRAWABLE_UNAVAILABLE) after the lease
    // was consumed: that request can never become a displayed frame.
    gate.invalidate(3u64)
    @Assert(gate.shouldCoalesce(3u64, 0u32, 200), false)
    @Assert(gate.shouldCoalesce(3u64, 0u32, 201), false)
    // The next accepted frame starts a fresh observation window.
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(4u64, 0u32, 300), true)
}

@Test
func firstFrameGateBoundedFallbackReleasesPendingPaint(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 50)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(9u64, 0u32, 1_000), true)
    @Assert(gate.shouldCoalesce(9u64, 0u32, 1_049), true)
    // No terminal callback arrived; the owner resumes rather than stalling.
    @Assert(gate.shouldCoalesce(9u64, 0u32, 1_050), false)
    @Assert(gate.shouldCoalesce(9u64, 0u32, 1_051), false)
}

@Test
func firstFrameGateObservesNativeOnlyAfterAnAcceptedFrame(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 1_000_000_000)
    @Assert(gate.needsNativeObservation, false)
    @Assert(gate.shouldCoalesce(1u64, 0u32, 1), false)
    gate.noteSubmittedFrame()
    @Assert(gate.needsNativeObservation, true)
    @Assert(gate.shouldCoalesce(1u64, 0u32, 2), true)
    @Assert(gate.shouldCoalesce(1u64, 1u32, 3), false)
    // The terminal is known; later paints do not repeat the native query.
    @Assert(gate.needsNativeObservation, false)
    @Assert(gate.shouldCoalesce(2u64, 0u32, 4), false)
}

@Test
func firstFrameGateWithoutConsumedDrawableNeverCoalesces(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 1_000_000_000)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(0u64, 0u32, 10), false)
    @Assert(gate.shouldCoalesce(0u64, 0u32, 11), false)
}

@Test
func firstFrameGateDisabledOutsideNativePresentationTracking(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: false, timeoutNs: 1_000_000_000)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(5u64, 0u32, 1), false)
}

@Test
func firstFramePaintCoalescingLeavesInputAndCandidateServiceUnblocked(): Unit {
    let gate = CjguiWindowFirstFramePresentationGate(enabled: true, timeoutNs: 1_000_000_000)
    gate.noteSubmittedFrame()
    @Assert(gate.shouldCoalesce(11u64, 0u32, 100), true)
    // A Ready retained candidate can still be serviced at the start of the
    // same turn; the gate holds no input, FIFO or projection state.
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(true, false, true, true), true)
    // And a non-Ready candidate remains admitted for the existing wake path.
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(true, false, true, false), false)
}

@Test
func readyCandidateServiceRequiresLiveOpenWindowAndExactReadyDrawable(): Unit {
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(true, false, true, true), true)
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(true, false, false, true), false)
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(true, false, true, false), false)
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(true, true, true, true), false)
    @Assert(cjguiShouldServiceReadyCandidateBeforeInput(false, false, true, true), false)
}