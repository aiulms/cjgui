package cjgui

import std.collection.*

public func cjguiComposableVertical(nodeId: Int64, semanticId: String, style: CjguiComposableUiStyle,
    inputScopeId!: String = "", layoutReuseKey!: String = "", identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        inputScopeId: inputScopeId, layoutReuseKey: layoutReuseKey, identity: identity)
}

public func cjguiComposableHorizontal(nodeId: Int64, semanticId: String, style: CjguiComposableUiStyle,
    inputScopeId!: String = "", layoutReuseKey!: String = "", identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_HORIZONTAL, "", "", "", -1, style,
        inputScopeId: inputScopeId, layoutReuseKey: layoutReuseKey, identity: identity)
}

/// Place the same children horizontally at or above `stackBelow` logical
/// points of inner width, and vertically below it. Each axis uses the normal
/// container rules for grow, alignment, padding and gap.
public func cjguiComposableAdaptiveRow(nodeId: Int64, semanticId: String, stackBelow: Int64,
    style: CjguiComposableUiStyle, inputScopeId!: String = "", layoutReuseKey!: String = "",
    identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_HORIZONTAL, "", "", "", -1, style,
        inputScopeId: inputScopeId, layoutReuseKey: layoutReuseKey,
        layoutSpec: Some(CjguiComposableUiLayoutSpec(stackBelow: stackBelow)), identity: identity)
}

/// Ordinary children share one content rect. Each child's own alignX/alignY
/// positions it; stretch consumes the shared rect. Paint/hit order keeps the
/// existing zIndex rule. This is not a modal layer and owns no focus/input.
public func cjguiComposableStack(nodeId: Int64, semanticId: String, style: CjguiComposableUiStyle,
    inputScopeId!: String = "", layoutReuseKey!: String = "", identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        inputScopeId: inputScopeId, layoutReuseKey: layoutReuseKey,
        layoutSpec: Some(CjguiComposableUiLayoutSpec(CJGUI_COMPOSABLE_UI_LAYOUT_STACK)), identity: identity)
}

/// Horizontal wrapping flow. The container uses `style.gap` between items and
/// `rowGap` (or `style.gap` when 0) between rows. An item wider than the
/// available row is clamped to that row width and measured there once.
public func cjguiComposableWrap(nodeId: Int64, semanticId: String, style: CjguiComposableUiStyle,
    rowGap!: Int64 = 0, inputScopeId!: String = "", layoutReuseKey!: String = "",
    identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_HORIZONTAL, "", "", "", -1, style,
        inputScopeId: inputScopeId, layoutReuseKey: layoutReuseKey,
        layoutSpec: Some(CjguiComposableUiLayoutSpec(CJGUI_COMPOSABLE_UI_LAYOUT_WRAP, rowGap: rowGap)),
        identity: identity)
}

/// One content child constrained to the declared ratio. Width is primary when
/// both parent extents are available; if the derived height exceeds the parent,
/// height constrains and width shrinks. Invalid ratio terms are rejected by the
/// layout candidate rather than rendered as a zero-size success.
public func cjguiComposableAspectRatio(nodeId: Int64, semanticId: String, aspectWidth: Int64,
    aspectHeight: Int64, style: CjguiComposableUiStyle, inputScopeId!: String = "",
    layoutReuseKey!: String = "", identity!: ?CjguiComposableUiIdentity = None): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1, style,
        inputScopeId: inputScopeId, layoutReuseKey: layoutReuseKey,
        layoutSpec: Some(CjguiComposableUiLayoutSpec(CJGUI_COMPOSABLE_UI_LAYOUT_ASPECT_RATIO,
            aspectWidth: aspectWidth, aspectHeight: aspectHeight)), identity: identity)
}

