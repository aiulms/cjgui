package cjgui

import std.collection.*
import std.time.*

enum CjguiWindowInteractionStageResult {
    | Ready(ArrayList<CjguiComposableUiDataTransferBinding>, MonoTime)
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

    init(sceneNodeWriter: CjguiWindowSceneNodeWriter, projectedFocus: CjguiWindowFocusState,
        scenes: CjguiWindowScenePublication, projectionRevisions: CjguiWindowProjectionRevisions,
        dataTransferState: CjguiWindowDataTransferState, diagnostics: CjguiWindowDiagnostics,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        ownerTurns: CjguiWindowOwnerTurns, inputLinkTrace: CjguiWindowInputLinkTracer,
        commandState: CjguiWindowCommandState, windowBackground: CjguiWindowBackgroundState,
        interactionPaint: CjguiWindowInteractionPaint) {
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

    func prepare(paintScene: CjguiComposableUiScene, candidateVersion: Int64, candidateBusinessOwnerRevision: Int64,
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
        return CjguiWindowInteractionStageResult.Ready(interactionDataTransferBindings, stageStarted)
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
