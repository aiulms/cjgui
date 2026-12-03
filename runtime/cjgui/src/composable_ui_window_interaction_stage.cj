package cjgui

import std.collection.*
import std.time.*

enum CjguiWindowInteractionSubmitResult {
    | Accepted(InternalRendererFrameResult)
    | Finished(Bool)
}

enum CjguiWindowInteractionStageResult {
    | Ready(CjguiComposableUiScene, Int64, ArrayList<CjguiComposableUiDataTransferBinding>, MonoTime)
    | Unchanged
    | Failed(Int32)
    | NeedsProjection
    | AwaitDrawable
}

/// Stages one interaction-only paint against the accepted layout. A full batch leaves
/// the original paint pending for the normal resumable projection.
class CjguiWindowInteractionStage {
    private let sceneNodeWriter: CjguiWindowSceneNodeWriter
    private let projectedFocus: CjguiWindowFocusState
    private let scenes: CjguiWindowScenePublication
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let dataTransferState: CjguiWindowDataTransferState
    private let diagnostics: CjguiWindowDiagnostics
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let ownerTurns: CjguiWindowOwnerTurns
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let commandState: CjguiWindowCommandState
    private let windowBackground: CjguiWindowBackgroundState
    private let interactionPaint: CjguiWindowInteractionPaint

    private let inputFeedback: CjguiWindowInputFeedback
    private let passMetrics: CjguiWindowPassMetrics
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let platformAppearance: CjguiWindowPlatformAppearance
    private let refreshState: CjguiWindowRefreshState

    init(sceneNodeWriter: CjguiWindowSceneNodeWriter, projectedFocus: CjguiWindowFocusState,
        scenes: CjguiWindowScenePublication, projectionRevisions: CjguiWindowProjectionRevisions,
        dataTransferState: CjguiWindowDataTransferState, diagnostics: CjguiWindowDiagnostics,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        ownerTurns: CjguiWindowOwnerTurns, inputLinkTrace: CjguiWindowInputLinkTracer,
        commandState: CjguiWindowCommandState, windowBackground: CjguiWindowBackgroundState,
        interactionPaint: CjguiWindowInteractionPaint,
        inputFeedback: CjguiWindowInputFeedback, passMetrics: CjguiWindowPassMetrics,
        animationDriver: CjguiComposableUiAnimationDriver, platformAppearance: CjguiWindowPlatformAppearance,
        refreshState: CjguiWindowRefreshState) {
        this.sceneNodeWriter = sceneNodeWriter
        this.projectedFocus = projectedFocus
        this.scenes = scenes
        this.projectionRevisions = projectionRevisions
        this.dataTransferState = dataTransferState
        this.diagnostics = diagnostics
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.ownerTurns = ownerTurns
        this.inputLinkTrace = inputLinkTrace
        this.commandState = commandState
        this.windowBackground = windowBackground
        this.interactionPaint = interactionPaint
        this.inputFeedback = inputFeedback
        this.passMetrics = passMetrics
        this.animationDriver = animationDriver
        this.platformAppearance = platformAppearance
        this.refreshState = refreshState
    }

    private var testPositionPresentFailuresRemaining: Int64 = 0
    private mut prop lastNativeStatus: Int32 {
        get() { return nativeOutcome.status }
        set(value) { nativeOutcome.recordStatus(value) }
    }

    func rejectNextPositionPresentation(): Unit { testPositionPresentFailuresRemaining += 1 }

    private func traceInputLink(stage: String, details: String): Unit {
        inputLinkTrace.trace(stage, details, nativeLifetime.sessionToken)
    }

