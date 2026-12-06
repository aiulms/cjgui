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

/// Ordered transfer packets for one accepted paint basis. A full packet
/// leaves its first unconsumed node for the next packet.
class CjguiInteractionPaintCursor {
    let base: CjguiComposableUiScene
    let paint: CjguiComposableUiScene
    let ownerRevision: Int64
    let requestEpoch: Int64
    let session: UInt64
    let focus: (Int64, Int64, Int64, Int64, Int64, UInt64)
    let chunks = ArrayList<(Int64, CjguiComposableUiNativeSceneBatch)>()
    private var index: Int64 = 0
    private let count: Int64

    init(base: CjguiComposableUiScene, paint: CjguiComposableUiScene, count: Int64,
        ownerRevision: Int64, requestEpoch: Int64, session: UInt64,
        focus: (Int64, Int64, Int64, Int64, Int64, UInt64)) {
        this.base = base; this.paint = paint; this.count = count
        this.ownerRevision = ownerRevision; this.requestEpoch = requestEpoch; this.session = session
        this.focus = focus
    }

    func matchesBasis(current: CjguiComposableUiScene, revision: Int64, epoch: Int64,
        session: UInt64, focus: (Int64, Int64, Int64, Int64, Int64, UInt64)): Bool {
        return refEq(base, current) && ownerRevision == revision && requestEpoch == epoch &&
            this.session == session && this.focus == focus
    }

    func nextIndex(): Int64 { return index }
    func complete(): Bool { return index == count }

    func advance(append: (Int64, CjguiComposableUiNativeSceneBatch) -> Int32): Int32 {
        let first = index
        let batch = interactionPaintSceneBatch()
        while (index < count && !batch.chunkNodeFull()) {
            let status = append(index, batch)
            if (status == CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL) { break }
            if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
            index += 1
        }
        if (index == first) { return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR }
        chunks.add((first, batch))
        return CJGUI_INTERNAL_RENDERER_OK
    }
}

/// resolveScene only changes paint style. For a retained transfer, the
/// bounds, clip chain, transforms and semantic/input identity must all
/// still agree with the scene from which that paint was resolved.
func cjguiInteractionChunkBasisMatches(previous: ArrayList<CjguiComposableUiLayoutNode>,
    next: ArrayList<CjguiComposableUiLayoutNode>): Bool {
    if (previous.size != next.size) { return false }
    for (i in 0..next.size) {
        let old = previous[i]
        let node = next[i]
        if (refEq(old, node)) { continue }
        let a = old.style
        let b = node.style
        if (!CjguiComposableUiProjectionComparison.sameRect(old.bounds, node.bounds) ||
            !CjguiComposableUiProjectionComparison.sameRect(old.clip, node.clip) ||
            a.translateX != b.translateX || a.translateY != b.translateY ||
            a.scaleX != b.scaleX || a.scaleY != b.scaleY || a.rotateDegrees != b.rotateDegrees ||
            a.pointerInteractive != b.pointerInteractive || old.subtreeNodeCount != node.subtreeNodeCount ||
            !CjguiComposableUiProjectionComparison.sameLayoutNode(old.withResolvedPaintStyle(b), node)) {
            return false
        }
    }
    return true
}

