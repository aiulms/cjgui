package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private func focusStateTestNode(nodeId: Int64, resourceId: Int64, value: String): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 140, 30)
    let declaration = cjguiComposableTextInput(nodeId, "focus-state-field", "Text", value, resourceId,
        CjguiComposableUiStyle(fixedWidth: 140, fixedHeight: 30), fieldId: "body",
        operationActionName: "WRITE_TEXT", operationResourceId: resourceId)
    return CjguiComposableUiLayoutNode(declaration, bounds, bounds)
}

@Test
func windowFocusStateProjectsUtf16AndRetainsOnlyMatchingIdentity(): Unit {
    let state = CjguiWindowFocusState()
    let first = focusStateTestNode(9601, 9602, "A中🙂")
    @Assert(state.project(first, None), true)
    @Assert(state.nodeId, 9601)
    @Assert(state.resourceId, 9602)
    @Assert(state.nodeKind, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    // A + 中 + the two UTF-16 code units for 🙂.
    @Assert(state.selectionStart, 4)
    @Assert(state.selectionEnd, 4)

    state.recordSelection(1, 3)
    let redraw = focusStateTestNode(9601, 9602, "A中🙂")
    @Assert(state.project(redraw, None), false)
    @Assert(state.selectionStart, 1)
    @Assert(state.selectionEnd, 3)

    let reboundResource = focusStateTestNode(9601, 9603, "xy")
    @Assert(state.project(reboundResource, Some((1, 2))), true)
    @Assert(state.nodeId, 9601)
    @Assert(state.resourceId, 9603)
    @Assert(state.selectionStart, 1)
    @Assert(state.selectionEnd, 2)
}

@Test
func windowFocusStateFiltersInteractionAndClearsSelection(): Unit {
    let state = CjguiWindowFocusState()
    let first = focusStateTestNode(9611, 9612, "A中🙂")
    @Assert(state.project(first, None), true)
    state.rememberInteraction(first, 27, 1, 2)
    @Assert(state.selectionStart, 4)
    @Assert(state.selectionEnd, 4)

    // A focus-bearing interaction updates the identity, but event 29 does not
    // publish a text selection range.
    let rebound = focusStateTestNode(9611, 9613, "B中")
    state.rememberInteraction(rebound, 29, 2, 3)
    @Assert(state.resourceId, 9613)
    @Assert(state.selectionStart, 4)
    @Assert(state.selectionEnd, 4)

    // Unsupported/refused event kinds cannot replace the shadow focus or range.
    let refused = focusStateTestNode(9699, 9698, "other")
    state.rememberInteraction(refused, 99, -4, -9)
    @Assert(state.nodeId, 9611)
    @Assert(state.resourceId, 9613)
    @Assert(state.selectionStart, 4)
    @Assert(state.selectionEnd, 4)

    state.rememberInteraction(rebound, 31, -3, -8)
    @Assert(state.selectionStart, 0)
    @Assert(state.selectionEnd, 0)
    state.rememberInteraction(rebound, 33, 3, 1)
    @Assert(state.selectionStart, 3)
    @Assert(state.selectionEnd, 3)

    state.recordSelection(-2, 99)
    @Assert(state.selectionStart, -2)
    @Assert(state.selectionEnd, 99)
    state.clear()
    @Assert(state.nodeId, -1)
    @Assert(state.resourceId, -1)
    @Assert(state.nodeKind, -1)
    @Assert(state.selectionStart, 0)
    @Assert(state.selectionEnd, 0)
}
