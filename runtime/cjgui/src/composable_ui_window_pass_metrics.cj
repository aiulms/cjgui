package cjgui

import cjgui_shared_operation_core.*

/// One window's projection pass counters and last-pass timings: how many
/// build/layout/native submissions it performed, how long the last one took,
/// and what the last layout actually reused. Everything here is a copied
/// scalar observation of a pass the window already ran; it never describes
/// domain latency, pixel visibility or readiness, and writing it requests no
/// work.
///
/// The window keeps every field private to this object, so a pass metric has
/// exactly one writer (the pass that produced it) and one reader (the
/// diagnostic/projection surface that publishes it).
class CjguiWindowPassMetrics {
    private var buildPassCount: Int64 = 0
    private var layoutPassCount: Int64 = 0
    private var nativeSubmissionCount: Int64 = 0
    private var lastBuildElapsedMs: Int64 = 0
    private var lastLayoutElapsedMs: Int64 = 0
    private var lastNativeMeasurementElapsedMs: Int64 = 0
    private var lastNativeStageAndSubmitElapsedMs: Int64 = 0
    private var lastNativeMeasurementCallCount: Int64 = 0
    private var lastLayoutReuseHitCount: Int64 = 0
    private var lastLayoutReuseMissCount: Int64 = 0
    private var lastLayoutReuseRevalidationNodeCount: Int64 = 0
    private var lastLayoutReuseReplayedNodeCount: Int64 = 0
    private var lastLayoutReuseEntryCount: Int64 = 0

    /// Restore what a freshly constructed state holds. Both per-session entry
    /// paths (construction and projection-policy start) zeroed every metric, so
    /// this is the single definition of that reset.
    func reset(): Unit {
        buildPassCount = 0
        layoutPassCount = 0
        nativeSubmissionCount = 0
        lastBuildElapsedMs = 0
        lastLayoutElapsedMs = 0
        lastNativeMeasurementElapsedMs = 0
        lastNativeStageAndSubmitElapsedMs = 0
        lastNativeMeasurementCallCount = 0
        lastLayoutReuseHitCount = 0
        lastLayoutReuseMissCount = 0
        lastLayoutReuseRevalidationNodeCount = 0
        lastLayoutReuseReplayedNodeCount = 0
        lastLayoutReuseEntryCount = 0
    }

    /// One accepted build declaration pass. Negative elapsed means the
    /// monotonic clock was unavailable and is kept as -1, never as a zero
    /// duration.
    func recordBuildPass(elapsedMs: Int64): Unit {
        lastBuildElapsedMs = elapsedMs
        buildPassCount += 1
    }

    /// The layout timings of the pass that just produced a candidate: layout
    /// elapsed, native text-measurement elapsed and its native call count. The
    /// layout PASS counter is incremented separately by `finishProjectionLayout`
    /// because it counts accepted-layout entries, not timing captures.
    func recordLayoutPass(elapsedMs: Int64, measurementMs: Int64, measurementCalls: Int64): Unit {
        lastLayoutElapsedMs = elapsedMs
        lastNativeMeasurementCallCount = measurementCalls
        lastNativeMeasurementElapsedMs = measurementMs
    }

    /// The same three timings at the direct layout site, where the caller still
    /// needs the raw nanosecond span for its own diagnostics. There is exactly
    /// one writer for these fields, so this only names that call site.
    func recordLayoutMeasurementSlice(elapsedMs: Int64, measurementMs: Int64, measurementCalls: Int64): Unit {
        recordLayoutPass(elapsedMs, measurementMs, measurementCalls)
    }

    func incrementLayoutPassCount(): Unit {
        layoutPassCount += 1
    }

    /// The subtree reuse a candidate layout reported, plus the stage-and-submit
    /// timing its caller is about to (re)measure.
    func recordLayoutReuse(hits: Int64, misses: Int64, revalidationNodes: Int64, replayedNodes: Int64,
        entries: Int64, stageAndSubmitMs: Int64): Unit {
        lastLayoutReuseHitCount = hits
        lastLayoutReuseMissCount = misses
        lastLayoutReuseRevalidationNodeCount = revalidationNodes
        lastLayoutReuseReplayedNodeCount = replayedNodes
        lastLayoutReuseEntryCount = entries
        lastNativeStageAndSubmitElapsedMs = stageAndSubmitMs
    }

    /// One accepted native submission. Only a real present/accept boundary
    /// increments this; a refused or pending candidate does not.
    func incrementNativeSubmissionCount(): Unit {
        nativeSubmissionCount += 1
    }

    func setLastStageAndSubmitElapsedMs(elapsedMs: Int64): Unit {
        lastNativeStageAndSubmitElapsedMs = elapsedMs
    }

    func buildPasses(): Int64 {
        return buildPassCount
    }

    func layoutPasses(): Int64 {
        return layoutPassCount
    }

    func nativeSubmissions(): Int64 {
        return nativeSubmissionCount
    }

    func lastNativeMeasurementMs(): Int64 {
        return lastNativeMeasurementElapsedMs
    }

    func lastNativeMeasurementCalls(): Int64 {
        return lastNativeMeasurementCallCount
    }

    func lastLayoutReuseHits(): Int64 {
        return lastLayoutReuseHitCount
    }

    func lastLayoutReuseReplayedNodes(): Int64 {
        return lastLayoutReuseReplayedNodeCount
    }

