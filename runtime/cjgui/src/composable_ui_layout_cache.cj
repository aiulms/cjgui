package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*

class CjguiComposableUiLayoutWorkCounter {
    var recursiveNodeLayoutCount: Int64 = 0
    var verticalContainerSolveCount: Int64 = 0
    var horizontalContainerSolveCount: Int64 = 0
    var layerHostSolveCount: Int64 = 0
    var scrollAreaSolveCount: Int64 = 0
    var scrollLayout: ?(Int64, Int64) = None
    var resourceGeneration: UInt64 = 0u64
    var reuseTranslatedScrollContent: Bool = true
    /// Hidden tab pages this solve presented WITHOUT measuring or drawing them.
    var hiddenTabPageCount: Int64 = 0
    var clipConstraintCapacityExceeded: Bool = false
    /// 定位信息：第一个超出裁剪约束容量的节点、当前深度/上限与约束链。
    /// 只用于诊断，不改变拒绝语义或容量。
    var clipCapacityDiagnostic: String = ""
    var dynamicIdentityIssue: String = ""
    /// Named fatal layout declaration issue (for example an invalid aspect
    /// ratio). It invalidates the whole candidate scene, never a zero-size
    /// success.
    var layoutIssue: String = ""
    /// Distinct public viewports staged by this solve.
    var stagedViewports: ArrayList<CjguiComposableUiScrollViewport> = ArrayList<CjguiComposableUiScrollViewport>()
    /// Candidate split track facts staged by this solve.
    var stagedSplitTracks: ArrayList<CjguiComposableUiSplitTrackFact> = ArrayList<CjguiComposableUiSplitTrackFact>()
}

/// One immutable, Cangjie-owned entry for a stable top-level composition
/// region. It retains resolved scalar layout nodes, never a component node,
/// native handle, renderer scene, or business owner.
private class CjguiComposableUiLayoutReuseCacheEntry {
    let regionNodeId: Int64
    let signature: String
    let nodes: ArrayList<CjguiComposableUiLayoutNode>
    let retainedNodeCount: Int64
    let retainedStringBytes: Int64
    let retainedBytes: Int64
    init(regionNodeId: Int64, signature: String, nodes: ArrayList<CjguiComposableUiLayoutNode>,
        retainedNodeCount: Int64, retainedStringBytes: Int64, retainedBytes: Int64) {
        this.regionNodeId = regionNodeId
        this.signature = signature
        this.nodes = ArrayList<CjguiComposableUiLayoutNode>(nodes)
        this.retainedNodeCount = retainedNodeCount
        this.retainedStringBytes = retainedStringBytes
        this.retainedBytes = retainedBytes
    }
}

/// Exact string payload accounting plus a conservative scalar-node envelope.
/// It is intentionally derived from resolved output instead of from the
/// signature: a short caller key must never evade the retained-output cap.
private class CjguiComposableUiLayoutReuseRetention {
    let nodeCount: Int64
    let stringBytes: Int64
    let totalBytes: Int64
    init(nodeCount: Int64, stringBytes: Int64, totalBytes: Int64) {
        this.nodeCount = nodeCount
        this.stringBytes = stringBytes
        this.totalBytes = totalBytes
    }
}

class CjguiComposableUiLayoutReuseSignature {
    let regionNodeId: Int64
    let isCacheable: Bool
    let value: String
    let nodeCount: Int64
    init(regionNodeId: Int64, isCacheable: Bool, value: String, nodeCount: Int64) {
        this.regionNodeId = regionNodeId
        this.isCacheable = isCacheable
        this.value = value
        this.nodeCount = nodeCount
    }
}

/// Optional cross-pass cache for stable composition regions. The canonical
/// solver still owns every resolved scene; this cache only replays a prior
/// region when its current value-derived signature, bounds, clip chain and
/// inherited input scope are all exact matches. The fixed entry and byte caps
/// deliberately decline reuse for unbounded text rather than retaining it.
let cjguiScrollContentLayoutTrace = getVariable("CJGUI_SCROLL_CONTENT_LAYOUT_TRACE") == Some("1")

