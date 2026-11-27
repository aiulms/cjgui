package cjgui_prototype_host

import cjgui.*
import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

// r75：公开定位的“可见标题”判定。上一轮的缺陷形态是同一 semanticId/resourceId 的
// 输入框（非记录标题按钮，或在列表矩形之外）也被当成已显露的标题。
// 这里直接构造已解析布局节点，不启动窗口。

private func prototypeR75Node(nodeId: Int64, semanticId: String, kind: Int64, actionName: String,
    resourceId: Int64, enabled!: Bool = true): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, kind, "", "", actionName, resourceId,
        CjguiComposableUiStyle(), enabled: enabled)
}

private func prototypeR75ScrollNode(nodeId: Int64, semanticId: String,
    viewport: CjguiComposableUiScrollViewport): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_SCROLL_AREA, "", "", "SCROLL", -1,
        CjguiComposableUiStyle(), scrollViewport: Some(viewport))
}

private func prototypeR75Layout(node: CjguiComposableUiNode, x: Int64, y: Int64, width: Int64, height: Int64,
    clipWidth!: Int64 = -1, clipHeight!: Int64 = -1, subtree!: Int64 = 1): CjguiComposableUiLayoutNode {
    let clipW = if (clipWidth >= 0) { clipWidth } else { width }
    let clipH = if (clipHeight >= 0) { clipHeight } else { height }
    let layout = CjguiComposableUiLayoutNode(node, CjguiComposableUiRect(x, y, width, height),
        CjguiComposableUiRect(x, y, clipW, clipH))
    layout.subtreeNodeCount = subtree
    return layout
}

private func prototypeR75ListNodes(viewport: CjguiComposableUiScrollViewport,
    children: ArrayList<CjguiComposableUiLayoutNode>): ArrayList<CjguiComposableUiLayoutNode> {
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    let list = prototypeR75Layout(prototypeR75ScrollNode(40, "prototype-record-list", viewport),
        0, 0, 400, 300, subtree: children.size + 1)
    nodes.add(list)
    for (child in children) {
        nodes.add(child)
    }
    return nodes
}

@Test
func prototypeR75VisibleTitleAcceptsSelectableButtonInsideList(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    let button = prototypeR75Layout(prototypeR75Node(41, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "SELECT_RECORD", 7), 10, 10, 200, 24)
    let nodes = prototypeR75ListNodes(viewport, ArrayList<CjguiComposableUiLayoutNode>([button]))
    let index = prototypeRecordListIndex(nodes, viewport)
    @Assert(index, 0)
    @Assert(prototypeRecordBoundsContain(nodes[0].bounds, button.bounds), true)
    @Assert(prototypeVisibleRecordTitle(nodes, index, "record-7", 7), true)
    // 同标识但不是 SELECT_RECORD 的普通文本即使落在列表内也不算已显露。
    let text = prototypeR75Layout(prototypeR75Node(42, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_TEXT, "", 7), 10, 10, 200, 24)
    let textNodes = prototypeR75ListNodes(viewport, ArrayList<CjguiComposableUiLayoutNode>([text]))
    @Assert(prototypeVisibleRecordTitle(textNodes, 0, "record-7", 7), false)
}

@Test
func prototypeR75VisibleTitleRejectsTextFieldWithSameIdentity(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    // 上一轮缺陷形态一：同 semanticId/resourceId 的输入框在列表矩形之外（列表上方
    // 的定位输入框），旧结算只比身份和自身裁剪，误当成已显露。
    let outside = prototypeR75Layout(prototypeR75Node(43, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_TEXT_INPUT, "", 7), 0, 400, 200, 24)
    // 缺陷形态二：同标识输入框落在列表子树与矩形内，但种类不是可点击标题。
    let inside = prototypeR75Layout(prototypeR75Node(44, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_TEXT_INPUT, "", 7), 10, 10, 200, 24)
    let nodes = prototypeR75ListNodes(viewport, ArrayList<CjguiComposableUiLayoutNode>([outside, inside]))
    let index = prototypeRecordListIndex(nodes, viewport)
    @Assert(index, 0)
    @Assert(nodes[0].subtreeNodeCount, 3)
    @Assert(prototypeVisibleRecordTitle(nodes, index, "record-7", 7), false)
}

