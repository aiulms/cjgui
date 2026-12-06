package cjgui

import std.time.*
import std.env.*
import std.collection.*

/// Stages one candidate's native scene batch and its declarations before selection preparation.
class CjguiWindowSceneBatchPreparation {
    private let instanceToken: Int64
    private let controller: CjguiComposableUiController
    private let diagnostics: CjguiWindowDiagnostics
    private let writer: CjguiWindowSceneNodeWriter
    private let lifetime: CjguiWindowNativeLifetime
    private let focus: CjguiWindowFocusState
    private let bindings: CjguiWindowSemanticBindings
    private let startup: CjguiWindowStartupProgress
    private let outcome: CjguiWindowNativeOutcome

    init(instanceToken: Int64, controller: CjguiComposableUiController,
        diagnostics: CjguiWindowDiagnostics, writer: CjguiWindowSceneNodeWriter,
        lifetime: CjguiWindowNativeLifetime, focus: CjguiWindowFocusState,
        bindings: CjguiWindowSemanticBindings, startup: CjguiWindowStartupProgress,
        outcome: CjguiWindowNativeOutcome) {
        this.instanceToken = instanceToken; this.controller = controller; this.diagnostics = diagnostics
        this.writer = writer; this.lifetime = lifetime; this.focus = focus; this.bindings = bindings
        this.startup = startup; this.outcome = outcome
    }

    private func recordElapsed(started: ?MonoTime): Unit {
        let elapsed = if (let Some(begin) <- started) {
            let value = (MonoTime.now() - begin).toNanoseconds()
            if (value < 0) { 0 } else { value }
        } else { -1 }
        diagnostics.recordNativeStageAndSubmitNanoseconds(elapsed)
    }

