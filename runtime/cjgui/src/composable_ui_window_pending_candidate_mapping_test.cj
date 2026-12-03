package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func pendingCandidateKeepsOriginalBasisAndRejectsZeroTicketWithoutWindow(): Unit {
    let outcome = CjguiWindowNativeOutcome()
    let refresh = CjguiWindowRefreshState()
    let pending = CjguiWindowPresentSettlement(outcome, refresh, CjguiWindowStartupProgress(), CjguiWindowDisplayProgressState())
    let root = cjguiComposableVertical(9940, "pending-candidate", CjguiComposableUiStyle())
    let bounds = CjguiComposableUiRect(0, 0, 100, 30)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    let previous = CjguiComposableUiScene(7, bounds, nodes)
    let paint = CjguiComposableUiScene(8, bounds, nodes)
    let commands = ArrayList<CjguiComposableUiCommand>([CjguiComposableUiCommand("pending", 9940, CjguiComposableUiShortcut("x"))])
    let transfers = ArrayList<CjguiComposableUiDataTransferBinding>()
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 13u64, 14u64)
    let candidate = CjguiComposableUiPreparedCandidate(None, root, paint, previous, 15, 16, viewport,
        commands, transfers, CjguiWindowBackgroundPolicy.OPAQUE, 2u32, 17, 0u64, 0u64,
        (-1, -1, -1), nodes, nodes, CjguiComposableUiNativeInputScopeTable(), None,
        ArrayList<CjguiStaticLayoutViewportBasis>())
    @Assert(pending.retainFullCandidate(candidate, 71u64), false)
    let saved = pending.pending().getOrThrow()
    @Assert(saved.ticketId, 71u64)
    @Assert(saved.consumedRequestEpoch, 17)
    @Assert(refEq(saved.paintScene, paint), true)
    @Assert(refEq(saved.root.getOrThrow(), root), true)
    @Assert(refEq(saved.previouslySubmittedScene.getOrThrow(), previous), true)
    @Assert(refEq(saved.candidateCommands.getOrThrow(), commands), true)
    @Assert(refEq(saved.candidateDataTransferBindings.getOrThrow(), transfers), true)
    @Assert(saved.windowBackgroundToken, CjguiWindowBackgroundPolicy.OPAQUE)
    @Assert(saved.windowBackgroundColorScheme, 2u32)
    @Assert(saved.declaredVersion, 15)
    @Assert(saved.candidateBusinessOwnerRevision, 16)
    @Assert(saved.viewportResizeVersion, 13u64)
    @Assert(saved.viewportResourceCompletionVersion, 14u64)
    @Assert(refresh.requested, true)
    @Assert(refresh.reason, "refresh_present_pending")

    let noTicketOutcome = CjguiWindowNativeOutcome()
    let noTicketRefresh = CjguiWindowRefreshState()
    let noTicket = CjguiWindowPresentSettlement(noTicketOutcome, noTicketRefresh,
        CjguiWindowStartupProgress(), CjguiWindowDisplayProgressState())
    @Assert(noTicket.retainFullCandidate(candidate, 0u64), false)
    @Assert(noTicket.pending().isNone(), true)
    @Assert(noTicketOutcome.failure, "present_pending_without_ticket")
    @Assert(noTicketRefresh.requested, false)
    @Assert(noTicketRefresh.reason, "refresh_present_pending_without_ticket")
}