/// Thin wrapper over the existing grow/min-size allocation. It introduces no
/// second flex algorithm: the parent's ordinary distribution sees a node with
/// only the requested growth weight and minimum extent.
public func cjguiComposableSpacer(nodeId: Int64, semanticId: String, axis!: Int64 = CjguiComposableUiSplitAxis.HORIZONTAL,
    grow!: Int64 = 1, minimumSize!: Int64 = 0): CjguiComposableUiNode {
    let weight = if (grow > 0) { grow } else { 1 }
    let minimum = if (minimumSize > 0) { minimumSize } else { 0 }
    if (axis == CjguiComposableUiSplitAxis.VERTICAL) {
        return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
            CjguiComposableUiStyle(growY: weight, minHeight: minimum,
                alignX: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
    }
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_HORIZONTAL, "", "", "", -1,
        CjguiComposableUiStyle(growX: weight, minWidth: minimum,
            alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
}

/// Compose a split view from two ordinary child subtrees. The generated
/// handle is a normal Cangjie node (node id `nodeId + 2`) and therefore shares
/// the canonical layout, hit-test and semantic projection. `firstSize` is a
/// logical-point hint; every layout pass clamps it against both pane minima.
public func cjguiComposableSplitView(nodeId: Int64, semanticId: String, first: CjguiComposableUiNode,
    second: CjguiComposableUiNode, axis: Int64, firstSize: Int64, minFirst: Int64, minSecond: Int64,
    style: CjguiComposableUiStyle, operationActionName!: String = "SET_SPLIT_SIZE", operationResourceId!: Int64 = -1,
    handleNodeId!: Int64 = -1, handleThickness!: Int64 = 8): CjguiComposableUiNode {
    let safeAxis = if (axis == CjguiComposableUiSplitAxis.VERTICAL) {
        CjguiComposableUiSplitAxis.VERTICAL
    } else {
        CjguiComposableUiSplitAxis.HORIZONTAL
    }
    let resolvedHandleId = if (handleNodeId >= 0) {
        handleNodeId
    } else {
        nodeId + 2
    }
    let handleStyle = if (safeAxis == CjguiComposableUiSplitAxis.VERTICAL) {
        CjguiComposableUiStyle(fixedHeight: if (handleThickness > 0) {
            handleThickness
        } else {
            1
        }, growX: 1)
    } else {
        CjguiComposableUiStyle(fixedWidth: if (handleThickness > 0) {
            handleThickness
        } else {
            1
        }, growY: 1)
    }
    let handle = CjguiComposableUiNode(resolvedHandleId, "${semanticId}-handle", CJGUI_COMPOSABLE_UI_SPLIT_HANDLE, "",
        "", "SPLIT_HANDLE", operationResourceId, handleStyle, operationActionName: operationActionName,
        operationResourceId: operationResourceId, pointerControlRole: "split_handle", pointerControlAxis: safeAxis,
        pointerControlMinimum: minFirst, pointerControlFirstSize: firstSize,
        pointerControlHandleThickness: if (handleThickness > 0) {
            handleThickness
        } else {
            1
        }, pointerControlSecondMinimum: minSecond)
    let containerKind = if (safeAxis == CjguiComposableUiSplitAxis.VERTICAL) {
        CJGUI_COMPOSABLE_UI_VERTICAL
    } else {
        CJGUI_COMPOSABLE_UI_HORIZONTAL
    }
    let container = CjguiComposableUiNode(nodeId, semanticId, containerKind, "", "", "", -1, style,
        operationActionName: operationActionName, operationResourceId: operationResourceId,
        pointerControlRole: "split_view", pointerControlAxis: safeAxis, pointerControlMinimum: minFirst,
        pointerControlFirstSize: firstSize, pointerControlHandleThickness: if (handleThickness > 0) {
            handleThickness
        } else {
            1
        }, pointerControlSecondMinimum: minSecond)
    container.add(first)
    container.add(handle)
    container.add(second)
    return container
}

/// ONE declared page of a public tab container: a stable page key, the title a
/// person reads, whether the container may switch to it, and the subtree it
/// presents. The key is the ONLY stable identity a caller needs; the container's
/// scope allocates the page's and the title's framework identities.
public class CjguiComposableUiTabPage {
    public let key: String
    public let title: String
    public let enabled: Bool
    public let content: CjguiComposableUiNode

    public init(key: String, title: String, content: CjguiComposableUiNode, enabled!: Bool = true) {
        this.key = key
        this.title = title
        this.content = content
        this.enabled = enabled
    }
}

/// The public tab container: a bounded set of pages (2..3 is the supported
/// working set) of which exactly ONE is active. `state` holds the active page as
/// WINDOW view state: the declared page only seeds a new instance, so a reorder,
/// a style change or an ordinary field refresh never moves a person back.
///
/// A hidden page keeps its scoped identity and its own view state, but it is NOT
/// measured, hit-tested or drawn: hiding is never deletion, and it is never a
/// business write. Both authors (handwritten and generated) build through this
/// ONE component, and the title row's identities come from `scope`, so no caller
/// owns an implementation-defined node id.
public func cjguiComposableTabs(scope: CjguiComposableUiIdentityScope, semanticId: String,
    pages: ArrayList<CjguiComposableUiTabPage>, state: CjguiComposableUiTabsState, style: CjguiComposableUiStyle,
    titleHeight!: Int64 = 28, titleStyle!: CjguiComposableUiStyle = CjguiComposableUiStyle(),
    titleInteraction!: CjguiComposableUiInteractionStyle = CjguiComposableUiInteractionStyle(),
    containerNodeId!: Int64 = -1): CjguiComposableUiNode {
    let safeTitleHeight = if (titleHeight > 0) {
        titleHeight
    } else {
        1
    }
    let titleRowStyle = CjguiComposableUiStyle(fixedHeight: safeTitleHeight, growX: 1)
    // Generated authors already reserve a stable numeric ID for this declared
    // container. Keep that exact ID so accepted-instance lookup and event
    // routing use the same identity; handwritten callers keep scoped identity.
    let containerIdentity: ?CjguiComposableUiIdentity = if (containerNodeId >= 0) {
        None
    } else {
        Some(scope.local("container"))
    }
    let container = CjguiComposableUiNode(containerNodeId, semanticId, CJGUI_COMPOSABLE_UI_TABS, "", "", "", -1, style,
        tabsState: state, tabsTitleHeight: safeTitleHeight,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_TAB_GROUP, identity: containerIdentity)
    let titleRow = CjguiComposableUiNode(-1, "${semanticId}-titles", CJGUI_COMPOSABLE_UI_HORIZONTAL, "", "", "", -1,
        titleRowStyle, identity: scope.local("titles"))
    // A title keeps the row's own centred geometry and takes only PAINT from
    // `titleStyle`/`titleInteraction`. The default pair is the empty style and
    // the empty interaction paint, so a caller that passes neither keeps the
    // exact title it had before (implicit defaults); a dark-surface consumer can
    // make its titles readable without a second focus owner or an inherited
    // colour system.
    let titleNodeStyle = CjguiComposableUiStyle(background: titleStyle.background, border: titleStyle.border,
        textColor: titleStyle.textColor, borderWidth: titleStyle.borderWidth, fontSize: titleStyle.fontSize,
        fontWeight: titleStyle.fontWeight, growX: 1, alignX: CJGUI_COMPOSABLE_UI_ALIGN_CENTER)
    var index = 0
    while (index < pages.size) {
        let page = pages[index]
        let title = CjguiComposableUiNode(-1, "${semanticId}-tab-${page.key}", CJGUI_COMPOSABLE_UI_TAB_TITLE, page.title,
            page.key, "ACTIVATE_TAB", -1, titleNodeStyle, enabled: page.enabled, tabsState: state, tabsPageKey: page.key,
            tabsTitleHeight: safeTitleHeight, interactionStyle: titleInteraction,
            semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_TAB, semanticSelected: page.key == state.activeKey(),
            identity: scope.local("tab-${page.key}"))
        titleRow.add(title)
        index += 1
    }
    container.add(titleRow)
    index = 0
    while (index < pages.size) {
        let page = pages[index]
        let active = page.key == state.activeKey()
        // The page keeps the caller's subtree, and the ACTIVE flag lives on the
        // page root so the layout presents exactly one page.
        let pageRoot = CjguiComposableUiNode(-1, page.content.semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
            CjguiComposableUiStyle(growX: 1), tabsState: state, tabsPageKey: page.key, tabsPageActive: active,
            identity: scope.local("page-${page.key}"))
        pageRoot.add(page.content)
        container.add(pageRoot)
        index += 1
    }
    return container
}

/// Safe split composition. Unlike the legacy numeric overload, the container
/// and handle are local identities below `scope`; no implementation detail
/// claims a caller-owned `nodeId + offset` range. The owning window resolves
/// them atomically with the rest of its candidate scene.
public func cjguiComposableScopedSplitView(scope: CjguiComposableUiIdentityScope, semanticId: String,
    first: CjguiComposableUiNode, second: CjguiComposableUiNode, axis: Int64, firstSize: Int64, minFirst: Int64,
    minSecond: Int64, style: CjguiComposableUiStyle, operationActionName!: String = "SET_SPLIT_SIZE",
    operationResourceId!: Int64 = -1, handleThickness!: Int64 = 8, splitState!: ?CjguiComposableUiSplitState = None,
    containerNodeId!: Int64 = -1): CjguiComposableUiNode {
    let safeAxis = if (axis == CjguiComposableUiSplitAxis.VERTICAL) {
        CjguiComposableUiSplitAxis.VERTICAL
    } else {
        CjguiComposableUiSplitAxis.HORIZONTAL
    }
    let safeThickness = if (handleThickness > 0) {
        handleThickness
    } else {
        1
    }
    let handleStyle = if (safeAxis == CjguiComposableUiSplitAxis.VERTICAL) {
        CjguiComposableUiStyle(fixedHeight: safeThickness, growX: 1)
    } else {
        CjguiComposableUiStyle(fixedWidth: safeThickness, growY: 1)
    }
    let handle = CjguiComposableUiNode(-1, "${semanticId}-handle", CJGUI_COMPOSABLE_UI_SPLIT_HANDLE, "", "",
        "SPLIT_HANDLE", operationResourceId, handleStyle, operationActionName: operationActionName,
        operationResourceId: operationResourceId, pointerControlRole: "split_handle", pointerControlAxis: safeAxis,
        pointerControlMinimum: minFirst, pointerControlFirstSize: firstSize,
        pointerControlHandleThickness: safeThickness, pointerControlSecondMinimum: minSecond,
        identity: scope.local("handle"), splitState: splitState)
    let containerKind = if (safeAxis == CjguiComposableUiSplitAxis.VERTICAL) {
        CJGUI_COMPOSABLE_UI_VERTICAL
    } else {
        CJGUI_COMPOSABLE_UI_HORIZONTAL
    }
    let container = CjguiComposableUiNode(containerNodeId, semanticId, containerKind, "", "", "", -1, style,
        operationActionName: operationActionName, operationResourceId: operationResourceId,
        pointerControlRole: "split_view", pointerControlAxis: safeAxis, pointerControlMinimum: minFirst,
        pointerControlFirstSize: firstSize, pointerControlHandleThickness: safeThickness,
        pointerControlSecondMinimum: minSecond,
        identity: if (containerNodeId >= 0) { None } else { Some(scope.local("container")) },
        splitState: splitState)
    container.add(first)
    container.add(handle)
    container.add(second)
    return container
}

/// One action declaration for `cjguiComposableScopedActionRow`. It carries
/// exactly the normal button's public value fields, not a native callback or
/// a new application command owner.
public class CjguiComposableUiActionItem {
    public let localKey: String
    /// Optional stable semantic name. When omitted, the row derives one from
    /// its own semantic id and `localKey` for newly authored consumers.
    public let semanticId: String
    public let label: String
    public let actionName: String
    public let resourceId: Int64
    public let style: CjguiComposableUiStyle
    public let isEnabled: Bool
    public let operationActionName: String
    public let operationResourceId: Int64

    public init(localKey: String, label: String, actionName: String, resourceId: Int64, style: CjguiComposableUiStyle,
        enabled!: Bool = true, operationActionName!: String = "", operationResourceId!: Int64 = -1,
        semanticId!: String = "") {
        this.localKey = localKey
        this.semanticId = semanticId
        this.label = label
        this.actionName = actionName
        this.resourceId = resourceId
        this.style = style
        this.isEnabled = enabled
        this.operationActionName = operationActionName
        this.operationResourceId = operationResourceId
    }
}
