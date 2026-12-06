package cjgui

import std.collection.*

let CJGUI_ANCHORED_MENU_OUTSIDE_ACTION = "CJGUI_ANCHORED_MENU_OUTSIDE"

func cjguiLayerHasAnchoredMenuOutsideSurface(layer: CjguiComposableUiNode): Bool {
    return layer.layerKind() == "menu" && !layer.layerIsModal() && !layer.layerAnchorAtPoint() &&
        (layer.layerAnchorNodeId() >= 0 || layer.layerAnchorReference().isSome() ||
            !layer.layerAnchorSemanticId().isEmpty() || !layer.layerOwnerSemanticId().isEmpty())
}

/// Layout and accepted focus use the same live anchor. A scoped reference
/// must match its full identity even if its numeric ID has not been filled in
/// yet (for example, when laying out a virtual row). The registry still
/// validates required references at the candidate acceptance boundary.
func cjguiResolveLayerAnchor(layer: CjguiComposableUiNode,
    nodes: ArrayList<CjguiComposableUiLayoutNode>): CjguiComposableUiLayoutNode {
    if (let Some(reference) <- layer.layerAnchorReference()) {
        if (let Some(identity) <- reference.scopedIdentity()) {
            for (node in nodes) {
                if (node.identityKey == identity.canonicalKey()) { return node }
            }
        } else if (reference.manualNodeId() >= 0) {
            for (node in nodes) {
                if (node.nodeId == reference.manualNodeId()) { return node }
            }
        }
        return CjguiComposableUiLayoutNode.missing()
    }

    let nodeId = layer.layerAnchorNodeId()
    if (nodeId >= 0) {
        for (node in nodes) {
            if (node.nodeId == nodeId) { return node }
        }
    }
    // Legacy declarations can carry a component's original number even
    // after the component acquired a scoped ID. Only a unique name is safe
    // here, since repeated components can share a semantic ID.
    let anchor = cjguiUniqueLayerAnchor(layer.layerAnchorSemanticId(), nodes)
    if (anchor.nodeId >= 0 || layer.layerOwnerSemanticId() == layer.layerAnchorSemanticId()) { return anchor }
    return cjguiUniqueLayerAnchor(layer.layerOwnerSemanticId(), nodes)
}

private func cjguiUniqueLayerAnchor(semanticId: String,
    nodes: ArrayList<CjguiComposableUiLayoutNode>): CjguiComposableUiLayoutNode {
    var matchNode = CjguiComposableUiLayoutNode.missing()
    if (!semanticId.isEmpty()) {
        for (node in nodes) {
            if (node.semanticId != semanticId || node.nodeId < 0) { continue }
            if (matchNode.nodeId >= 0) { return CjguiComposableUiLayoutNode.missing() }
            matchNode = node
        }
    }
    return matchNode
}

/// The generated surface is stacked behind its menu and above the underlying
/// page. Its scope identifies the one accepted layer allowed to dismiss.
func cjguiAcceptedAnchoredMenuForSurface(scene: CjguiComposableUiScene,
    surface: CjguiComposableUiLayoutNode): CjguiComposableUiLayoutNode {
    if (surface.actionName == CJGUI_ANCHORED_MENU_OUTSIDE_ACTION && !surface.inputScopeId.isEmpty()) {
        for (node in scene.nodes()) {
            if (node.layerKind == "menu" && node.layerId == surface.inputScopeId &&
                node.inputScopeId == surface.inputScopeId) { return node }
        }
    }
    return CjguiComposableUiLayoutNode.missing()
}

enum CjguiWindowModalFocusChange {
    | Unchanged | Enter(Int64) | Leave(Int64)
}

/// The accepted input-scope stack and editor displaced by each layer. Native
/// focus and selection restoration remain separate effects of reconciliation.
class CjguiWindowLayerFocus {
    private var activeModalId: String = ""
    private var modalRestoreNodeId: Int64 = -1
    private let activeLayerIds = ArrayList<String>()
    private let activeInlineLayers = HashSet<String>()
    private let activeLayerRestoreNodeIds = ArrayList<Int64>()
    private let displacedTextBookmarks = HashMap<String, CjguiComposableUiPageFocusBookmark>()
    // Accepted popup transitions are derived from this same accepted layer
    // stack. Preparation never stages here, so a rejected candidate cannot
    // publish an opener/destination/focus fact.
    private let popupTransitions = CjguiPopupTransitionLedger()

    func hasAcceptedLayer(id: String): Bool {
        for (layerId in activeLayerIds) { if (layerId == id) { return true } }
        return false
    }

    func matchesAcceptedLayers(layers: ArrayList<CjguiComposableUiNode>): Bool {
        if (layers.size != activeLayerIds.size) { return false }
        for (index in 0..layers.size) {
            if (layers[index].layerId() != activeLayerIds[index]) { return false }
        }
        return true
    }

    func modalLayerId(): String { return activeModalId }
    func restoreNodeId(): Int64 { return modalRestoreNodeId }
    func isInlineLayer(id: String): Bool { return activeInlineLayers.contains(id) }
    func acceptedLayerCount(): Int64 { return activeLayerIds.size }
    func acceptedLayerId(index: Int64): String { return activeLayerIds[index] }
    func acceptedLayerRestoreNodeId(index: Int64): Int64 { return activeLayerRestoreNodeIds[index] }

