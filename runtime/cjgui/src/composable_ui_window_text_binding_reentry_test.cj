package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private class TextBindingReentryController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9700, "binding-reentry", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private class TextBindingReentrySource <: CjguiRangeTextSource {
    let body = FakeTextOwner("outer")
    let inner = FakeTextOwner("inner")
    let window: CjguiComposableUiWindow
    var entered = false
    var sawEmpty = false
    var nodeBefore: Int64 = -2
    var innerInstalled = false
    var innerSession: ?CjguiTextSession = None

    init(window: CjguiComposableUiWindow) { this.window = window }
    public func rangeTextVersion(): Int64 { return body.rangeTextVersion() }
    public func confirmRangeTextVersion(expectedVersion: Int64, action: () -> Bool): Bool {
        return body.confirmRangeTextVersion(expectedVersion, action)
    }
    public func rebaseRangeTextSelection(fromVersion: Int64, startByte: Int64,
        endByte: Int64): ?(Int64, Int64, Int64) {
        return body.rebaseRangeTextSelection(fromVersion, startByte, endByte)
    }
    public func rangeTextByteLength(): Int64 { return body.rangeTextByteLength() }
    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        if (!entered) {
            entered = true
            sawEmpty = window.textSession().isNone()
            nodeBefore = window.ownedTextSessionBoundNodeId()
            let nested = window.bindRangeTextSession(9702, "inner", inner, inner, 9802,
                CJGUI_COMPOSABLE_UI_TEXT_INPUT)
            innerSession = Some(nested)
            innerInstalled = window.textSession().isSome() && window.ownedTextSessionBoundNodeId() == 9702 &&
                window.textSessionMirrorText() == "inner"
        }
        return body.readRangeText(startByte, maxBytes)
    }
}

@Test
func textBindingSourceReentryPublishesOuterAfterInnerWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let original = FakeTextOwner("original")
    let old = window.bindRangeTextSession(9701, "original", original, original, 9801,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(old.isBound(), true)
    let source = TextBindingReentrySource(window)
    let outer = window.bindRangeTextSession(9703, "outer", source, source.body, 9803,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(source.entered, true)
    @Assert(source.sawEmpty, true)
    @Assert(source.nodeBefore, -1)
    @Assert(source.innerInstalled, true)
    @Assert(source.innerSession.getOrThrow().isBound(), true)
    @Assert(old.isBound(), false)
    @Assert(outer.isBound(), true)
    @Assert(refEq(window.textSession().getOrThrow(), outer), true)
    @Assert(window.ownedTextSessionBoundNodeId(), 9703)
    @Assert(window.textSessionMirrorText(), "outer")
}

@Test
func selectionRestoreSettlementRejectsStaleRequestWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let source = FakeTextOwner("original")
    let session = window.bindRangeTextSession(9701, "restore-source", source, source, 9801,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(session.isBound(), true)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)

    let first = window.requestTextSelectionRestore(9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "original", 1, 2)
    @Assert(first > 0, true)
    @Assert(window.selectionRestoreState(first), "pending")
    @Assert(window.requestTextSelectionRestore(9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "original", 1, 2), first)

    let second = window.requestTextSelectionRestore(9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "original", 3, 4)
    @Assert(second > first, true)
    @Assert(window.selectionRestoreState(first), "superseded")
    @Assert(window.pendingSelectionRestoreId(), second)
    @Assert(window.cancelSelectionRestoreForAuthorFocus(first), false)
    @Assert(window.selectionRestoreState(second), "pending")

    @Assert(window.cancelSelectionRestoreForAuthorFocus(second), true)
    @Assert(window.selectionRestoreState(second), "human_selection_superseded")
    @Assert(window.pendingSelectionRestoreId(), -1)
    @Assert(window.cancelSelectionRestoreForAuthorFocus(second), false)
    @Assert(window.textSessionMirrorText(), "original")
}
