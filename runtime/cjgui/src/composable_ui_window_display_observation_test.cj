package cjgui

private func displayObservationTestProgress(completion: UInt64, failure: UInt64, duration: Int64,
    overlay: UInt64, effectScene: UInt64, effectFrame: UInt64, width: Float64):
    InternalRendererComposableDisplayProgressResult {
    var geometry = CjguiInternalRendererComposableDisplayProgress()
    geometry.currentPointWidth = width
    geometry.currentPointHeight = 200.0
    geometry.currentBackingScale = 2.0
    return InternalRendererComposableDisplayProgressResult(CJGUI_INTERNAL_RENDERER_OK, 1u64,
        completion, failure, duration, overlay, effectScene, effectFrame, 3u32, 1u32, 0u32, 1u32, geometry)
}

@Test
func windowDisplayObservationRetainsZeroAndAcceptsSmallerPositiveValues(): Unit {
    let state = CjguiWindowDisplayProgressState()
    state.applyDisplayProgress(displayObservationTestProgress(20u64, 18u64, 45, 16u64, 12u64, 14u64, 320.0))
    let first = state.observation()
    @Assert(first.metalCompletionFrameIndex, 20)
    @Assert(first.metalFailureFrameIndex, 18)
    @Assert(first.metalGpuDurationMicros, 45)
    @Assert(first.overlayDrawnSceneVersion, 16)
    @Assert(state.effectSubmittedSceneVersion, 12)
    @Assert(state.effectSubmittedFrameIndex, 14)

    state.applyDisplayProgress(displayObservationTestProgress(0u64, 0u64, -1, 0u64, 0u64, 0u64, 320.0))
    let zero = state.observation()
    @Assert(zero.metalCompletionFrameIndex, 20)
    @Assert(zero.metalFailureFrameIndex, 18)
    @Assert(zero.metalGpuDurationMicros, -1)
    @Assert(zero.overlayDrawnSceneVersion, 16)
    @Assert(state.effectSubmittedSceneVersion, -1)
    @Assert(state.effectSubmittedFrameIndex, -1)

    state.applyDisplayProgress(displayObservationTestProgress(3u64, 2u64, 7, 4u64, 0u64, 0u64, 320.0))
    let lower = state.observation()
    @Assert(lower.metalCompletionFrameIndex, 3)
    @Assert(lower.metalFailureFrameIndex, 2)
    @Assert(lower.metalGpuDurationMicros, 7)
    @Assert(lower.overlayDrawnSceneVersion, 4)
    state.recordReadback(1)
    @Assert(state.observation().metalCompletionFrameIndex, 1)
}

@Test
func windowDisplayObservationResetPreservesGeometryUnlessRequested(): Unit {
    let state = CjguiWindowDisplayProgressState()
    state.applyDisplayProgress(displayObservationTestProgress(8u64, 7u64, 6, 5u64, 4u64, 3u64, 320.0))
    @Assert(state.lastGeometry.state, "available")
    @Assert(state.lastGeometry.currentWidthPoints, 320.0)
    state.reset()
    let reset = state.observation()
    @Assert(reset.metalCompletionFrameIndex, -1)
    @Assert(reset.metalFailureFrameIndex, -1)
    @Assert(reset.metalGpuDurationMicros, -1)
    @Assert(reset.overlayDrawnSceneVersion, -1)
    @Assert(state.effectSubmittedSceneVersion, -1)
    @Assert(state.effectSubmittedFrameIndex, -1)
    @Assert(state.lastGeometry.state, "available")
    @Assert(state.lastGeometry.currentWidthPoints, 320.0)
    state.reset(resetGeometry: true)
    @Assert(state.lastGeometry.state, "unavailable")
}

@Test
func windowFramePublicationKeepsTheLastFullSubmissionAcrossPaintAndRetirement(): Unit {
    let state = CjguiWindowDisplayProgressState()
    let metrics = CjguiWindowPassMetrics()
    state.acceptScene(7)
    @Assert(state.acceptedSceneVersion, 7)
    @Assert(state.submittedSceneVersion, -1)
    @Assert(state.submittedFrameIndex, -1)
    @Assert(state.lastFullSubmission.isNone(), true)

    state.recordFullSubmission(7, 14, metrics)
    let captured = state.lastFullSubmission.getOrThrow()
    @Assert(captured.acceptedSceneVersion, 7)
    @Assert(captured.submittedSceneVersion, 7)
    @Assert(captured.submissionCount, 1)
    @Assert(state.submittedFrameIndex, 14)
    state.publishInteractionScene(8)
    @Assert(state.acceptedSceneVersion, 8)
    @Assert(state.submittedSceneVersion, 8)
    @Assert(state.submittedFrameIndex, 14)
    state.recordSubmittedFrame(15)
    @Assert(state.submittedFrameIndex, 15)
    @Assert(refEq(state.lastFullSubmission.getOrThrow(), captured), true)

    state.acceptScene(0)
    state.clearSubmittedScene()
    state.recordSubmittedFrame(-1)
    state.reset()
    @Assert(state.acceptedSceneVersion, 0)
    @Assert(state.submittedSceneVersion, -1)
    @Assert(state.submittedFrameIndex, -1)
    @Assert(refEq(state.lastFullSubmission.getOrThrow(), captured), true)
    state.clearFullSubmissionSnapshot()
    @Assert(state.lastFullSubmission.isNone(), true)
}

@Test
func windowFrameReceiptPreservesZeroAndUsesExplicitPositive(): Unit {
    let state = CjguiWindowDisplayProgressState()
    state.publishInteractionScene(7)
    state.recordSubmittedFrame(19)
    let empty = InternalRendererComposableDisplayProgressResult(CJGUI_INTERNAL_RENDERER_OK, 0u64,
        0u64, 0u64, -1, 0u64, 0u64, 0u64, 0u32, 0u32, 0u32, 0u32, CjguiInternalRendererComposableDisplayProgress())
    state.applyDisplayProgress(empty)
    @Assert(state.submittedFrameIndex, 19)
    state.applyDisplayProgress(displayObservationTestProgress(0u64, 0u64, -1, 0u64, 0u64, 0u64, 320.0))
    @Assert(state.submittedFrameIndex, 1)
    @Assert(state.acceptedSceneVersion, 7)
    @Assert(state.submittedSceneVersion, 7)
    @Assert(state.lastFullSubmission.isNone(), true)
}
