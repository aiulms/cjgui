package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func pendingPresentRetainsTheSubmittedEpochAndSettlesOnlyItsTicket(): Unit {
    let nativeOutcome = CjguiWindowNativeOutcome()
    let refresh = CjguiWindowRefreshState()
    let startup = CjguiWindowStartupProgress()
    let settlement = CjguiWindowPresentSettlement(nativeOutcome, refresh, startup, CjguiWindowDisplayProgressState())
    let paint = CjguiComposableUiScene(1, CjguiComposableUiRect(0, 0, 1, 1),
        ArrayList<CjguiComposableUiLayoutNode>())
    let bindings = ArrayList<CjguiComposableUiDataTransferBinding>()
    refresh.requestRefresh()
    let epoch = refresh.epoch
    @Assert(settlement.retainInteraction(paintScene: paint, dataTransferBindings: bindings,
        ticketId: 0u64, consumedRequestEpoch: epoch), false)
    @Assert(settlement.hasPending(), false)
    @Assert(nativeOutcome.failure, "present_pending_without_ticket")
    @Assert(startup.phase, "pending_without_ticket")
    @Assert(settlement.retainInteraction(paintScene: paint, dataTransferBindings: bindings,
        ticketId: 7u64, consumedRequestEpoch: epoch), false)
    let submitted = settlement.pending().getOrThrow()
    @Assert(submitted.attemptId, 2)
    @Assert(submitted.ticketId, 7u64)
    refresh.requestRefresh()
    @Assert(refresh.epoch > submitted.consumedRequestEpoch, true)
    @Assert(settlement.recordAdvance(CjguiWindowPresentAdvance.AckFailed(-9, true)).isNone(), true)
    @Assert(settlement.pending().getOrThrow().ticketId, 7u64)
    @Assert(nativeOutcome.status, -9)
    @Assert(nativeOutcome.failure, "present_ack_retry")
    @Assert(settlement.recordAdvance(CjguiWindowPresentAdvance.CoreIncomplete("fault", false)).isNone(), true)
    @Assert(settlement.lastFault, "")
    @Assert(settlement.recordAdvance(CjguiWindowPresentAdvance.CoreIncomplete("fault", true)).isNone(), true)
    @Assert(settlement.lastFault, "fault")
    @Assert(nativeOutcome.status, CJGUI_INTERNAL_RENDERER_OK)
    @Assert(settlement.recordAdvance(CjguiWindowPresentAdvance.Drained).getOrThrow(), false)
    @Assert(settlement.hasPending(), false)
    @Assert(refresh.requested, true)
}

@Test
func fullPresentTicketRequiresEverySubmittedInputAndRetainsThePreviousScene(): Unit {
    let root = cjguiComposableVertical(9108, "ticket-root", CjguiComposableUiStyle())
    let rect = CjguiComposableUiRect(0, 0, 10, 10)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    let paint = CjguiComposableUiScene(12, rect, nodes)
    let previous = CjguiComposableUiScene(9, rect, nodes)
    let commands = ArrayList<CjguiComposableUiCommand>()
    let bindings = ArrayList<CjguiComposableUiDataTransferBinding>()
    let missingRoot = CjguiComposableUiPendingPresentTransaction(0, 1, 7u64, 4, paint,
        candidateCommands: Some(commands), candidateDataTransferBindings: Some(bindings))
    let missingCommands = CjguiComposableUiPendingPresentTransaction(0, 2, 8u64, 4, paint,
        root: Some(root), candidateDataTransferBindings: Some(bindings))
    let missingBindings = CjguiComposableUiPendingPresentTransaction(0, 3, 9u64, 4, paint,
        root: Some(root), candidateCommands: Some(commands))
    @Assert(missingRoot.fullSceneInputs().isNone(), true)
    @Assert(missingCommands.fullSceneInputs().isNone(), true)
    @Assert(missingBindings.fullSceneInputs().isNone(), true)
    let first = CjguiComposableUiPendingPresentTransaction(0, 4, 10u64, 4, paint, root: Some(root),
        candidateCommands: Some(commands), candidateDataTransferBindings: Some(bindings))
    let later = CjguiComposableUiPendingPresentTransaction(0, 5, 11u64, 5, paint, root: Some(root),
        previouslySubmittedScene: Some(previous), candidateCommands: Some(commands), candidateDataTransferBindings: Some(bindings))
    @Assert(first.fullSceneInputs().getOrThrow()[3].version, 12)
    @Assert(later.fullSceneInputs().getOrThrow()[3].version, 9)
}
