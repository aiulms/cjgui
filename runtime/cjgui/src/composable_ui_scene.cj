package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*

public class CjguiComposableUiScene {
    public let version: Int64
    public let viewport: CjguiComposableUiRect
    private let resolvedNodes: ArrayList<CjguiComposableUiLayoutNode>
    private let resolvedVisualGeometry: ArrayList<CjguiComposableUiVisualGeometry>
    private let validValue: Bool
    private let layoutErrorValue: String
    private let layoutDiagnosticValue: String
    let hasSelectionBackground: Bool
    let hasPlatformSelectionBackground: Bool
    public init(version: Int64, viewport: CjguiComposableUiRect, nodes: ArrayList<CjguiComposableUiLayoutNode>,
        valid!: Bool = true, layoutError!: String = "", layoutDiagnostic!: String = "") {
        this.version = version
        this.viewport = viewport
        this.resolvedNodes = ArrayList<CjguiComposableUiLayoutNode>(nodes)
        let geometries = ArrayList<CjguiComposableUiVisualGeometry>()
        let ancestry = ArrayList<Int64>()
        var depth: Int64 = 0
        var geometryError = ""
        var index: Int64 = 0
        var selectionBackground = false
        var platformSelectionBackground = false
        while (index < nodes.size) {
            let node = nodes[index]
            for (run in node.textStyleRuns) {
                if (run.isSelectionBackground()) { selectionBackground = true }
                if (run.usesPlatformSelectionBackground()) { platformSelectionBackground = true }
            }
            if (let Some(reason) <- cjguiSelectionBackgroundRunsRejection(node.value, node.textStyleRuns)) {
                geometryError = reason
            }
            while (depth > 0 && ancestry[depth - 1] + nodes[ancestry[depth - 1]].subtreeNodeCount <= index) {
                depth -= 1
            }
            // A paint-only presentation may replace the local translation
            // without changing the integer layout or declared target.
            let localX = node.style.translateX
            let localY = node.style.translateY
            let parentX = if (depth > 0) { geometries[ancestry[depth - 1]].translateX } else { 0.0 }
            let parentY = if (depth > 0) { geometries[ancestry[depth - 1]].translateY } else { 0.0 }
            let x = parentX + localX
            let y = parentY + localY
            if (node.subtreeNodeCount < 1 || index + node.subtreeNodeCount > nodes.size) {
                geometryError = "translation_subtree_span_invalid"
            } else if (localX.isNaN() || localX.isInf() || localY.isNaN() || localY.isInf() ||
                localX < -1024.0 || localX > 1024.0 || localY < -1024.0 || localY > 1024.0) {
                geometryError = "translation_value_invalid"
            } else if (x.isNaN() || x.isInf() || y.isNaN() || y.isInf() ||
                x < -4096.0 || x > 4096.0 || y < -4096.0 || y > 4096.0 ||
                Float64(node.bounds.x) + x < -1000000000.0 ||
                Float64(node.bounds.x) + Float64(node.bounds.width) + x > 1000000000.0 ||
                Float64(node.bounds.y) + y < -1000000000.0 ||
                Float64(node.bounds.y) + Float64(node.bounds.height) + y > 1000000000.0) {
                geometryError = "translation_cumulative_invalid"
            }
            let clipXs = ArrayList<Float64>()
            let clipYs = ArrayList<Float64>()
            for (clip in node.clipConstraints()) {
                var ownerX = 0.0
                var ownerY = 0.0
                if (clip.ownerIdentity.size > 0) {
                    var found = false
                    var ancestor: Int64 = 0
                    while (ancestor < depth) {
                        let ancestorIndex = ancestry[ancestor]
                        if (nodes[ancestorIndex].identityKey == clip.ownerIdentity) {
                            ownerX = geometries[ancestorIndex].translateX
                            ownerY = geometries[ancestorIndex].translateY
                            found = true
                        }
                        ancestor += 1
                    }
                    if (!found) { geometryError = "translation_clip_owner_invalid" }
                }
                clipXs.add(ownerX)
                clipYs.add(ownerY)
            }
            geometries.add(CjguiComposableUiVisualGeometry(x, y, clipXs, clipYs,
                scaleX: node.style.scaleX, scaleY: node.style.scaleY))
            if (depth < ancestry.size) { ancestry[depth] = index } else { ancestry.add(index) }
            depth += 1
            index += 1
        }
        this.resolvedVisualGeometry = geometries
        this.hasSelectionBackground = selectionBackground
        this.hasPlatformSelectionBackground = platformSelectionBackground
        this.validValue = valid && geometryError.size == 0
        this.layoutErrorValue = if (layoutError.size > 0) { layoutError } else { geometryError }
        this.layoutDiagnosticValue = layoutDiagnostic
    }
    public func nodes(): ArrayList<CjguiComposableUiLayoutNode> {
        return ArrayList<CjguiComposableUiLayoutNode>(resolvedNodes)
    }
    public func isValid(): Bool {
        return validValue
    }
    public func layoutError(): String {
        return layoutErrorValue
    }

