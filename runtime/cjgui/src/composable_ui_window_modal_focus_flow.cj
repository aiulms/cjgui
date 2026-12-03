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
func cjguiRememberScopedFocus(window: CjguiComposableUiWindow, requests: CjguiWindowFocusRequests,
    scope: CjguiComposableUiIdentityScope, localKey: String, refresh!: Bool = false): Unit {
    requests.rememberScopedFocus(scope, localKey)
    if (refresh) { window.requestRefresh() }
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

/// Satisfy a scoped focus request whose row was not in the accepted scene yet.
func cjguiFlushPendingScopedFocus(window: CjguiComposableUiWindow,
    requests: CjguiWindowFocusRequests): Unit {
    if (let Some((scope, key)) <- requests.takeScopedFocus()) {
        let _ = window.focusScopedNode(scope, key)
    }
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