public class CjguiComposableUiLayoutReuseCache {
    private let maximumEntryCount: Int64
    private let maximumSignatureBytes: Int64
    private let maximumRetainedNodeCount: Int64
    private let maximumRetainedStringBytes: Int64
    private let maximumRetainedBytes: Int64
    // Full structural signatures walk and encode every direct region. They
    // remain available only for diagnostics; production caches require the
    // caller's explicit stable-region key before doing cross-pass work.
    private let permitsStructuralSignatures: Bool
    private var entries: ArrayList<CjguiComposableUiLayoutReuseCacheEntry>
    private var pendingEntries: ArrayList<CjguiComposableUiLayoutReuseCacheEntry>
    private var passHitCountValue: Int64
    private var passMissCountValue: Int64
    private var passRevalidationNodeCountValue: Int64
    private var passReplayedNodeCountValue: Int64
    private var retainedNodeCountValue: Int64
    private var retainedStringBytesValue: Int64
    private var retainedBytesValue: Int64
    private var pendingNodeCountValue: Int64
    private var pendingStringBytesValue: Int64
    private var pendingBytesValue: Int64
    private var passBudgetSkipCountValue: Int64

    public init(maxEntries!: Int64 = 4, maxSignatureBytes!: Int64 = 262144, maxRetainedNodes!: Int64 = 1024,
        maxRetainedStringBytes!: Int64 = 262144, maxRetainedBytes!: Int64 = 524288,
        allowStructuralSignatures!: Bool = false) {
        this.maximumEntryCount = if (maxEntries < 1) {
            1
        } else if (maxEntries > 8) {
            8
        } else {
            maxEntries
        }
        this.maximumSignatureBytes = if (maxSignatureBytes < 1024) {
            1024
        } else if (maxSignatureBytes > 524288) {
            524288
        } else {
            maxSignatureBytes
        }
        this.maximumRetainedNodeCount = if (maxRetainedNodes < 1) {
            1
        } else if (maxRetainedNodes > 8192) {
            8192
        } else {
            maxRetainedNodes
        }
        this.maximumRetainedStringBytes = if (maxRetainedStringBytes < 1024) {
            1024
        } else if (maxRetainedStringBytes > 524288) {
            524288
        } else {
            maxRetainedStringBytes
        }
        this.maximumRetainedBytes = if (maxRetainedBytes < 4096) {
            4096
        } else if (maxRetainedBytes > 1048576) {
            1048576
        } else {
            maxRetainedBytes
        }
        this.permitsStructuralSignatures = allowStructuralSignatures
        this.entries = ArrayList<CjguiComposableUiLayoutReuseCacheEntry>()
        this.pendingEntries = ArrayList<CjguiComposableUiLayoutReuseCacheEntry>()
        this.passHitCountValue = 0
        this.passMissCountValue = 0
        this.passRevalidationNodeCountValue = 0
        this.passReplayedNodeCountValue = 0
        this.retainedNodeCountValue = 0
        this.retainedStringBytesValue = 0
        this.retainedBytesValue = 0
        this.pendingNodeCountValue = 0
        this.pendingStringBytesValue = 0
        this.pendingBytesValue = 0
        this.passBudgetSkipCountValue = 0
    }

    /// A failed solve never promotes its candidate entries. Existing accepted
    /// entries remain derived data and can only be used after their full
    /// signature is revalidated on a later successful solve.
    func beginPass(): Unit {
        pendingEntries.clear()
        pendingNodeCountValue = 0
        pendingStringBytesValue = 0
        pendingBytesValue = 0
        passHitCountValue = 0
        passMissCountValue = 0
        passRevalidationNodeCountValue = 0
        passReplayedNodeCountValue = 0
        passBudgetSkipCountValue = 0
    }

    func discardPass(): Unit {
        pendingEntries.clear()
        pendingNodeCountValue = 0
        pendingStringBytesValue = 0
        pendingBytesValue = 0
    }

    func commitPass(): Unit {
        for (candidate in pendingEntries) {
            var existingIndex: Int64 = 0
            while (existingIndex < entries.size) {
                if (entries[existingIndex].regionNodeId == candidate.regionNodeId) {
                    removeAcceptedEntry(existingIndex)
                    break
                }
                existingIndex += 1
            }
            while (entries.size >= maximumEntryCount || retainedNodeCountValue + candidate.retainedNodeCount >
                    maximumRetainedNodeCount || retainedStringBytesValue + candidate.retainedStringBytes >
                    maximumRetainedStringBytes || retainedBytesValue + candidate.retainedBytes > maximumRetainedBytes) {
                if (entries.size == 0) {
                    passBudgetSkipCountValue += 1
                    break
                }
                removeAcceptedEntry(0)
            }
            if (candidateFits(candidate)) {
                entries.add(candidate)
                retainedNodeCountValue += candidate.retainedNodeCount
                retainedStringBytesValue += candidate.retainedStringBytes
                retainedBytesValue += candidate.retainedBytes
            }
        }
        pendingEntries.clear()
        pendingNodeCountValue = 0
        pendingStringBytesValue = 0
        pendingBytesValue = 0
    }

