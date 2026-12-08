package cjgui

import std.collection.*
import std.env.*

// Accepted focus and modal-return rules. Layer focus owns the accepted scope
// stack; the modal return carries the request and its terminal receipt.

/// The one identity comparison a modal or page bookmark must pass before the
/// window may hand the remembered editor the keyboard. `windowSession` is the
/// allocating window's own session token, so a bookmark from another window,
/// or from an earlier session of this one, never matches an accepted node.
func cjguiModalBookmarkMatches(windowSession: String, bookmark: CjguiComposableUiPageFocusBookmark,
    node: CjguiComposableUiLayoutNode): Bool {
    return bookmark.windowSession == windowSession && bookmark.nodeId == node.nodeId &&
        bookmark.resourceId == node.resourceId && bookmark.nodeKind == node.nodeKind &&
        bookmark.semanticId == node.semanticId && bookmark.semanticIncarnation == node.semanticIncarnation &&
        bookmark.fieldId == node.fieldId && bookmark.operationResourceId == node.operationResourceId &&
        bookmark.operationActionName == node.operationActionName
}

/// The text editor a closing non-modal layer should hand the keyboard to: the
/// field the person focused while the layer was open when it still exists in
/// the scene, otherwise the editor the layer displaced when it opened. A menu
/// that focuses its own text field would otherwise replace the page bookmark
/// with a node that disappears together with the layer.
func cjguiReturnTextBookmark(root: CjguiComposableUiNode, scene: CjguiComposableUiScene,
    layerId: String, lastBookmark: ?CjguiComposableUiPageFocusBookmark,
    layerFocus: CjguiWindowLayerFocus, windowSession: String): ?CjguiComposableUiPageFocusBookmark {
    var candidates = ArrayList<CjguiComposableUiPageFocusBookmark>()
    if (let Some(bookmark) <- lastBookmark) { candidates.add(bookmark) }
    if (let Some(bookmark) <- layerFocus.displacedBookmark(layerId)) { candidates.add(bookmark) }
    for (bookmark in candidates) {
        if (!cjguiFocusTreeContainsNode(root, bookmark.nodeId)) { continue }
        let node = scene.nodeForId(bookmark.nodeId)
        if (cjguiModalBookmarkMatches(windowSession, bookmark, node) && node.canReceiveFocus() &&
            cjguiEditableTextFocusKind(node.nodeKind)) {
            return Some(bookmark)
        }
    }
    return None
}

/// Whether a remembered bookmark still names the live accepted editor of the
/// scene the window would return the keyboard to right now.
func cjguiLiveTextBookmark(bookmark: CjguiComposableUiPageFocusBookmark, root: CjguiComposableUiNode,
    scene: CjguiComposableUiScene, windowSession: String): Bool {
    if (!cjguiFocusTreeContainsNode(root, bookmark.nodeId)) { return false }
    let node = scene.nodeForId(bookmark.nodeId)
    return cjguiModalBookmarkMatches(windowSession, bookmark, node) && node.canReceiveFocus() &&
        cjguiEditableTextFocusKind(node.nodeKind)
}

/// One accepted focus target and the refusal token that explains its absence.
/// `failure` is empty exactly when `node` passed the window's accepted-scene
/// validation; the window writes the token to `lastNativeFailure` itself.
struct CjguiFocusTargetPlan {
    let node: CjguiComposableUiLayoutNode
    let failure: String

    init(node: CjguiComposableUiLayoutNode, failure: String) {
        this.node = node
        this.failure = failure
    }
}

/// Validate the accepted node one explicit focus entry names. A vanished or
/// non-focusable row keeps the caller's own refusal token, which stays distinct
/// per entry so the existing diagnostics are unchanged.
func cjguiFocusTargetPlan(scene: CjguiComposableUiScene, nodeId: Int64,
    missingFailure!: String): CjguiFocusTargetPlan {
    let node = scene.nodeForId(nodeId)
    if (node.nodeId != nodeId || !node.canReceiveFocus()) {
        return CjguiFocusTargetPlan(node, missingFailure)
    }
    return CjguiFocusTargetPlan(node, "")
}

