package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

/// Resolved output shared verbatim by the renderer bridge, native hit test,
/// focus plumbing and accessibility projection.
public class CjguiComposableUiLayoutNode {
    public let nodeId: Int64
    public let semanticId: String
    public let nodeKind: Int64
    public let label: String
    public let value: String
    public let actionName: String
    public let resourceId: Int64
    public let fieldId: String
    public let operationActionName: String
    public let operationResourceId: Int64
    public let displayValueRole: String
    public let imageResourcePath: String
    public let imageResourceId: String
    public let imageResourceVersion: Int64
    public let imageTransferOffer: ?CjguiSharedOperationTransferOffer
    public let imageContentMode: Int64
    public let isEnabled: Bool
    public let isReadOnly: Bool
    public let tabInsertsText: Bool
    public let pointerControlRole: String
    public let pointerControlAxis: Int64
    public let pointerControlMinimum: Int64
    public let pointerControlMaximum: Int64
    public let pointerControlStep: Int64
    public let pointerControlHandleThickness: Int64
    public let pointerControlFirstSize: Int64
    public let pointerControlSecondMinimum: Int64
    public let bounds: CjguiComposableUiRect
    /// Number of preorder scene records in this node's subtree, including self.
    /// The value is relative to this record, so it is unchanged when a cached
    /// subtree slice is replayed elsewhere in the scene array.
    public var subtreeNodeCount: Int64 = 1
    /// The shared viewport of this scroll area, when its author bound one. The
    /// layout reports the accepted extents through it; the value-based scroll
    /// area keeps `None`.
    public let scrollViewport: ?CjguiComposableUiScrollViewport
    /// The shared view state of a generated split instance, kept for the same
    /// reason as the viewport: the framework's single size rule updates it.
    public let splitState: ?CjguiComposableUiSplitState
    /// Tab-container facts carried onto the resolved layout node: the shared view
    /// state, this node's page key (when it is a page) and whether that page is
    /// the ACTIVE one the scene really presents.
    public let tabsState: ?CjguiComposableUiTabsState
    public let tabsPageKey: String
    public let tabsPageActive: Bool
    public let tabsTitleHeight: Int64
    /// Axis-aligned intersection of `clipConstraints`, retained for cheap
    /// bounds, AX frames and resource visibility. It is not a substitute for
    /// the original rounded shapes below.
    public let clip: CjguiComposableUiRect
    /// Compatibility view of the newest constraint. Consumers that need an
    /// exact clip must use `clipConstraints()`; native receives every entry.
    public let clipCornerRadius: Int64
    private let resolvedClipConstraints: ArrayList<CjguiComposableUiClipConstraint>
    /// The immutable declaration is retained separately from the currently
    /// resolved paint so interaction-only presentation can reuse geometry.
    public let declaredStyle: CjguiComposableUiStyle
    public let style: CjguiComposableUiStyle
    /// Presentation runs carried from the source component, so the scene
    /// projection can install them for the renderer.
    public let textStyleRuns: Array<CjguiComposableUiTextStyleRun>
    public let interactionStyle: CjguiComposableUiInteractionStyle
    public let ownerInteractionState: Int64
    public let semanticRole: Int64
    public let semanticLabel: String
    public let semanticHelp: String
    public let semanticSelected: Bool
    public let semanticExpandable: Bool
    public let semanticExpanded: Bool
    public let semanticLevel: Int64
    public let semanticKey: String
    public let semanticParentKey: String
    public let semanticIncarnation: Int64
    /// A non-empty scope traps native focus navigation to a currently visible
    /// layer. It is derived during Cangjie layout, never guessed by AppKit.
    public let inputScopeId: String
    public let layerId: String
    public let layerKind: String
    /// Stable identity of the declaration this node was resolved from. It is the
    /// scoped canonical key when the author declared one, otherwise the semantic
    /// id, otherwise the resolved node id: never empty, and unique within one
    /// accepted scene. Consumers use it to resolve a real ancestor chain (for
    /// example the clip owners of a reveal) without comparing geometry.
    public let identityKey: String
    private let scopedIdentityValue: ?CjguiComposableUiIdentity
    public init(node: CjguiComposableUiNode, bounds: CjguiComposableUiRect, clip: CjguiComposableUiRect,
        inputScopeId!: String = "", clipCornerRadius!: Int64 = 0,
        clipConstraints!: ArrayList<CjguiComposableUiClipConstraint> = ArrayList<CjguiComposableUiClipConstraint>(),
        resolvedPaintStyle!: Option<CjguiComposableUiStyle> = None) {
        this.nodeId = node.nodeId
        this.semanticId = node.semanticId
        this.nodeKind = node.nodeKind
        this.label = node.label
        this.value = node.value
        this.actionName = node.actionName
        this.resourceId = node.resourceId
        this.fieldId = node.fieldId
        this.operationActionName = node.operationActionName
        this.operationResourceId = node.operationResourceId
        this.displayValueRole = node.displayValueRole
        this.imageResourcePath = node.imageResourcePath
        this.imageResourceId = node.imageResourceId
        this.imageResourceVersion = node.imageResourceVersion
        this.imageTransferOffer = node.imageTransferOffer
        this.imageContentMode = node.imageContentMode
        this.isEnabled = node.isEnabled
        this.isReadOnly = node.isReadOnly
        this.tabInsertsText = node.tabInsertsText
        this.pointerControlRole = node.pointerControlRole
        this.pointerControlAxis = node.pointerControlAxis
        this.pointerControlMinimum = node.pointerControlMinimum
        this.pointerControlMaximum = node.pointerControlMaximum
        this.pointerControlStep = node.pointerControlStep
        this.pointerControlHandleThickness = node.pointerControlHandleThickness
        this.pointerControlFirstSize = node.pointerControlFirstSize
        this.pointerControlSecondMinimum = node.pointerControlSecondMinimum
        this.scrollViewport = node.scrollViewport
        this.splitState = node.splitState
        this.tabsState = node.tabsState
        this.tabsPageKey = node.tabsPageKey
        this.tabsPageActive = node.tabsPageActive
        this.tabsTitleHeight = node.tabsTitleHeight
        this.bounds = bounds
        this.clip = clip
        this.clipCornerRadius = if (clipCornerRadius < 0) {
            0
        } else {
            clipCornerRadius
        }
        this.resolvedClipConstraints = ArrayList<CjguiComposableUiClipConstraint>(clipConstraints)
        this.declaredStyle = node.style
        this.style = if (let Some(value) <- resolvedPaintStyle) {
            value
        } else {
            node.style
        }
        this.textStyleRuns = node.textStyleRuns
        this.interactionStyle = node.interactionStyle
        this.ownerInteractionState = node.ownerInteractionState
        this.semanticRole = node.semanticRole
        this.semanticLabel = node.semanticLabel
        this.semanticHelp = node.semanticHelp
        this.semanticSelected = node.semanticSelected
        this.semanticExpandable = node.semanticExpandable
        this.semanticExpanded = node.semanticExpanded
        this.semanticLevel = node.semanticLevel
        this.semanticKey = node.semanticKey
        this.semanticParentKey = node.semanticParentKey
        this.semanticIncarnation = node.semanticIncarnation
        this.inputScopeId = if (node.layerId().size > 0) {
            node.layerId()
        } else {
            inputScopeId
        }
        this.layerId = node.layerId()
        this.layerKind = node.layerKind()
        this.identityKey = CjguiComposableUiLayoutNode.identityKeyFor(node)
        this.scopedIdentityValue = node.scopedIdentity()
    }

