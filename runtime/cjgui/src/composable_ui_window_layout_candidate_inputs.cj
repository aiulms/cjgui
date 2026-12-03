package cjgui

import std.collection.*
import std.time.*

/// Prepares candidate identity and external input declarations in layout order.
class CjguiWindowLayoutCandidateInputs {
    private let controller: CjguiComposableUiController
    private let registry: CjguiComposableUiIdentityRegistry
    private let diagnostics: CjguiWindowDiagnostics
    private let startup: CjguiWindowStartupProgress
    private let commands: CjguiWindowCommandState
    private let modal: CjguiWindowModalFocus
    private let transfers: CjguiWindowDataTransferState
    private let failure: CjguiWindowProjectionFailure

    init(controller: CjguiComposableUiController, registry: CjguiComposableUiIdentityRegistry,
        diagnostics: CjguiWindowDiagnostics, startup: CjguiWindowStartupProgress,
        commands: CjguiWindowCommandState, modal: CjguiWindowModalFocus,
        transfers: CjguiWindowDataTransferState, failure: CjguiWindowProjectionFailure) {
        this.controller = controller; this.registry = registry; this.diagnostics = diagnostics; this.startup = startup
        this.commands = commands; this.modal = modal; this.transfers = transfers; this.failure = failure
    }

    func prepare(root: CjguiComposableUiNode, scene: CjguiComposableUiScene, paintScene: CjguiComposableUiScene,
        frozenCommands: ?ArrayList<CjguiComposableUiCommand>, participant: ?CjguiComposableUiSceneRefreshParticipant,
        ownerRevision: Int64): ?(CjguiComposableUiNativeInputScopeTable, ArrayList<CjguiComposableUiCommand>,
            ArrayList<CjguiComposableUiDataTransferBinding>, Int64) {
        let inputScopes = cjguiNativeInputScopesFor(paintScene)
        let started: ?MonoTime = if (diagnostics.timingEnabled()) { Some(MonoTime.now()) } else { None }
        startup.recordPhase("identity_prepare")
        let prepared = registry.prepareCandidate()
        let elapsed = if (let Some(begin) <- started) {
            let nanos = (MonoTime.now() - begin).toNanoseconds()
            if (nanos < 0) { 0 } else { nanos }
        } else { -1 }
        diagnostics.recordIdentityCandidatePrepareNanoseconds(elapsed)
        if (!prepared) {
            let issue = registry.lastIssue()
            if (let Some(value) <- participant) { value.rollbackSceneRefresh(issue) }
            registry.rollbackCandidate()
            let _ = failure.noteIdentityRefreshFailure(issue)
            return None
        }
        let candidateCommands = match (commands.collectCandidateCommands(frozenCommands, participant, scene, diagnostics, startup)) {
            case Some(value) => value
            case None =>
                let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "candidate_commands_invalid")
                return None
        }
        modal.rememberModalReturnPosition(root)
        startup.recordPhase("data_transfer_bindings")
        let candidateTransfers = match (transfers.bindingsFor(paintScene, controller)) {
            case Some(value) => value
            case None =>
                let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "data_transfer_bindings_invalid")
                return None
        }
        let candidateRevision = if (ownerRevision == cjguiCurrentBusinessOwnerRevision(controller)) { ownerRevision } else { -1 }
        return Some((inputScopes, candidateCommands, candidateTransfers, candidateRevision))
    }
}
