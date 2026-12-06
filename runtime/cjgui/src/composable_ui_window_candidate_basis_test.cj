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

    // A native candidate's ownership query can also change focus during admission.
    let _ = focus.project(node, None)
    let rows = ArrayList<CjguiComposableUiLayoutNode>()
    let native = CjguiComposableUiPreparedCandidate(None, field, scenes.input, scenes.input, 1, 5,
        viewport, ArrayList<CjguiComposableUiCommand>(), ArrayList<CjguiComposableUiDataTransferBinding>(),
        "opaque", 0u32, refresh.epoch, lifetime.sessionToken, binding.nativeEpoch,
        (9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT), rows, rows, CjguiComposableUiNativeInputScopeTable(),
        None, ArrayList<CjguiStaticLayoutViewportBasis>())
    @Assert(basis.retainedCandidateChanged(native, viewport, 1), true)
    @Assert(owner.calls, 2)
    @Assert(focus.nodeId, -1)
    let _ = focus.project(node, None)
    @Assert(basis.matchesWheelSource(native), false)
    @Assert(owner.calls, 3)
    @Assert(focus.nodeId, -1)
}

@Test
func staticLayoutAdmissionKeepsNodeCapacityWithoutWindow(): Unit {
    let focus = CjguiWindowFocusState()
    let controller = CandidateBasisReentrantController(focus)
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let refresh = CjguiWindowRefreshState()
    let viewState = CjguiWindowViewState(1)
    let basis = CjguiWindowCandidateBasis(controller, 1, lifetime, scenes, binding, refresh, focus,
        viewState, CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let layout = CjguiWindowLayoutPreparation()
    let correlation = CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false)
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), layout, basis, correlation)
    let root = cjguiComposableVertical(8000, "capacity-root", CjguiComposableUiStyle())
    for (index in 0..1023) {
        root.add(cjguiComposableText(8001 + index, "capacity-${index}", "", CjguiComposableUiStyle()))
    }
    @Assert(layout.canPrepare(root, 1, None, basis, turns), true)
    root.add(cjguiComposableText(9999, "capacity-overflow", "", CjguiComposableUiStyle()))
    @Assert(layout.canPrepare(root, 1, None, basis, turns), false)
}

private class BasisVirtualListSource <: CjguiComposableUiVirtualListSource {
    public func itemCount(): Int64 { return 4 }
    public func itemAt(index: Int64): CjguiComposableUiVirtualListItem {
        return CjguiComposableUiVirtualListItem("item-${index}", index, "item ${index}")
    }
    public func indexForKey(key: String): Int64 { return -1 }
    public func buildRow(item: CjguiComposableUiVirtualListItem, isSelected: Bool,
        isFocused: Bool): CjguiComposableUiNode {
        return cjguiComposableText(9500 + item.resourceId, "row-${item.resourceId}", item.title,
            CjguiComposableUiStyle(fixedHeight: 20))
    }
}

@Test
func staticLayoutAdmissionRecordsDynamicMaterialization(): Unit {
    let focus = CjguiWindowFocusState()
    let controller = CandidateBasisReentrantController(focus)
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let refresh = CjguiWindowRefreshState()
    let viewState = CjguiWindowViewState(1)
    let basis = CjguiWindowCandidateBasis(controller, 1, lifetime, scenes, binding, refresh, focus,
        viewState, CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let layout = CjguiWindowLayoutPreparation()
    let correlation = CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false)
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), layout, basis, correlation)
    let plain = cjguiComposableVertical(9600, "static-admission-root", CjguiComposableUiStyle())
    plain.add(cjguiComposableText(9601, "static-admission-text", "hello", CjguiComposableUiStyle()))
    @Assert(layout.canPrepare(plain, 1, None, basis, turns), true)
    @Assert(layout.staticTreeHasDynamicMaterialization(), false)
    // A list source with state is admitted, but it may replace children during
    // a solve; the declaration receipt must stay disabled for that tree.
    let dynamic = cjguiComposableVertical(9610, "dynamic-admission-root", CjguiComposableUiStyle())
    dynamic.add(cjguiComposableVirtualList(9611, "dynamic-admission-list", 9612,
        BasisVirtualListSource(), CjguiComposableUiVirtualListState(), 20, 0, 0,
        CjguiComposableUiStyle(fixedWidth: 200, fixedHeight: 100)))
    @Assert(layout.canPrepare(dynamic, 1, None, basis, turns), true)
    @Assert(layout.staticTreeHasDynamicMaterialization(), true)
    // A later static admission resets the fact for its own tree.
    @Assert(layout.canPrepare(plain, 1, None, basis, turns), true)
    @Assert(layout.staticTreeHasDynamicMaterialization(), false)
}
