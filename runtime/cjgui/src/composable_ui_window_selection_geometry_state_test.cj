package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private func selectionGeometryRequestForTest(session: CjguiTextSession,
    binding: UInt64, start16: Int64, end16: Int64): CjguiSelectionGeometryRequest {
    let ticket = session.freezeSelectionTicket()
    return CjguiSelectionGeometryRequest(1, binding, 41, 42, CJGUI_COMPOSABLE_UI_TEXT_INPUT, ticket, None,
        session.mirrorSnapshot(), 0, 0, start16, end16)
}

@Test
func selectionGeometryRechecksResizeAndKeepsLeaseOnlyForMatchingChoice(): Unit {
    let owner = FakeTextOwner("A中🙂B")
    let session = makeSession(owner, nodeId: 41)
    let initialSelection = session.selection16()
    let request = selectionGeometryRequestForTest(session, 7u64,
        initialSelection[0], initialSelection[1])
    let accepted = CjguiAcceptedSelectionGeometry(request, 12, 4u64, 2, 7u64,
        nativeLayoutLease: 91u64)

    @Assert(accepted.isRevealedIn(12, 4u64, request), true)
    @Assert(accepted.leaseFor(request), 91u64)
    @Assert(accepted.isRevealedIn(12, 5u64, request), false)
    @Assert(accepted.leaseFor(request), 91u64)

    session.setSelection16(1, 3)
    let changedSelection = selectionGeometryRequestForTest(session, 7u64, 1, 3)
    @Assert(accepted.isRevealedIn(12, 4u64, changedSelection), false)
    @Assert(accepted.leaseFor(changedSelection), 0u64)
}

@Test
func selectionGeometryGestureRequiresTheCompleteNineteenSlotFact(): Unit {
    let owner = FakeTextOwner("geometry")
    let session = makeSession(owner, nodeId: 41)
    let selection = session.selection16()
    let choice = selectionGeometryRequestForTest(session, 7u64, selection[0], selection[1])
    let state = CjguiWindowSelectionGeometryState()
    let fact = Array<UInt64>(19, repeat: 0u64)
    fact[1] = 8u64
    fact[15] = 3u64

    state.recordGesture(fact, true, Some(choice))
    let matching = state.readGesture(true, fact)
    @Assert(matching[0].refusalReason().isNone(), true)
    @Assert(cjguiSameSelectionGeometryRequest(matching[1].getOrThrow(), choice), true)

    let wrongLength = Array<UInt64>(18, repeat: 0u64)
    @Assert(state.readGesture(true, wrongLength)[0].refusalReason().getOrThrow(), "gesture_unavailable")
    state.recordGesture(wrongLength, false, None)
    let stillMatching = state.readGesture(true, fact)
    @Assert(stillMatching[0].refusalReason().isNone(), true)
    @Assert(cjguiSameSelectionGeometryRequest(stillMatching[1].getOrThrow(), choice), true)

    let changedFact = fact.clone()
    changedFact[8] = 1u64
    @Assert(state.readGesture(true, changedFact)[0].refusalReason().getOrThrow(), "gesture_completion_unavailable")

    let accepted = CjguiAcceptedSelectionGeometry(choice, 12, 4u64, 2, 7u64,
        nativeLayoutLease: 91u64)
    state.publishAccepted(accepted)
    @Assert(state.accepted().isSome(), true)
    @Assert(state.currentRequest().isSome(), true)
    @Assert(state.beginPromotion().getOrThrow().nativeLayoutLease, 91u64)
    @Assert(state.currentRequest().isNone(), true)
    state.publishAccepted(accepted)
    state.resetBinding()
    @Assert(state.accepted().isNone(), true)
    @Assert(state.currentRequest().isNone(), true)
    @Assert(state.readGesture(true, fact)[0].refusalReason().getOrThrow(), "gesture_completion_unavailable")
}
