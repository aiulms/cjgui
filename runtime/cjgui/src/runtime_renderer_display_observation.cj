package cjgui


@When[os != "macOS"]
func internalRendererRevealOwnedMultilineSelection(_scene: UInt64, _completion: CjguiInstalledSelectionCompletion): Bool {
    false
}

// Ordinary copied result, not an ABI/POD or a retained native object.
struct InternalRendererDiagnosticScalarSnapshotResult {
    let status: Int32
    let progress: CjguiInternalRendererComposableDisplayProgress
    let workload: CjguiInternalRendererDiagnosticWorkload
    let timing: CjguiInternalRendererDiagnosticTiming
    init(status: Int32, progress: CjguiInternalRendererComposableDisplayProgress,
        workload: CjguiInternalRendererDiagnosticWorkload, timing: CjguiInternalRendererDiagnosticTiming) {
        this.status = status
        this.progress = progress
        this.workload = workload
        this.timing = timing
    }
}

@When[os == "macOS"]
func internalRendererDiagnosticScalarSnapshot(session: UInt64, sceneVersion: UInt64):
    InternalRendererDiagnosticScalarSnapshotResult {
    let (generation, _) = internalRendererCoordinateLifetime(session)
    var progress = CjguiInternalRendererComposableDisplayProgress()
    var workload = CjguiInternalRendererDiagnosticWorkload()
    var timing = CjguiInternalRendererDiagnosticTiming()
    let status = unsafe { cjgui_internal_renderer_diagnostic_scalar_snapshot(session,
        generation, sceneVersion, inout progress, inout workload, inout timing) }
    return InternalRendererDiagnosticScalarSnapshotResult(status, progress, workload, timing)
}

@When[os != "macOS"]
func internalRendererDiagnosticScalarSnapshot(session: UInt64, sceneVersion: UInt64):
    InternalRendererDiagnosticScalarSnapshotResult {
    return InternalRendererDiagnosticScalarSnapshotResult(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
        CjguiInternalRendererComposableDisplayProgress(), CjguiInternalRendererDiagnosticWorkload(),
        CjguiInternalRendererDiagnosticTiming())
}

/// Reads already-observed renderer facts only. It must never schedule a frame
/// or touch the native input FIFO, so an external GET can safely call it.
func internalRendererComposableDisplayProgress(session: UInt64): InternalRendererComposableDisplayProgressResult {
    var progress = CjguiInternalRendererComposableDisplayProgress()
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe { status = cjgui_internal_renderer_composable_display_progress(session, inout progress) }
    cjguiOwnerTraceBoundary(session, 0u64, 142u32, 0u32, 75u32, 0u64, UInt64.Max)
    return InternalRendererComposableDisplayProgressResult(
        status,
        progress.submittedFrameIndex,
        progress.observedMetalCompletionFrameIndex,
        progress.observedMetalFailureFrameIndex,
        progress.observedMetalGpuDurationMicros,
        progress.overlayDrawnProjectionVersion,
        progress.effectSubmittedSceneVersion,
        progress.effectSubmittedFrameIndex,
        progress.effectRequestedRadiusPoints,
        progress.effectMode,
        progress.effectFallbackReason,
        progress.effectCompletion,
        progress
    )
}

/// Observe the last complete main-thread publication for this exact accepted
/// scene. This is not an input/restore ACK or a fresh native-state barrier.
/// A missing/stale publication remains unavailable; do not queue a main hop
/// merely to turn an observation into a value.
@When[os == "macOS"]
func internalRendererPublishedComposableDisplayProgress(session: UInt64, sceneVersion: UInt64):
    InternalRendererComposableDisplayProgressResult {
    let copied = internalRendererDiagnosticScalarSnapshot(session, sceneVersion)
    let progress = copied.progress
    return InternalRendererComposableDisplayProgressResult(
        copied.status,
        progress.submittedFrameIndex,
        progress.observedMetalCompletionFrameIndex,
        progress.observedMetalFailureFrameIndex,
        progress.observedMetalGpuDurationMicros,
        progress.overlayDrawnProjectionVersion,
        progress.effectSubmittedSceneVersion,
        progress.effectSubmittedFrameIndex,
        progress.effectRequestedRadiusPoints,
        progress.effectMode,
        progress.effectFallbackReason,
        progress.effectCompletion,
        progress
    )
}
