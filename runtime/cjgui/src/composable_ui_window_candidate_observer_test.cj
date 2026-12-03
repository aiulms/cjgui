package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private class CandidateObserverDisabledController <: CjguiComposableUiController &
    CjguiComposableUiBusinessOwnerRevisionProvider & CjguiComposableUiPreparationDependencyProvider {
    var calls: Int64 = 0
    public func uiSceneVersion(): Int64 { calls += 1; return 1 }
    public func uiBusinessOwnerRevision(): Int64 { calls += 1; return 1 }
    public func uiPreparationDependencyVersion(): Int64 { calls += 1; return 1 }
    public func buildUi(): CjguiComposableUiNode {
        calls += 1
        return cjguiComposableVertical(9750, "observer-test", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func candidateObserverDisabledDoesNotReadControllerWithoutWindow(): Unit {
    let controller = CandidateObserverDisabledController()
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let refresh = CjguiWindowRefreshState()
    let focus = CjguiWindowFocusState()
    let views = CjguiWindowViewState(1)
    let scroll = CjguiWindowScrollState()
    let basis = CjguiWindowCandidateBasis(controller, 1, lifetime, scenes, binding, refresh, focus, views,
        CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), scroll)
    let layout = CjguiWindowLayoutPreparation()
    let correlation = CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false)
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), layout, basis, correlation)
    let outcome = CjguiWindowNativeOutcome()
    let transfer = CjguiWindowSelectionTransfer()
    let completion = CjguiSelectionCompletionPublication()
    let caret = CjguiWindowCaretInput(lifetime, 1, binding, transfer, outcome, scenes, completion)
    let layerFocus = CjguiWindowLayerFocus()
    let reading = CjguiWindowDetachedSourceReading(lifetime, scenes, binding, layerFocus, completion, transfer)
    let handoff = CjguiWindowOwnerHandoff(lifetime, 1, binding, transfer, outcome, caret,
        CjguiWindowSelectionRestoreState(), completion, reading)
    let observer = CjguiWindowCandidateObserver(controller, lifetime, outcome,
        CjguiWindowStartupProgress(), turns, basis, CjguiWindowPreparationState(), layout, scenes, refresh,
        binding, focus, CjguiWindowPointerInput(lifetime, CjguiWindowPointerCapture(), layerFocus, binding, controller, scenes),
        scroll, CjguiWindowCandidateFailureTrace(enabled: false),
        correlation, transfer, handoff, false)
    observer.recordCandidateLifecycle("cancel", "test", failure: true)
    @Assert(controller.calls, 0)
}
