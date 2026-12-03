package cjgui

import std.collection.*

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

    func updateModal(next: ?CjguiComposableUiNode): CjguiWindowModalFocusChange {
        if (let Some(layer) <- next) {
            if (layer.layerId() == activeModalId) { return CjguiWindowModalFocusChange.Unchanged }
            activeModalId = layer.layerId()
            modalRestoreNodeId = layer.layerAnchorNodeId()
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

    func acceptLayers(layers: ArrayList<CjguiComposableUiNode>, acceptedScene: CjguiComposableUiScene): Unit {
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
                layer.layerAnchorNodeId()
            } else { -1 })
        }
    }

    func resetAcceptedLayers(): Unit {
        activeModalId = ""
        modalRestoreNodeId = -1
        activeLayerIds.clear()
        activeInlineLayers.clear()
        activeLayerRestoreNodeIds.clear()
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
