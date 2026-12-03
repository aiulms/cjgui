package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class OrdinaryReturnController <: CjguiComposableUiController {
    let focusCallbacks = ArrayList<Int64>()
    var window: ?CjguiComposableUiWindow = None
    var observedOwnedQuery = false
    let querySource = FakeTextOwner("")

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(1, "ordinary-return-root", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_FOCUS) {
            focusCallbacks.add(event.node.nodeId)
            if (let Some(current) <- window) {
                if (event.node.nodeId == 403) {
                    let session = current.bindRangeTextSession(403, "accepted-query", querySource, querySource,
                        4301, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
                    observedOwnedQuery = session.isBound() && current.ownedTextSessionBoundNodeId() == 403
                }
            }
        }
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(kind: Int64, node: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func ordinaryReturnNode(incarnation!: Int64 = 1, field!: String = "name",
    owner!: Int64 = 41, enabled!: Bool = true, readOnly!: Bool = false,
    body!: String = "before"): CjguiComposableUiLayoutNode {
    let node = CjguiComposableUiNode(99101, "ordinary-return-editor", CJGUI_COMPOSABLE_UI_TEXT_INPUT,
        "Name", body, "", 4101, CjguiComposableUiStyle(fixedWidth: 220, fixedHeight: 36),
        semanticIncarnation: incarnation, fieldId: field, operationResourceId: owner,
        operationActionName: "EDIT", enabled: enabled, readOnly: readOnly)
    let rect = CjguiComposableUiRect(0, 0, 220, 36)
    return CjguiComposableUiLayoutNode(node, rect, rect)
}

@Test
func ordinaryEditingReturnRejectsReboundOwnerAndIncarnation(): Unit {
    let before = ordinaryReturnNode()
    for (after in [ordinaryReturnNode(incarnation: 2), ordinaryReturnNode(field: "other"),
        ordinaryReturnNode(owner: 42)]) {
        let window = CjguiComposableUiWindow(OrdinaryReturnController())
        @Assert(window.modalFocusFixtureForTest().testEditingReturnAfterAcceptedScene(before, Some(after)), false)
    }
}

@Test
func ordinaryEditingReturnKeepsCurrentBodyButRejectsUnavailableOrReopened(): Unit {
    let before = ordinaryReturnNode()
    let valid = CjguiComposableUiWindow(OrdinaryReturnController())
    @Assert(valid.modalFocusFixtureForTest().testEditingReturnAfterAcceptedScene(before, Some(ordinaryReturnNode(body: "owner changed"))), true)
    let missing: ?CjguiComposableUiLayoutNode = None
    for (after in [missing, Some(ordinaryReturnNode(enabled: false))]) {
        let window = CjguiComposableUiWindow(OrdinaryReturnController())
        @Assert(window.modalFocusFixtureForTest().testEditingReturnAfterAcceptedScene(before, after), false)
    }
    // Read-only input is still a legal selection/copy focus under the existing
    // canReceiveFocus contract; availability and edit permission differ.
    let readOnly = CjguiComposableUiWindow(OrdinaryReturnController())
    @Assert(readOnly.modalFocusFixtureForTest().testEditingReturnAfterAcceptedScene(before, Some(ordinaryReturnNode(readOnly: true))), true)
    let reopened = CjguiComposableUiWindow(OrdinaryReturnController())
    @Assert(reopened.modalFocusFixtureForTest().testEditingReturnAfterAcceptedScene(before, Some(before), newSession: true), false)
}

@Test
func scopedEditingReturnReferenceCanPrepareTheNextDialog(): Unit {
    let window = CjguiComposableUiWindow(OrdinaryReturnController())
    @Assert(window.modalFocusFixtureForTest().testScopedFocusReturnCandidate(true), "")
}

@Test
func scopedFocusedReturnReferenceCanPrepareTheNextDialog(): Unit {
    let window = CjguiComposableUiWindow(OrdinaryReturnController())
    @Assert(window.modalFocusFixtureForTest().testScopedFocusReturnCandidate(false), "")
}

@Test
func scopedFocusReturnReferenceFollowsAcceptedIdentityLifetime(): Unit {
    let registry = CjguiComposableUiIdentityRegistry()
    let scope = CjguiComposableUiIdentityScope("return-lifetime")
    let root = cjguiComposableVertical(701, "return-lifetime-root", CjguiComposableUiStyle())
    let field = CjguiComposableUiNode(-1, "return-lifetime-field", CJGUI_COMPOSABLE_UI_TEXT_INPUT,
        "Name", "Body", "", 7101, CjguiComposableUiStyle(), identity: Some(scope.local("field")))
    root.add(field)
    @Assert(registry.beginCandidate(), true)
    @Assert(registry.resolveCandidate(root), "")
    @Assert(registry.prepareCandidate(), true)
    registry.commitCandidate()
    let oldId = field.nodeId
    let reference = registry.referenceForAcceptedNode(oldId).getOrThrow()
    @Assert(reference.scopedIdentity().getOrThrow().canonicalKey(), scope.local("field").canonicalKey())
    // A rejected duplicate declaration cannot replace the accepted bookmark.
    let rejected = cjguiComposableVertical(702, "return-lifetime-rejected", CjguiComposableUiStyle())
    rejected.add(field)
    rejected.add(field)
    @Assert(registry.beginCandidate(), true)
    @Assert(registry.resolveCandidate(rejected).startsWith("identity_duplicate"), true)
    registry.rollbackCandidate()
    @Assert(registry.referenceForAcceptedNode(oldId).isSome(), true)
    let empty = cjguiComposableVertical(703, "return-lifetime-empty", CjguiComposableUiStyle())
    @Assert(registry.beginCandidate(), true)
    @Assert(registry.resolveCandidate(empty), "")
    @Assert(registry.prepareCandidate(), true)
    registry.commitCandidate()
    @Assert(registry.liveCount(), 0)
    @Assert(registry.referenceForAcceptedNode(oldId).isNone(), true)
    @Assert(registry.beginCandidate(), true)
    @Assert(registry.resolveCandidate(root), "")
    @Assert(registry.prepareCandidate(), true)
    registry.commitCandidate()
    @Assert(field.nodeId > oldId, true)
    @Assert(registry.referenceForAcceptedNode(oldId).isNone(), true)
    @Assert(registry.referenceForAcceptedNode(field.nodeId).isSome(), true)
}

@Test
func modalReturnQueryWaitsForExitAfterAcceptedInitialFocus(): Unit {
    let window = CjguiComposableUiWindow(OrdinaryReturnController())
    let facts = window.modalFocusFixtureForTest().testInitialLayerFocusPreservesReturnBookmark(observePreExit: true)
    @Assert(facts[0], "true")
    @Assert(facts[1], "true")
    @Assert(facts[2], "pending")
}

@Test
func modalReturnQueryKeepsDifferentAndRefusedTargetsTerminal(): Unit {
    let wrong = CjguiComposableUiWindow(OrdinaryReturnController())
    let changed = wrong.modalFocusFixtureForTest().testInitialLayerFocusPreservesReturnBookmark(observePreExit: true, observedTarget: 999)
    @Assert(changed[2], "target_changed")
    let refused = CjguiComposableUiWindow(OrdinaryReturnController())
    let failure = refused.modalFocusFixtureForTest().testInitialLayerFocusPreservesReturnBookmark(observePreExit: true,
        preExitRefusal: "candidate_rejected")
    @Assert(failure[2], "target_changed")
}


@Test
func scopedFocusUsesAcceptedIdentityAfterMaterializationWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(OrdinaryReturnController())
    let scope = CjguiComposableUiIdentityScope("scoped-return")
    let statuses = ArrayList<Int32>([CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD, CJGUI_INTERNAL_RENDERER_OK])
    window.focusProbe().setFocusNativeStatusesForTest(statuses)

    @Assert(window.focusScopedNode(scope, "field"), false)
    @Assert(window.focusProbe().focusNativeCallsForTest(), 0)
    @Assert(window.modalFocusFixtureForTest().testScopedFocusReturnCandidate(false), "")
    @Assert(window.focusScopedNode(scope, "field"), false)
    @Assert(window.focusProbe().focusNativeCallsForTest(), 1)
    @Assert(window.focusScopedNode(scope, "field"), true)
    @Assert(window.focusProbe().focusNativeCallsForTest(), 2)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

@Test
func acceptedModalFocusReturnsToOrdinaryEditorAfterQueryBindsWithoutWindow(): Unit {
    let controller = OrdinaryReturnController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    try {
        let rect = CjguiComposableUiRect(0, 0, 260, 48)
        let field = cjguiComposableTextInput(401, "ordinary-return-field", "Name", "value", 4101,
            CjguiComposableUiStyle(), fieldId: "name")
        let query = cjguiComposableTextInput(403, "accepted-query", "Search", "", 4301, CjguiComposableUiStyle())
        let fieldLayout = CjguiComposableUiLayoutNode(field, rect, rect)
        let queryLayout = CjguiComposableUiLayoutNode(query, rect, rect, inputScopeId: "accepted-dialog")
        let open = cjguiComposableVertical(400, "accepted-open", CjguiComposableUiStyle())
        let dialog = cjguiComposableDialogLayer(402, "accepted-dialog", "accepted-dialog", "ordinary-return-field",
            401, CjguiComposableUiStyle(), initialFocusNodeId: 403)
        dialog.add(query)
        open.add(field)
        open.add(dialog)
        let closed = cjguiComposableVertical(400, "accepted-closed", CjguiComposableUiStyle())
        closed.add(field)
        window.focusProbe().setFocusNativeStatusesForTest(ArrayList<Int32>([CJGUI_INTERNAL_RENDERER_OK, CJGUI_INTERNAL_RENDERER_OK]))

        @Assert(window.modalFocusFixtureForTest().testAcceptFocusLayersWithoutWindow(open, CjguiComposableUiScene(1, rect,
            ArrayList<CjguiComposableUiLayoutNode>([fieldLayout, queryLayout]))), "accepted-dialog")
        @Assert(controller.focusCallbacks.size, 1)
        @Assert(controller.focusCallbacks[0], 403)
        @Assert(controller.observedOwnedQuery, true)
        @Assert(window.ownedInputFocusInstalled(), true)

        @Assert(window.modalFocusFixtureForTest().testAcceptFocusLayersWithoutWindow(closed, CjguiComposableUiScene(2, rect,
            ArrayList<CjguiComposableUiLayoutNode>([fieldLayout]))), "")
        @Assert(controller.focusCallbacks.size, 2)
        @Assert(controller.focusCallbacks[1], 401)
        @Assert(window.ownedTextSessionBoundNodeId(), 403)
        @Assert(window.ownedInputFocusInstalled(), false)
        @Assert(window.focusProbe().focusNativeCallsForTest(), 2)
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    } finally {
        controller.window = None
    }
}
