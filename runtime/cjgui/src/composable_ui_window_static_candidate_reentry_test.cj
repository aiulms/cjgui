package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class StaticCandidateReentryController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    var turns: ?CjguiWindowOwnerTurns = None
    var binding: ?CjguiWindowTextBinding = None
    let replacementBudget = CjguiOwnerTurnBudget()
    var swapOnCommands = false
    var rebindOnVersion = false
    var commandCalls: Int64 = 0
    public func uiSceneVersion(): Int64 {
        if (rebindOnVersion) { binding.getOrThrow().advanceNativeEpoch() }
        return 1
    }
    public func buildUi(): CjguiComposableUiNode { return cjguiComposableVertical(9900, "static-reentry", CjguiComposableUiStyle()) }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func commitSceneRefresh(): Unit {}
    public func rollbackSceneRefresh(): Unit {}
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        commandCalls += 1
        if (swapOnCommands) { turns.getOrThrow().attachExplicit(replacementBudget) }
        return ArrayList()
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
func staticCandidateFreezeKeepsCapturedBudgetAndRereadsBindingWithoutWindow(): Unit {
    let controller = StaticCandidateReentryController()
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
    let layerFocus = CjguiWindowLayerFocus()
    let caret = CjguiWindowCaretInput(lifetime, 1, binding, transfer, outcome, scenes, completion, focus)
    let reading = CjguiWindowDetachedSourceReading(lifetime, scenes, binding, CjguiWindowLayerFocus(), completion, transfer)
    let handoff = CjguiWindowOwnerHandoff(lifetime, 1, binding, transfer, outcome, caret,
        CjguiWindowSelectionRestoreState(), completion, reading)
    let observer = CjguiWindowCandidateObserver(controller, lifetime, outcome, CjguiWindowStartupProgress(),
        turns, basis, CjguiWindowPreparationState(), layout, scenes, refresh, binding, focus,
        CjguiWindowPointerInput(lifetime, CjguiWindowPointerCapture(), layerFocus, binding, controller, scenes), scroll, CjguiWindowCandidateFailureTrace(enabled: false), correlation,
        transfer, handoff, false)
    let registry = CjguiComposableUiIdentityRegistry()
    let commands = CjguiWindowCommandState(controller, lifetime, scenes, focus, CjguiWindowProjectionRevisions(),
        registry, binding, handoff, outcome)
    let builder = CjguiWindowStaticCandidateBuilder(layout, basis, registry, commands, views, scenes, lifetime,
        CjguiWindowTextMeasurerState(), observer, refresh)
    let originalBudget = CjguiOwnerTurnBudget()
    turns.attachExplicit(originalBudget)
    controller.turns = Some(turns)
    controller.binding = Some(binding)
    // This synthetic token changes only Cangjie state; no native session or window is created.
    lifetime.publishCreated(42u64)
    @Assert(originalBudget.begin(), true)
    for (token in 1..33) { @Assert(originalBudget.retainPreparedOwner(UInt64(token)), true) }
    let root = controller.buildUi()
    let paint: ?CjguiInstalledSelectionCompletion = None
    let selection: ?CjguiCandidateSelectionDeclaration = None
    let observation: ?CjguiSelectionGeometryRequest = None
    let dependency: ?Int64 = None
    let ticket: ?CjguiTextSelectionTicket = None
    let prepared = (-1, paint, root, selection, observation)
    let frozen = (refresh.epoch, binding.nativeEpoch, dependency, (-1, -1, -1), ticket)
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64)
    controller.swapOnCommands = true
    let capacity = builder.prepare(prepared, frozen, Some(controller), viewport, 1, 1,
        (CjguiWindowBackgroundPolicy.OPAQUE, 2u32), None, originalBudget)
    @Assert(match (capacity) { case CjguiStaticCandidateBuildResult.CapacityRefused => true; case _ => false }, true)
    @Assert(controller.commandCalls, 1)
    @Assert(refEq(turns.budget.getOrThrow(), controller.replacementBudget), true)
    @Assert(layout.staticLayout().isNone(), true)
    @Assert(refresh.reason, "none")
    controller.rebindOnVersion = true
    let changed = builder.prepare(prepared, frozen, Some(controller), viewport, 1, 1,
        (CjguiWindowBackgroundPolicy.OPAQUE, 2u32), None, originalBudget)
    @Assert(match (changed) { case CjguiStaticCandidateBuildResult.BasisChanged => true; case _ => false }, true)
    @Assert(controller.commandCalls, 1)
    originalBudget.end()
    lifetime.retireNativeIdentity()
}
