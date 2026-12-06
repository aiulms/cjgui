package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

// Wave 14 U2 framework evidence. The model tests drive the accepted transition
// ledger directly; the search-panel case additionally runs the real window
// host so declaration -> preparation -> native scene -> focus return is one
// end-to-end path. No test starts a demo application or a visible desk window.

private let wave14PopupFocusRect = CjguiComposableUiRect(0, 0, 640, 480)

private func wave14PopupFocusStyle(): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(fixedWidth: 160, fixedHeight: 30)
}

private func wave14PopupFocusLayout(node: CjguiComposableUiNode,
    inputScope!: String = ""): CjguiComposableUiLayoutNode {
    return CjguiComposableUiLayoutNode(node, wave14PopupFocusRect, wave14PopupFocusRect,
        inputScopeId: inputScope)
}

private func wave14PopupFocusBookmark(nodeId: Int64, start: Int64, end: Int64,
    semanticId: String): CjguiComposableUiPageFocusBookmark {
    return CjguiComposableUiPageFocusBookmark(0, "", nodeId, 7, CJGUI_COMPOSABLE_UI_TEXT_INPUT,
        start, end, 6, windowSession: "wave14-popup-focus-window", semanticId: semanticId,
        semanticIncarnation: 0, fieldId: "value", modalBody: "邮件😀中文")
}

private func wave14PopupFocusOpenerNode(nodeId: Int64, semanticId: String, label: String,
    key: String, expanded: Bool): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_BUTTON, label, "", "OPEN", 0,
        wave14PopupFocusStyle(), semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON,
        semanticKey: key, semanticLabel: label, semanticExpandable: true, semanticExpanded: expanded)
}

private func wave14PopupFocusMenuNode(nodeId: Int64, semanticId: String, layerId: String,
    openerKey: String, targetKey: String, anchorNodeId: Int64, initialFocus: Int64): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
        wave14PopupFocusStyle(), layerId: layerId, layerKind: "menu",
        layerOwnerSemanticId: openerKey, layerAnchorSemanticId: openerKey,
        layerAnchorNodeId: anchorNodeId, layerInitialFocusNodeId: initialFocus,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, semanticKey: targetKey,
        semanticParentKey: openerKey, semanticLabel: "更多菜单")
}

private func wave14PopupFocusMenuItemNode(nodeId: Int64, semanticId: String, label: String,
    key: String, menuKey: String): CjguiComposableUiNode {
    return CjguiComposableUiNode(nodeId, semanticId, CJGUI_COMPOSABLE_UI_BUTTON, label, "", "ACT", 0,
        wave14PopupFocusStyle(), semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM,
        semanticKey: key, semanticParentKey: menuKey, semanticLabel: label)
}

// ---- Packet 1: declaration, validation, projection ------------------------

@Test
func testWave14PopupFocusRoleConstantsKeepTheLockedZeroToTwelveSpace(): Unit {
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_AUTO, 0)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX, 7)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON, 8)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON, 9)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, 10)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM, 11)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG, 12)
    @Assert(CJGUI_COMPOSABLE_UI_SEMANTIC_MAX_ROLE, 12)
}

