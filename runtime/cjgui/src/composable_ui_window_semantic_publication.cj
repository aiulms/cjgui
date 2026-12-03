package cjgui

import std.collection.*

/// Publishes the already-admitted semantic candidate after the host marks it irreversible.
class CjguiWindowSemanticPublication {
    private let registry: CjguiComposableUiIdentityRegistry
    private let navigation: CjguiWindowFocusNavigation
    private let refresh: CjguiWindowProjectionRefresh
    private let scenes: CjguiWindowScenePublication
    private let revisions: CjguiWindowProjectionRevisions
    private let commands: CjguiWindowCommandState
    private let selection: CjguiWindowCandidateSelectionState
    private let transfers: CjguiWindowDataTransferState
    private let ledger: CjguiComposableUiTransferLedger
    private let lifetime: CjguiWindowNativeLifetime
    private let effects: CjguiWindowDisplayProgressState

    init(registry: CjguiComposableUiIdentityRegistry, navigation: CjguiWindowFocusNavigation,
        refresh: CjguiWindowProjectionRefresh, scenes: CjguiWindowScenePublication,
        revisions: CjguiWindowProjectionRevisions, commands: CjguiWindowCommandState,
        selection: CjguiWindowCandidateSelectionState, transfers: CjguiWindowDataTransferState,
        ledger: CjguiComposableUiTransferLedger, lifetime: CjguiWindowNativeLifetime,
        effects: CjguiWindowDisplayProgressState) {
        this.registry = registry; this.navigation = navigation; this.refresh = refresh; this.scenes = scenes
        this.revisions = revisions; this.commands = commands; this.selection = selection; this.transfers = transfers
        this.ledger = ledger; this.lifetime = lifetime; this.effects = effects
    }

    func publish(root: CjguiComposableUiNode, paintScene: CjguiComposableUiScene, candidateVersion: Int64,
        participant: ?CjguiComposableUiSceneRefreshParticipant, candidateCommands: ArrayList<CjguiComposableUiCommand>,
        candidateSelection: ?CjguiCandidateSelectionDeclaration,
        candidateTransfers: ArrayList<CjguiComposableUiDataTransferBinding>): Unit {
        registry.commitCandidate()
        navigation.flushPendingScopedFocus(refresh)
        navigation.flushPendingSemanticFocus(refresh)
        if (!CjguiComposableUiProjectionComparison.sameComponentTree(scenes.root, root)) {
            revisions.recordIssuedVersion(candidateVersion)
            scenes.publishRendered(root, paintScene)
        }
        if (let Some(value) <- participant) { value.commitSceneRefresh() }
        commands.replaceCommandBindings(candidateCommands)
        selection.publish(candidateSelection)
        transfers.replaceBindings(candidateTransfers)
        ledger.settleTransferSceneReceipts(lifetime.windowIdentity, candidateTransfers, scenes.rendered.version,
            effects.submittedFrameIndex)
    }
}
