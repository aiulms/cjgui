package cjgui

import std.collection.*

// B20: modal-return bookmarks, modal focus transitions, scoped/accepted/
// semantic focus lookup and projected-focus validation.
//
// Split out of `CjguiComposableUiWindow` (task B20). Every declaration here is
// package-private. The window stays the single writer of `lastNativeFailure`,
// `lastNativeStatus`, `interactionVersion` and the accepted layer stack: these
// helpers only compare facts the caller already owns and return the decision
// the window applies through its existing private focus entries. No helper
// takes a function value, so this file allocates no closure.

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

/// Coordinate the owned mirror and selection with the closing candidate's
/// published body BEFORE any candidate basis is frozen. The source adapter owns
/// the replacement policy (a generated field's external whole-value write moves
/// its choice to the end); the window only adopts the exact body that candidate
/// publishes. No owner write happens here.
func cjguiCoordinateOwnedModalReturnSelection(root: CjguiComposableUiNode,
    scene: CjguiComposableUiScene, basis: CjguiCandidateModalTraceBasis,
    layerFocus: CjguiWindowLayerFocus, session: ?CjguiTextSession, ownedNodeId: Int64,
    ownedResourceId: Int64, ownedNodeKind: Int64): Unit {
    cjguiCandidateTraceModalCandidate("coordinate_begin", root, scene, basis)
    if (layerFocus.modalLayerId().size == 0 || cjguiTopModalFocusLayer(root).isSome() ||
        layerFocus.restoreNodeId() < 0) { return }
    let bound = match (session) { case Some(value) => value; case None => return }
    if (!bound.isBound() || bound.hasComposition() || bound.awaitingCalibration()) { return }
    let target = scene.nodeForId(layerFocus.restoreNodeId())
    if (target.nodeId != ownedNodeId || target.resourceId != ownedResourceId ||
        target.nodeKind != ownedNodeKind) { return }
    let _ = bound.refreshMirrorForAcceptedScene(target.value)
    if (basis.modalReturns.traceEnabled()) {
        cjguiCandidateTraceModalReturn("coordinate_end", "target=${target.nodeId}", basis)
    }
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

/// The accepted node one semantic focus request names, with the binding epoch
/// that makes a deferred retry valid for exactly this declaration. The first
/// focusable match wins; a semantic id that only names non-focusable rows is
/// absent, not a focus refusal.
struct CjguiSemanticFocusTarget {
    let node: CjguiComposableUiLayoutNode
    let bindingEpoch: UInt64

    init(node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64) {
        this.node = node
        this.bindingEpoch = bindingEpoch
    }
}

func cjguiSemanticFocusTarget(scene: CjguiComposableUiScene, semanticId: String,
    bindings: HashMap<Int64, (String, UInt64)>): ?CjguiSemanticFocusTarget {
    for (node in scene.nodes()) {
        if (node.semanticId != semanticId || !node.canReceiveFocus()) { continue }
        return Some(CjguiSemanticFocusTarget(node, cjguiCurrentAcceptedBindingEpoch(bindings, node)))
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
func cjguiRememberScopedFocus(window: CjguiComposableUiWindow, requests: CjguiWindowFocusRequests,
    scope: CjguiComposableUiIdentityScope, localKey: String, refresh!: Bool = false): Unit {
    requests.rememberScopedFocus(scope, localKey)
    if (refresh) { window.requestRefresh() }
}

/// Remember one accepted focus target for the commit that makes it reachable,
/// then request that commit. Every deferred entry uses the same sequence so a
/// reveal and a scene refresh cannot be ordered differently per caller.
func cjguiRememberDeferredFocus(window: CjguiComposableUiWindow, requests: CjguiWindowFocusRequests,
    node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64, fresh!: Bool = false): Unit {
    requests.rememberSemanticFocus(node, bindingEpoch, fresh: fresh)
    requests.clearScopedFocus()
    window.requestRefresh()
}

/// Satisfy a scoped focus request whose row was not in the accepted scene yet.
func cjguiFlushPendingScopedFocus(window: CjguiComposableUiWindow,
    requests: CjguiWindowFocusRequests): Unit {
    if (let Some((scope, key)) <- requests.takeScopedFocus()) {
        let _ = window.focusScopedNode(scope, key)
    }
}

/// One projected-focus preflight. `failure` is empty exactly when the accepted
/// node may enter the native focus entry; otherwise it is the exact token the
/// window publishes.
struct CjguiProjectedFocusPlan {
    let node: CjguiComposableUiLayoutNode
    let failure: String

    init(node: CjguiComposableUiLayoutNode, failure: String) {
        this.node = node
        this.failure = failure
    }
}

/// Validate one accepted node's visible geometry for the native focus entry.
/// Focus must use the same accepted visual geometry as reveal, hit and AX: a
/// child can move independently of the owner of each clip, so the visible
/// intersection is computed from the accepted geometry and the node's own clip
/// constraints. A fully clipped target would receive a keyboard it cannot show.
func cjguiProjectedFocusPlan(scene: CjguiComposableUiScene, nodeId: Int64): CjguiProjectedFocusPlan {
    let node = scene.nodeForId(nodeId)
    if (node.nodeId != nodeId || !node.canReceiveFocus()) {
        return CjguiProjectedFocusPlan(node, "focus_target_unavailable")
    }
    let geometry = match (scene.visualGeometryForId(nodeId)) {
        case Some(value) => value
        case None => return CjguiProjectedFocusPlan(node, "focus_target_geometry_unavailable")
    }
    let constraints = node.clipConstraints()
    if (constraints.size != geometry.clipCount()) {
        return CjguiProjectedFocusPlan(node, "focus_target_geometry_unavailable")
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
        return CjguiProjectedFocusPlan(node, "focus_target_fully_clipped")
    }
    return CjguiProjectedFocusPlan(node, "")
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

/// One step of a modal focus update that the window itself must perform. Only
/// the native focus entries and the existing candidate-return consumer stay on
/// the window; every branch, cleanup and trace line is decided here.
enum CjguiModalFocusUpdateStep {
    | NoAction
    | FocusInitial(Int64)
    | ConsumeReturn(CjguiCandidateModalReturn)
    | RestorePosition(Int64)
}

/// One acceptance-time focus reconciliation. The window creates it from the
/// layer stack it is about to accept, reports each native decision back, and
/// keeps the `interactionVersion` write for itself. A candidate's own return is
/// consumed before the layer stack is reconciled, and an installed return
/// already satisfies the update. Closing a layer retires the transient modal
/// facts and validates the remembered text bookmark against the accepted scene.
class CjguiModalFocusUpdate {
    private let modalReturns: CjguiWindowModalReturn
    private let layerFocus: CjguiWindowLayerFocus
    private let visibleLayers: ArrayList<CjguiComposableUiNode>
    private let root: CjguiComposableUiNode
    private let scene: CjguiComposableUiScene
    private let acceptedScene: CjguiComposableUiScene
    private let lastBookmark: ?CjguiComposableUiPageFocusBookmark
    private let windowSession: String
    private let intent: ?CjguiCandidateModalReturn
    private let traceTransition: Bool
    private let layersChanged: Bool
    private var didSetFocus: Bool
    private var attemptedReturn: Bool = false

    init(modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
        visibleLayers: ArrayList<CjguiComposableUiNode>, root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene, acceptedScene: CjguiComposableUiScene,
        lastBookmark: ?CjguiComposableUiPageFocusBookmark, windowSession: String,
        intent: ?CjguiCandidateModalReturn, focusAlreadyChosen: Bool) {
        this.modalReturns = modalReturns
        this.layerFocus = layerFocus
        this.visibleLayers = visibleLayers
        this.root = root
        this.scene = scene
        this.acceptedScene = acceptedScene
        this.lastBookmark = lastBookmark
        this.windowSession = windowSession
        this.intent = intent
        this.traceTransition = modalReturns.traceEnabled() &&
            (layerFocus.modalLayerId().size > 0 || cjguiTopModalFocusLayer(root).isSome())
        this.layersChanged = !layerFocus.matchesAcceptedLayers(visibleLayers)
        this.didSetFocus = focusAlreadyChosen
    }

    func traceBefore(basis: CjguiCandidateModalTraceBasis): Unit {
        if (traceTransition) { cjguiCandidateTraceModalCandidate("update_modal_before", root, scene, basis) }
    }

    /// The candidate's own return is attempted exactly once per update, and an
    /// installed return already satisfies this focus reconciliation.
    func recordCandidateReturn(accepted: Bool): Unit {
        attemptedReturn = true
        didSetFocus = didSetFocus || accepted
    }

    func onModalChange(change: CjguiWindowModalFocusChange): CjguiModalFocusUpdateStep {
        match (change) {
            case CjguiWindowModalFocusChange.Enter(initialNodeId) =>
                if (!didSetFocus && initialNodeId >= 0) {
                    return CjguiModalFocusUpdateStep.FocusInitial(initialNodeId)
                }
            case CjguiWindowModalFocusChange.Leave(restoreNodeId) =>
                if (restoreNodeId >= 0) {
                    // A source editor must reinstall its prior owner choice
                    // after the modal query proxy has displaced it.
                    attemptedReturn = true
                    if (!didSetFocus) {
                        let step = match (intent) {
                            case Some(value) => CjguiModalFocusUpdateStep.ConsumeReturn(value)
                            case None => CjguiModalFocusUpdateStep.RestorePosition(restoreNodeId)
                        }
                        return step
                    }
                }
            case CjguiWindowModalFocusChange.Unchanged => ()
        }
        return CjguiModalFocusUpdateStep.NoAction
    }

    func recordFocus(didFocus: Bool): Unit {
        didSetFocus = didSetFocus || didFocus
    }

    func needsCloseLookup(): Bool {
        return !didSetFocus && !attemptedReturn
    }

    func adoptCloseBookmark(bookmark: ?CjguiComposableUiPageFocusBookmark): Unit {
        if (let Some(value) <- bookmark) { modalReturns.rememberTextBookmark(Some(value)) }
    }

    func needsOpenLookup(): Bool {
        return !didSetFocus
    }

    /// The last newly visible layer owns the initial keyboard target, so Tab
    /// and Escape can reach it even for a non-modal popup.
    func acceptedOpenFocusNode(): Int64 {
        return layerFocus.focusAfterLayerOpen(visibleLayers, acceptedScene, lastBookmark)
    }

    /// Retire the transient modal facts and publish the accepted layer stack.
    func finish(): Unit {
        if (layerFocus.modalLayerId() == "") {
            modalReturns.clearSelectionCoordinates()
            if (didSetFocus) { modalReturns.rememberTextBookmark(None) }
        }
        if (let Some(bookmark) <- modalReturns.textBookmark()) {
            if (!cjguiModalBookmarkMatches(windowSession, bookmark, scene.nodeForId(bookmark.nodeId))) {
                modalReturns.rememberTextBookmark(None)
            }
        }
        layerFocus.acceptLayers(visibleLayers, acceptedScene)
    }

    func traceAfter(basis: CjguiCandidateModalTraceBasis): Unit {
        if (traceTransition) {
            cjguiCandidateTraceModalReturn("update_modal_after",
                "attempted=${attemptedReturn} did_focus=${didSetFocus} layers=${layerFocus.acceptedLayerCount()}",
                basis)
        }
    }

    func acceptedLayersChanged(): Bool {
        return layersChanged
    }
}