@Test
func testWave14PopupFocusDeclarationAndNativeProjectionCarryRoleParentAndExpansion(): Unit {
    let opener = wave14PopupFocusOpenerNode(1, "wave14-more", "更多", "more", true)
    let openerLayout = wave14PopupFocusLayout(opener)
    @Assert(cjguiNativeSemanticRole(openerLayout), UInt32(8))
    let (openerStatus, _, openerKey, openerParent, openerLabel, _) =
        cjguiNativeSemanticMetadataFields(openerLayout)
    @Assert(openerStatus, CJGUI_INTERNAL_RENDERER_OK)
    @Assert(openerKey, "more")
    @Assert(openerParent, "")
    @Assert(openerLabel, "更多")

    let menu = wave14PopupFocusMenuNode(10, "wave14-menu", "wave14-menu-layer", "more",
        "wave14-menu", 1, 11)
    let item = wave14PopupFocusMenuItemNode(11, "wave14-export", "导出规则", "wave14-export",
        "wave14-menu")
    menu.add(item)
    let menuLayout = wave14PopupFocusLayout(menu)
    let itemLayout = wave14PopupFocusLayout(item, inputScope: "wave14-menu-layer")
    @Assert(cjguiNativeSemanticRole(menuLayout), UInt32(10))
    @Assert(cjguiNativeSemanticRole(itemLayout), UInt32(11))
    let (_, _, _, menuParent, _, _) = cjguiNativeSemanticMetadataFields(menuLayout)
    @Assert(menuParent, "more")
    let (itemStatus, _, itemKey, itemParent, _, _) = cjguiNativeSemanticMetadataFields(itemLayout)
    @Assert(itemStatus, CJGUI_INTERNAL_RENDERER_OK)
    @Assert(itemKey, "wave14-export")
    @Assert(itemParent, "wave14-menu")

    let dialog = CjguiComposableUiNode(20, "wave14-find-dialog", CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
        wave14PopupFocusStyle(), layerId: "wave14-find-layer", layerKind: "dialog", layerIsModal: true,
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG, semanticKey: "wave14-find-dialog",
        semanticParentKey: "find", semanticLabel: "查找规则", semanticExpandable: true,
        semanticExpanded: true)
    let dialogLayout = wave14PopupFocusLayout(dialog)
    @Assert(cjguiNativeSemanticRole(dialogLayout), UInt32(12))
    let (dialogStatus, _, dialogKey, dialogParent, dialogLabel, _) =
        cjguiNativeSemanticMetadataFields(dialogLayout)
    @Assert(dialogStatus, CJGUI_INTERNAL_RENDERER_OK)
    @Assert(dialogKey, "wave14-find-dialog")
    @Assert(dialogParent, "find")
    @Assert(dialogLabel, "查找规则")

    // Role 13 is outside the locked transport range and is projected as AUTO.
    let beyond = CjguiComposableUiNode(30, "wave14-beyond", CJGUI_COMPOSABLE_UI_BUTTON, "x", "", "", 0,
        wave14PopupFocusStyle(), semanticRole: 13, semanticKey: "beyond")
    @Assert(cjguiNativeSemanticRole(wave14PopupFocusLayout(beyond)), UInt32(0))
}

