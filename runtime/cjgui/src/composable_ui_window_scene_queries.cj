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

// ---------------------------------------------------------------------------
// Part B: owned multiline viewport and detached-source measurement
// ---------------------------------------------------------------------------

/// Exact logical-point metrics of the accepted active owned multiline control.
/// Unavailable platform/view/edition, an unbound session or a pending modal
/// layer all answer None rather than a stale viewport.
func cjguiOwnedMultilineViewport(window: CjguiComposableUiWindow, nodeId: Int64, isWindowOpen: Bool,
    modalLayerId: String, sessionNodeId: Int64, session: ?CjguiTextSession, sessionNodeKind: Int64,
    scene: CjguiComposableUiScene, sessionToken: UInt64, sessionResourceId: Int64,
    bindingEpoch: UInt64): ?CjguiOwnedMultilineViewport {
    if (!isWindowOpen || modalLayerId.size != 0 || nodeId <= 0 ||
        nodeId != sessionNodeId || session.isNone() ||
        sessionNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) { return None }
    let sceneVersion = scene.version
    if (sceneVersion < 0) { return None }
    let identity = match (window.liveWindowSessionIdentity()) {
        case Some(value) => value
        case None => return None
    }
    let mirror = session.getOrThrow().mirrorSnapshot()
    if (!mirror.prepared || mirror.contentVersion != mirror.sourceVersion) { return None }
    if (let Some((offset, extent, content)) <- internalRendererOwnedMultilineViewport(sessionToken,
        UInt64(sceneVersion), UInt64(nodeId), sessionResourceId, bindingEpoch)) {
        return Some(CjguiOwnedMultilineViewport(nodeId, sessionResourceId, sceneVersion,
            bindingEpoch, identity, mirror.contentVersion, offset, extent, content))
    }
    return None
}

/// Scrolls the same accepted multiline control without placing a caret,
/// moving its selection or writing to the text owner.
func cjguiScrollOwnedMultilineViewport(window: CjguiComposableUiWindow,
    viewport: CjguiOwnedMultilineViewport, offset: Float64, isWindowOpen: Bool,
    modalLayerId: String, sceneVersion: Int64, sessionNodeId: Int64, sessionResourceId: Int64,
    bindingEpoch: UInt64, session: ?CjguiTextSession, sessionToken: UInt64): Bool {
    if (!isWindowOpen || modalLayerId.size != 0 || viewport.sceneVersion != sceneVersion ||
        viewport.sceneVersion < 0 || viewport.nodeId <= 0 || viewport.nodeId != sessionNodeId ||
        viewport.resourceId != sessionResourceId || viewport.bindingEpoch != bindingEpoch ||
        window.liveWindowSessionIdentity() != Some(viewport.windowIdentity)) {
        return false
    }
    let owned = match (session) { case Some(value) => value; case None => return false }
    if (owned.contentVersion() != viewport.contentVersion) { return false }
    return internalRendererScrollOwnedMultilineViewport(sessionToken, UInt64(viewport.sceneVersion),
        UInt64(viewport.nodeId), viewport.resourceId, viewport.bindingEpoch, offset)
}

/// Measure one detached reading lease against the renderer's current detached
/// viewport. The reading only measures; installing the lease stays a window
/// decision (`present` asks the renderer to publish the bounded slice).
func cjguiMeasureDetachedSourceReading(window: CjguiComposableUiWindow,
    reading: CjguiDetachedSourceReadingPane, byte: Int64, present: Bool, isWindowOpen: Bool,
    closePending: Bool, retryPending: Bool, modalLayerId: String, sessionNodeId: Int64,
    sessionResourceId: Int64, bindingEpoch: UInt64, session: ?CjguiTextSession, scene: Int64,
    sessionToken: UInt64): ?CjguiOwnedMultilineSourceViewport {
    if (!isWindowOpen || internalRendererCloseStopsNewOwnerWork(closePending, retryPending) ||
        modalLayerId.size != 0 || reading.nodeId != sessionNodeId ||
        reading.resourceId != sessionResourceId ||
        reading.binding != bindingEpoch || window.liveWindowSessionIdentity() != Some(reading.window)) {
        return None
    }
    let installed = match (window.installedSelectionCompletion()) {
        case Some(value) => value
        case None => return None
    }
    if (installed.transferId != reading.transfer ||
        !cjguiSameSourceChoice(installed.sourceSelection, reading.selection)) { return None }
    if (scene < 0) { return None }
    let content = reading.slice.content
    let reveal = if (byte < 0) { -1 } else {
        match (cjguiUtf8OffsetToUtf16(content, byte - reading.slice.actualStart)) {
            case Some(value) => value
            case None => return None
        }
    }
    let (offset, first16, last16) = match (internalRendererDetachedSourceViewport(sessionToken, UInt64(scene),
        UInt64(reading.nodeId), reading.resourceId, reading.binding, reading.lease,
        if (present) { Some(content) } else { None }, reveal)) {
        case Some(value) => value
        case None => return None
    }
    let first = match (cjguiUtf16OffsetToUtf8(content, first16)) {
        case Some(value) => value
        case None => return None
    }
    let last = match (cjguiUtf16OffsetToUtf8(content, last16)) {
        case Some(value) => value
        case None => return None
    }
    return Some(CjguiOwnedMultilineSourceViewport(reading.nodeId, reading.resourceId, scene, reading.binding,
        reading.window, session.getOrThrow().mirrorSnapshot(), offset, first, last,
        readingStart: reading.slice.actualStart, readingBytes: content.size, detachedLease: reading.lease))
}