    func signatureFor(node: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
        parentClipConstraints: ArrayList<CjguiComposableUiClipConstraint>, inheritedInputScope: String,
        measurementEnvironmentKey: String): CjguiComposableUiLayoutReuseSignature {
        // An arbitrary `TextMeasurer` has no identity or generation contract.
        // Declining it is the only safe public default for a shared cache.
        if (measurementEnvironmentKey.size == 0) {
            return CjguiComposableUiLayoutReuseSignature(node.nodeId, false, "", 0)
        }
        let explicitReuseKey = node.layoutReuseKey()
        if (explicitReuseKey.size == 0 && !permitsStructuralSignatures) {
            return CjguiComposableUiLayoutReuseSignature(node.nodeId, false, "", 0)
        }
        let builder = StringBuilder(256)
        let byteCount = ArrayList<Int64>([0])
        let nodeCount = ArrayList<Int64>([0])
        let cacheable = ArrayList<Bool>([true])
        appendString(builder, byteCount, cacheable, "layout-region-v2")
        appendString(builder, byteCount, cacheable, measurementEnvironmentKey)
        appendRect(builder, byteCount, cacheable, bounds)
        appendString(builder, byteCount, cacheable, inheritedInputScope)
        appendInt(builder, byteCount, cacheable, parentClipConstraints.size)
        for (constraint in parentClipConstraints) {
            appendRect(builder, byteCount, cacheable, constraint.rect)
            appendInt(builder, byteCount, cacheable, constraint.cornerRadius)
            appendString(builder, byteCount, cacheable, constraint.ownerIdentity)
        }
        // Opt-in keys are only accepted for ordinary regions. The caller
        // must include every relevant descendant input in the key; bounds,
        // clipping and inherited scope remain engine-owned and are always
        // included above. Layer hosts and scroll areas stay canonical because
        // their output depends on anchor ordering or mutable materialization.
        if (explicitReuseKey.size > 0 && node.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA && node.nodeKind !=
            CJGUI_COMPOSABLE_UI_LAYER_HOST && node.layerId().size == 0 && node.layerKind().size == 0 &&
            !containsNonCacheableDescendant(node, nodeCount)) {
            appendString(builder, byteCount, cacheable, "layout-region-key-v1")
            appendString(builder, byteCount, cacheable, explicitReuseKey)
            // The key owns descendant CONTENT; the root declaration itself
            // remains engine-owned and must be encoded without a second walk.
            let rootCount = ArrayList<Int64>([0])
            appendNode(builder, byteCount, rootCount, cacheable, node, includeChildren: false)
        } else {
            if (!permitsStructuralSignatures) {
                // An explicit key may still have required a descendant scan
                // before it was rejected (for example nested scroll/layer).
                // Keep that actual safety work visible in the pass metrics.
                return CjguiComposableUiLayoutReuseSignature(node.nodeId, false, "", nodeCount[0])
            }
            appendNode(builder, byteCount, nodeCount, cacheable, node)
        }
        return CjguiComposableUiLayoutReuseSignature(node.nodeId, cacheable[0], if (cacheable[0]) {
            builder.toString()
        } else {
            ""
        }, nodeCount[0])
    }

    func scrollContentSignature(node: CjguiComposableUiNode, bounds: CjguiComposableUiRect,
        fixedClips: ArrayList<CjguiComposableUiClipConstraint>, inputScope: String,
        environment: String, viewport: CjguiComposableUiScrollViewport, revision: Int64,
        resourceGeneration: UInt64): ?CjguiComposableUiLayoutReuseSignature {
        if (environment.isEmpty() || viewport.originStageRefusal().size > 0 ||
            viewport.pendingOriginAnchor().isSome() || viewport.stagedOriginNavigation() ||
            viewport.layoutOriginOffset() != viewport.acceptedOriginOffset() ||
            !canTranslateScrollContent(node)) { return None }
        let builder = StringBuilder(256)
        let bytes = ArrayList<Int64>([0])
        let cacheable = ArrayList<Bool>([true])
        appendString(builder, bytes, cacheable, "scroll-content-v1")
        appendString(builder, bytes, cacheable, environment)
        appendString(builder, bytes, cacheable, inputScope)
        appendString(builder, bytes, cacheable, "${resourceGeneration}")
        appendInt(builder, bytes, cacheable, viewport.viewStateIdentity())
        appendInt(builder, bytes, cacheable, viewport.acceptedOriginOffset())
        appendInt(builder, bytes, cacheable, revision)
        appendRect(builder, bytes, cacheable, bounds)
        appendInt(builder, bytes, cacheable, fixedClips.size)
        for (clip in fixedClips) {
            appendRect(builder, bytes, cacheable, clip.rect)
            appendInt(builder, bytes, cacheable, clip.cornerRadius)
            appendString(builder, bytes, cacheable, clip.ownerIdentity)
        }
        appendNode(builder, bytes, ArrayList<Int64>([0]), cacheable, node, includeChildren: false)
        if (!cacheable[0]) { return None }
        return Some(CjguiComposableUiLayoutReuseSignature(node.nodeId, true, builder.toString(), 0))
    }

