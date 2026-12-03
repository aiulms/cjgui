package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private class TextPositionTestSource <: CjguiRangeTextSource {
    private let body: FakeTextOwner
    var versionReads: Int64 = 0
    var inspectDuringFreeze: ?(CjguiWindowTextPositions, CjguiTextSession, CjguiAcceptedSelectionTicket) = None
    var stopDuringFreeze: UInt64 = 0u64

    init(body: FakeTextOwner) { this.body = body }

    public func rangeTextVersion(): Int64 {
        versionReads += 1
        if (let Some((positions, session, ticket)) <- inspectDuringFreeze) {
            inspectDuringFreeze = None
            if (let Some(candidate) <- positions.candidateForSelection(Some(session), ticket, 3)) {
                stopDuringFreeze = candidate.stopId
            }
            throw Exception("test_position_source_version_unavailable")
        }
        return body.rangeTextVersion()
    }

    public func confirmRangeTextVersion(version: Int64, action: () -> Bool): Bool {
        return body.confirmRangeTextVersion(version, action)
    }

    public func rebaseRangeTextSelection(version: Int64, start: Int64, end: Int64): ?(Int64, Int64, Int64) {
        return body.rebaseRangeTextSelection(version, start, end)
    }

    public func rangeTextByteLength(): Int64 { return body.rangeTextByteLength() }

    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        return body.readRangeText(startByte, maxBytes)
    }
}

private func textPositionTestPosition(stop: UInt64, byte: UInt64,
    affinity!: UInt32 = CJGUI_TEXT_AFFINITY_UPSTREAM): CjguiAcceptedTextPosition {
    return CjguiAcceptedTextPosition(CJGUI_INTERNAL_RENDERER_OK, 191, 8u64,
        [97u64, stop, byte, UInt64(affinity), 0u64, 1u64, 0u64, 0u64], Array<Float64>(4, repeat: 0.0))
}

private func textPositionTestTicket(binding: UInt64, session: CjguiTextSession, text: String):
    CjguiAcceptedSelectionTicket {
    return CjguiAcceptedSelectionTicket(binding, session.freezeSelectionTicket(), 8, 191, 192,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT, text)
}

@Test
func windowTextPositionsCandidateRequiresMatchingBindingChoiceAndUtf16Focus(): Unit {
    let text = "é😀x"
    let body = FakeTextOwner(text)
    let source = TextPositionTestSource(body)
    let session = CjguiTextSession(CjguiRangeTextWindow(191, "text-position", source, body))
    session.bind()
    let positions = CjguiWindowTextPositions()
    let ticket = textPositionTestTicket(7u64, session, text)
    let otherBinding = textPositionTestTicket(8u64, session, text)
    positions.beginCandidate(textPositionTestPosition(16u64, 6u64), 7u64)
    positions.finishCandidate(Some(session))

    let before = source.versionReads
    @Assert(positions.candidateForSelection(Some(session), otherBinding, 3).isNone(), true)
    @Assert(source.versionReads, before)
    @Assert(positions.candidateForSelection(Some(session), ticket, 3).getOrThrow().stopId, 16u64)
    @Assert(source.versionReads > before, true)
    @Assert(positions.candidateForSelection(Some(session), ticket, 6).isNone(), true)

    // The same offsets selected again constitute a new choice.
    session.setSelection16(0, 0)
    @Assert(positions.candidateForSelection(Some(session), ticket, 3).isNone(), true)
}

@Test
func windowTextPositionsFailedFreezePreservesPriorSemanticAndNewQuery(): Unit {
    let text = "é😀x"
    let body = FakeTextOwner(text)
    let source = TextPositionTestSource(body)
    let session = CjguiTextSession(CjguiRangeTextWindow(191, "text-position", source, body))
    session.bind()
    let positions = CjguiWindowTextPositions()
    let ticket = textPositionTestTicket(8u64, session, text)
    positions.beginCandidate(textPositionTestPosition(17u64, 0u64), 7u64)
    positions.finishCandidate(Some(session))

    positions.beginCandidate(textPositionTestPosition(18u64, 6u64), 8u64)
    source.inspectDuringFreeze = Some((positions, session, ticket))
    var failedDuringFreeze = false
    try {
        positions.finishCandidate(Some(session))
    } catch (error: Exception) {
        failedDuringFreeze = error.message == "test_position_source_version_unavailable"
    }
    @Assert(failedDuringFreeze, true)
    @Assert(source.stopDuringFreeze, 18u64)
    @Assert(positions.candidateForSelection(Some(session), ticket, 3).getOrThrow().stopId, 18u64)
}

@Test
func windowTextPositionsCommittedStopsAndPlainBranchRetireTogether(): Unit {
    let text = "é😀x"
    let owner = FakeTextOwner(text)
    let session = CjguiTextSession(CjguiRangeTextWindow(191, "text-position", owner, owner))
    session.bind()
    let positions = CjguiWindowTextPositions()
    let ticket = textPositionTestTicket(7u64, session, text)
    let candidate = textPositionTestPosition(19u64, 6u64)
    positions.beginCandidate(candidate, 7u64)
    positions.finishCandidate(Some(session))
    positions.commit(191, Some(candidate))
    @Assert(positions.candidateForSelection(Some(session), ticket, 3).isNone(), true)
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_UPSTREAM)[1], 19u64)
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_UPSTREAM)[0], 97u64)
    @Assert(positions.stopFor(192, 6, CJGUI_TEXT_AFFINITY_UPSTREAM)[1], 0u64)
    @Assert(positions.stopFor(191, 2, CJGUI_TEXT_AFFINITY_UPSTREAM)[1], 0u64)
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_DOWNSTREAM)[1], 0u64)
    positions.commit(191, Some(textPositionTestPosition(20u64, 6u64, affinity: CJGUI_TEXT_AFFINITY_AUTO)))
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_AUTO)[1], 0u64)
    positions.commit(191, Some(candidate))

    positions.adoptPlainNavigation(session, 28.0, CJGUI_TEXT_AFFINITY_UPSTREAM)
    positions.stampPlainBinding(7u64)
    positions.retirePlainBranchIfChanged(ticket.semantic, 7u64, 191)
    @Assert(positions.plainNavigationInputs()[0], CJGUI_TEXT_AFFINITY_UPSTREAM)
    @Assert(positions.plainNavigationInputs()[1], 28.0)
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_UPSTREAM)[1], 19u64)
    positions.retirePlainBranchIfChanged(ticket.semantic, 8u64, 191)
    @Assert(positions.plainNavigationInputs()[0], CJGUI_TEXT_AFFINITY_AUTO)
    @Assert(positions.plainNavigationInputs()[1], -1.0)
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_UPSTREAM)[1], 0u64)

    positions.commit(191, Some(candidate))
    positions.commit(191, None)
    @Assert(positions.stopFor(191, 6, CJGUI_TEXT_AFFINITY_UPSTREAM)[1], 0u64)
}