    /// Bounded, additive location detail for a layout refusal. Empty when the
    /// scene is valid or the failure has no structured detail. `layoutError()`
    /// keeps its exact machine token, so existing consumers are unaffected.
    public func layoutDiagnostic(): String {
        return layoutDiagnosticValue
    }
    public func visualGeometryAt(index: Int64): CjguiComposableUiVisualGeometry {
        return resolvedVisualGeometry[index]
    }
    public func visualGeometryForId(nodeId: Int64): ?CjguiComposableUiVisualGeometry {
        var index: Int64 = 0
        while (index < resolvedNodes.size) {
            if (resolvedNodes[index].nodeId == nodeId) { return Some(resolvedVisualGeometry[index]) }
            index += 1
        }
        return None
    }
    public func visualBoundsForId(nodeId: Int64): ?CjguiComposableUiVisualRect {
        var index: Int64 = 0
        while (index < resolvedNodes.size) {
            if (resolvedNodes[index].nodeId == nodeId) {
                return Some(resolvedVisualGeometry[index].visualBounds(resolvedNodes[index].bounds))
            }
            index += 1
        }
        return None
    }
    public func nodeForId(nodeId: Int64): CjguiComposableUiLayoutNode {
        for (node in resolvedNodes) {
            if (node.nodeId == nodeId) {
                return node
            }
        }
        return CjguiComposableUiLayoutNode.missing()
    }
    public func resolveInput(nodeId: Int64, resourceId: Int64, nodeKind: Int64, projectionVersion: Int64): CjguiComposableUiLayoutNode {
        if (!validValue || projectionVersion != version) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let node = nodeForId(nodeId)
        if (!node.canReceiveInput() || node.resourceId != resourceId || node.nodeKind != nodeKind) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return node
    }
    /// Resolve a node that opted into pointer reporting but is deliberately NOT
    /// an input. A read-only presentation surface needs click coordinates, yet
    /// `resolveInput` refuses anything that cannot receive editable input, which
    /// left its ACTIVATE/FOCUS events rejected before reaching the controller.
    /// Identity and version checks stay identical to `resolveInput`.
    public func resolvePointerTarget(nodeId: Int64, resourceId: Int64, nodeKind: Int64, projectionVersion: Int64): CjguiComposableUiLayoutNode {
        if (!validValue || projectionVersion != version) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let node = nodeForId(nodeId)
        if (node.resourceId != resourceId || node.nodeKind != nodeKind) {
            return CjguiComposableUiLayoutNode.missing()
        }
        if (!node.canReceiveInput() && !node.style.pointerInteractive) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return node
    }
    /// Resolve a SCROLL intent for a node that declared wheel eligibility
    /// instead of being a scroll-area/input kind. Native hit routing already
    /// admits such a container (`scrollNodeContainingPoint` matches
    /// `wheelScrollable`), so the accepted projection must admit the same node
    /// for the same intent or the two halves disagree and the gesture is
    /// dropped. Identity and version checks mirror `resolvePointerTarget`;
    /// this resolver is deliberately scroll-only (a wheel-eligible container is
    /// not a click/keyboard/focus target).
    public func resolveWheelTarget(nodeId: Int64, resourceId: Int64, nodeKind: Int64, projectionVersion: Int64): CjguiComposableUiLayoutNode {
        if (!validValue || projectionVersion != version) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let node = nodeForId(nodeId)
        if (node.resourceId != resourceId || node.nodeKind != nodeKind) {
            return CjguiComposableUiLayoutNode.missing()
        }
        if (!node.isEnabled || (!node.style.wheelScrollable && node.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA)) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return node
    }
    /// Platform-owned selection is not an edit. Allow it for an enabled
    /// read-only text field while retaining the same full identity/version
    /// check used for editable input.
    public func resolveSelection(nodeId: Int64, resourceId: Int64, nodeKind: Int64, projectionVersion: Int64): CjguiComposableUiLayoutNode {
        if (!validValue || projectionVersion != version) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let node = nodeForId(nodeId)
        let isText = node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind ==
            CJGUI_COMPOSABLE_UI_INTEGER_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        if (!isText || !node.isEnabled || node.resourceId != resourceId || node.nodeKind != nodeKind) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return node
    }
    /// Resolve a selection change made on the platform text proxy of a presentation TEXT
    /// node. The node must have declared itself pointer-interactive, be enabled and not be
    /// read-only, which is the same admission the Linux proxy applies before it takes the
    /// gesture. Identity and version checks stay identical to `resolveSelection`.
    public func resolvePresentationTextSelection(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        projectionVersion: Int64): CjguiComposableUiLayoutNode {
        if (!validValue || projectionVersion != version) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let node = nodeForId(nodeId)
        if (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !node.isEnabled || node.isReadOnly ||
            !node.style.pointerInteractive || node.resourceId != resourceId || node.nodeKind != nodeKind) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return node
    }
    public func hitTest(x: Int64, y: Int64): CjguiComposableUiLayoutNode {
        return hitTestVisual(Float64(x), Float64(y))
    }
    /// Exact point hit test against this accepted scene. The native pointer
    /// ingress uses the same Float64 visual and clip rectangles.
    public func hitTestVisual(x: Float64, y: Float64): CjguiComposableUiLayoutNode {
        if (!validValue) {
            return CjguiComposableUiLayoutNode.missing()
        }
        // Prefer the INNERMOST input-capable node under the point, not merely the last node in resolved
        // order. A scroll area / column that CONTAINS interactive text is itself input-capable, so it used
        // to win this loop and swallow clicks meant for the text inside it (measured 2026-09-25: a click on
        // a body fragment delivered the event to the scroll node 311 and the caret never moved). The
        // smallest containing area is the innermost target; ties keep the previous topmost preference.
        var best = CjguiComposableUiLayoutNode.missing()
        var bestRect = CjguiComposableUiVisualRect(0.0, 0.0, 0.0, 0.0)
        var found = false
        var index = resolvedNodes.size - 1
        while (index >= 0) {
            let node = resolvedNodes[index]
            let geometry = resolvedVisualGeometry[index]
            let visual = geometry.visualBounds(node.bounds)
            if (node.canReceiveInput() && visual.contains(x, y) &&
                geometry.containsClips(node.clipConstraints(), x, y)) {
                // Topmost wins; a later (lower, usually deeper) node may take over ONLY when it lies strictly
                // inside the current best. Comparing AREA alone let a small sibling in a LOWER layer beat a
                // large upper layer that also contained the point (regression introduced 2026-09-25), while
                // containment still keeps the original fix: the body fragment inside the scroll node wins.
                let insideBest = cjguiComposableVisualHitMayTakeOver(bestRect, visual)
                if (!found || insideBest) {
                    best = node
                    bestRect = visual
                    found = true
                }
            }
            index -= 1
        }
        return best
    }
    public func focusScopeForNode(nodeId: Int64): String {
        return nodeForId(nodeId).inputScopeId
    }
}