    /// The stable identity rule used by `identityKey` and by the clip constraint
    /// the layout engine records for a clipping node. Scoped declarations use
    /// their canonical scope/key; otherwise the semantic id, and only a node with
    /// neither falls back to its resolved numeric id.
    static func identityKeyFor(node: CjguiComposableUiNode): String {
        if (let Some(identity) <- node.scopedIdentity()) {
            if (identity.isValid()) {
                return identity.canonicalKey()
            }
        }
        if (node.semanticId.size > 0) {
            return "semantic:${node.semanticId}"
        }
        return "node:${node.nodeId}"
    }
    public static func missing(): CjguiComposableUiLayoutNode {
        return CjguiComposableUiLayoutNode(
            CjguiComposableUiNode(-1, "", CJGUI_COMPOSABLE_UI_TEXT, "", "", "", -1, CjguiComposableUiStyle()),
            CjguiComposableUiRect(0, 0, 0, 0),
            CjguiComposableUiRect(0, 0, 0, 0)
        )
    }
    public func acceptsInput(): Bool {
        return nodeKind == CJGUI_COMPOSABLE_UI_BUTTON || nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || nodeKind ==
            CJGUI_COMPOSABLE_UI_INTEGER_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || nodeKind ==
            CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_LAYER_BACKDROP || nodeKind ==
            CJGUI_COMPOSABLE_UI_SCROLL_AREA || nodeKind == CJGUI_COMPOSABLE_UI_SPLIT_HANDLE || nodeKind ==
            CJGUI_COMPOSABLE_UI_SLIDER || nodeKind == CJGUI_COMPOSABLE_UI_TAB_TITLE || (nodeKind ==
            CJGUI_COMPOSABLE_UI_VECTOR_GRAPHIC && actionName.size > 0)
    }
    public func clipConstraints(): ArrayList<CjguiComposableUiClipConstraint> {
        return ArrayList<CjguiComposableUiClipConstraint>(resolvedClipConstraints)
    }
    /// The rectangular region this node's visual output can touch, which is
    /// `bounds` widened by the support domain of a visible outer shadow. The
    /// effect is paint-only, so `bounds`, `clip` and hit testing are unchanged;
    /// this derived rectangle exists so an incremental-invalidation or
    /// diagnostic pass can distinguish "where the node is" from "where its
    /// pixels can land". With no visible shadow it equals `bounds`.
    public func effectOutputBounds(): CjguiComposableUiRect {
        if (let Some(shadow) <- this.style.shadow) {
            if (shadow.isVisible()) {
                // A Gaussian-style blur is approximated by three times its
                // radius; spread grows the shape on every side.
                let support = shadow.blurRadius * 3 + shadow.spread
                let offsetLeft = if (shadow.offsetX < 0) {
                    shadow.offsetX
                } else {
                    0
                }
                let offsetRight = if (shadow.offsetX > 0) {
                    shadow.offsetX
                } else {
                    0
                }
                let offsetTop = if (shadow.offsetY < 0) {
                    shadow.offsetY
                } else {
                    0
                }
                let offsetBottom = if (shadow.offsetY > 0) {
                    shadow.offsetY
                } else {
                    0
                }
                let left = offsetLeft - support
                let right = offsetRight + support
                let top = offsetTop - support
                let bottom = offsetBottom + support
                return CjguiComposableUiRect(bounds.x + left, bounds.y + top, bounds.width + (right - left),
                    bounds.height + (bottom - top))
            }
        }
        return bounds
    }
    /// Create a paint-only snapshot for an already resolved layout node. This
    /// deliberately rebuilds no geometry or text metrics: every structural
    /// field is copied verbatim and callers supply only a style produced by
    /// `CjguiComposableUiInteractionStyle.resolve`.
    public func withResolvedPaintStyle(resolvedStyle: CjguiComposableUiStyle): CjguiComposableUiLayoutNode {
        let projectionNode = CjguiComposableUiNode(nodeId, semanticId, nodeKind, label, value, actionName, resourceId,
            declaredStyle, scrollViewport: scrollViewport, splitState: splitState, enabled: isEnabled,
            readOnly: isReadOnly, fieldId: fieldId, tabsState: tabsState, tabsPageKey: tabsPageKey,
            tabsPageActive: tabsPageActive, tabsTitleHeight: tabsTitleHeight, operationActionName: operationActionName,
            operationResourceId: operationResourceId, displayValueRole: displayValueRole,
            imageResourcePath: imageResourcePath, imageResourceId: imageResourceId,
            imageResourceVersion: imageResourceVersion, imageContentMode: imageContentMode,
            imageTransferOffer: imageTransferOffer,
            textStyleRuns: textStyleRuns,
            tabInsertsText: tabInsertsText, layerId: layerId, layerKind: layerKind, inputScopeId: inputScopeId,
            pointerControlRole: pointerControlRole, pointerControlAxis: pointerControlAxis,
            pointerControlMinimum: pointerControlMinimum, pointerControlMaximum: pointerControlMaximum,
            pointerControlStep: pointerControlStep, pointerControlHandleThickness: pointerControlHandleThickness,
            pointerControlFirstSize: pointerControlFirstSize, pointerControlSecondMinimum: pointerControlSecondMinimum,
            interactionStyle: interactionStyle, ownerInteractionState: ownerInteractionState,
            semanticRole: semanticRole, semanticLabel: semanticLabel, semanticHelp: semanticHelp, semanticSelected: semanticSelected,
            semanticExpandable: semanticExpandable,
            semanticExpanded: semanticExpanded, semanticLevel: semanticLevel, semanticKey: semanticKey,
            semanticParentKey: semanticParentKey, semanticIncarnation: semanticIncarnation,
            identity: scopedIdentityValue)
        let resolved = CjguiComposableUiLayoutNode(projectionNode, bounds, clip, inputScopeId: inputScopeId,
            clipCornerRadius: clipCornerRadius, clipConstraints: resolvedClipConstraints,
            resolvedPaintStyle: Some(resolvedStyle))
        resolved.subtreeNodeCount = subtreeNodeCount
        return resolved
    }
    /// Rebuild this immutable projection node with candidate geometry while
    /// retaining every semantic, paint, resource and subtree field verbatim.
    /// Used only by the scroll-origin handoff after the canonical child solve.
    func withResolvedGeometry(resolvedBounds: CjguiComposableUiRect,
        resolvedConstraints: ArrayList<CjguiComposableUiClipConstraint>): CjguiComposableUiLayoutNode {
        var resolvedClip = resolvedBounds
        if (resolvedConstraints.size > 0) {
            resolvedClip = resolvedConstraints[0].rect.intersect(resolvedBounds)
            var index: Int64 = 1
            while (index < resolvedConstraints.size) {
                resolvedClip = resolvedClip.intersect(resolvedConstraints[index].rect)
                index += 1
            }
        }
        let projectionNode = CjguiComposableUiNode(nodeId, semanticId, nodeKind, label, value, actionName, resourceId,
            declaredStyle, scrollViewport: scrollViewport, splitState: splitState, enabled: isEnabled,
            readOnly: isReadOnly, fieldId: fieldId, tabsState: tabsState, tabsPageKey: tabsPageKey,
            tabsPageActive: tabsPageActive, tabsTitleHeight: tabsTitleHeight, operationActionName: operationActionName,
            operationResourceId: operationResourceId, displayValueRole: displayValueRole,
            imageResourcePath: imageResourcePath, imageResourceId: imageResourceId,
            imageResourceVersion: imageResourceVersion, imageContentMode: imageContentMode,
            imageTransferOffer: imageTransferOffer, textStyleRuns: textStyleRuns,
            tabInsertsText: tabInsertsText, layerId: layerId,
            layerKind: layerKind, inputScopeId: inputScopeId, pointerControlRole: pointerControlRole,
            pointerControlAxis: pointerControlAxis, pointerControlMinimum: pointerControlMinimum,
            pointerControlMaximum: pointerControlMaximum, pointerControlStep: pointerControlStep,
            pointerControlHandleThickness: pointerControlHandleThickness,
            pointerControlFirstSize: pointerControlFirstSize, pointerControlSecondMinimum: pointerControlSecondMinimum,
            interactionStyle: interactionStyle, ownerInteractionState: ownerInteractionState,
            semanticRole: semanticRole, semanticLabel: semanticLabel, semanticHelp: semanticHelp, semanticSelected: semanticSelected,
            semanticExpandable: semanticExpandable, semanticExpanded: semanticExpanded,
            semanticLevel: semanticLevel, semanticKey: semanticKey, semanticParentKey: semanticParentKey,
            semanticIncarnation: semanticIncarnation, identity: scopedIdentityValue)
        let resolved = CjguiComposableUiLayoutNode(projectionNode, resolvedBounds, resolvedClip,
            inputScopeId: inputScopeId, clipCornerRadius: clipCornerRadius,
            clipConstraints: resolvedConstraints, resolvedPaintStyle: Some(style))
        resolved.subtreeNodeCount = subtreeNodeCount
        return resolved
    }
    public func containsResolvedClip(x: Int64, y: Int64): Bool {
        if (!clip.contains(x, y)) {
            return false
        }
        for (constraint in resolvedClipConstraints) {
            if (!constraint.contains(x, y)) {
                return false
            }
        }
        return true
    }
    public func canReceiveInput(): Bool {
        return acceptsInput() && isEnabled && !isReadOnly
    }
    /// Read-only text remains a platform text target for focus, selection and
    /// copy.  It intentionally does not pass editable input events back to
    /// the controller.
    /// Whether this accepted node is a tab TITLE whose container bound shared tab
    /// view state. Activation is then a framework-owned view intent.
    public func isTabTitle(): Bool {
        return nodeKind == CJGUI_COMPOSABLE_UI_TAB_TITLE
    }
    /// Whether this accepted node IS a public tab container.
    public func isTabsContainer(): Bool {
        return nodeKind == CJGUI_COMPOSABLE_UI_TABS
    }
    /// Whether this accepted node is one PAGE of a tab container.
    public func isTabPage(): Bool {
        return tabsPageKey.size > 0
    }
    public func canReceiveFocus(): Bool {
        if (nodeKind == CJGUI_COMPOSABLE_UI_LAYER_BACKDROP) {
            return false
        }
        if (!isEnabled) {
            return false
        }
        // A pointer-interactive PRESENTATION text node owns a caret and receives product
        // key intents (e.g. Tab for table cell navigation), so it is focusable even though
        // it is not an editable input. Without this, the focus a click establishes is lost
        // on the next projection change and key intents have no target at all.
        if (nodeKind == CJGUI_COMPOSABLE_UI_TEXT && this.style.pointerInteractive) {
            return true
        }
        if (!isReadOnly) {
            return acceptsInput()
        }
        return nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
    }
}