    /// Build the read-only external window context from the exact accepted
    /// scene. The window passes its own already-published facts; every pass
    /// metric below is read from this object, so the projection can never
    /// disagree with the counters it reports.
    func buildWindowProjection(renderedRoot: CjguiComposableUiNode, renderedScene: CjguiComposableUiScene,
        focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
        focusedSelectionStart: Int64, focusedSelectionEnd: Int64,
        submittedSceneVersion: Int64, sessionIdentity: String, acceptedSceneVersion: Int64,
        submittedFrameIndex: Int64, observedMetalCompletionFrameIndex: Int64,
        observedMetalFailureFrameIndex: Int64, observedMetalGpuDurationMicros: Int64,
        overlayDrawnSceneVersion: Int64, pendingRefreshReason: String,
        lastNativeFailure: String): CjguiSharedOperationWindowProjection {
        let focused = renderedScene.nodeForId(focusedNodeId)
        let hasLiveFocusedIdentity = focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
            focused.nodeKind == focusedNodeKind
        return CjguiComposableUiWindowProjectionBuilder.fromScene(
            renderedRoot,
            renderedScene,
            focusedNodeId: if (hasLiveFocusedIdentity) {
                focusedNodeId
            } else {
                -1
            },
            selectionStart: if (hasLiveFocusedIdentity) {
                focusedSelectionStart
            } else {
                0
            },
            selectionEnd: if (hasLiveFocusedIdentity) {
                focusedSelectionEnd
            } else {
                0
            },
            nativeSubmissionVersion: submittedSceneVersion,
            sessionIdentity: sessionIdentity,
            acceptedSceneVersion: acceptedSceneVersion,
            submittedSceneVersion: submittedSceneVersion,
            submittedFrameIndex: submittedFrameIndex,
            observedMetalCompletionFrameIndex: observedMetalCompletionFrameIndex,
            observedMetalFailureFrameIndex: observedMetalFailureFrameIndex,
            observedMetalGpuDurationMicros: observedMetalGpuDurationMicros,
            overlayDrawnSceneVersion: overlayDrawnSceneVersion,
            pendingRefreshReason: pendingRefreshReason,
            lastNativeFailure: lastNativeFailure,
            buildPassCount: buildPassCount,
            layoutPassCount: layoutPassCount,
            nativeSubmissionCount: nativeSubmissionCount,
            lastBuildElapsedMs: lastBuildElapsedMs,
            lastLayoutElapsedMs: lastLayoutElapsedMs,
            lastNativeMeasurementElapsedMs: lastNativeMeasurementElapsedMs,
            lastNativeStageAndSubmitElapsedMs: lastNativeStageAndSubmitElapsedMs,
            lastNativeMeasurementCallCount: lastNativeMeasurementCallCount,
            layoutReuseHitCount: lastLayoutReuseHitCount,
            layoutReuseMissCount: lastLayoutReuseMissCount,
            layoutReuseRevalidationNodeCount: lastLayoutReuseRevalidationNodeCount,
            layoutReuseReplayedNodeCount: lastLayoutReuseReplayedNodeCount,
            layoutReuseEntryCount: lastLayoutReuseEntryCount
        )
    }
}

/// One window's accepted window-background (material) facts. The token and
/// color scheme belong to the ACCEPTED scene rather than the newest host offer,
/// so a pending present ticket cannot leak a candidate palette into native
/// staging. `environmentRevision` is the last sampled system environment and
/// `recoveryRequested` is this window's own demand to recover a reduced
/// material; both are per-session and reset with it.
class CjguiWindowBackgroundState {
    private var acceptedWindowBackgroundToken: String = CjguiWindowBackgroundPolicy.OPAQUE
    private var acceptedWindowBackgroundColorScheme: UInt32 = 2u32
    private var observedWindowBackgroundEnvironmentRevision: UInt64 = 0u64
    private var windowBackgroundRecoveryRequested: Bool = false

    /// Restore what a freshly constructed state holds: opaque material, the
    /// default accepted appearance code (2), no sampled revision and no
    /// recovery demand.
    func reset(): Unit {
        acceptedWindowBackgroundToken = CjguiWindowBackgroundPolicy.OPAQUE
        acceptedWindowBackgroundColorScheme = 2u32
        observedWindowBackgroundEnvironmentRevision = 0u64
        windowBackgroundRecoveryRequested = false
    }

    /// Adopt the candidate material and appearance that native just accepted.
    /// Acceptance also satisfies any outstanding recovery demand, because the
    /// recovered material is now the accepted one.
    func adoptAccepted(token: String, colorScheme: UInt32): Unit {
        acceptedWindowBackgroundToken = token
        acceptedWindowBackgroundColorScheme = colorScheme
        clearRecovery()
    }

    /// Record the sampled environment revision and report whether it actually
    /// changed. Only a real transition may raise a recovery demand.
    func noteEnvironmentRevision(revision: UInt64): Bool {
        let changed = revision != observedWindowBackgroundEnvironmentRevision
        observedWindowBackgroundEnvironmentRevision = revision
        return changed
    }

    func requestRecovery(): Unit {
        windowBackgroundRecoveryRequested = true
    }

    func clearRecovery(): Unit {
        windowBackgroundRecoveryRequested = false
    }

    func recoveryRequested(): Bool {
        return windowBackgroundRecoveryRequested
    }

    func acceptedToken(): String {
        return acceptedWindowBackgroundToken
    }

    func acceptedColorScheme(): UInt32 {
        return acceptedWindowBackgroundColorScheme
    }
}