    func stage(candidate: CjguiComposableUiPreparedCandidate, nodes: ArrayList<CjguiComposableUiLayoutNode>, resourceCompletionChanged: Bool,
        started: ?MonoTime, configuration: CjguiWindowCandidateConfiguration,
        cancellation: CjguiWindowCandidateCancellation, failure: CjguiWindowProjectionFailure,
        preparation: CjguiWindowPreparationState, turns: CjguiWindowOwnerTurns,
        refresh: CjguiWindowRefreshState, observer: CjguiWindowCandidateObserver,
        transfers: CjguiWindowDataTransferState): Bool {
        if (candidate.nativeStaged) { return true }
        if (!candidate.sceneBatchConfigured) {
            match (configuration.configure(candidate)) {
                case CjguiCandidateConfigurationResult.Ready => ()
                case CjguiCandidateConfigurationResult.Superseded =>
                    if (let Some(status) <- cancellation.cancelSubmitted(candidate, "native_source_superseded")) {
                        return failure.rejectParticipantCandidate(candidate.participant, status,
                            reason: "native_preparation_cancel_failed", selectionTransfer: candidate.selectionTransfer)
                    }
                    return false
                case CjguiCandidateConfigurationResult.Rejected(status) =>
                    recordElapsed(started)
                    return failure.rejectParticipantCandidate(candidate.participant, status, selectionTransfer: candidate.selectionTransfer)
            }
        }
        if (candidate.staging.needsNodes(nodes.size)) {
            let hasOwnerRevision = (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome()
            let (status, refusal) = candidate.staging.sendNext(candidate, writer, sceneBatchChunkNodeLimit(),
                resourceCompletionChanged, diagnostics.sceneWriteTraceEnabled(), instanceToken,
                controller as CjguiComposableUiTextPointerRegionProvider, lifetime, focus, bindings, startup, outcome, hasOwnerRevision)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                recordElapsed(started)
                return failure.rejectParticipantCandidate(candidate.participant, status,
                    selectionTransfer: candidate.selectionTransfer, reason: refusal)
            }
            if (candidate.staging.needsNodes(nodes.size)) {
                preparation.retainPending(candidate, turns, lifetime, refresh, observer,
                    "refresh_preparing_scene_batch", "scene_batch_progress")
                return false
            }
        }
        let status = configuration.stageBindings(candidate, transfers)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            recordElapsed(started)
            return failure.rejectParticipantCandidate(candidate.participant, status, selectionTransfer: candidate.selectionTransfer)
        }
        return true
    }
    /// Finishes the selection-bound command menu before reserving the drawable.
    /// Reads the budget again at the same boundaries as the window path.
    func prepareMenuAndDrawable(candidate: CjguiComposableUiPreparedCandidate,
        turns: CjguiWindowOwnerTurns, preparation: CjguiWindowPreparationState,
        refresh: CjguiWindowRefreshState, observer: CjguiWindowCandidateObserver,
        nativePreparation: CjguiWindowNativePreparationFlow, commands: CjguiWindowCommandState,
        configuration: CjguiWindowCandidateConfiguration, cancellation: CjguiWindowCandidateCancellation,
        failure: CjguiWindowProjectionFailure): Bool {
        let useOwnedPreparation = if (let Some(budget) <- turns.budget) {
            internalRendererUsesOwnedPreparationOperations() && budget.isActive()
        } else { false }
        if (candidate.selectionTransfer.isSome()) {
            if (useOwnedPreparation) {
                if (let Some(budget) <- turns.budget) {
                    let progress = nativePreparation.advanceCommandMenu(candidate, budget,
                        selectionBinding: Some(candidate.bindingEpoch + 1u64))
                    if (progress == 0) {
                        preparation.retainNativeCandidate(candidate)
                        let _ = budget.retainPreparedOwner(lifetime.sessionToken)
                        refresh.retainFor("refresh_preparing_command_binding")
                        observer.recordCandidateLifecycle("retain", "candidate_command_binding_preparation")
                        return false
                    }
                    if (progress != 1) {
                        let _ = failure.rejectParticipantCandidate(candidate.participant, outcome.status,
                            selectionTransfer: candidate.selectionTransfer, reason: "candidate_command_binding_prepare")
                        return false
                    }
                    candidate.packet.stagePendingMenuBindings(commands)
                    outcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
                }
            } else {
                outcome.recordStatus(commands.stageNativeCommandMenu(candidate.commands, UInt64(candidate.paintScene.version),
                    candidate.packet.inputScopes, candidate.paintScene, true, candidate.businessOwnerRevision,
                    selectionBinding: Some(candidate.bindingEpoch + 1u64)))
            }
            if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
                let _ = failure.rejectParticipantCandidate(candidate.participant, outcome.status,
                    selectionTransfer: candidate.selectionTransfer, reason: "candidate_command_binding_stage")
                return false
            }
        }
        let (status, ready) = configuration.reserveDrawable(candidate, useOwnedPreparation)
        outcome.recordStatus(status)
        if (status == CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
            if (let Some(cancelStatus) <- cancellation.cancelSubmitted(candidate, "drawable_basis_superseded")) {
                let _ = failure.rejectParticipantCandidate(candidate.participant, cancelStatus,
                    reason: "native_preparation_cancel_failed", selectionTransfer: candidate.selectionTransfer)
            }
            return false
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            if (getVariable("CJGUI_PREPARE_FAILURE_TRACE").isSome()) {
                println("CJGUI_DRAWABLE_PREPARATION_FAILURE status=${status} " +
                    "preparation=${candidate.preparationId} " +
                    "scene=${candidate.paintScene.version} sync_fallback=${candidate.packet.syncFallback}")
            }
            let _ = failure.rejectParticipantCandidate(candidate.participant, status,
                selectionTransfer: candidate.selectionTransfer, reason: "drawable_preparation_failed")
            return false
        }
        if (!ready) {
            preparation.retainPending(candidate, turns, lifetime, refresh, observer,
                "refresh_preparing_drawable", "drawable_resource_preparation")
            return false
        }
        return true
    }


    func beginCandidateStage(candidate: CjguiComposableUiPreparedCandidate, views: CjguiWindowViewState,
        revisions: CjguiWindowProjectionRevisions, failure: CjguiWindowProjectionFailure): Bool {
        if (!views.canCommitStagedSceneViewports()) {
            if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) {
                candidate.packet.cancelNativeWithOutcome(candidate, outcome)
            }
            return failure.rejectParticipantCandidate(candidate.participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                selectionTransfer: candidate.selectionTransfer, reason: "scroll_origin_anchor_superseded")
        }
        revisions.recordIssuedVersion(candidate.paintScene.version)
        return true
    }

    func preparePresentation(candidate: CjguiComposableUiPreparedCandidate, caret: CjguiWindowCaretInput,
        views: CjguiWindowViewState, failure: CjguiWindowProjectionFailure): Bool {
        let paintPublication: ?CjguiInstalledSelectionCompletion = if (candidate.selectionTransfer.isNone()) {
            candidate.selectionPaint
        } else { None }
        if (let Some(publication) <- paintPublication) {
            outcome.recordStatus(internalRendererStageSelectionPaint(publication, UInt64(candidate.paintScene.version)))
            if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
                return failure.rejectParticipantCandidate(candidate.participant, outcome.status,
                    selectionTransfer: candidate.selectionTransfer, reason: "selection_paint_publication_superseded")
            }
        }
        if (candidate.packet.syncFallback || !candidate.packet.nativeBegun) {
            outcome.recordStatus(cjguiCandidateStageCandidateCaret(candidate, 0u64, instanceToken))
            if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
                return failure.rejectParticipantCandidate(candidate.participant, outcome.status,
                    selectionTransfer: candidate.selectionTransfer, reason: "candidate_caret_stale")
            }
        }
        startup.recordPhase("native_present")
        if (!caret.residentSourceCandidateStillCurrent(candidate)) {
            return failure.rejectParticipantCandidate(candidate.participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                selectionTransfer: candidate.selectionTransfer, reason: "resident_source_superseded")
        }
        if (!views.canCommitStagedSceneViewports()) {
            return failure.rejectParticipantCandidate(candidate.participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                selectionTransfer: candidate.selectionTransfer, reason: "scroll_origin_anchor_superseded")
        }
        return true
    }

    func settleSubmittedFrame(candidate: CjguiComposableUiPreparedCandidate, stageStarted: ?MonoTime,
        status: Int32, ticketId: UInt64, observer: CjguiWindowCandidateObserver,
        metrics: CjguiWindowPassMetrics, preparation: CjguiWindowPreparationState,
        settlement: CjguiWindowPresentSettlement, cancellation: CjguiWindowCandidateCancellation,
        failure: CjguiWindowProjectionFailure): Bool {
        if (candidate.packet.syncFallback) { observer.traceFallbackCandidate(9u32, status, candidate, 0u64) }
        let elapsed = if (let Some(begin) <- stageStarted) {
            let value = (MonoTime.now() - begin).toNanoseconds()
            if (value < 0) { 0 } else { value }
        } else { -1 }
        metrics.setLastStageAndSubmitElapsedMs(if (elapsed >= 0) { elapsed / 1000000 } else { -1 })
        diagnostics.recordNativeStageAndSubmitNanoseconds(elapsed)
        outcome.recordStatus(status)
        if (outcome.status == CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING) {
            preparation.retainNativeCandidate(candidate)
            observer.recordCandidateLifecycle("retain", "original_A_input")
            return false
        }
        if (outcome.status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
            let _ = settlement.retainFullCandidate(candidate, ticketId)
            return false
        }
        if (outcome.status != CJGUI_INTERNAL_RENDERER_OK && outcome.status != CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            if (outcome.status == CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE) {
                if (getVariable("CJGUI_DRAWABLE_RESIZE_TRACE").isSome() ||
                    getVariable("CJGUI_DRAWABLE_RESIZE_PROBE").isSome()) {
                    println("CJGUI_DRAWABLE_RESIZE CORE_REFUSAL status=${status} " +
                        "prelude=${candidate.packet.preludeProgress()} preparation=${candidate.preparationId} " +
                        "cangjie_accepted=${candidate.previousScene.version} candidate=${candidate.paintScene.version}")
                }
                if (let Some(cancelStatus) <- cancellation.cancelSubmitted(candidate, "drawable_unavailable")) {
                    return failure.rejectParticipantCandidate(candidate.participant, cancelStatus,
                        reason: "native_preparation_cancel_failed", selectionTransfer: candidate.selectionTransfer)
                }
                return false
            }
            let _ = failure.rejectParticipantCandidate(candidate.participant, outcome.status,
                selectionTransfer: candidate.selectionTransfer, reason: "present_settlement_rejected",
                terminalPresentRejected: true)
            return false
        }
        return true
    }

}