/// Read the source byte span of the still-installed owned multiline mirror.
/// `prior` must name the same window/scene/resource/binding/content revision or
/// the measurement is refused as stale.
func cjguiMeasureOwnedMultilineSourceViewport(window: CjguiComposableUiWindow, nodeId: Int64,
    sourceByte: Int64, prior: ?CjguiOwnedMultilineSourceViewport, isWindowOpen: Bool,
    closePending: Bool, retryPending: Bool, modalLayerId: String, sessionNodeId: Int64,
    sessionNodeKind: Int64, session: ?CjguiTextSession, sessionResourceId: Int64,
    bindingEpoch: UInt64, scene: CjguiComposableUiScene,
    sessionToken: UInt64): ?CjguiOwnedMultilineSourceViewport {
    if (!isWindowOpen || internalRendererCloseStopsNewOwnerWork(closePending, retryPending) ||
        modalLayerId.size != 0 || nodeId <= 0 || nodeId != sessionNodeId ||
        sessionNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) { return None }
    let owned = match (session) { case Some(value) => value; case None => return None }
    let identity = match (window.liveWindowSessionIdentity()) {
        case Some(value) => value
        case None => return None
    }
    let mirror = owned.mirrorSnapshot()
    let sceneVersion = scene.version
    if (sceneVersion < 0 || !mirror.prepared || mirror.contentVersion != mirror.sourceVersion ||
        scene.nodeForId(nodeId).value != mirror.text) { return None }
    let installed = match (window.installedSelectionCompletion()) {
        case Some(value) => value
        case None => return None
    }
    if (installed.targetNodeId != nodeId || installed.targetResourceId != sessionResourceId ||
        installed.targetNodeKind != sessionNodeKind || installed.targetBody != mirror.text) { return None }
    if (let Some(viewport) <- prior) {
        if (viewport.windowIdentity != identity || viewport.sceneVersion != sceneVersion ||
            viewport.resourceId != sessionResourceId || viewport.bindingEpoch != bindingEpoch ||
            viewport.contextEpoch != mirror.contextEpoch || viewport.mirrorRevision != mirror.mirrorRevision ||
            viewport.contentVersion != mirror.contentVersion) { return None }
    }
    let reveal16 = if (sourceByte < 0) { -1 } else {
        match (cjguiUtf8OffsetToUtf16(mirror.text, sourceByte - mirror.startByte)) {
            case Some(value) => value
            case None => return None
        }
    }
    let (offset, start16, end16) = match (internalRendererOwnedMultilineSourceViewport(sessionToken,
        UInt64(sceneVersion), UInt64(nodeId), sessionResourceId, bindingEpoch, reveal16)) {
        case Some(value) => value
        case None => return None
    }
    let start = match (cjguiUtf16OffsetToUtf8(mirror.text, start16)) {
        case Some(value) => value
        case None => return None
    }
    let end = match (cjguiUtf16OffsetToUtf8(mirror.text, end16)) {
        case Some(value) => value
        case None => return None
    }
    return Some(CjguiOwnedMultilineSourceViewport(nodeId, sessionResourceId, sceneVersion,
        bindingEpoch, identity, mirror, offset, start, end))
}
