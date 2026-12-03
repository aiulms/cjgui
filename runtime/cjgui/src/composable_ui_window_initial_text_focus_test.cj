package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private class FocusIntentTestSource <: CjguiRangeTextSource {
    private let body: FakeTextOwner
    var versionReads: Int64 = 0
    var observeIntentAndFail: ?CjguiWindowInitialTextFocus = None
    var observedReservation = false

    init(body: FakeTextOwner) { this.body = body }

    public func rangeTextVersion(): Int64 {
        versionReads += 1
        if (let Some(intent) <- observeIntentAndFail) {
            observeIntentAndFail = None
            observedReservation = intent.hasIssued() && !intent.hasIntent() && !intent.canQueue()
            throw Exception("test_focus_intent_source_unavailable")
        }
        return body.rangeTextVersion()
    }

    public func confirmRangeTextVersion(version: Int64, action: () -> Bool): Bool {
        return body.confirmRangeTextVersion(version, action)
    }

    public func rebaseRangeTextSelection(version: Int64, startByte: Int64, endByte: Int64): ?(Int64, Int64, Int64) {
        return body.rebaseRangeTextSelection(version, startByte, endByte)
    }

    public func rangeTextByteLength(): Int64 { return body.rangeTextByteLength() }

    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        return body.readRangeText(startByte, maxBytes)
    }
}

@Test
func initialTextFocusRetainsOnceAndClearsOnlyTicketAndRequest(): Unit {
    let intent = CjguiWindowInitialTextFocus()
    @Assert(intent.hasIssued(), false)
    @Assert(intent.hasIntent(), false)
    @Assert(intent.canQueue(), false)

    let owner = FakeTextOwner("A中🙂")
    let session = makeSession(owner, nodeId: 9701)
    let ticket = intent.retain(session)
    @Assert(intent.hasIssued(), true)
    @Assert(intent.hasIntent(), true)
    @Assert(intent.canQueue(), true)
    @Assert(ticket.contentVersion, session.freezeSelectionTicket().contentVersion)
    @Assert(intent.sessionForIntent(Some(session)).isSome(), true)

    let otherOwner = FakeTextOwner("other")
    let other = makeSession(otherOwner, nodeId: 9702)
    otherOwner.bumpVersionOnly()
    @Assert(intent.sessionForIntent(Some(other)).isNone(), true)
    @Assert(intent.sessionForIntent(None).isNone(), true)

    intent.recordQueuedRequest(44)
    @Assert(intent.ownsRequest(44), true)
    @Assert(intent.ownsRequest(45), false)
    @Assert(intent.canQueue(), false)

    intent.clear()
    @Assert(intent.hasIssued(), true)
    @Assert(intent.hasIntent(), false)
    @Assert(intent.canQueue(), false)
    @Assert(intent.ownsRequest(44), false)
}

@Test
func automaticSelectionRestoreDeduplicatesOnlyMatchingBindingAndTicket(): Unit {
    let owner = FakeTextOwner("text")
    let source = FocusIntentTestSource(owner)
    let session = CjguiTextSession(CjguiRangeTextWindow(9711, "automatic-restore", source, owner))
    session.bind()
    let state = CjguiWindowSelectionRestoreState()
    let ticket = session.freezeSelectionTicket()
    state.rememberAutomaticRequest(ticket, 8u64)
    @Assert(state.matchesAutomaticRequest(session, 8u64), true)

    // A different binding must reject before asking the session to refresh or
    // compare its semantic ticket.
    let readsBeforeBindingMismatch = source.versionReads
    @Assert(state.matchesAutomaticRequest(session, 9u64), false)
    @Assert(source.versionReads, readsBeforeBindingMismatch)

    session.setSelection16(1, 1)
    @Assert(state.matchesAutomaticRequest(session, 8u64), false)
}


@Test
func initialTextFocusReservesBeforeSourceCallbackAndPublishesOnlyOnReturn(): Unit {
    let owner = FakeTextOwner("text")
    let source = FocusIntentTestSource(owner)
    let session = CjguiTextSession(CjguiRangeTextWindow(9712, "initial-focus", source, owner))
    session.bind()
    let intent = CjguiWindowInitialTextFocus()
    source.observeIntentAndFail = Some(intent)
    var refused = false
    try {
        let _ = intent.retain(session)
    } catch (error: Exception) {
        refused = error.message == "test_focus_intent_source_unavailable"
    }
    @Assert(refused, true)
    @Assert(source.observedReservation, true)
    @Assert(intent.hasIssued(), true)
    @Assert(intent.hasIntent(), false)
    @Assert(intent.canQueue(), false)
}
