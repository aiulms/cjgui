package cjgui

import std.collection.*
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
    let caret = CjguiWindowCaretInput(lifetime, 1, binding, transfer, outcome, scenes, completion, focus)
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

@Test
func candidateNativeConfigurationRejectsInvalidSessionWithoutWindow(): Unit {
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
    let startup = CjguiWindowStartupProgress()
    let transfer = CjguiWindowSelectionTransfer()
    let completion = CjguiSelectionCompletionPublication()
    let caret = CjguiWindowCaretInput(lifetime, 1, binding, transfer, outcome, scenes, completion)
    let reading = CjguiWindowDetachedSourceReading(lifetime, scenes, binding, CjguiWindowLayerFocus(), completion, transfer)
    let handoff = CjguiWindowOwnerHandoff(lifetime, 1, binding, transfer, outcome, caret,
        CjguiWindowSelectionRestoreState(), completion, reading)
    let observer = CjguiWindowCandidateObserver(controller, lifetime, outcome, startup, turns, basis,
        CjguiWindowPreparationState(), layout, scenes, refresh, binding, focus, CjguiWindowPointerInput(), scroll,
        CjguiWindowCandidateFailureTrace(enabled: false), correlation, transfer, handoff, false)
    let registry = CjguiComposableUiIdentityRegistry()
    let commandState = CjguiWindowCommandState(controller, lifetime, scenes, focus,
        CjguiWindowProjectionRevisions(), registry, binding, handoff, outcome)
    let configuration = CjguiWindowCandidateConfiguration(lifetime, startup, outcome, turns, commandState,
        CjguiWindowDiagnostics(), observer, CjguiWindowComposition(), scenes, binding)
    let rect = CjguiComposableUiRect(0, 0, 100, 30)
    let root = cjguiComposableVertical(9700, "config-test", CjguiComposableUiStyle())
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    let scene = CjguiComposableUiScene(1, rect, nodes)
    let candidate = CjguiComposableUiPreparedCandidate(None, root, scene, scenes.input, 1, 0,
        InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64),
        ArrayList<CjguiComposableUiCommand>(), ArrayList<CjguiComposableUiDataTransferBinding>(), "opaque", 0u32,
        0, lifetime.sessionToken, 0u64, (-1, -1, -1), nodes, nodes,
        CjguiComposableUiNativeInputScopeTable(), None, ArrayList<CjguiStaticLayoutViewportBasis>())
    let result = configuration.configure(candidate)
    let rejected = match (result) {
        case CjguiCandidateConfigurationResult.Rejected(status) => status != CJGUI_INTERNAL_RENDERER_OK
        case _ => false
    }
    @Assert(rejected, true)
    @Assert(startup.phase, "native_menu")
    @Assert(candidate.sceneBatchConfigured, false)
    @Assert(lifetime.isOpen, false)
}
