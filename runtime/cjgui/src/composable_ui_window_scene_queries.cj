package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

// Read-only accepted-scene queries and owned multiline viewport measurement.
//
// Every function here observes state the window already committed, or asks the
// native renderer for the geometry of that same committed state. None of them
// writes a window field: the window keeps ownership of its scene, text session,
// preview paint and detached-reading publication state, and calls in with
// immutable facts. That keeps the read paths cheap to reason about and free of
// hidden publication side effects.

// ---------------------------------------------------------------------------
// Part A: accepted scene queries
// ---------------------------------------------------------------------------

/// Displayed text of the accepted node carrying this semantic id, or None when
/// the accepted scene has no such node. A text node carries its string in
/// `value` and a button in `label`, so the displayed text is whichever the node
/// kind really uses.
func cjguiAcceptedNodeText(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
    semanticId: String): ?String {
    if (!isWindowOpen) {
        return None
    }
    for (node in renderedScene.nodes()) {
        if (node.semanticId == semanticId) {
            if (!node.label.isEmpty()) {
                return Some(node.label)
            }
            return Some(node.value)
        }
    }
    return None
}

/// One line per accepted node:
/// node_id|kind|semantic_id|label|value|field_id|action|operation|
/// operation_target|resource|role|gap|padding|x,y,w,h.
func cjguiAcceptedSceneDump(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene): String {
    if (!isWindowOpen) {
        return ""
    }
    let builder = StringBuilder()
    for (node in renderedScene.nodes()) {
        builder.append(
            "${node.nodeId}|${node.nodeKind}|${node.semanticId}|${node.label}|${node.value}|" +
                "${node.fieldId}|${node.actionName}|${node.operationActionName}|" +
                "${node.operationResourceId}|${node.resourceId}|${node.displayValueRole}|" +
                "${node.style.gap}|${node.style.padding}|" +
                "${node.bounds.x},${node.bounds.y},${node.bounds.width},${node.bounds.height}\n")
    }
    return builder.toString()
}

/// Typed prefix of the accepted scene, captured on the owning thread. A
/// negative `maxNodes` is refused rather than clamped.
func cjguiUiStructureSnapshot(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
    maxNodes: Int64): ?CjguiSharedOperationUiStructureSnapshot {
    if (!isWindowOpen || maxNodes < 0) { return None }
    let scene = renderedScene
    let nodes = scene.nodes()
    let hierarchy = CjguiDiagnosticHierarchyCursor(nodes)
    let prefix = ArrayList<CjguiSharedOperationUiStructureNode>()
    var index: Int64 = 0
    while (index < nodes.size && index < maxNodes) {
        let node = nodes[index]
        hierarchy.advanceTo(index)
        prefix.add(CjguiSharedOperationUiStructureNode(node.nodeId, node.nodeKind,
            parentIndex: hierarchy.parentIndex, semanticId: node.semanticId, label: node.label, value: node.value,
            fieldId: node.fieldId, actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, resourceId: node.resourceId,
            displayValueRole: node.displayValueRole, gap: node.style.gap, padding: node.style.padding,
            x: node.bounds.x, y: node.bounds.y, width: node.bounds.width, height: node.bounds.height,
            enabled: node.isEnabled, readOnly: node.isReadOnly))
        index += 1
    }
    return Some(CjguiSharedOperationUiStructureSnapshot(scene.version, scene.isValid(), nodes.size, prefix))
}

/// Accepted VALUE of the node carrying this semantic id. This is the precise
/// probe for an editable control's displayed content, where `label` stays the
/// accessible caption.
func cjguiAcceptedNodeValue(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
    semanticId: String): ?String {
    if (!isWindowOpen) {
        return None
    }
    for (node in renderedScene.nodes()) {
        if (node.semanticId == semanticId) {
            return Some(node.value)
        }
    }
    return None
}

/// Accepted integer layout geometry of the node carrying this semantic id.
func cjguiAcceptedNodeBounds(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
    semanticId: String): ?CjguiComposableUiRect {
    if (!isWindowOpen) {
        return None
    }
    for (node in renderedScene.nodes()) {
        if (node.semanticId == semanticId) {
            return Some(node.bounds)
        }
    }
    return None
}

/// Exact logical-point presentation bounds of an accepted semantic node, which
/// differ from `cjguiAcceptedNodeBounds` whenever a transform applies.
func cjguiAcceptedNodeVisualBounds(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
    semanticId: String): ?CjguiComposableUiVisualRect {
    if (!isWindowOpen) { return None }
    let nodes = renderedScene.nodes()
    var index: Int64 = 0
    while (index < nodes.size) {
        if (nodes[index].semanticId == semanticId) {
            return Some(renderedScene.visualGeometryAt(index).visualBounds(nodes[index].bounds))
        }
        index += 1
    }
    return None
}

/// Number of nodes in the accepted scene, zero when nothing is accepted.
func cjguiAcceptedNodeCount(isWindowOpen: Bool, renderedScene: CjguiComposableUiScene): Int64 {
    if (!isWindowOpen) {
        return 0
    }
    return renderedScene.nodes().size
}

/// Snapshot copy of the accepted layout nodes; the caller owns the returned
/// list and cannot mutate the accepted scene through it.
func cjguiAcceptedSceneNodes(isWindowOpen: Bool,
    renderedScene: CjguiComposableUiScene): ArrayList<CjguiComposableUiLayoutNode> {
    if (!isWindowOpen) {
        return ArrayList<CjguiComposableUiLayoutNode>()
    }
    let snapshot = ArrayList<CjguiComposableUiLayoutNode>()
    for (node in renderedScene.nodes()) {
        snapshot.add(node)
    }
    return snapshot
}