/// The first focusable row named by a semantic focus request.
func cjguiSemanticFocusTarget(scene: CjguiComposableUiScene,
    semanticId: String): ?CjguiComposableUiLayoutNode {
    for (node in scene.nodes()) {
        if (node.semanticId == semanticId && node.canReceiveFocus()) { return Some(node) }
    }
    return None
}

/// The accepted node id a scoped declaration names right now, or a negative id
/// while the scene that materializes it has not been accepted yet.
func cjguiScopedFocusNodeId(registry: CjguiComposableUiIdentityRegistry,
    scope: CjguiComposableUiIdentityScope, localKey: String): Int64 {
    return registry.acceptedNodeIdForReference(CjguiComposableUiNodeReference.scoped(scope, localKey))
}

/// Keep the SAME accepted request for the commit that reveals or materializes
/// the row. The reveal commit, not the request, owns the actual focus.
func cjguiRememberScopedFocus(projectionRefresh: CjguiWindowProjectionRefresh, requests: CjguiWindowFocusRequests,
    scope: CjguiComposableUiIdentityScope, localKey: String, refresh!: Bool = false): Unit {
    requests.rememberScopedFocus(scope, localKey)
    if (refresh) { projectionRefresh.request() }
}

/// Remember one accepted focus target for the commit that makes it reachable,
/// then request that commit. Every deferred entry uses the same sequence so a
/// reveal and a scene refresh cannot be ordered differently per caller.
func cjguiRememberDeferredFocus(projectionRefresh: CjguiWindowProjectionRefresh, requests: CjguiWindowFocusRequests,
    node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64, fresh!: Bool = false): Unit {
    requests.rememberSemanticFocus(node, bindingEpoch, fresh: fresh)
    requests.clearScopedFocus()
    projectionRefresh.request()
}

/// Validate one accepted node's visible geometry for the native focus entry.
/// Focus must use the same accepted visual geometry as reveal, hit and AX: a
/// child can move independently of the owner of each clip, so the visible
/// intersection is computed from the accepted geometry and the node's own clip
/// constraints. A fully clipped target would receive a keyboard it cannot show.
func cjguiProjectedFocusGeometryFailure(scene: CjguiComposableUiScene,
    node: CjguiComposableUiLayoutNode): String {
    let geometry = match (scene.visualGeometryForId(node.nodeId)) {
        case Some(value) => value
        case None => return "focus_target_geometry_unavailable"
    }
    let constraints = node.clipConstraints()
    if (constraints.size != geometry.clipCount()) {
        return "focus_target_geometry_unavailable"
    }
    let bounds = geometry.visualBounds(node.bounds)
    var left = bounds.x
    var top = bounds.y
    var right = bounds.x + bounds.width
    var bottom = bounds.y + bounds.height
    var clipIndex: Int64 = 0
    while (clipIndex < constraints.size) {
        let clip = geometry.visualClipAt(constraints, clipIndex)
        if (clip.x > left) { left = clip.x }
        if (clip.y > top) { top = clip.y }
        if (clip.x + clip.width < right) { right = clip.x + clip.width }
        if (clip.y + clip.height < bottom) { bottom = clip.y + clip.height }
        clipIndex += 1
    }
    if (right <= left || bottom <= top) {
        return "focus_target_fully_clipped"
    }
    return ""
}

/// The diagnostic token for one refused native focus entry. A retryable
/// renderer refusal stays distinguishable from a terminal one, because only the
/// retryable case may be remembered for the next commit.
func cjguiFocusNativeFailureName(status: Int32): String {
    return if (cjguiFocusNativeFailureIsRetryable(status)) {
        "focus_native_unavailable"
    } else {
        "focus_native_terminal"
    }
}

