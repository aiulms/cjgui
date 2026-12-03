package cjgui

import std.collection.*
import std.time.*

/// Decides whether the current candidate can publish without a native frame.
class CjguiWindowSemanticEligibility {
    private let revisions: CjguiWindowProjectionRevisions
    private let scenes: CjguiWindowScenePublication
    private let diagnostics: CjguiWindowDiagnostics
    private let selectionState: CjguiWindowCandidateSelectionState
    private let selectionGeometry: CjguiWindowSelectionGeometryState
    private let basis: CjguiWindowCandidateBasis
    private let transfer: CjguiWindowSelectionTransfer
    private let binding: CjguiWindowTextBinding
    private let installedSource: CjguiWindowInstalledSource
    private let background: CjguiWindowBackgroundState
    private let dataTransfers: CjguiWindowDataTransferState

    init(revisions: CjguiWindowProjectionRevisions, scenes: CjguiWindowScenePublication,
        diagnostics: CjguiWindowDiagnostics, selectionState: CjguiWindowCandidateSelectionState,
        selectionGeometry: CjguiWindowSelectionGeometryState, basis: CjguiWindowCandidateBasis,
        transfer: CjguiWindowSelectionTransfer, binding: CjguiWindowTextBinding,
        installedSource: CjguiWindowInstalledSource, background: CjguiWindowBackgroundState,
        dataTransfers: CjguiWindowDataTransferState) {
        this.revisions = revisions; this.scenes = scenes; this.diagnostics = diagnostics
        this.selectionState = selectionState; this.selectionGeometry = selectionGeometry; this.basis = basis
        this.transfer = transfer; this.binding = binding; this.installedSource = installedSource
        this.background = background; this.dataTransfers = dataTransfers
    }

    func allows(paintScene: CjguiComposableUiScene, viewport: InternalRendererViewportResult,
        ownerRevision: Int64, selection: ?CjguiCandidateSelectionDeclaration,
        observation: ?CjguiSelectionGeometryRequest, backgroundToken: String, backgroundScheme: UInt32,
        bindings: ArrayList<CjguiComposableUiDataTransferBinding>): Bool {
        let resourceChanged = viewport.resourceCompletionVersion != revisions.acceptedResourceCompletion
        let geometryChanged = viewport.resizeVersion != revisions.acceptedResizeVersion
        let started: ?MonoTime = if (diagnostics.timingEnabled()) { Some(MonoTime.now()) } else { None }
        let matchesScene = cjguiSameRenderedScene(scenes.rendered, paintScene)
        let elapsed = if (let Some(begin) <- started) {
            let value = (MonoTime.now() - begin).toNanoseconds()
            if (value < 0) { 0 } else { value }
        } else { -1 }
        diagnostics.recordSameSceneComparisonNanoseconds(elapsed)
        let matchesSelection = selectionState.matchesAccepted(selection) &&
            cjguiSelectionGeometryCanReuse(selectionGeometry.currentRequest(), observation)
        let ownerNeedsNative = basis.semanticOwnerNeedsNative(revisions, ownerRevision)
        let focusNeedsNative = basis.semanticFocusNeedsNative(paintScene)
        let selectionNeedsNative = match (transfer.active()) {
            case Some(proof) => proof.active &&
                proof.candidate.targetSceneVersion == UInt64(scenes.input.version) &&
                proof.receipt.sceneVersion == proof.candidate.targetSceneVersion &&
                proof.receipt.bindingEpoch == binding.nativeEpoch &&
                installedSource.generation() != 0u64 &&
                installedSource.generation() == proof.candidate.sourceRendererSessionGeneration
            case None => false
        }
        return !resourceChanged && !geometryChanged && basis.semanticTailAllows(paintScene, matchesScene,
            matchesSelection, ownerNeedsNative, focusNeedsNative, selectionNeedsNative,
            background, backgroundToken, backgroundScheme, dataTransfers, bindings)
    }
}
