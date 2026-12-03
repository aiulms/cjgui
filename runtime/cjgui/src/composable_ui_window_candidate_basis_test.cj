package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class CandidateBasisReentrantController <: CjguiComposableUiController &
    CjguiComposableUiBusinessOwnerRevisionProvider {
    let focus: CjguiWindowFocusState
    var calls: Int64 = 0
    init(focus: CjguiWindowFocusState) { this.focus = focus }
    public func uiSceneVersion(): Int64 { return 1 }
    public func uiBusinessOwnerRevision(): Int64 { calls += 1; focus.clear(); return 5 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9700, "basis-test", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
}

@Test
func candidateBasisReadsFocusAfterOwnerRevisionCallbackWithoutWindow(): Unit {
    let focus = CjguiWindowFocusState()
    let owner = CandidateBasisReentrantController(focus)
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let refresh = CjguiWindowRefreshState()
    let viewState = CjguiWindowViewState(1)
    let animations = CjguiComposableUiAnimationDriver(1)
    let interaction = CjguiWindowInteractionPaint()
    let scroll = CjguiWindowScrollState()
    let basis = CjguiWindowCandidateBasis(owner, 1, lifetime, scenes, binding, refresh, focus,
        viewState, animations, interaction, scroll)
    let rect = CjguiComposableUiRect(0, 0, 100, 30)
    let field = cjguiComposableTextInput(9701, "basis-field", "Text", "abc", 9801,
        CjguiComposableUiStyle())
    let node = CjguiComposableUiLayoutNode(field, rect, rect)
    let _ = focus.project(node, None)
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64)
    let candidate = CjguiComposableUiStaticLayoutPreparation(None, owner.buildUi(), 0, 1, 5,
        viewport, 1, "", 0u32, ArrayList<CjguiComposableUiCommand>(), 0,
        CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN, 0u64,
        (9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT), None, ArrayList<CjguiStaticLayoutViewportBasis>(),
        CjguiPreparedStaticTextMeasurer(CjguiInternalRendererTextMeasurer(0u64), CjguiOwnerTurnBudget()))
    @Assert(basis.staticLayoutBasisChangeReason(candidate, viewport, 1), "focus")
    @Assert(owner.calls, 1)
    @Assert(focus.nodeId, -1)
}