@Test
func testWave14PopupFocusMalformedPopupRelationshipsAreNamedRefusals(): Unit {
    @Assert(cjguiComposableUiPopupRoleIssue(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON, "more", "更多",
        "", false, false), "popup_trigger_not_expandable")
    @Assert(cjguiComposableUiPopupRoleIssue(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, "", "菜单", "more",
        false, false), "popup_target_key_missing")
    @Assert(cjguiComposableUiPopupRoleIssue(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, "menu", "菜单", "",
        false, false), "popup_parent_key_missing")
    @Assert(cjguiComposableUiPopupRoleIssue(CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG, "dialog", "", "find",
        true, true), "popup_dialog_name_missing")
    @Assert(cjguiComposableUiPopupRoleIssue(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, "menu", "菜单", "more",
        false, false), "")
    // The scene metadata channel refuses the same malformed declaration before
    // it can be staged.
    let broken = CjguiComposableUiNode(9, "wave14-broken-menu", CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
        wave14PopupFocusStyle(), layerId: "wave14-broken-layer", layerKind: "menu",
        semanticRole: CJGUI_COMPOSABLE_UI_SEMANTIC_MENU, semanticKey: "broken",
        semanticParentKey: "", semanticLabel: "broken")
    let (brokenStatus, _, _, _, _, _) = cjguiNativeSemanticMetadataFields(wave14PopupFocusLayout(broken))
    @Assert(brokenStatus, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
}

@Test
func testWave14PopupFocusDeclarationHelpersSetTheAcceptedRelationship(): Unit {
    let trigger = cjguiComposableButton(1, "wave14-helper-more", "更多", "MORE", 0,
        wave14PopupFocusStyle())
    let triggerIssue = cjguiComposableUiDeclarePopupTrigger(trigger, "more", label: "更多", expanded: true)
    @Assert(triggerIssue, "")
    @Assert(trigger.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON)
    @Assert(trigger.semanticKey, "more")
    @Assert(trigger.semanticExpandable, true)
    @Assert(trigger.semanticExpanded, true)

    let menu = cjguiComposableAnchoredLayer(10, "wave14-helper-menu", "wave14-helper-layer",
        "menu", "wave14-helper-more", 1, wave14PopupFocusStyle())
    let menuIssue = cjguiComposableUiDeclareMenuLayer(menu, "more-menu", "more", label: "更多菜单")
    @Assert(menuIssue, "")
    @Assert(menu.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU)
    @Assert(menu.semanticKey, "more-menu")
    @Assert(menu.semanticParentKey, "more")

    let item = cjguiComposableButton(11, "wave14-helper-item", "导出", "EXPORT", 0,
        wave14PopupFocusStyle())
    let itemIssue = cjguiComposableUiDeclareMenuItem(item, "more-export", "more-menu", label: "导出")
    @Assert(itemIssue, "")
    @Assert(item.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM)
    @Assert(item.semanticParentKey, "more-menu")

    let dialog = cjguiComposableDialogLayer(20, "wave14-helper-dialog", "wave14-helper-dialog-layer",
        "wave14-helper-find", 36, wave14PopupFocusStyle(), initialFocusNodeId: 21)
    @Assert(cjguiComposableUiDeclareDialog(dialog, "find-dialog", "find", "查找规则"), "")
    @Assert(dialog.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG)
    @Assert(dialog.semanticParentKey, "find")
    @Assert(dialog.semanticLabel, "查找规则")
    @Assert(dialog.semanticExpanded, true)
    @Assert(cjguiComposableUiDeclareDialog(dialog, "find-dialog", "find", ""),
        "popup_dialog_name_missing")

    let opener = cjguiComposableButton(36, "wave14-helper-find", "查找规则", "FIND", 0,
        wave14PopupFocusStyle())
    let openerIssue = cjguiComposableUiDeclarePopupOpener(opener, "find", label: "查找规则")
    @Assert(openerIssue, "")
    @Assert(opener.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_BUTTON)
    @Assert(opener.semanticKey, "find")
    @Assert(cjguiComposableUiPopupReferenceKey(CjguiComposableUiNodeReference.manual(13)), "node-13")

    @Assert(cjguiComposableUiPopupRoleIssue(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON, "more",
        "更多", "", false, true), "popup_expanded_without_expandable")
}

@Test
func testWave14PopupFocusGeneratedObservationNamesEveryPopupRole(): Unit {
    @Assert(cjguiGeneratedUiControlRoleToken(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON), "menu_button")
    @Assert(cjguiGeneratedUiControlRoleToken(CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON), "popup_button")
    @Assert(cjguiGeneratedUiControlRoleToken(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU), "menu")
    @Assert(cjguiGeneratedUiControlRoleToken(CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM), "menu_item")
    @Assert(cjguiGeneratedUiControlRoleToken(CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG), "dialog")
    @Assert(cjguiGeneratedUiControlRoleToken(CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX), "checkbox")
}

// ---- Packet 2: accepted transition and focus/return ------------------------

@Test
func testWave14PopupFocusAcceptedTransitionBindsOpenerTargetFocusAndReturn(): Unit {
    let focus = CjguiWindowLayerFocus()
    let opener = wave14PopupFocusOpenerNode(1, "wave14-more", "更多", "more", true)
    let menu = wave14PopupFocusMenuNode(10, "wave14-menu", "wave14-menu-layer", "more",
        "wave14-menu", 1, 11)
    menu.add(wave14PopupFocusMenuItemNode(11, "wave14-export", "导出规则", "wave14-export",
        "wave14-menu"))
    let nodes = ArrayList<CjguiComposableUiLayoutNode>([
        wave14PopupFocusLayout(opener),
        wave14PopupFocusLayout(menu),
        wave14PopupFocusLayout(menu.children()[0], inputScope: "wave14-menu-layer")])
    let scene = CjguiComposableUiScene(10, wave14PopupFocusRect, nodes)
    let layers = ArrayList<CjguiComposableUiNode>([menu])
    focus.rememberDisplacedEditor("wave14-menu-layer", wave14PopupFocusBookmark(13, 6, 6, "wave14-field"))
    focus.acceptLayers(layers, scene)

    let transition = focus.popupTransition("wave14-menu-layer").getOrThrow()
    @Assert(transition.isCurrent(), true)
    @Assert(transition.openerKey, "more")
    @Assert(transition.openerRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON)
    @Assert(transition.popupRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU)
    @Assert(transition.isExpanded(), true)
    @Assert(transition.targetKey, "wave14-menu")
    @Assert(transition.parentKey, "more")
    @Assert(transition.initialFocusNodeId, 11)
    @Assert(transition.returnNodeId, 1)
    @Assert(transition.returnSelectionStart, 6)
    @Assert(transition.returnSelectionEnd, 6)
    @Assert(transition.returnSemanticId, "wave14-field")
    @Assert(transition.nestedDepth, 0)
    @Assert(transition.issue, "")
    @Assert(focus.openPopupTransitionCount(), 1)

    // Escape dismisses the popup: the SAME transition records the reason and
    // the exact return bookmark; focus restoration is the window's existing
    // modal/layer return, now driven by the same accepted fact.
    focus.notePopupCloseReason(CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE)
    let closedScene = CjguiComposableUiScene(11, wave14PopupFocusRect, ArrayList<CjguiComposableUiLayoutNode>([
        wave14PopupFocusLayout(opener)]))
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>(), closedScene)
    let closed = focus.lastPopupTransition("wave14-menu-layer").getOrThrow()
    @Assert(closed.transitionId, transition.transitionId)
    @Assert(closed.isOpen(), false)
    @Assert(closed.isCurrent(), false)
    @Assert(closed.isSuperseded(), false)
    @Assert(closed.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE)
    @Assert(closed.returnSelectionStart, 6)
    @Assert(closed.returnSelectionEnd, 6)
    @Assert(focus.openPopupTransitionCount(), 0)
}

