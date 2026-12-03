package cjgui

import std.time.*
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
}