    func topNonInlineLayer(): String {
        var result = "none"
        for (id in activeLayerIds) {
            if (!activeInlineLayers.contains(id)) { result = id }
        }
        return result
    }

    func updateModal(next: ?CjguiComposableUiNode, acceptedScene!: ?CjguiComposableUiScene = None): CjguiWindowModalFocusChange {
        if (let Some(layer) <- next) {
            if (layer.layerId() == activeModalId) { return CjguiWindowModalFocusChange.Unchanged }
            activeModalId = layer.layerId()
            modalRestoreNodeId = match (acceptedScene) {
                case Some(scene) => cjguiResolveLayerAnchor(layer, scene.nodes()).nodeId
                case None => layer.layerAnchorNodeId()
            }
            return CjguiWindowModalFocusChange.Enter(layer.layerInitialFocusNodeId())
        }
        if (activeModalId.isEmpty()) { return CjguiWindowModalFocusChange.Unchanged }
        let restoreNodeId = modalRestoreNodeId
        activeModalId = ""
        modalRestoreNodeId = -1
        return CjguiWindowModalFocusChange.Leave(restoreNodeId)
    }

    func displacedBookmark(layerId: String): ?CjguiComposableUiPageFocusBookmark {
        return displacedTextBookmarks.get(layerId)
    }

    func rememberDisplacedEditor(layerId: String, bookmark: CjguiComposableUiPageFocusBookmark): Unit {
        displacedTextBookmarks.add(layerId, bookmark)
    }

    private func popupReturnBookmarkFor(layerId: String,
        fallback: ?CjguiComposableUiPageFocusBookmark): ?CjguiComposableUiPageFocusBookmark {
        return match (displacedTextBookmarks.get(layerId)) {
            case Some(bookmark) => Some(bookmark)
            case None => fallback
        }
    }

    /// The accepted transition that currently owns one layer, if it is still
    /// the current generation. A stale reference returns None.
    func popupTransition(layerId: String): ?CjguiComposableUiPopupTransition {
        return popupTransitions.openTransition(layerId)
    }

    /// The newest transition (open or closed) that named this layer.
    func lastPopupTransition(layerId: String): ?CjguiComposableUiPopupTransition {
        return popupTransitions.lastTransition(layerId)
    }

    func popupTransitionSnapshot(): ArrayList<CjguiComposableUiPopupTransition> {
        return popupTransitions.recentSnapshot()
    }

    func openPopupTransitionCount(): Int64 {
        return popupTransitions.openCount()
    }

    /// The top-most accepted popup is the one an Escape/outside dismissal
    /// closes. The ledger consumes this reason on the next accepted snapshot.
    func notePopupCloseReason(reason: String): Unit {
        popupTransitions.requestCloseReason(reason)
    }

    /// The first surviving owner receives focus when a dialog and its children close.
    /// A non-text popup anchor gives priority to the still-live displaced editor.
    func focusAfterLayerClose(layers: ArrayList<CjguiComposableUiNode>, root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene, lastTextBookmark: ?CjguiComposableUiPageFocusBookmark,
        publication: CjguiWindowFocusPublication): (Int64, ?CjguiComposableUiPageFocusBookmark) {
        var textBookmark: ?CjguiComposableUiPageFocusBookmark = None
        for (index in 0..activeLayerIds.size) {
            let id = activeLayerIds[index]
            if (cjguiFocusLayersContain(layers, id)) { continue }
            var restoreNodeId = activeLayerRestoreNodeIds[index]
            if (restoreNodeId >= 0 && !cjguiEditableTextFocusKind(scene.nodeForId(restoreNodeId).nodeKind)) {
                var chosen: ?CjguiComposableUiPageFocusBookmark = None
                if (let Some(bookmark) <- lastTextBookmark) {
                    if (publication.liveTextBookmark(bookmark, root)) { chosen = Some(bookmark) }
                }
                if (chosen.isNone()) {
                    if (let Some(bookmark) <- displacedTextBookmarks.get(id)) {
                        if (publication.liveTextBookmark(bookmark, root)) { chosen = Some(bookmark) }
                    }
                }
                if (let Some(bookmark) <- chosen) {
                    textBookmark = Some(bookmark)
                    restoreNodeId = bookmark.nodeId
                }
            }
            if (restoreNodeId >= 0 && cjguiFocusTreeContainsNode(root, restoreNodeId)) {
                return (restoreNodeId, textBookmark)
            }
        }
        return (-1, textBookmark)
    }