/// Stages interaction-only paint against the accepted layout. Larger
/// transfers keep their exact accepted basis and resume by packet.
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

    private var transfer: ?CjguiInteractionPaintCursor = None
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
        if (let Some(cursor) <- transfer && !transferBasisMatches(cursor, candidateBusinessOwnerRevision)) {
            transfer = None
            return CjguiWindowInteractionStageResult.NeedsProjection
        }
        let candidateVersion = projectionRevisions.candidateVersion()
        let resolutionStarted = MonoTime.now()
        let paintScene = this.resolveScene(scenes.input, version: candidateVersion)
        diagnostics.recordInteractionPaintResolutionNanoseconds(elapsedNanoseconds(resolutionStarted))
        if (!paintScene.isValid()) {
            // A legal spring target may have an illegal cumulative overshoot.
            // Snap its two channels to that preflighted target and retry from
            // the last accepted picture on the next bounded animation chance.
            transfer = None
            animationDriver.convergePositions()
            return CjguiWindowInteractionStageResult.Failed(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let previousNodes = scenes.input.nodes()
        let nextNodes = paintScene.nodes()
        diagnostics.recordCandidateNodeCount(nextNodes.size)
        if (previousNodes.size != nextNodes.size) {
            transfer = None
            return CjguiWindowInteractionStageResult.NeedsProjection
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

    private func focusBasis(): (Int64, Int64, Int64, Int64, Int64, UInt64) {
        let node = scenes.input.nodeForId(projectedFocus.nodeId)
        let binding = if (node.nodeId >= 0) { inputFeedback.candidateBindingEpoch(node, scenes.input.version) }
            else { 0u64 }
        return (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind,
            projectedFocus.selectionStart, projectedFocus.selectionEnd, binding)
    }

    private func transferBasisMatches(cursor: CjguiInteractionPaintCursor, ownerRevision: Int64): Bool {
        if (refreshState.requested ||
            !cursor.matchesBasis(scenes.input, ownerRevision, refreshState.epoch, nativeLifetime.sessionToken, focusBasis())) {
            return false
        }
        let viewport = internalRendererComposableViewport(nativeLifetime.sessionToken)
        return viewport.status == CJGUI_INTERNAL_RENDERER_OK &&
            viewport.resizeVersion == projectionRevisions.acceptedResizeVersion &&
            viewport.resourceCompletionVersion == projectionRevisions.acceptedResourceCompletion
    }

    private func chunkBasisMatches(cursor: CjguiInteractionPaintCursor,
        previous: ArrayList<CjguiComposableUiLayoutNode>, next: ArrayList<CjguiComposableUiLayoutNode>,
        bindings: ArrayList<CjguiComposableUiDataTransferBinding>): Bool {
        return cjguiInteractionChunkBasisMatches(previous, next) &&
            dataTransferState.matchesAcceptedBindings(bindings) && transferBasisMatches(cursor, cursor.ownerRevision)
    }

    private func appendPaintNode(paintScene: CjguiComposableUiScene, index: Int64,
        node: CjguiComposableUiLayoutNode, previous: CjguiComposableUiLayoutNode, candidateBusinessOwnerRevision: Int64,
        previousInputScopes: CjguiComposableUiNativeInputScopeTable, nextInputScopes: CjguiComposableUiNativeInputScopeTable,
        batch: CjguiComposableUiNativeSceneBatch): Int32 {
        let nativeGeometry = cjguiNativeSceneGeometry(node.nodeId, paintScene, index)
        if (nativeGeometry.status != CJGUI_INTERNAL_RENDERER_OK) { return nativeGeometry.status }
        let scope = nextInputScopes.codeFor(node.inputScopeId)
        let previousScope = previousInputScopes.codeFor(previous.inputScopeId)
        let focused = node.nodeId == projectedFocus.nodeId
        if (CjguiComposableUiProjectionComparison.sameLayoutNode(previous, node) && previousScope == scope &&
            !(focused && cjguiEditableTextFocusKind(node.nodeKind))) {
            return batch.addGeometryOnly(nativeGeometry.value)
        }
        if (diagnostics.sceneWriteTraceEnabled()) {
            interactionPaintWriteTrace(index, previous, node, previousScope, scope)
        }
        let preserves = focused && cjguiPreservesOwnerStableText(previous, node, projectionRevisions.acceptedOwnerRevision,
            candidateBusinessOwnerRevision, projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
        return sceneNodeWriter.stageNode(node, paintScene.version, index, scope, candidateBusinessOwnerRevision,
            preserves, batch, nativeGeometry.value)
    }

    private func prepare(paintScene: CjguiComposableUiScene, candidateVersion: Int64, candidateBusinessOwnerRevision: Int64,
        previousNodes: ArrayList<CjguiComposableUiLayoutNode>, nextNodes: ArrayList<CjguiComposableUiLayoutNode>,
        observePaintCost: Bool): CjguiWindowInteractionStageResult {
        let preflightStarted = MonoTime.now()
        let (previousInputScopes, nextInputScopes) = interactionPaintInputScopes(previousNodes, nextNodes)
        let interactionDataTransferBindings = if (let Some(bindings) <- dataTransferState.bindingsForAcceptedScene(paintScene)) {
            bindings
        } else {
            transfer = None
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
            return CjguiWindowInteractionStageResult.NeedsProjection
        }
        let cursor = if (let Some(retained) <- transfer && retained.paint.version == candidateVersion &&
            interactionPaintNodesUnchanged(retained.paint.nodes(), nextNodes)) {
            retained
        } else {
            CjguiInteractionPaintCursor(scenes.input, paintScene, nextNodes.size, candidateBusinessOwnerRevision,
                refreshState.epoch, nativeLifetime.sessionToken, focusBasis())
        }
        let exceedsNodeChunk = nextNodes.size > sceneBatchChunkNodeLimit()
        if (exceedsNodeChunk && !chunkBasisMatches(cursor, previousNodes, nextNodes, interactionDataTransferBindings)) {
            transfer = None
            return CjguiWindowInteractionStageResult.NeedsProjection
        }
        while (!cursor.complete()) {
            lastNativeStatus = cursor.advance({ index, batch =>
                appendPaintNode(paintScene, index, nextNodes[index], previousNodes[index], candidateBusinessOwnerRevision,
                    previousInputScopes, nextInputScopes, batch)
            })
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                transfer = None
                diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
            }
            // For a small scene the byte or payload cap can still require
            // another packet. Apply the same accepted-basis gate.
            if (!exceedsNodeChunk && cursor.chunks.size == 1 && !cursor.complete() &&
                !chunkBasisMatches(cursor, previousNodes, nextNodes, interactionDataTransferBindings)) {
                transfer = None
                return CjguiWindowInteractionStageResult.NeedsProjection
            }
            if (!cursor.complete() && !ownerTurns.ownerBudgetAdmits(4000, "interaction_chunk")) {
                transfer = Some(cursor)
                return CjguiWindowInteractionStageResult.AwaitDrawable
            }
        }
        if (cursor.chunks.size > 1) {
            if (!transferBasisMatches(cursor, candidateBusinessOwnerRevision)) {
                transfer = None
                return CjguiWindowInteractionStageResult.NeedsProjection
            }
            transfer = Some(cursor)
            if (!ownerTurns.ownerBudgetAdmits(4000, "interaction_submit")) {
                return CjguiWindowInteractionStageResult.AwaitDrawable
            }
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
        transfer = None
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
        let deadline = cjguiNativeSceneBatchDeadlineNs(ownerTurns.budget)
        for ((first, batch) in cursor.chunks) {
            lastNativeStatus = batch.flush(nativeLifetime.sessionToken, candidateVersion, UInt32(first), deadline)
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
                return CjguiWindowInteractionStageResult.Failed(lastNativeStatus)
            }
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
    func releaseDrawable(): Unit { transfer = None }

    @When[os == "macOS"]
    func releaseDrawable(): Unit {
        transfer = None
        let _ = internalRendererCancelComposablePreparation(nativeLifetime.sessionToken, 0u64)
    }
}