    func submit(paintScene: CjguiComposableUiScene,
        interactionDataTransferBindings: ArrayList<CjguiComposableUiDataTransferBinding>, stageStarted: MonoTime,
        selectionObservation: ?CjguiSelectionGeometryRequest, presentSettlement: CjguiWindowPresentSettlement,
        eventSchedule: CjguiWindowEventSchedule, projectionFailure: CjguiWindowProjectionFailure): CjguiWindowInteractionSubmitResult {
        let frame = internalRendererPresentComposableScene(nativeLifetime.sessionToken)
        let elapsed = MonoTime.now() - stageStarted
        passMetrics.setLastStageAndSubmitElapsedMs(elapsed.toMilliseconds())
        diagnostics.recordNativeStageAndSubmitNanoseconds(elapsed.toNanoseconds())
        nativeOutcome.recordStatus(frame.status)
        if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING) {
            eventSchedule.deferPaint()
            return CjguiWindowInteractionSubmitResult.Finished(false)
        }
        if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
            // A1：交互投影同样会产生票据，必须建立自己的事务（它没有 participant /
            // identity / layout 候选，收尾不走完整刷新链，也不调用完整回滚链）。
            return CjguiWindowInteractionSubmitResult.Finished(presentSettlement.retainInteraction(paintScene: paintScene,
                dataTransferBindings: interactionDataTransferBindings, ticketId: frame.ticketId,
                consumedRequestEpoch: refreshState.epoch, selectionObservation: selectionObservation))
        }
        if (nativeOutcome.status != CJGUI_INTERNAL_RENDERER_OK && nativeOutcome.status != CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            return CjguiWindowInteractionSubmitResult.Finished(projectionFailure.noteInteractionPaintFailure(nativeOutcome.status))
        }
        return CjguiWindowInteractionSubmitResult.Accepted(frame)
    }

    func beginAcceptedPaint(scene: CjguiComposableUiScene, issuedVersion: Int64, frameIndex: Int64): Unit {
        diagnostics.finalizeWorkloadAttempt(nativeLifetime.sessionToken, "accepted", scene.version, frameIndex,
            ownerTurns, scenes, passMetrics)
        projectionRevisions.recordIssuedVersion(issuedVersion)
        scenes.publishPaint(scene)
    }


    func resolveScene(source: CjguiComposableUiScene, version!: Int64 = -1,
        candidateModalLayerId!: ?String = None): CjguiComposableUiScene {
        return interactionPaint.resolveScene(source, version, animationDriver,
            platformAppearance.deliveredAccentToken(), inputFeedback, candidateModalLayerId)
    }

    /// Resolve the accepted layout without rebuilding it. An unchanged result
    /// still publishes the pending animation target and releases the drawable.
    func eligibleOwnerRevision(controller: CjguiComposableUiController, projectionRefresh: CjguiWindowProjectionRefresh,
        eventSchedule: CjguiWindowEventSchedule): ?Int64 {
        // Reusing accepted layout is safe only while its declaration and
        // owner base are current. An outstanding full refresh must publish
        // before paint can restage the focused editor under a newer scene.
        let candidateBusinessOwnerRevision = cjguiCurrentBusinessOwnerRevision(controller)
        if (refreshState.requested || projectionRevisions.acceptedUiVersion != controller.uiSceneVersion() ||
            projectionRevisions.acceptedOwnerRevision != candidateBusinessOwnerRevision) {
            // Owner-only movement otherwise passes refreshIfNeeded's scalar
            // unchanged gate. Establish that existing demand once and keep
            // the replaceable paint intent for its ordinary continuation.
            if (!refreshState.requested) { projectionRefresh.request() }
            eventSchedule.deferPaint()
            this.releaseDrawable()
            return None
        }
        return Some(candidateBusinessOwnerRevision)
    }

    func resolveAndStage(candidateBusinessOwnerRevision: Int64): CjguiWindowInteractionStageResult {
        // Keep this package-only timing snapshot at the same boundary as the
        // ordinary refresh transaction.  A probe can then distinguish style
        // resolution, comparison and native stage/present without exposing
        // diagnostics to public consumers.
        if (!diagnostics.attemptActive()) {
            diagnostics.resetTiming()
            diagnostics.beginWorkloadAttempt(nativeLifetime, ownerTurns, scenes, passMetrics)
        }
        // Use the existing bounded, opt-in causal stream. In particular, do
        // not charge a drawable wait to paint resolution or call it CPU work.
        let observePaintCost = inputLinkTrace.isActive()
        let paintBeginNs = if (observePaintCost) {
            unsafe { cjgui_internal_renderer_owner_clock_ns() }
        } else { 0u64 }
        let paintBeginThread = if (observePaintCost) { ownerTurns.preparationCorrelationThread() } else { UInt64.Max }
        let paintBeginCpu = if (observePaintCost) {
            unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
        } else { 0u64 }
        // The press-down snapshot remains for its paired release/cancel after
        // repaint. Press paint still checks the current activation identity.
        inputFeedback.reconcileHoverAfterProjection()
        let candidateVersion = projectionRevisions.candidateVersion()
        let resolutionStarted = MonoTime.now()
        let paintScene = this.resolveScene(scenes.input, version: candidateVersion)
        diagnostics.recordInteractionPaintResolutionNanoseconds(elapsedNanoseconds(resolutionStarted))
        if (!paintScene.isValid()) {
            // A legal spring target may have an illegal cumulative overshoot.
            // Snap its two channels to that preflighted target and retry from
            // the last accepted picture on the next bounded animation chance.
            animationDriver.convergePositions()
            return CjguiWindowInteractionStageResult.Failed(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let previousNodes = scenes.input.nodes()
        let nextNodes = paintScene.nodes()
        diagnostics.recordCandidateNodeCount(nextNodes.size)
        if (previousNodes.size != nextNodes.size) {
            return CjguiWindowInteractionStageResult.Failed(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let comparisonStarted = MonoTime.now()
        let samePaint = interactionPaintNodesUnchanged(previousNodes, nextNodes)
        diagnostics.recordInteractionPaintComparisonNanoseconds(elapsedNanoseconds(comparisonStarted))
        if (observePaintCost) {
            let paintEndCpu = unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
            let paintEndThread = ownerTurns.preparationCorrelationThread()
            // Enclose both CPU samples inside the wall-clock interval. A
            // CPU-bound resolve must not fail validity just because reading
            // the ending CPU clock occurred after the ending wall clock.
            let paintEndNs = unsafe { cjgui_internal_renderer_owner_clock_ns() }
            let cpuValid = paintBeginThread != UInt64.Max && paintBeginThread == paintEndThread &&
                paintBeginCpu > 0u64 && paintEndCpu >= paintBeginCpu && paintEndNs >= paintBeginNs &&
                paintEndCpu - paintBeginCpu <= paintEndNs - paintBeginNs
            let cpu = if (cpuValid) { "${paintEndCpu - paintBeginCpu}" } else { "unknown" }
            this.traceInputLink("interaction_cost", "turn=${ownerTurns.ownerTraceTurnIdentity()} " +
                "base_scene=${scenes.input.version} candidate_scene=${candidateVersion} " +
                "declared_base=${projectionRevisions.acceptedUiVersion} request_current=${refreshState.epoch} " +
                "begin_ns=${paintBeginNs} end_ns=${paintEndNs} tid=${paintEndThread} " +
                "thread_cpu_ns=${cpu} cpu_valid=${cpuValid} " +
                "resolve_ns=${diagnostics.paintResolutionNanoseconds()} " +
                "compare_ns=${diagnostics.paintComparisonNanoseconds()} " +
                "nodes=${nextNodes.size} same_paint=${samePaint}")
        }
        if (samePaint) {
            // The first hover can have exactly the old pixels at t=0 while its
            // accepted target has changed. Publish that target and request the
            // next animation frame even without a native resubmission.
            interactionPaint.commitStagedAnimationPaint(animationDriver, positionPresented: interactionPaint.stagedPositionRequestAlreadyVisible(scenes.input, animationDriver))
            releaseDrawable()
            diagnostics.finalizeWorkloadAttempt(nativeLifetime.sessionToken, "unchanged", -1, -1, ownerTurns, scenes, passMetrics)
            return CjguiWindowInteractionStageResult.Unchanged
        }
        return prepare(paintScene, candidateVersion, candidateBusinessOwnerRevision, previousNodes, nextNodes, observePaintCost)
    }

    private func prepare(paintScene: CjguiComposableUiScene, candidateVersion: Int64, candidateBusinessOwnerRevision: Int64,
        previousNodes: ArrayList<CjguiComposableUiLayoutNode>, nextNodes: ArrayList<CjguiComposableUiLayoutNode>,
        observePaintCost: Bool): CjguiWindowInteractionStageResult {
        // Bounded transfer preflight. Interaction paint restages the accepted
        // layout synchronously; a scene beyond one chunk must use the existing
        // resumable refresh candidate instead of a monolithic native entry.
        // Nothing here touches native configure or a drawable yet, so an
        // over-budget paint keeps the live accepted scene and its animation
        // responsibility untouched.
        let preflightStarted = MonoTime.now()
        let (previousInputScopes, nextInputScopes) = interactionPaintInputScopes(previousNodes, nextNodes)
        let interactionDataTransferBindings = if (let Some(bindings) <- dataTransferState.bindingsForAcceptedScene(paintScene)) {
            bindings
        } else {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
            return CjguiWindowInteractionStageResult.Failed(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let nativeBatch = interactionPaintSceneBatch()
        var interactionBatchFull = false
        var index: Int64 = 0
        while (index < nextNodes.size) {
            let node = nextNodes[index]
            let nativeGeometry = cjguiNativeSceneGeometry(node.nodeId, paintScene, index)
            if (nativeGeometry.status != CJGUI_INTERNAL_RENDERER_OK) {
                diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                return CjguiWindowInteractionStageResult.Failed(nativeGeometry.status)
            }
            let nativeInputScope = nextInputScopes.codeFor(node.inputScopeId)
            let previousNativeInputScope = previousInputScopes.codeFor(previousNodes[index].inputScopeId)
            let preservesOwnerStableText = node.nodeId == projectedFocus.nodeId && cjguiPreservesOwnerStableText(
                scenes.input.nodeForId(node.nodeId), node, projectionRevisions.acceptedOwnerRevision,
                candidateBusinessOwnerRevision, projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
            // Paint-only native generations must also replace a stale COW hint.
            if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNodes[index], node) || previousNativeInputScope != nativeInputScope ||
                (node.nodeId == projectedFocus.nodeId && cjguiEditableTextFocusKind(node.nodeKind))) {
                if (diagnostics.sceneWriteTraceEnabled()) {
                    interactionPaintWriteTrace(index, previousNodes[index], node, previousNativeInputScope,
                        nativeInputScope)
                }
                lastNativeStatus = sceneNodeWriter.stageNode(node, candidateVersion, index, nativeInputScope,
                    candidateBusinessOwnerRevision, preservesOwnerStableText, nativeBatch, nativeGeometry.value)
                if (lastNativeStatus == CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL) { interactionBatchFull = true; break }
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                    return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
                }
            } else {
                if (nativeBatch.chunkNodeFull()) { interactionBatchFull = true; break }
                lastNativeStatus = nativeBatch.addGeometryOnly(nativeGeometry.value)
                if (lastNativeStatus == CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL) { interactionBatchFull = true; break }
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                    return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
                }
            }
            index += 1
        }
        if (interactionBatchFull) {
            // The same paint intent continues through the ordinary resumable
            // refresh candidate; deferring does not drop the frame or the
            // animation completion responsibility.
            return CjguiWindowInteractionStageResult.NeedsProjection
        }
        // Keep the same observed interval across a real resource wait. The
        // normal deferred flag retains only replaceable visual work, while
        // the projection-bound slot prevents accepted-A repaint stealing it.
        let readinessBeginNs = if (observePaintCost) {
            unsafe { cjgui_internal_renderer_owner_clock_ns() }
        } else { 0u64 }
        let (drawableStatus, drawableReady) = interactionDrawableReadiness(candidateVersion)
        if (observePaintCost && inputLinkTrace.isActive()) {
            let readinessEndNs = unsafe { cjgui_internal_renderer_owner_clock_ns() }
            traceInputLink("interaction_drawable", "turn=${ownerTurns.ownerTraceTurnIdentity()} " +
                "base_scene=${scenes.input.version} candidate_scene=${candidateVersion} " +
                "begin_ns=${readinessBeginNs} end_ns=${readinessEndNs} " +
                "status=${drawableStatus} ready=${drawableReady}")
        }
        if (drawableStatus != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiWindowInteractionStageResult.Failed(drawableStatus)
        }
        if (!drawableReady) {
            return CjguiWindowInteractionStageResult.AwaitDrawable
        }
        let stageStarted = MonoTime.now()
        lastNativeStatus = internalRendererConfigureComposableScene(nativeLifetime.sessionToken, UInt64(candidateVersion),
            UInt32(nextNodes.size))
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
        }
        // Native commits a scene and its command-menu generation atomically.
        // Interaction paint does not change command declarations, but it still
        // advances the accepted scene version; restage the existing Cangjie
        // declarations under that version without entering the controller.
        let interactionCommands = ArrayList<CjguiComposableUiCommand>()
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            interactionCommands.add(binding.declaration)
        }
        lastNativeStatus = commandState.stageNativeCommandMenu(interactionCommands, UInt64(candidateVersion), nextInputScopes,
            paintScene, false, candidateBusinessOwnerRevision)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
        }
        lastNativeStatus = nativeBatch.flush(nativeLifetime.sessionToken, candidateVersion, 0u32, cjguiNativeSceneBatchDeadlineNs(ownerTurns.budget))
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
        }
        lastNativeStatus = dataTransferState.stageNative(nativeLifetime.sessionToken, interactionDataTransferBindings, candidateVersion)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
        }
        lastNativeStatus = internalRendererStageWindowBackground(nativeLifetime.sessionToken, UInt64(candidateVersion),
            if (windowBackground.acceptedToken() == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) {
                1u32
            } else {
                0u32
            }, windowBackground.acceptedColorScheme())
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
        }
        if (testPositionPresentFailuresRemaining > 0 && interactionPaint.hasStagedPositions()) {
            testPositionPresentFailuresRemaining -= 1
            return CjguiWindowInteractionStageResult.Failed(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        return CjguiWindowInteractionStageResult.Ready(paintScene, candidateVersion, interactionDataTransferBindings, stageStarted)
    }

    private func elapsedNanoseconds(started: MonoTime): Int64 {
        let elapsed = (MonoTime.now() - started).toNanoseconds()
        return if (elapsed >= 0) {
            elapsed
        } else {
            0
        }
    }

    @When[os != "macOS"]
    private func interactionDrawableReadiness(projection: Int64): (Int32, Bool) {
        return (CJGUI_INTERNAL_RENDERER_OK, true)
    }

    @When[os == "macOS"]
    private func interactionDrawableReadiness(projection: Int64): (Int32, Bool) {
        return internalRendererReserveComposableDrawable(nativeLifetime.sessionToken, 0u64, UInt64(projection))
    }

    @When[os != "macOS"]
    func releaseDrawable(): Unit {}

    @When[os == "macOS"]
    func releaseDrawable(): Unit {
        let _ = internalRendererCancelComposablePreparation(nativeLifetime.sessionToken, 0u64)
    }
}
