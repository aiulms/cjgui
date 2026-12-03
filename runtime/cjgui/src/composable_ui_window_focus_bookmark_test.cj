package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func pageAndTextBookmarksRetainSeparateLifetimes(): Unit {
    let state = CjguiWindowPageFocus()
    let focus = CjguiWindowFocusState()
    let tabs = CjguiComposableUiTabsState("main")
    let style = CjguiComposableUiStyle()
    let page = CjguiComposableUiNode(610, "bookmark-page", CJGUI_COMPOSABLE_UI_VERTICAL,
        "", "", "", -1, style, tabsState: Some(tabs), tabsPageKey: "main", tabsPageActive: true)
    let field = cjguiComposableTextInput(611, "bookmark-field", "Body", "a😊b", 51, style)
    page.add(field)
    let bounds = CjguiComposableUiRect(0, 0, 120, 80)
    let node = CjguiComposableUiLayoutNode(field, bounds, bounds)
    let absent = CjguiComposableUiScene(1, bounds, ArrayList<CjguiComposableUiLayoutNode>())
    let current = CjguiComposableUiScene(2, bounds, ArrayList<CjguiComposableUiLayoutNode>([node]))
    let _ = focus.project(node, Some((1, 3)))
    state.rememberTextFocus(node, focus.selectionStart, focus.selectionEnd, "original-session")
    state.rememberFocusedPage(node, absent, page, focus)
    @Assert(state.bookmarkFor(tabs.viewStateIdentity(), "main").isNone(), true)
    state.rememberFocusedPage(node, current, page, focus)
    let bookmark = state.bookmarkFor(tabs.viewStateIdentity(), "main").getOrThrow()
    @Assert(bookmark.nodeId, node.nodeId)
    @Assert(bookmark.selectionStart, 1)
    @Assert(bookmark.selectionEnd, 3)
    @Assert(bookmark.valueLength, 4)
    focus.recordSelection(0, 1)
    state.rememberFocusedPage(node, current, page, focus)
    @Assert(state.bookmarkCount(), 1)
    @Assert(state.bookmarkFor(tabs.viewStateIdentity(), "main").getOrThrow().selectionStart, 0)
    state.clearPages()
    @Assert(state.bookmarkCount(), 0)
    let modal = state.lastTextBookmark().getOrThrow()
    @Assert(modal.windowSession, "original-session")
    @Assert(modal.modalBody, "a😊b")
    @Assert(modal.selectionStart, 1)
    @Assert(modal.selectionEnd, 3)
}