    // A moving clip can coincide with a fixed clip when cached. Layout folds
    // equal clips together, so only subtrees without their own clip preserve
    // the same clip ownership under translation.
    // Geometry-only reuse still builds the current scene and rechecks identity.
    private func canTranslateScrollContent(node: CjguiComposableUiNode): Bool {
        if (node.style.clipsContent || node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA ||
            node.nodeKind == CJGUI_COMPOSABLE_UI_LAYER_HOST ||
            node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER || node.isSplitView() || node.isTabsContainer() ||
            node.isTabPage() || node.layerId().size > 0 || node.layerKind().size > 0 ||
            node.scopedIdentity().isSome() || node.imageTransferOffer.isSome()) { return false }
        for (child in node.children()) {
            if (!canTranslateScrollContent(child)) { return false }
        }
        return true
    }

    func replay(signature: CjguiComposableUiLayoutReuseSignature): ?ArrayList<CjguiComposableUiLayoutNode> {
        passRevalidationNodeCountValue += signature.nodeCount
        if (!signature.isCacheable) {
            return None
        }
        for (entry in entries) {
            if (entry.signature == signature.value) {
                passHitCountValue += 1
                passReplayedNodeCountValue += entry.nodes.size
                return Some(ArrayList<CjguiComposableUiLayoutNode>(entry.nodes))
            }
        }
        passMissCountValue += 1
        return None
    }

    func stage(signature: CjguiComposableUiLayoutReuseSignature, nodes: ArrayList<CjguiComposableUiLayoutNode>): Unit {
        if (!signature.isCacheable || nodes.size == 0) {
            return
        }
        let retention = retentionFor(nodes, signature.value.size)
        let candidate = CjguiComposableUiLayoutReuseCacheEntry(signature.regionNodeId, signature.value, nodes,
            retention.nodeCount, retention.stringBytes, retention.totalBytes)
        var existingIndex: Int64 = 0
        var priorNodeCount: Int64 = 0
        var priorStringBytes: Int64 = 0
        var priorBytes: Int64 = 0
        while (existingIndex < pendingEntries.size) {
            let existing = pendingEntries[existingIndex]
            if (existing.regionNodeId == signature.regionNodeId) {
                priorNodeCount = existing.retainedNodeCount
                priorStringBytes = existing.retainedStringBytes
                priorBytes = existing.retainedBytes
                break
            }
            existingIndex += 1
        }
        if (!candidateFits(candidate) || pendingNodeCountValue - priorNodeCount + candidate.retainedNodeCount >
            maximumRetainedNodeCount || pendingStringBytesValue - priorStringBytes + candidate.retainedStringBytes >
            maximumRetainedStringBytes || pendingBytesValue - priorBytes + candidate.retainedBytes > maximumRetainedBytes) {
            passBudgetSkipCountValue += 1
            return
        }
        if (existingIndex < pendingEntries.size) {
            let _ = pendingEntries.remove(at: existingIndex)
            pendingNodeCountValue -= priorNodeCount
            pendingStringBytesValue -= priorStringBytes
            pendingBytesValue -= priorBytes
        }
        pendingEntries.add(candidate)
        pendingNodeCountValue += candidate.retainedNodeCount
        pendingStringBytesValue += candidate.retainedStringBytes
        pendingBytesValue += candidate.retainedBytes
    }

    func passHitCount(): Int64 {
        return passHitCountValue
    }
    func passMissCount(): Int64 {
        return passMissCountValue
    }
    func passRevalidationNodeCount(): Int64 {
        return passRevalidationNodeCountValue
    }
    func passReplayedNodeCount(): Int64 {
        return passReplayedNodeCountValue
    }
    func entryCount(): Int64 {
        return entries.size
    }
    func retainedNodeCount(): Int64 {
        return retainedNodeCountValue
    }
    func retainedStringBytes(): Int64 {
        return retainedStringBytesValue
    }
    func retainedBytes(): Int64 {
        return retainedBytesValue
    }
    func pendingNodeCount(): Int64 {
        return pendingNodeCountValue
    }
    func pendingStringBytes(): Int64 {
        return pendingStringBytesValue
    }
    func pendingBytes(): Int64 {
        return pendingBytesValue
    }
    func passBudgetSkipCount(): Int64 {
        return passBudgetSkipCountValue
    }