@Test
func testWave14PopupFocusNestedCloseRestoresTheInnerOpenerThenThePageOpener(): Unit {
    let focus = CjguiWindowLayerFocus()
    let opener = wave14PopupFocusOpenerNode(1, "wave14-more", "更多", "more", true)
    let menu = wave14PopupFocusMenuNode(10, "wave14-menu", "wave14-menu-layer", "more",
        "wave14-menu", 1, 11)
    let subTrigger = wave14PopupFocusMenuItemNode(11, "wave14-sub-trigger", "更多操作",
        "wave14-sub-trigger", "wave14-menu")
    menu.add(subTrigger)
    let submenu = wave14PopupFocusMenuNode(20, "wave14-submenu", "wave14-submenu-layer",
        "wave14-sub-trigger", "wave14-submenu", 11, 21)
    submenu.add(wave14PopupFocusMenuItemNode(21, "wave14-sub-item", "导出", "wave14-sub-item",
        "wave14-submenu"))
    let baseNodes = ArrayList<CjguiComposableUiLayoutNode>([
        wave14PopupFocusLayout(opener),
        wave14PopupFocusLayout(menu),
        wave14PopupFocusLayout(subTrigger, inputScope: "wave14-menu-layer")])
    let nestedNodes = ArrayList<CjguiComposableUiLayoutNode>(baseNodes)
    nestedNodes.add(wave14PopupFocusLayout(submenu))
    nestedNodes.add(wave14PopupFocusLayout(submenu.children()[0], inputScope: "wave14-submenu-layer"))

    focus.rememberDisplacedEditor("wave14-menu-layer", wave14PopupFocusBookmark(13, 6, 6, "wave14-field"))
    focus.rememberDisplacedEditor("wave14-submenu-layer", wave14PopupFocusBookmark(11, 2, 2, "wave14-sub-trigger"))
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>([menu]),
        CjguiComposableUiScene(20, wave14PopupFocusRect, baseNodes))
    let outer = focus.popupTransition("wave14-menu-layer").getOrThrow()
    @Assert(outer.nestedDepth, 0)
    @Assert(outer.isCurrent(), true)

    focus.acceptLayers(ArrayList<CjguiComposableUiNode>([menu, submenu]),
        CjguiComposableUiScene(21, wave14PopupFocusRect, nestedNodes))
    let inner = focus.popupTransition("wave14-submenu-layer").getOrThrow()
    @Assert(inner.nestedDepth, 1)
    @Assert(inner.openerKey, "wave14-sub-trigger")
    @Assert(inner.returnNodeId, 11)
    @Assert(focus.openPopupTransitionCount(), 2)

    // Inner close: the outer menu remains current and the inner transition
    // names the menu item that opened it, not the page-level opener.
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>([menu]),
        CjguiComposableUiScene(22, wave14PopupFocusRect, baseNodes))
    let innerClosed = focus.lastPopupTransition("wave14-submenu-layer").getOrThrow()
    @Assert(innerClosed.isOpen(), false)
    @Assert(innerClosed.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ACCEPTED)
    @Assert(innerClosed.returnNodeId, 11)
    @Assert(focus.popupTransition("wave14-menu-layer").getOrThrow().isCurrent(), true)

    // Outer outside-dismissal: the explicit reason belongs to the outer popup.
    focus.notePopupCloseReason(CJGUI_COMPOSABLE_UI_POPUP_CLOSE_OUTSIDE)
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>(),
        CjguiComposableUiScene(23, wave14PopupFocusRect, ArrayList<CjguiComposableUiLayoutNode>([
            wave14PopupFocusLayout(opener)])))
    let outerClosed = focus.lastPopupTransition("wave14-menu-layer").getOrThrow()
    @Assert(outerClosed.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_OUTSIDE)
    @Assert(outerClosed.returnNodeId, 1)
    @Assert(outerClosed.returnSelectionStart, 6)
    @Assert(focus.openPopupTransitionCount(), 0)
}

