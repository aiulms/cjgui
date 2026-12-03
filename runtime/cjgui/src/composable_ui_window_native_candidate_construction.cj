package cjgui

import std.collection.*

/// Freezes one native candidate after the semantic-only route has declined it.
class CjguiWindowNativeCandidateConstruction {
    private let views: CjguiWindowViewState
    private let restoration: CjguiWindowSelectionRestoreLifecycle
    private let binding: CjguiWindowTextBinding
    private let scenes: CjguiWindowScenePublication
    private let refresh: CjguiWindowRefreshState
    private let lifetime: CjguiWindowNativeLifetime
    private let focus: CjguiWindowFocusState
    private let inputTrace: CjguiWindowInputLinkTracer

    init(views: CjguiWindowViewState, restoration: CjguiWindowSelectionRestoreLifecycle,
        binding: CjguiWindowTextBinding, scenes: CjguiWindowScenePublication, refresh: CjguiWindowRefreshState,
        lifetime: CjguiWindowNativeLifetime, focus: CjguiWindowFocusState, inputTrace: CjguiWindowInputLinkTracer) {
        this.views = views; this.restoration = restoration; this.binding = binding; this.scenes = scenes
        this.refresh = refresh; this.lifetime = lifetime; this.focus = focus; this.inputTrace = inputTrace
    }

    func prepare(root: CjguiComposableUiNode, paintScene: CjguiComposableUiScene,
        participant: ?CjguiComposableUiSceneRefreshParticipant, viewport: InternalRendererViewportResult,
        versions: (Int64, Int64, ?Int64), commands: ArrayList<CjguiComposableUiCommand>,
        transfers: ArrayList<CjguiComposableUiDataTransferBinding>, background: (String, UInt32),
        nodes: ArrayList<CjguiComposableUiLayoutNode>, scopes: CjguiComposableUiNativeInputScopeTable,
        selection: (?CjguiInstalledSelectionCompletion, ?CjguiCandidateSelectionDeclaration, ?CjguiSelectionGeometryRequest)):
        CjguiComposableUiPreparedCandidate {
        let viewportBases = ArrayList<CjguiStaticLayoutViewportBasis>()
        views.collectStaticLayoutViewportBases(root, viewportBases)
        restoration.coordinateOwnedModalReturnSelection(root, paintScene)
        let selectionBasis: ?CjguiTextSelectionTicket = if (let Some(session) <- binding.session) {
            if (session.isBound() && !session.hasComposition() && !session.awaitingCalibration()) {
                Some(session.freezeSelectionTicket())
            } else { None }
        } else { None }
        let candidate = CjguiComposableUiPreparedCandidate(participant, root, paintScene, scenes.input,
            versions[0], versions[1], viewport, commands, transfers, background[0], background[1],
            refresh.epoch, lifetime.sessionToken, binding.nativeEpoch, (focus.nodeId, focus.resourceId, focus.nodeKind),
            nodes, scenes.input.nodes(), scopes, selectionBasis, viewportBases, selectionPaint: selection[0],
            candidateSelection: selection[1], selectionObservation: selection[2], preparationDependency: versions[2])
        if (inputTrace.isActive()) {
            inputTrace.trace("candidate_create", "window=${lifetime.windowIdentity} preparation=${candidate.preparationId} " +
                "request_epoch=${candidate.requestEpoch} base_scene=${candidate.previousScene.version} " +
                "target_scene=${candidate.paintScene.version}", lifetime.sessionToken)
        }
        return candidate
    }
    /// Completes modal ownership and retains only this candidate if the turn yields.
    func admit(candidate: CjguiComposableUiPreparedCandidate, modalFocus: CjguiWindowModalFocus,
        modalReturns: CjguiWindowModalReturn, failure: CjguiWindowProjectionFailure,
        preparation: CjguiWindowPreparationState, turns: CjguiWindowOwnerTurns,
        observer: CjguiWindowCandidateObserver): Bool {
        candidate.modalReturn = modalFocus.prepareCandidateModalReturn(candidate.root, candidate.paintScene, candidate.preparationId)
        if (candidate.modalReturn.isNone() && modalReturns.pendingExit() != 0u64 &&
            cjguiTopModalFocusLayer(candidate.root).isNone()) {
            modalReturns.terminateExit("modal_exit_return_unavailable", lifetime.sessionToken)
        }
        if (let Some(intent) <- candidate.modalReturn) {
            if (intent.refusal.size > 0) {
                restoration.terminateModalCandidate(intent, intent.refusal)
                return failure.rejectParticipantCandidate(candidate.participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                    reason: intent.refusal, selectionTransfer: candidate.selectionTransfer)
            }
        }
        match (preparation.retainCandidateForOwnerTurn(candidate, turns, lifetime, observer, refresh)) {
            case CjguiCandidateOwnerAdmission.Direct => return true
            case CjguiCandidateOwnerAdmission.Retained => return false
            case CjguiCandidateOwnerAdmission.CapacityRefused =>
                return failure.rejectParticipantCandidate(candidate.participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "owner_preparation_capacity")
        }
    }

}