/// Derives the external read-only window context from the exact component
/// declaration passed to the layout engine. A consumer never maintains a
/// parallel window/group/control relation table: moving, adding or removing a
/// node changes this output on the next scene submission.
public class CjguiComposableUiWindowProjectionBuilder {
    public static func fromScene(
        root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene,
        focusedNodeId!: Int64 = -1,
        selectionStart!: Int64 = 0,
        selectionEnd!: Int64 = 0,
        nativeSubmissionVersion!: Int64 = -1,
        sessionIdentity!: String = "unavailable",
        acceptedSceneVersion!: Int64 = 0,
        submittedSceneVersion!: Int64 = -1,
        submittedFrameIndex!: Int64 = -1,
        observedMetalCompletionFrameIndex!: Int64 = -1,
        observedMetalFailureFrameIndex!: Int64 = -1,
        observedMetalGpuDurationMicros!: Int64 = -1,
        overlayDrawnSceneVersion!: Int64 = -1,
        pendingRefreshReason!: String = "none",
        lastNativeFailure!: String = "none",
        buildPassCount!: Int64 = 0,
        layoutPassCount!: Int64 = 0,
        nativeSubmissionCount!: Int64 = 0,
        lastBuildElapsedMs!: Int64 = 0,
        lastLayoutElapsedMs!: Int64 = 0,
        lastNativeMeasurementElapsedMs!: Int64 = 0,
        lastNativeStageAndSubmitElapsedMs!: Int64 = 0,
        lastNativeMeasurementCallCount!: Int64 = 0,
        layoutReuseHitCount!: Int64 = 0,
        layoutReuseMissCount!: Int64 = 0,
        layoutReuseRevalidationNodeCount!: Int64 = 0,
        layoutReuseReplayedNodeCount!: Int64 = 0,
        layoutReuseEntryCount!: Int64 = 0
    ): CjguiSharedOperationWindowProjection {
        let nodes = ArrayList<CjguiSharedOperationWindowNode>()
        let relations = ArrayList<CjguiSharedOperationRelation>()
        let fieldValues = ArrayList<CjguiSharedOperationWindowFieldValue>()
        let collections = ArrayList<CjguiSharedOperationWindowCollection>()
        appendNode(root, "", "", true, nodes, relations, fieldValues, collections)
        let focused = scene.nodeForId(focusedNodeId)
        let focusId = if (focused.nodeId == focusedNodeId) {
            focused.semanticId
        } else {
            ""
        }
        let isTextSelection = focusId.size > 0 && (focused.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
            focused.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT || focused.nodeKind ==
            CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        let start = if (selectionStart < 0) {
            0
        } else {
            selectionStart
        }
        let end = if (selectionEnd < start) {
            start
        } else {
            selectionEnd
        }
        return CjguiSharedOperationWindowProjection(
            true,
            scene.version,
            nativeSubmissionVersion,
            "unavailable",
            focusId,
            start,
            end,
            relations,
            nodes: nodes,
            fieldValues: fieldValues,
            collections: collections,
            hasTextSelection: isTextSelection,
            sessionIdentity: sessionIdentity,
            acceptedSceneVersion: acceptedSceneVersion,
            submittedSceneVersion: submittedSceneVersion,
            submittedFrameIndex: submittedFrameIndex,
            observedMetalCompletionFrameIndex: observedMetalCompletionFrameIndex,
            observedMetalFailureFrameIndex: observedMetalFailureFrameIndex,
            observedMetalGpuDurationMicros: observedMetalGpuDurationMicros,
            overlayDrawnSceneVersion: overlayDrawnSceneVersion,
            pendingRefreshReason: pendingRefreshReason,
            lastNativeFailure: lastNativeFailure,
            buildPassCount: buildPassCount,
            layoutPassCount: layoutPassCount,
            nativeSubmissionCount: nativeSubmissionCount,
            lastBuildElapsedMs: lastBuildElapsedMs,
            lastLayoutElapsedMs: lastLayoutElapsedMs,
            lastNativeMeasurementElapsedMs: lastNativeMeasurementElapsedMs,
            lastNativeStageAndSubmitElapsedMs: lastNativeStageAndSubmitElapsedMs,
            lastNativeMeasurementCallCount: lastNativeMeasurementCallCount,
            layoutReuseHitCount: layoutReuseHitCount,
            layoutReuseMissCount: layoutReuseMissCount,
            layoutReuseRevalidationNodeCount: layoutReuseRevalidationNodeCount,
            layoutReuseReplayedNodeCount: layoutReuseReplayedNodeCount,
            layoutReuseEntryCount: layoutReuseEntryCount
        )
    }

    private static func appendNode(
        node: CjguiComposableUiNode,
        parentKind: String,
        parentSemanticId: String,
        isRoot: Bool,
        outputNodes: ArrayList<CjguiSharedOperationWindowNode>,
        outputRelations: ArrayList<CjguiSharedOperationRelation>,
        outputFieldValues: ArrayList<CjguiSharedOperationWindowFieldValue>,
        outputCollections: ArrayList<CjguiSharedOperationWindowCollection>
    ): Unit {
        let kind = semanticNodeKind(node, isRoot)
        let resourceIds = nodeResourceIds(node)
        outputNodes.add(CjguiSharedOperationWindowNode(node.nodeId, node.semanticId, kind, resourceIds))
        if (!isRoot) {
            outputRelations.add(
                CjguiSharedOperationRelation(
                    parentKind,
                    parentSemanticId,
                    "CONTAINS",
                    kind,
                    node.semanticId,
                    resourceIds: resourceIds
                )
            )
        }
        if (node.layerId().size > 0 && node.layerKind().size > 0) {
            outputRelations.add(
                CjguiSharedOperationRelation(
                    "layer",
                    node.layerId(),
                    "HAS_KIND",
                    "layer_kind",
                    node.layerKind()
                )
            )
            // A layer declared without a component owner (for example a
            // panel anchored by reference) has no identifier to publish.
            // Omitting the relation is the honest projection; an empty
            // target would violate the public snapshot contract.
            if (node.layerOwnerSemanticId().size > 0) {
                outputRelations.add(
                    CjguiSharedOperationRelation(
                        "layer",
                        node.layerId(),
                        "OWNS_CONTEXT",
                        "component",
                        node.layerOwnerSemanticId()
                    )
                )
            }
            if (node.layerAnchorSemanticId().size > 0) {
                outputRelations.add(
                    CjguiSharedOperationRelation(
                        "layer",
                        node.layerId(),
                        "ANCHORED_TO",
                        "component",
                        node.layerAnchorSemanticId()
                    )
                )
            }
            outputRelations.add(
                CjguiSharedOperationRelation(
                    "layer",
                    node.layerId(),
                    "FOCUS_SCOPE",
                    "scope",
                    node.layerId()
                )
            )
        }
        if (let Some(source) <- node.layoutVirtualListSource()) {
            if (let Some(state) <- node.layoutVirtualListState()) {
                outputCollections.add(
                    CjguiSharedOperationWindowCollection(
                        node.semanticId,
                        source.itemCount(),
                        state.materializedStart(),
                        state.materializedEnd(),
                        state.selectedKey(),
                        state.focusedKey()
                    )
                )
            }
        } else if (let Some(source) <- node.layoutVariableHeightListSource()) {
            if (let Some(state) <- node.layoutVirtualListState()) {
                outputCollections.add(
                    CjguiSharedOperationWindowCollection(
                        node.semanticId,
                        source.itemCount(),
                        state.materializedStart(),
                        state.materializedEnd(),
                        state.selectedKey(),
                        state.focusedKey()
                    )
                )
            }
        }
        let operationResourceId = projectedResourceId(node)
        // State role and shown value are direct component declarations. This
        // covers both controls and read-only text without forcing an external
        // client to parse underscores from an opaque relation target.
        if (operationResourceId >= 0 && node.fieldId.size > 0 && node.displayValueRole.size > 0) {
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(
                    node.semanticId,
                    operationResourceId,
                    node.fieldId,
                    node.displayValueRole,
                    "component_value",
                    CjguiSharedOperationValue.string(node.value)
                )
            )
        }
        // Pointer controls publish value/range facts as ordinary semantic
        // fields. They are read-only projections; an external write still
        // has to enter the consumer's existing owner/CAS action path.
        if (operationResourceId >= 0 && node.pointerControlRole == "slider") {
            let current = if (let Some(parsed) <- Int64.tryParse(node.value)) {
                parsed
            } else {
                node.pointerControlMinimum
            }
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "value", "control",
                    "pointer_value", CjguiSharedOperationValue.integer(current)))
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "minimum", "control",
                    "pointer_range", CjguiSharedOperationValue.integer(node.pointerControlMinimum)))
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "maximum", "control",
                    "pointer_range", CjguiSharedOperationValue.integer(node.pointerControlMaximum)))
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "step", "control",
                    "pointer_range", CjguiSharedOperationValue.integer(node.pointerControlStep)))
        } else if (operationResourceId >= 0 && node.pointerControlRole == "split_handle") {
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "firstSize", "control",
                    "pointer_value", CjguiSharedOperationValue.integer(node.pointerControlFirstSize)))
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "minimumFirst", "control",
                    "pointer_range", CjguiSharedOperationValue.integer(node.pointerControlMinimum)))
            outputFieldValues.add(
                CjguiSharedOperationWindowFieldValue(node.semanticId, operationResourceId, "minimumSecond", "control",
                    "pointer_range", CjguiSharedOperationValue.integer(node.pointerControlSecondMinimum)))
        }
        if (operationResourceId >= 0 && kind == "control") {
            let resourceSemanticId = "resource${operationResourceId}"
            outputRelations.add(
                CjguiSharedOperationRelation(
                    "control",
                    node.semanticId,
                    "TARGETS",
                    "resource",
                    resourceSemanticId,
                    resourceIds: resourceIds
                )
            )
            if (node.fieldId.size > 0) {
                outputRelations.add(
                    CjguiSharedOperationRelation(
                        "control",
                        node.semanticId,
                        "BINDS",
                        "field",
                        "${resourceSemanticId}_${node.fieldId}",
                        resourceIds: resourceIds
                    )
                )
            }
            if (node.operationActionName.size > 0) {
                outputRelations.add(
                    CjguiSharedOperationRelation(
                        "control",
                        node.semanticId,
                        "INVOKES",
                        "action",
                        node.operationActionName,
                        resourceIds: resourceIds
                    )
                )
            }
        }
        for (child in node.children()) {
            appendNode(child, kind, node.semanticId, false, outputNodes, outputRelations, outputFieldValues,
                outputCollections)
        }
    }

    private static func nodeResourceIds(node: CjguiComposableUiNode): ArrayList<Int64> {
        let resourceId = projectedResourceId(node)
        if (resourceId < 0) {
            return ArrayList<Int64>()
        }
        return ArrayList<Int64>([resourceId])
    }

    private static func projectedResourceId(node: CjguiComposableUiNode): Int64 {
        return if (node.operationResourceId >= 0) {
            node.operationResourceId
        } else {
            node.resourceId
        }
    }

    private static func semanticNodeKind(node: CjguiComposableUiNode, isRoot: Bool): String {
        if (isRoot) {
            return "window"
        }
        if (node.layerId().size > 0 && node.layerKind().size > 0) {
            return "layer"
        }
        let nodeKind = node.nodeKind
        if (nodeKind == CJGUI_COMPOSABLE_UI_BUTTON || nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || nodeKind ==
            CJGUI_COMPOSABLE_UI_INTEGER_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || nodeKind ==
            CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA || nodeKind ==
            CJGUI_COMPOSABLE_UI_SPLIT_HANDLE || nodeKind == CJGUI_COMPOSABLE_UI_SLIDER) {
            return "control"
        }
        if (nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            return "text"
        }
        return "group"
    }
}