@Test
func testWave14PopupFocusRapidReopenAndReplacementSupersedeTheOldTransition(): Unit {
    let focus = CjguiWindowLayerFocus()
    let opener = wave14PopupFocusOpenerNode(1, "wave14-more", "更多", "more", true)
    let menu = wave14PopupFocusMenuNode(10, "wave14-menu", "wave14-menu-layer", "more",
        "wave14-menu", 1, 11)
    menu.add(wave14PopupFocusMenuItemNode(11, "wave14-export", "导出规则", "wave14-export",
        "wave14-menu"))
    let nodes = ArrayList<CjguiComposableUiLayoutNode>([
        wave14PopupFocusLayout(opener),
        wave14PopupFocusLayout(menu),
        wave14PopupFocusLayout(menu.children()[0], inputScope: "wave14-menu-layer")])
    focus.rememberDisplacedEditor("wave14-menu-layer", wave14PopupFocusBookmark(13, 6, 6, "wave14-field"))
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>([menu]),
        CjguiComposableUiScene(30, wave14PopupFocusRect, nodes))
    let first = focus.popupTransition("wave14-menu-layer").getOrThrow()

    // Rapid reopen: close and open are separate accepted snapshots. The old
    // transition never becomes current again.
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>(),
        CjguiComposableUiScene(31, wave14PopupFocusRect, ArrayList<CjguiComposableUiLayoutNode>([
            wave14PopupFocusLayout(opener)])))
    @Assert(first.isCurrent(), false)
    focus.rememberDisplacedEditor("wave14-menu-layer", wave14PopupFocusBookmark(13, 6, 6, "wave14-field"))
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>([menu]),
        CjguiComposableUiScene(32, wave14PopupFocusRect, nodes))
    let reopened = focus.popupTransition("wave14-menu-layer").getOrThrow()
    @Assert(reopened.transitionId != first.transitionId, true)
    @Assert(reopened.isCurrent(), true)

    // A replacement declaration on the SAME layer id supersedes the previous
    // transition before the new one is installed. A late observer holding the
    // old reference cannot publish it.
    let replacement = wave14PopupFocusMenuNode(10, "wave14-menu", "wave14-menu-layer", "more",
        "wave14-menu-replaced", 1, 11)
    replacement.add(wave14PopupFocusMenuItemNode(11, "wave14-export", "导出规则", "wave14-export",
        "wave14-menu-replaced"))
    let replacementNodes = ArrayList<CjguiComposableUiLayoutNode>([
        wave14PopupFocusLayout(opener),
        wave14PopupFocusLayout(replacement),
        wave14PopupFocusLayout(replacement.children()[0], inputScope: "wave14-menu-layer")])
    focus.rememberDisplacedEditor("wave14-menu-layer", wave14PopupFocusBookmark(13, 6, 6, "wave14-field"))
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>([replacement]),
        CjguiComposableUiScene(33, wave14PopupFocusRect, replacementNodes))
    @Assert(reopened.isSuperseded(), true)
    @Assert(reopened.isCurrent(), false)
    @Assert(reopened.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_SUPERSEDED)
    let current = focus.popupTransition("wave14-menu-layer").getOrThrow()
    @Assert(current.targetKey, "wave14-menu-replaced")
    @Assert(current.isCurrent(), true)
}