    private func candidateFits(candidate: CjguiComposableUiLayoutReuseCacheEntry): Bool {
        return candidate.retainedNodeCount <= maximumRetainedNodeCount && candidate.retainedStringBytes <=
            maximumRetainedStringBytes && candidate.retainedBytes <= maximumRetainedBytes
    }

    private func removeAcceptedEntry(index: Int64): Unit {
        let removed = entries.remove(at: index)
        retainedNodeCountValue -= removed.retainedNodeCount
        retainedStringBytesValue -= removed.retainedStringBytes
        retainedBytesValue -= removed.retainedBytes
    }

    private func retentionFor(nodes: ArrayList<CjguiComposableUiLayoutNode>, signatureBytes: Int64): CjguiComposableUiLayoutReuseRetention {
        var stringBytes: Int64 = 0
        var scalarBytes: Int64 = signatureBytes
        for (node in nodes) {
            stringBytes += node.semanticId.size + node.label.size + node.value.size + node.actionName.size + node
                .fieldId
                .size + node.operationActionName.size + node.displayValueRole.size + node.imageResourcePath.size + node
                .imageResourceId
                .size + node.style.fontFamily.size + node.inputScopeId.size + node.layerId.size + node.layerKind.size
            for (run in node.textStyleRuns) {
                stringBytes += run.fontFamily.size
                scalarBytes += 128
            }
            // Fixed scalar/array headers plus all retained clipping scalars.
            let imageBytes = if (let Some(offer) <- node.imageTransferOffer) {
                offer.payloadByteCount
            } else { 0 }
            scalarBytes += 320 + node.clipConstraints().size * 40 + imageBytes
        }
        return CjguiComposableUiLayoutReuseRetention(nodes.size, stringBytes, scalarBytes + stringBytes)
    }