@Test
func prototypeR75VisibleTitleRejectsButtonOutsideListOrOwnClip(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    // 底边超出列表矩形。
    let belowList = prototypeR75Layout(prototypeR75Node(45, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "SELECT_RECORD", 7), 10, 290, 200, 24)
    let belowNodes = prototypeR75ListNodes(viewport, ArrayList<CjguiComposableUiLayoutNode>([belowList]))
    @Assert(prototypeVisibleRecordTitle(belowNodes, 0, "record-7", 7), false)
    // 超出自身裁剪矩形。
    let clipped = prototypeR75Layout(prototypeR75Node(46, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "SELECT_RECORD", 7), 10, 10, 200, 24, clipHeight: 10)
    let clippedNodes = prototypeR75ListNodes(viewport, ArrayList<CjguiComposableUiLayoutNode>([clipped]))
    @Assert(prototypeVisibleRecordTitle(clippedNodes, 0, "record-7", 7), false)
}

@Test
func prototypeR75VisibleTitleRequiresSelectActionEnabledAndResource(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    let wrongAction = prototypeR75Layout(prototypeR75Node(47, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "FILTER_RECORDS", 7), 10, 10, 200, 24)
    let wrongActionNodes = prototypeR75ListNodes(viewport,
        ArrayList<CjguiComposableUiLayoutNode>([wrongAction]))
    @Assert(prototypeVisibleRecordTitle(wrongActionNodes, 0, "record-7", 7), false)
    let disabled = prototypeR75Layout(prototypeR75Node(48, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "SELECT_RECORD", 7, enabled: false), 10, 10, 200, 24)
    let disabledNodes = prototypeR75ListNodes(viewport, ArrayList<CjguiComposableUiLayoutNode>([disabled]))
    @Assert(prototypeVisibleRecordTitle(disabledNodes, 0, "record-7", 7), false)
    let wrongResource = prototypeR75Layout(prototypeR75Node(49, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "SELECT_RECORD", 8), 10, 10, 200, 24)
    let wrongResourceNodes = prototypeR75ListNodes(viewport,
        ArrayList<CjguiComposableUiLayoutNode>([wrongResource]))
    @Assert(prototypeVisibleRecordTitle(wrongResourceNodes, 0, "record-7", 7), false)
}

@Test
func prototypeR75VisibleTitleRejectsUnboundViewportAndPlainVerticalList(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    let other = CjguiComposableUiScrollViewport()
    let button = prototypeR75Layout(prototypeR75Node(50, "prototype-record-record-7",
        CJGUI_COMPOSABLE_UI_BUTTON, "SELECT_RECORD", 7), 10, 10, 200, 24)
    // 列表节点绑定的是另一个 viewport：不是本次接受场景的那一份。
    let nodes = prototypeR75ListNodes(other, ArrayList<CjguiComposableUiLayoutNode>([button]))
    @Assert(prototypeRecordListIndex(nodes, viewport), -1)
    @Assert(prototypeVisibleRecordTitle(nodes, -1, "record-7", 7), false)
    // 筛选无结果时列表退化为普通 vertical 节点，没有 scroll viewport。
    let emptyList = prototypeR75Layout(prototypeR75Node(40, "prototype-record-list",
        CJGUI_COMPOSABLE_UI_VERTICAL, "", -1), 0, 0, 400, 300, subtree: 2)
    let emptyNodes = ArrayList<CjguiComposableUiLayoutNode>([emptyList, button])
    @Assert(prototypeRecordListIndex(emptyNodes, viewport), -1)
    @Assert(prototypeVisibleRecordTitle(emptyNodes, -1, "record-7", 7), false)
}