@Test
func testWave14PopupFocusSearchDialogIsANamedDestinationWithAStableOpener(): Unit {
    let panel = CjguiSearchableSelectionPanel("wave14-popup-focus")
    @Assert(panel.openerKey(), "")
    panel.open("查找规则", ArrayList<CjguiSearchableSelectionItem>([
        CjguiSearchableSelectionItem("name", "中规则"),
        CjguiSearchableSelectionItem("channel", "通知通道")]),
        CjguiComposableUiNodeReference.manual(13), openerKey: "wave14-find")
    @Assert(panel.openerKey(), "wave14-find")
    @Assert(panel.popupRole(), CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG)
    @Assert(panel.popupExpanded(), true)
    @Assert(panel.transitionState(), "open")
    @Assert(panel.closeReason(), "")

    let tree = panel.attachTo(cjguiComposableVertical(1, "wave14-popup-focus-base",
        CjguiComposableUiStyle()), CjguiComposableUiTheme.paperLight())
    var dialog: ?CjguiComposableUiNode = None
    for (child in tree.children()) {
        if (child.semanticId == "search-panel-wave14-popup-focus-dialog") { dialog = Some(child) }
    }
    let dialogNode = dialog.getOrThrow()
    @Assert(dialogNode.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG)
    @Assert(dialogNode.semanticKey, "search-panel-wave14-popup-focus")
    @Assert(dialogNode.semanticParentKey, "wave14-find")
    @Assert(dialogNode.semanticLabel, "查找规则")
    @Assert(dialogNode.semanticExpandable, true)
    @Assert(dialogNode.semanticExpanded, true)
    let (panelDialogStatus, _, _, panelDialogParent, _, _) =
        cjguiNativeSemanticMetadataFields(wave14PopupFocusLayout(dialogNode))
    @Assert(panelDialogStatus, CJGUI_INTERNAL_RENDERER_OK)
    @Assert(panelDialogParent, "wave14-find")

    // One physical input is applied once even if the same notification arrives
    // twice; an IME composition update and its commit are accepted atomically.
    let queryNode = CjguiComposableUiNode(991, "search-panel-wave14-popup-focus-query",
        CJGUI_COMPOSABLE_UI_TEXT_INPUT, "搜索", "", "", 0, wave14PopupFocusStyle())
    let queryLayout = wave14PopupFocusLayout(queryNode, inputScope: "search-panel-wave14-popup-focus")
    let first = CjguiComposableUiEvent(queryLayout, CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "中", 1, 1, 1,
        inputSequence: 7u64)
    let _ = panel.applyUiEvent(first)
    @Assert(panel.query(), "中")
    @Assert(panel.queryChangeCount(), 1)
    @Assert(panel.resultCount(), 1)
    let _ = panel.applyUiEvent(first)
    @Assert(panel.queryChangeCount(), 1)
    let composing = CjguiComposableUiEvent(queryLayout, CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "zhong", 5, 5, 1,
        inputSequence: 8u64)
    let _ = panel.applyUiEvent(composing)
    @Assert(panel.query(), "zhong")
    @Assert(panel.queryChangeCount(), 2)
    @Assert(panel.isOpen(), true)
    let committed = CjguiComposableUiEvent(queryLayout, CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "中", 1, 1, 1,
        inputSequence: 9u64)
    let _ = panel.applyUiEvent(committed)
    @Assert(panel.query(), "中")
    @Assert(panel.queryChangeCount(), 3)
    @Assert(panel.isOpen(), true)

    panel.cancel()
    @Assert(panel.isOpen(), false)
    @Assert(panel.popupExpanded(), false)
    @Assert(panel.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE)
    @Assert(panel.transitionState(), "closed")
}