    /// The last newly visible layer owns the initial keyboard target, so Tab
    /// and Escape can reach it even for a non-modal popup.
    func focusAfterLayerOpen(layers: ArrayList<CjguiComposableUiNode>, acceptedScene: CjguiComposableUiScene,
        lastTextBookmark: ?CjguiComposableUiPageFocusBookmark): Int64 {
        var focusNodeId: Int64 = -1
        var layerId = ""
        for (layer in layers) {
            if (hasAcceptedLayer(layer.layerId())) { continue }
            layerId = layer.layerId()
            let initialId = layer.layerInitialFocusNodeId()
            focusNodeId = if (initialId >= 0) { initialId } else { firstLayerFocusableNode(layerId, acceptedScene) }
        }
        if (focusNodeId >= 0 && !layerId.isEmpty()) {
            if (let Some(bookmark) <- lastTextBookmark) { rememberDisplacedEditor(layerId, bookmark) }
        }
        return focusNodeId
    }

    func acceptLayers(layers: ArrayList<CjguiComposableUiNode>, acceptedScene: CjguiComposableUiScene,
        returnBookmark!: ?CjguiComposableUiPageFocusBookmark = None): Unit {
        // Record the accepted popup transition BEFORE the old layer arrays are
        // replaced: the displaced-editor bookmarks still describe the opening
        // that this exact snapshot closes (or keeps open).
        popupTransitions.acceptSnapshot(layers, acceptedScene,
            { layerId => this.popupReturnBookmarkFor(layerId, returnBookmark) })
        if (displacedTextBookmarks.size > 0) {
            let gone = ArrayList<String>()
            for (id in displacedTextBookmarks.keys()) {
                if (!cjguiFocusLayersContain(layers, id)) { gone.add(id) }
            }
            for (id in gone) { let _ = displacedTextBookmarks.remove(id) }
        }
        activeLayerIds.clear()
        activeInlineLayers.clear()
        activeLayerRestoreNodeIds.clear()
        for (layer in layers) {
            let id = layer.layerId()
            activeLayerIds.add(id)
            if (layer.layerKind() == "inline") { activeInlineLayers.add(id) }
            // Informational layers remain visible and have no focus to return.
            activeLayerRestoreNodeIds.add(if (layerHasAcceptedFocusTarget(layer, acceptedScene)) {
                cjguiResolveLayerAnchor(layer, acceptedScene.nodes()).nodeId
            } else { -1 })
        }
    }

    func resetAcceptedLayers(): Unit {
        activeModalId = ""
        modalRestoreNodeId = -1
        activeLayerIds.clear()
        activeInlineLayers.clear()
        activeLayerRestoreNodeIds.clear()
        popupTransitions.reset()
    }

    func setModalForTest(id: String, restore: Int64): Unit {
        activeModalId = id
        modalRestoreNodeId = restore
    }

    func clearAcceptedLayersForTest(): Unit {
        activeLayerIds.clear()
        activeLayerRestoreNodeIds.clear()
    }

    func seedAcceptedLayerForTest(id: String, restore: Int64): Unit {
        activeLayerIds.add(id)
        activeLayerRestoreNodeIds.add(restore)
    }

    private func layerHasAcceptedFocusTarget(layer: CjguiComposableUiNode,
        acceptedScene: CjguiComposableUiScene): Bool {
        // A modal owns its scope even without a currently enabled focus control.
        if (layer.layerIsModal()) { return true }
        let initialId = layer.layerInitialFocusNodeId()
        if (initialId >= 0) {
            let target = acceptedScene.nodeForId(initialId)
            if (target.nodeId == initialId && target.canReceiveFocus() &&
                (target.inputScopeId == layer.layerId() || cjguiFocusTreeContainsNode(layer, initialId))) {
                return true
            }
        }
        return firstLayerFocusableNode(layer.layerId(), acceptedScene) >= 0
    }

    private func firstLayerFocusableNode(layerId: String, scene: CjguiComposableUiScene): Int64 {
        for (node in scene.nodes()) {
            if (node.inputScopeId == layerId && node.canReceiveFocus()) { return node.nodeId }
        }
        return -1
    }
}

func cjguiCollectFocusLayers(node: CjguiComposableUiNode, output: ArrayList<CjguiComposableUiNode>): Unit {
    if (node.layerId().size > 0 && node.layerKind().size > 0) {
        output.add(node)
    }
    for (child in node.children()) {
        cjguiCollectFocusLayers(child, output)
    }
}
func cjguiFocusLayersContain(layers: ArrayList<CjguiComposableUiNode>, layerId: String): Bool {
    for (layer in layers) {
        if (layer.layerId() == layerId) {
            return true
        }
    }
    return false
}
func cjguiFocusTreeContainsNode(node: CjguiComposableUiNode, nodeId: Int64): Bool {
    if (node.nodeId == nodeId) {
        return true
    }
    for (child in node.children()) {
        if (cjguiFocusTreeContainsNode(child, nodeId)) {
            return true
        }
    }
    return false
}
func cjguiTopModalFocusLayer(node: CjguiComposableUiNode): ?CjguiComposableUiNode {
    var latest: ?CjguiComposableUiNode = if (node.layerIsModal()) {
        Some(node)
    } else {
        None
    }
    for (child in node.children()) {
        if (let Some(candidate) <- cjguiTopModalFocusLayer(child)) {
            latest = Some(candidate)
        }
    }
    return latest
}
func cjguiEditableTextFocusKind(nodeKind: Int64): Bool {
    return nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
        nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
}