/// Coordinates an accepted layer transition and its native focus return. The
/// accepted layer stack and the matching return/request each keep their own
/// storage. Receipt validation and fallback always run at their original
/// boundary, before later input can borrow the proposed target.
class CjguiWindowModalFocus {
    private let modalReturns: CjguiWindowModalReturn
    private let layerFocus: CjguiWindowLayerFocus
    private let scenes: CjguiWindowScenePublication
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let projectedFocus: CjguiWindowFocusState
    private let pageFocus: CjguiWindowPageFocus
    private let focusRegistration: CjguiWindowFocusRegistration
    private let focusNavigation: CjguiWindowFocusNavigation
    private let focusPublication: CjguiWindowFocusPublication
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let selectionCompletionPublication: CjguiSelectionCompletionPublication
    private let projectionRefresh: CjguiWindowProjectionRefresh

    init(modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
        scenes: CjguiWindowScenePublication,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        projectedFocus: CjguiWindowFocusState, pageFocus: CjguiWindowPageFocus,
        focusRegistration: CjguiWindowFocusRegistration, focusNavigation: CjguiWindowFocusNavigation,
        focusPublication: CjguiWindowFocusPublication, selectionRestore: CjguiWindowSelectionRestoreState,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle,
        selectionCompletionPublication: CjguiSelectionCompletionPublication,
        projectionRefresh: CjguiWindowProjectionRefresh) {
        this.modalReturns = modalReturns
        this.layerFocus = layerFocus
        this.scenes = scenes
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.projectedFocus = projectedFocus
        this.pageFocus = pageFocus
        this.focusRegistration = focusRegistration
        this.focusNavigation = focusNavigation
        this.focusPublication = focusPublication
        this.selectionRestore = selectionRestore
        this.selectionRestoration = selectionRestoration
        this.selectionCompletionPublication = selectionCompletionPublication
        this.projectionRefresh = projectionRefresh
    }

    /// Stages the candidate's modal return at the native submission boundary.
    func stageCandidateReturn(candidate: CjguiComposableUiPreparedCandidate, failure: CjguiWindowProjectionFailure,
        contextMenu: CjguiWindowContextMenu): Bool {
        if (let Some(intent) <- candidate.modalReturn) {
            if (getVariable("CJGUI_MODAL_RETURN_TRACE").isSome()) {
                println("CJGUI_MODAL_SUBMIT request=${intent.request} scene=${intent.scene} refusal=${intent.refusal} current=${this.candidateIsCurrent(intent)}")
            }
            if (intent.refusal.size > 0 || !this.candidateIsCurrent(intent)) {
                return failure.rejectParticipantCandidate(candidate.participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                    reason: if (intent.refusal.size > 0) { intent.refusal } else { "modal_return_superseded" },
                    selectionTransfer: candidate.selectionTransfer)
            }
            // The normal candidate transfer still has to pass native
            // installation and return its own receipt. Staging the previous
            // menu anchor as another focus owner would overwrite that transfer.
            intent.contextMenuSelectionTransfer = contextMenu.selectionClosingTransfer(candidate)
            if (intent.contextMenuSelectionTransfer != 0u64) { return true }
            nativeOutcome.recordStatus(internalRendererStageModalReturn(nativeLifetime.sessionToken,
                intent.wire(candidate.preparationId), if (intent.focusMode == 4u64) { "" } else { intent.target.value }))
            if (nativeOutcome.status != CJGUI_INTERNAL_RENDERER_OK) {
                return failure.rejectParticipantCandidate(candidate.participant, nativeOutcome.status,
                    reason: "modal_return_prepare_refused", selectionTransfer: candidate.selectionTransfer)
            }
        }
        return true
    }

