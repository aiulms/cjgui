package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class StaticSliceController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode { return cjguiComposableVertical(9900, "slice-root", CjguiComposableUiStyle()) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func staticLayoutEmptySliceCompletesWithoutNativeTextOrWindow(): Unit {
    let controller = StaticSliceController()
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let refresh = CjguiWindowRefreshState()
    let focus = CjguiWindowFocusState()
    let views = CjguiWindowViewState(1)
    let basis = CjguiWindowCandidateBasis(controller, 1, lifetime, scenes, binding, refresh, focus, views,
        CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let layout = CjguiWindowLayoutPreparation()
    let correlation = CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false)
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), layout, basis, correlation)
    let budget = CjguiOwnerTurnBudget()
    turns.attachExplicit(budget)
    let diagnostics = CjguiWindowDiagnostics()
    let metrics = CjguiWindowPassMetrics()
    let measurerState = CjguiWindowTextMeasurerState()
    let measurer = measurerState.current
    let slice = CjguiWindowLayoutSliceWork(lifetime, turns, diagnostics, metrics, measurerState)
    let registry = CjguiComposableUiIdentityRegistry()
    let root = controller.buildUi()
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64)
    @Assert(registry.beginCandidate(), true)
    cjguiFreezePreparedLayoutInputs(root, 100, 30, registry)
    let candidate = CjguiComposableUiStaticLayoutPreparation(None, root, 0, 1, -1, viewport,
        1, CjguiWindowBackgroundPolicy.OPAQUE, 2u32, ArrayList<CjguiComposableUiCommand>(), 0,
        lifetime.sessionToken, 0u64, (-1, -1, -1), None, ArrayList<CjguiStaticLayoutViewportBasis>(),
        CjguiPreparedStaticTextMeasurer(measurer, budget))
    @Assert(budget.begin(budgetMicroseconds: 1000000), true)
    @Assert(candidate.advanceLayout(layout, budget, measurer, registry, views, slice), true)
    let (_, result) = candidate.readyLayout()
    @Assert(result.scene.isValid(), true)
    @Assert(measurer.measurementPassNativeCallCount(), 0)
    @Assert(lifetime.isOpen, false)
    candidate.releaseMeasurements(false)
    budget.end()
    registry.rollbackCandidate()
}