/// The framework's pointer hit-priority rule, extracted as a PURE function so it can be unit-tested and so
/// the Cangjie contract and the native `nodeAtPoint:` implementation can cite one rule in one place.
///
/// Rule (2026-09-26): TOPMOST wins; a later (lower) candidate may take over ONLY when it lies strictly inside
/// the current best. Comparing area alone let a small sibling in a LOWER layer beat a large upper layer that
/// also contained the point, while containment still keeps the 2026-09-25 fix (the interactive text node
/// inside the scroll area keeps winning over its container).
public func cjguiComposableHitMayTakeOver(bestX: Int64, bestY: Int64, bestWidth: Int64, bestHeight: Int64,
    candidateX: Int64, candidateY: Int64, candidateWidth: Int64, candidateHeight: Int64): Bool {
    return candidateX >= bestX && candidateY >= bestY && candidateX + candidateWidth <= bestX + bestWidth &&
        candidateY + candidateHeight <= bestY + bestHeight
}

func cjguiComposableVisualHitMayTakeOver(best: CjguiComposableUiVisualRect,
    candidate: CjguiComposableUiVisualRect): Bool {
    return candidate.x >= best.x && candidate.y >= best.y &&
        candidate.x + candidate.width <= best.x + best.width &&
        candidate.y + candidate.height <= best.y + best.height
}