    func updateAcceptedLayers(root: CjguiComposableUiNode,
        modalReturn!: ?CjguiCandidateModalReturn = None, focusAlreadyChosen!: Bool = false,
        installedSelection!: ?CjguiInstalledSelectionCompletion = None): Unit {
        let traceTransition = modalReturns.traceEnabled() &&
            (layerFocus.modalLayerId().size > 0 || cjguiTopModalFocusLayer(root).isSome())
        if (traceTransition) { selectionRestoration.traceModalCandidate("update_modal_before", root, scenes.input) }
        let visibleLayers = ArrayList<CjguiComposableUiNode>()
        cjguiCollectFocusLayers(root, visibleLayers)
        let layersChanged = !layerFocus.matchesAcceptedLayers(visibleLayers)
        var didSetFocus = focusAlreadyChosen
        // The text editor a layer that opens in this acceptance starts on.
        var openedEditorFocus: Int64 = -1
        var attemptedReturn = false
        if (let Some(intent) <- modalReturn) {
            attemptedReturn = true
            let acceptedReturn = this.consumeCandidateModalReturn(intent, installedSelection: installedSelection)
            didSetFocus = didSetFocus || acceptedReturn
        }
        match (layerFocus.updateModal(cjguiTopModalFocusLayer(root), acceptedScene: Some(scenes.input))) {
            case CjguiWindowModalFocusChange.Enter(initialNodeId) =>
                if (!didSetFocus && initialNodeId >= 0) {
                    didSetFocus = focusNavigation.focusLayerInitialNode(initialNodeId, projectionRefresh)
                    if (didSetFocus) { openedEditorFocus = initialNodeId }
                }
            case CjguiWindowModalFocusChange.Leave(restoreNodeId) =>
                if (restoreNodeId >= 0) {
                    // A source editor must reinstall its prior owner choice
                    // after the modal query proxy has displaced it.
                    attemptedReturn = true
                    if (!didSetFocus) {
                        didSetFocus = if (let Some(intent) <- modalReturn) {
                            this.consumeCandidateModalReturn(intent, installedSelection: installedSelection)
                        } else { this.restoreModalReturnPosition(restoreNodeId) }
                    }
                }
            case CjguiWindowModalFocusChange.Unchanged => ()
        }
        if (!didSetFocus && !attemptedReturn) {
            let (restoreNodeId, textBookmark) = layerFocus.focusAfterLayerClose(visibleLayers, root,
                scenes.input, pageFocus.lastTextBookmark(), focusPublication)
            if (let Some(bookmark) <- textBookmark) { modalReturns.rememberTextBookmark(Some(bookmark)) }
            if (restoreNodeId >= 0) { didSetFocus = this.restoreModalReturnPosition(restoreNodeId) }
        }
        if (!didSetFocus) {
            let nodeId = layerFocus.focusAfterLayerOpen(visibleLayers, scenes.rendered, pageFocus.lastTextBookmark())
            if (nodeId >= 0) {
                didSetFocus = focusNavigation.focusLayerInitialNode(nodeId, projectionRefresh)
                if (didSetFocus) { openedEditorFocus = nodeId }
            }
        }
        // Requests signed before this layer opened wait behind its editor.
        selectionRestoration.noteOpenedLayerFocus(openedEditorFocus)
        if (layerFocus.modalLayerId() == "") {
            modalReturns.clearSelectionCoordinates()
            if (didSetFocus) { modalReturns.rememberTextBookmark(None) }
        }
        if (let Some(bookmark) <- modalReturns.textBookmark()) {
            if (!focusPublication.modalBookmarkMatches(bookmark, scenes.input.nodeForId(bookmark.nodeId))) {
                modalReturns.rememberTextBookmark(None)
            }
        }
        // The accepted transition captures the editor bookmark the open
        // displaced, so an Escape/outside dismissal restores that exact
        // selection rather than the layer's own initial text field.
        layerFocus.acceptLayers(visibleLayers, scenes.rendered,
            returnBookmark: pageFocus.lastTextBookmark())
        if (layersChanged) {
            focusPublication.recordInteraction()
        }
        if (traceTransition) { selectionRestoration.traceModalReturn("update_modal_after",
            "attempted=${attemptedReturn} did_focus=${didSetFocus} layers=${layerFocus.acceptedLayerCount()}") }
    }