// ---- Headless end-to-end: accepted dialog, typing, return bookmark --------

@Test
func testWave14PopupFocusSearchPanelKeepsFirstCharacterAndRestoresTheSixToSixBookmark(): Unit {
    let panel = CjguiSearchableSelectionPanel("wave14-popup-focus")
    panel.open("查找规则", ArrayList<CjguiSearchableSelectionItem>([
        CjguiSearchableSelectionItem("name", "中规则"),
        CjguiSearchableSelectionItem("channel", "通知通道")]),
        CjguiComposableUiNodeReference.manual(13), openerKey: "wave14-find")
    let base = cjguiComposableVertical(1, "wave14-popup-focus-base", CjguiComposableUiStyle())
    let tree = panel.attachTo(base, CjguiComposableUiTheme.paperLight())
    let layers = ArrayList<CjguiComposableUiNode>()
    cjguiCollectFocusLayers(tree, layers)
    @Assert(layers.size, 1)
    let dialog = layers[0]
    @Assert(dialog.layerId(), "search-panel-wave14-popup-focus")
    // The window identity registry resolves these in a live candidate; the
    // headless accepted-scene test resolves the same declarations directly.
    dialog.nodeId = 9901
    dialog.resolveLayerAnchorNodeId(13)
    var query: ?CjguiComposableUiNode = None
    for (child in dialog.children()) {
        if (child.semanticId == "search-panel-wave14-popup-focus-query") {
            child.nodeId = 9902
            query = Some(child)
        }
    }
    let queryNode = query.getOrThrow()
    dialog.resolveLayerInitialFocusNodeId(9902)
    let sceneNodes = ArrayList<CjguiComposableUiLayoutNode>([
        wave14PopupFocusLayout(dialog),
        wave14PopupFocusLayout(queryNode, inputScope: dialog.layerId())])
    let scene = CjguiComposableUiScene(1, wave14PopupFocusRect, sceneNodes)
    let focus = CjguiWindowLayerFocus()
    focus.rememberDisplacedEditor(dialog.layerId(),
        wave14PopupFocusBookmark(13, 6, 6, "wave14-popup-focus-field"))
    focus.acceptLayers(layers, scene)
    let transition = focus.popupTransition(dialog.layerId()).getOrThrow()
    @Assert(transition.isCurrent(), true)
    @Assert(transition.openerKey, "wave14-find")
    @Assert(transition.popupRole, CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG)
    @Assert(transition.isExpanded(), true)
    @Assert(transition.targetKey, "search-panel-wave14-popup-focus")
    @Assert(transition.parentKey, "wave14-find")
    @Assert(transition.initialFocusNodeId, 9902)
    @Assert(transition.returnNodeId, 13)
    @Assert(transition.returnSelectionStart, 6)
    @Assert(transition.returnSelectionEnd, 6)
    @Assert(transition.returnSemanticId, "wave14-popup-focus-field")

    // One physical input is applied once even if its notification arrives
    // twice; an IME marked-text update and its commit both keep the dialog open.
    let queryEventNode = wave14PopupFocusLayout(queryNode, inputScope: dialog.layerId())
    let typed = CjguiComposableUiEvent(queryEventNode, CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "中", 1, 1, 1,
        inputSequence: 21u64)
    let _ = panel.applyUiEvent(typed)
    @Assert(panel.query(), "中")
    @Assert(panel.queryChangeCount(), 1)
    @Assert(panel.resultCount(), 1)
    let _ = panel.applyUiEvent(typed)
    @Assert(panel.queryChangeCount(), 1)
    let composing = CjguiComposableUiEvent(queryEventNode, CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "zhong", 5, 5, 1,
        inputSequence: 22u64)
    let _ = panel.applyUiEvent(composing)
    @Assert(panel.query(), "zhong")
    @Assert(panel.isOpen(), true)
    let committed = CjguiComposableUiEvent(queryEventNode, CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "中", 1, 1, 1,
        inputSequence: 23u64)
    let _ = panel.applyUiEvent(committed)
    @Assert(panel.query(), "中")
    @Assert(panel.isOpen(), true)

    // Escape closes the accepted dialog and hands back the recorded field
    // bookmark: node 13 with selection 6:6. No fixed delay participates.
    panel.cancel()
    focus.notePopupCloseReason(CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE)
    let opener = cjguiComposableButton(13, "wave14-popup-focus-field", "字段", "EDIT_TEXT", 7,
        CjguiComposableUiStyle(fixedHeight: 36))
    let closedScene = CjguiComposableUiScene(2, wave14PopupFocusRect,
        ArrayList<CjguiComposableUiLayoutNode>([wave14PopupFocusLayout(opener)]))
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>(), closedScene)
    let closed = focus.lastPopupTransition(dialog.layerId()).getOrThrow()
    @Assert(closed.isOpen(), false)
    @Assert(closed.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE)
    @Assert(closed.returnNodeId, 13)
    @Assert(closed.returnSelectionStart, 6)
    @Assert(closed.returnSelectionEnd, 6)
    @Assert(panel.closeReason(), CJGUI_COMPOSABLE_UI_POPUP_CLOSE_ESCAPE)
}

