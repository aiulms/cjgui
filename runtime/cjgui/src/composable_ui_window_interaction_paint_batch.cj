package cjgui

import std.collection.*

/// The caller has already checked the node counts.
func interactionPaintNodesUnchanged(previousNodes: ArrayList<CjguiComposableUiLayoutNode>,
    nextNodes: ArrayList<CjguiComposableUiLayoutNode>): Bool {
    var compareIndex: Int64 = 0
    while (compareIndex < nextNodes.size) {
        if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNodes[compareIndex], nextNodes[compareIndex])) {
            return false
        }
        compareIndex += 1
    }
    return true
}

/// Allocate scope codes in projection order, separately for each tree.
func interactionPaintInputScopes(previousNodes: ArrayList<CjguiComposableUiLayoutNode>,
    nextNodes: ArrayList<CjguiComposableUiLayoutNode>):
    (CjguiComposableUiNativeInputScopeTable, CjguiComposableUiNativeInputScopeTable) {
    let previousInputScopes = CjguiComposableUiNativeInputScopeTable()
    let nextInputScopes = CjguiComposableUiNativeInputScopeTable()
    for (node in previousNodes) {
        let _ = previousInputScopes.codeFor(node.inputScopeId)
    }
    for (node in nextNodes) {
        let _ = nextInputScopes.codeFor(node.inputScopeId)
    }
    return (previousInputScopes, nextInputScopes)
}

func interactionPaintSceneBatch(): CjguiComposableUiNativeSceneBatch {
    let nativeBatch = CjguiComposableUiNativeSceneBatch()
    nativeBatch.configureChunk(sceneBatchChunkNodeLimit(),
        CJGUI_NATIVE_SCENE_BATCH_CHUNK_STRING_BYTES, CJGUI_NATIVE_SCENE_BATCH_CHUNK_PAYLOAD_BYTES)
    return nativeBatch
}

/// Report the first difference to the optional scene-write trace.
func interactionPaintWriteTrace(index: Int64, previousNode: CjguiComposableUiLayoutNode,
    node: CjguiComposableUiLayoutNode, previousNativeInputScope: UInt64, nativeInputScope: UInt64): Unit {
    var reason = "focused_editor"
    if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNode, node)) {
        if (CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(previousNode) && CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)) {
            reason = "identity"
        } else if (!CjguiComposableUiProjectionComparison.sameRect(previousNode.bounds, node.bounds)) {
            reason = "rect"
        } else if (!CjguiComposableUiProjectionComparison.sameRect(previousNode.clip, node.clip)) {
            reason = "clip"
        } else if (!CjguiComposableUiProjectionComparison.sameStyle(previousNode.style, node.style)) {
            reason = "style"
        } else {
            reason = "runs"
        }
    } else if (previousNativeInputScope != nativeInputScope) {
        reason = "scope"
    }
    println("CJGUI_SCENE_WRITE path=interaction index=${index} nodeId=${node.nodeId} " +
        "kind=${node.nodeKind} layerKind=[${node.layerKind}] reason=${reason} " +
        "prev=[${previousNode.bounds.x},${previousNode.bounds.y},${previousNode.bounds.width}," +
        "${previousNode.bounds.height}] cur=[${node.bounds.x},${node.bounds.y},${node.bounds.width}," +
        "${node.bounds.height}] prev_clip=[${previousNode.clip.x},${previousNode.clip.y}," +
        "${previousNode.clip.width},${previousNode.clip.height}] cur_clip=[${node.clip.x}," +
        "${node.clip.y},${node.clip.width},${node.clip.height}] neutral=${CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)} " +
        "scope=${previousNativeInputScope}->${nativeInputScope}")
}