    private func containsNonCacheableDescendant(node: CjguiComposableUiNode, nodeCount: ArrayList<Int64>): Bool {
        nodeCount[0] += 1
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA || node.nodeKind == CJGUI_COMPOSABLE_UI_LAYER_HOST ||
            node.layerId().size > 0 || node.layerKind().size > 0) {
            return true
        }
        for (child in node.children()) {
            if (containsNonCacheableDescendant(child, nodeCount)) {
                return true
            }
        }
        return false
    }

    private func appendNode(builder: StringBuilder, byteCount: ArrayList<Int64>, nodeCount: ArrayList<Int64>,
        cacheable: ArrayList<Bool>, node: CjguiComposableUiNode, includeChildren!: Bool = true): Unit {
        if (!cacheable[0]) {
            return
        }
        nodeCount[0] += 1
        // Virtual materialization mutates its transient child range during a
        // solve, while layer bounds depend on sibling anchor output. Neither
        // is safe to replay as an independent region.
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA || node.nodeKind == CJGUI_COMPOSABLE_UI_LAYER_HOST ||
            node.layerId().size > 0 || node.layerKind().size > 0) {
            cacheable[0] = false
            return
        }
        appendInt(builder, byteCount, cacheable, node.nodeId)
        appendInt(builder, byteCount, cacheable, node.nodeKind)
        appendString(builder, byteCount, cacheable, node.semanticId)
        appendString(builder, byteCount, cacheable, CjguiComposableUiLayoutNode.identityKeyFor(node))
        appendString(builder, byteCount, cacheable, node.label)
        appendString(builder, byteCount, cacheable, node.value)
        appendString(builder, byteCount, cacheable, node.actionName)
        appendInt(builder, byteCount, cacheable, node.resourceId)
        appendInt(builder, byteCount, cacheable, node.semanticRole)
        appendString(builder, byteCount, cacheable, node.semanticLabel)
        appendString(builder, byteCount, cacheable, node.semanticHelp)
        appendBool(builder, byteCount, cacheable, node.semanticSelected)
        appendBool(builder, byteCount, cacheable, node.semanticExpandable)
        appendBool(builder, byteCount, cacheable, node.semanticExpanded)
        appendInt(builder, byteCount, cacheable, node.semanticLevel)
        appendString(builder, byteCount, cacheable, node.semanticKey)
        appendString(builder, byteCount, cacheable, node.semanticParentKey)
        appendInt(builder, byteCount, cacheable, node.semanticIncarnation)
        appendString(builder, byteCount, cacheable, node.fieldId)
        appendString(builder, byteCount, cacheable, node.operationActionName)
        appendInt(builder, byteCount, cacheable, node.operationResourceId)
        appendString(builder, byteCount, cacheable, node.displayValueRole)
        appendString(builder, byteCount, cacheable, node.imageResourcePath)
        appendString(builder, byteCount, cacheable, node.imageResourceId)
        appendInt(builder, byteCount, cacheable, node.imageResourceVersion)
        appendInt(builder, byteCount, cacheable, node.imageContentMode)
        if (let Some(offer) <- node.imageTransferOffer) {
            appendInt(builder, byteCount, cacheable, 1)
            appendInt(builder, byteCount, cacheable, offer.offerIdentity)
        } else { appendInt(builder, byteCount, cacheable, 0) }
        appendBool(builder, byteCount, cacheable, node.isEnabled)
        appendBool(builder, byteCount, cacheable, node.isReadOnly)
        appendBool(builder, byteCount, cacheable, node.tabInsertsText)
        appendString(builder, byteCount, cacheable, node.pointerControlRole)
        appendInt(builder, byteCount, cacheable, node.pointerControlAxis)
        appendInt(builder, byteCount, cacheable, node.pointerControlMinimum)
        appendInt(builder, byteCount, cacheable, node.pointerControlMaximum)
        appendInt(builder, byteCount, cacheable, node.pointerControlStep)
        appendInt(builder, byteCount, cacheable, node.pointerControlHandleThickness)
        appendInt(builder, byteCount, cacheable, node.pointerControlFirstSize)
        appendInt(builder, byteCount, cacheable, node.pointerControlSecondMinimum)
        appendInt(builder, byteCount, cacheable, node.ownerInteractionState)
        appendInteractionStyle(builder, byteCount, cacheable, node.interactionStyle)
        appendInt(builder, byteCount, cacheable, node.textStyleRuns.size)
        for (run in node.textStyleRuns) { appendString(builder, byteCount, cacheable, run.encoded()) }
        appendInt(builder, byteCount, cacheable, node.scrollOffset)
        // A split's current first-pane size lives in its shared view state, not
        // in the declaration, so a divider size change must invalidate a cached
        // region even though the node tree itself was not rebuilt.
        appendInt(builder, byteCount, cacheable, if (let Some(state) <- node.splitState) {
            state.firstSize()
        } else {
            0
        })
        appendInt(builder, byteCount, cacheable, node.layoutHeightOverride())
        appendInt(builder, byteCount, cacheable, node.virtualContentHeight())
        appendInt(builder, byteCount, cacheable, node.virtualVerticalOrigin())
        appendInt(builder, byteCount, cacheable, node.variableRowOffset())
        if (let Some(spec) <- node.layoutSpec) {
            appendInt(builder, byteCount, cacheable, 1)
            appendInt(builder, byteCount, cacheable, spec.mode)
            appendInt(builder, byteCount, cacheable, spec.aspectWidth)
            appendInt(builder, byteCount, cacheable, spec.aspectHeight)
            appendInt(builder, byteCount, cacheable, spec.rowGap)
            if (spec.mode == CJGUI_COMPOSABLE_UI_LAYOUT_ADAPTIVE_ROW) {
                appendInt(builder, byteCount, cacheable, spec.stackBelow)
            }
        } else {
            appendInt(builder, byteCount, cacheable, 0)
        }
        appendString(builder, byteCount, cacheable, node.explicitInputScopeId())
        appendStyle(builder, byteCount, cacheable, node.style)
        if (includeChildren) {
            let children = node.children()
            appendInt(builder, byteCount, cacheable, children.size)
            for (child in children) {
                appendNode(builder, byteCount, nodeCount, cacheable, child)
            }
        }
    }

    private func appendInteractionPaint(builder: StringBuilder, byteCount: ArrayList<Int64>,
        cacheable: ArrayList<Bool>, paint: CjguiComposableUiPaintStyle): Unit {
        for (color in [paint.background, paint.border, paint.textColor]) {
            if (let Some(value) <- color) {
                appendInt(builder, byteCount, cacheable, 1)
                appendColor(builder, byteCount, cacheable, value)
            } else { appendInt(builder, byteCount, cacheable, 0) }
        }
        if (let Some(width) <- paint.borderWidth) {
            appendInt(builder, byteCount, cacheable, 1)
            appendInt(builder, byteCount, cacheable, width)
        } else { appendInt(builder, byteCount, cacheable, 0) }
    }

    private func appendInteractionStyle(builder: StringBuilder, byteCount: ArrayList<Int64>,
        cacheable: ArrayList<Bool>, style: CjguiComposableUiInteractionStyle): Unit {
        for (paint in [style.normal, style.hover, style.pressed, style.focused, style.disabled, style.selected, style.checked]) {
            appendInteractionPaint(builder, byteCount, cacheable, paint)
        }
    }

    private func appendStyle(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>,
        style: CjguiComposableUiStyle): Unit {
        appendColor(builder, byteCount, cacheable, style.background)
        appendColor(builder, byteCount, cacheable, style.border)
        appendColor(builder, byteCount, cacheable, style.textColor)
        appendInt(builder, byteCount, cacheable, style.padding)
        appendInt(builder, byteCount, cacheable, style.gap)
        appendInt(builder, byteCount, cacheable, style.fixedWidth)
        appendInt(builder, byteCount, cacheable, style.fixedHeight)
        appendInt(builder, byteCount, cacheable, style.growX)
        appendInt(builder, byteCount, cacheable, style.growY)
        appendInt(builder, byteCount, cacheable, style.borderWidth)
        appendInt(builder, byteCount, cacheable, style.cornerRadius)
        appendBool(builder, byteCount, cacheable, style.clipsContent)
        appendFloat(builder, byteCount, cacheable, style.fontSize)
        appendInt(builder, byteCount, cacheable, style.fontWeight)
        appendString(builder, byteCount, cacheable, style.fontFamily)
        appendFloat(builder, byteCount, cacheable, style.letterSpacing)
        appendFloat(builder, byteCount, cacheable, style.lineHeight)
        appendString(builder, byteCount, cacheable, "overflow=${style.textMaxLines}:${style.textOverflow}")
        if (let Some(radii) <- style.cornerRadii) {
            appendString(builder, byteCount, cacheable,
                "corners=${radii.topLeft}:${radii.topRight}:${radii.bottomRight}:${radii.bottomLeft}")
        } else {
            appendString(builder, byteCount, cacheable, "corners=-")
        }
        appendInt(builder, byteCount, cacheable, style.minWidth)
        appendInt(builder, byteCount, cacheable, style.maxWidth)
        appendInt(builder, byteCount, cacheable, style.idealWidth)
        appendInt(builder, byteCount, cacheable, style.minHeight)
        appendInt(builder, byteCount, cacheable, style.maxHeight)
        appendInt(builder, byteCount, cacheable, style.idealHeight)
        appendInt(builder, byteCount, cacheable, style.alignX)
        appendInt(builder, byteCount, cacheable, style.alignY)
        appendInt(builder, byteCount, cacheable, style.contentAlignX)
        appendInt(builder, byteCount, cacheable, style.contentAlignY)
        // Declaration completeness (B, 2026-09-28): a displacement, wheel
        // eligibility, short-content alignment or pointer-delivery change is a
        // real declaration change. Leaving them out made a cached region replay
        // the previous offset/alignment and kept a staged native node from
        // updating its accepted input projection.
        appendInt(builder, byteCount, cacheable, style.offsetX)
        appendInt(builder, byteCount, cacheable, style.offsetY)
        appendFloat(builder, byteCount, cacheable, style.translateX)
        appendFloat(builder, byteCount, cacheable, style.translateY)
        appendFloat(builder, byteCount, cacheable, style.scaleX)
        appendFloat(builder, byteCount, cacheable, style.scaleY)
        appendInt(builder, byteCount, cacheable, style.zIndex)
        appendFloat(builder, byteCount, cacheable, style.rotateDegrees)
        if (let Some(value) <- style.iconTint) {
            appendInt(builder, byteCount, cacheable, 1)
            appendColor(builder, byteCount, cacheable, value)
        } else {
            appendInt(builder, byteCount, cacheable, 0)
        }
        appendBool(builder, byteCount, cacheable, style.wheelScrollable)
        appendInt(builder, byteCount, cacheable, style.scrollContentAlignY)
        appendBool(builder, byteCount, cacheable, style.pointerInteractive)
        // Effects are part of the style's identity: changing ONLY a shadow
        // parameter or one gradient stop must produce a different signature, or
        // a cached region would keep the previous picture. The optional value is
        // framed by an explicit present flag so "no effect" and "effect whose
        // first scalar is zero" cannot collide.
        if (let Some(value) <- style.shadow) {
            appendInt(builder, byteCount, cacheable, 1)
            appendColor(builder, byteCount, cacheable, value.color)
            appendInt(builder, byteCount, cacheable, value.offsetX)
            appendInt(builder, byteCount, cacheable, value.offsetY)
            appendInt(builder, byteCount, cacheable, value.blurRadius)
            appendInt(builder, byteCount, cacheable, value.spread)
        } else {
            appendInt(builder, byteCount, cacheable, 0)
        }
        if (let Some(value) <- style.gradient) {
            appendInt(builder, byteCount, cacheable, 1)
            appendFloat(builder, byteCount, cacheable, value.startX)
            appendFloat(builder, byteCount, cacheable, value.startY)
            appendFloat(builder, byteCount, cacheable, value.endX)
            appendFloat(builder, byteCount, cacheable, value.endY)
            appendInt(builder, byteCount, cacheable, value.stops.size)
            for (stop in value.stops) {
                appendFloat(builder, byteCount, cacheable, stop.position)
                appendColor(builder, byteCount, cacheable, stop.color)
            }
        } else {
            appendInt(builder, byteCount, cacheable, 0)
        }
        if (let Some(value) <- style.effectGroup) {
            appendInt(builder, byteCount, cacheable, 1)
            appendFloat(builder, byteCount, cacheable, value.opacity)
            appendString(builder, byteCount, cacheable, value.blendMode)
            appendInt(builder, byteCount, cacheable, value.backdropBlurRadiusPoints)
            appendString(builder, byteCount, cacheable, value.backdropBlurFallback)
            if (let Some(mask) <- value.mask) {
                appendInt(builder, byteCount, cacheable, 1)
                appendFloat(builder, byteCount, cacheable, mask.startX)
                appendFloat(builder, byteCount, cacheable, mask.startY)
                appendFloat(builder, byteCount, cacheable, mask.endX)
                appendFloat(builder, byteCount, cacheable, mask.endY)
                appendInt(builder, byteCount, cacheable, mask.stops.size)
                for (stop in mask.stops) {
                    appendFloat(builder, byteCount, cacheable, stop.position)
                    appendFloat(builder, byteCount, cacheable, stop.alpha)
                }
            } else {
                appendInt(builder, byteCount, cacheable, 0)
            }
        } else {
            appendInt(builder, byteCount, cacheable, 0)
        }
    }

    private func appendColor(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>,
        color: CjguiComposableUiColor): Unit {
        appendFloat(builder, byteCount, cacheable, color.red)
        appendFloat(builder, byteCount, cacheable, color.green)
        appendFloat(builder, byteCount, cacheable, color.blue)
        appendFloat(builder, byteCount, cacheable, color.alpha)
    }

    private func appendRect(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>,
        rect: CjguiComposableUiRect): Unit {
        appendInt(builder, byteCount, cacheable, rect.x)
        appendInt(builder, byteCount, cacheable, rect.y)
        appendInt(builder, byteCount, cacheable, rect.width)
        appendInt(builder, byteCount, cacheable, rect.height)
    }

    private func appendBool(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>, value: Bool): Unit {
        appendInt(builder, byteCount, cacheable, if (value) {
            1
        } else {
            0
        })
    }

    private func appendInt(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>, value: Int64): Unit {
        appendScalar(builder, byteCount, cacheable, value.toString())
    }

    private func appendFloat(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>,
        value: Float64): Unit {
        appendScalar(builder, byteCount, cacheable, value.toString())
    }

    /// Numeric values are emitted in a fixed field order with an unambiguous
    /// delimiter, so their exact UTF-8 bytes can count toward the cache cap
    /// without the deliberately conservative string-field framing overhead.
    private func appendScalar(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>,
        value: String): Unit {
        if (!cacheable[0]) {
            return
        }
        byteCount[0] += value.size + 1
        if (byteCount[0] > maximumSignatureBytes) {
            cacheable[0] = false
            return
        }
        builder.append(value)
        builder.append("|")
    }

    private func appendString(builder: StringBuilder, byteCount: ArrayList<Int64>, cacheable: ArrayList<Bool>,
        value: String): Unit {
        if (!cacheable[0]) {
            return
        }
        // The decimal byte length, colon and trailing separator are all
        // counted. `String.size` is UTF-8 byte length in this runtime.
        byteCount[0] += value.size + value.size.toString().size + 2
        if (byteCount[0] > maximumSignatureBytes) {
            cacheable[0] = false
            return
        }
        builder.append(value.size)
        builder.append(":")
        builder.append(value)
        builder.append("|")
    }
}