@Test
func testWave14PopupFocusScopedAnchorBindsLayoutInitialFocusAndReturn(): Unit {
    let scope = CjguiComposableUiIdentityScope("wave14-placement")
    let opener = cjguiComposableButton(18, "scoped-more", "更多", "OPEN", 1,
        wave14PopupFocusStyle(), identity: Some(scope.local("more")))
    @Assert(cjguiComposableUiDeclarePopupTrigger(opener, "scoped-more-key",
        role: CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON, label: "更多", expanded: true), "")
    let base = cjguiComposableHorizontal(1, "base", CjguiComposableUiStyle())
    base.add(cjguiComposableText(2, "spacer", "Rules", CjguiComposableUiStyle(fixedWidth: 180)))
    base.add(opener)
    let host = cjguiComposableLayerHost(3, "host", CjguiComposableUiStyle())
    host.add(base)
    // The old numeric anchor misses after scoped registration. Both the
    // menu position and accepted input/focus facts must recover the opener.
    let menu = cjguiComposableAnchoredLayer(4, "scoped-menu", "scoped-menu", "menu",
        opener.semanticId, 18, CjguiComposableUiStyle(fixedWidth: 170, fixedHeight: 70))
    @Assert(cjguiComposableUiDeclareMenuLayer(menu, "scoped-menu-key", "scoped-more-key", label: "更多操作"), "")
    menu.add(wave14PopupFocusMenuItemNode(5, "scoped-item", "执行", "scoped-item-key", "scoped-menu-key"))
    host.add(menu)
    let identities = CjguiComposableUiIdentityRegistry()
    @Assert(identities.beginCandidate(), true)
    @Assert(identities.resolveCandidate(host), "")
    let scene = CjguiComposableUiLayoutEngine.layoutWithMetrics(host, wave14PopupFocusRect, 1,
        CjguiComposableUiFallbackTextMeasurer(), identityRegistry: Some(identities)).scene
    @Assert(identities.prepareCandidate(), true)
    identities.commitCandidate()
    @Assert(scene.isValid(), true)
    @Assert(opener.nodeId != 18, true)
    let anchor = scene.nodeForId(opener.nodeId)
    let popup = scene.nodeForId(4)
    @Assert(anchor.bounds.x > 100 && popup.bounds.x == anchor.bounds.x, true)
    @Assert(popup.bounds.y, anchor.bounds.y + anchor.bounds.height)

    let focus = CjguiWindowLayerFocus()
    let layers = ArrayList<CjguiComposableUiNode>([menu])
    @Assert(focus.focusAfterLayerOpen(layers, scene, None), 5)
    focus.acceptLayers(layers, scene)
    let transition = focus.popupTransition("scoped-menu").getOrThrow()
    @Assert(transition.initialFocusNodeId, 5)
    @Assert(transition.openerNodeId, opener.nodeId)
    @Assert(transition.returnNodeId, opener.nodeId)
    @Assert(focus.acceptedLayerRestoreNodeId(0), opener.nodeId)
    focus.acceptLayers(ArrayList<CjguiComposableUiNode>(), scene)
    @Assert(transition.isCurrent(), false)
}