    private func consumeCandidateModalReturn(intent: CjguiCandidateModalReturn,
        installedSelection!: ?CjguiInstalledSelectionCompletion = None): Bool {
        // Old rolled-back carriers cannot consume or terminate a replacement,
        // and a late cancellation cannot overwrite an already installed fact.
        if (!modalReturns.carrierMatches(intent)) { return false }
        if (intent.contextMenuSelectionTransfer != 0u64) {
            if (let Some(actual) <- installedSelection) {
                if (actual.transferId == intent.contextMenuSelectionTransfer &&
                    actual.windowSession == nativeLifetime.sessionToken && actual.targetSceneVersion == intent.scene &&
                    actual.targetBindingEpoch == focusRegistration.installedSourceFacts().bindingEpoch) {
                    modalReturns.completeWithContextMenuSelection(actual.targetNodeId)
                    return true
                }
            }
            selectionRestoration.terminateModalCandidate(intent, "context_menu_selection_receipt_mismatch")
            return false
        }
        let (status, receipt) = internalRendererModalReturnReceipt(nativeLifetime.sessionToken,
            UInt64(intent.scene), UInt64(intent.request))
        if (modalReturns.traceEnabled()) { selectionRestoration.traceModalReturn("native_receipt",
            "request=${intent.request} candidate=${intent.scene} status=${status} receipt=${receipt}") }
        return this.finishCandidateModalReturn(intent, status, receipt)
    }

    func finishCandidateModalReturn(intent: CjguiCandidateModalReturn,
        status: Int32, receipt: Array<UInt64>): Bool {
        return modalReturns.finishCandidate(intent, status, receipt, focusRegistration.installedSourceFacts(), selectionRestore,
            focusPublication, selectionRestoration, scenes, nativeOutcome)
    }

    func restoreModalReturnPosition(nodeId: Int64): Bool {
        return modalReturns.restorePosition(nodeId, focusRegistration.installedSourceFacts(), scenes,
            selectionRestoration, focusNavigation, projectedFocus, nativeOutcome)
    }

    func rememberModalReturnPosition(root: CjguiComposableUiNode): Unit {
        modalReturns.rememberReturnPosition(root, focusRegistration.installedSourceFacts(), layerFocus, pageFocus.lastTextBookmark(),
            selectionCompletionPublication, focusPublication, selectionRestoration)
    }

    /// Consume the selection the owner/source adapter has already provided for
    /// the closing candidate. Candidate preparation never invents or writes a
    /// selection; an invalid mapping stays a named failure.
    func prepareCandidateModalReturn(root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene, preparation: UInt64): ?CjguiCandidateModalReturn {
        selectionRestoration.traceModalCandidate("prepare_return", root, scene)
        return modalReturns.prepareCandidate(root, scene, preparation, focusRegistration.installedSourceFacts(), layerFocus, selectionRestore, pageFocus.lastTextBookmark(),
            focusPublication, selectionRestoration)
    }

    func prepareCandidateLayerFocus(target: CjguiComposableUiLayoutNode,
        scene: CjguiComposableUiScene, preparation: UInt64,
        opensInlineLayer!: Bool = false): ?CjguiCandidateModalReturn {
        return modalReturns.prepareLayerFocus(target, scene, preparation, focusRegistration.installedSourceFacts(), layerFocus, selectionRestore,
            selectionRestoration, opensInlineLayer)
    }

    /// A closing candidate cannot install its atomic return. Clear the carrier
    /// and publish a terminal reason so the layer may still close through the
    /// ordinary restore path; never leave the panel waiting on a stale carrier.
    func candidateIsCurrent(intent: CjguiCandidateModalReturn): Bool {
        return modalReturns.candidateIsCurrent(intent, focusRegistration.installedSourceFacts(), layerFocus)
    }

    func returnPositionState(targetId: Int64): String {
        return modalReturns.returnPositionState(targetId, focusRegistration.installedSourceFacts(), layerFocus, selectionRestore)
    }

    func abandonCandidateModalReturn(reason: String): Unit {
        modalReturns.abandonCandidate(reason, nativeLifetime.sessionToken, selectionRestoration)
    }
}
