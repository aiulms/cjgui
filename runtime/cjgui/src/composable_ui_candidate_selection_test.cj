package cjgui

import std.unittest.*
import std.unittest.testmacro.*

private func candidateSelectionFixture(mapping: String, focus!: Int64 = 8,
    target!: Int64 = 107): ?CjguiCandidateSelectionDeclaration {
    let source = CjguiSourceSelectionSnapshot(1, 9, 4, focus,
        documentId: "candidate-owner", sessionEpoch: 2, viewGeneration: 3)
    let semantic = CjguiTextSelectionTicket(2, 3, 1, 1, 9)
    return Some(CjguiCandidateSelectionDeclaration(Some(CjguiComposableUiCandidateSelectionProjection(
        None, source, semantic, mapping, target, 1, CJGUI_COMPOSABLE_UI_TEXT, "abcdefghijkl",
        4, 8, 8))))
}

@Test
func candidateSelectionRequiresNativePublicationForSamePixelsAtNewSourceOrigin(): Unit {
    let accepted = candidateSelectionFixture("owner:1:source=0")
    @Assert(cjguiSameCandidateSelection(accepted, candidateSelectionFixture("owner:1:source=0")), true)
    @Assert(cjguiSameCandidateSelection(accepted, candidateSelectionFixture("owner:1:source=64")), false)
    @Assert(cjguiSameCandidateSelection(accepted, candidateSelectionFixture("owner:1:source=0", focus: 7)), false)
    @Assert(cjguiSameCandidateSelection(accepted, candidateSelectionFixture("owner:1:source=0", target: 1013)), false)
}

@Test
func candidateSelectionExplicitAbsenceIsDifferentFromLegacyAndPreviouslyVisibleCaret(): Unit {
    let absent: ?CjguiCandidateSelectionDeclaration = Some(CjguiCandidateSelectionDeclaration(None))
    @Assert(cjguiSameCandidateSelection(None, absent), false)
    @Assert(cjguiSameCandidateSelection(absent, absent), true)
    @Assert(cjguiSameCandidateSelection(candidateSelectionFixture("owner:1:source=0"), absent), false)
}

private func candidateSelectionStateReceipt(): CjguiInstalledSelectionCompletion {
    let selected = CjguiSourceSelectionSnapshot(1, 9, 4, 8,
        documentId: "candidate-owner", sessionEpoch: 2, viewGeneration: 3)
    let semantic = CjguiTextSelectionTicket(2, 3, 1, 1, 9)
    var candidate = CjguiInternalSelectionTransferCandidate()
    candidate.transferId = 11u64
    candidate.sourceRendererSessionGeneration = 12u64
    candidate.sourceWindowInstanceToken = 13u64
    candidate.sourceContextEpoch = 2u64
    candidate.sourceMirrorRevision = 3u64
    candidate.sourceOwnerVersion = 1
    candidate.sourceNodeId = 107u64
    candidate.targetNodeId = 107u64
    candidate.targetResourceId = 1
    candidate.targetNodeKind = UInt32(CJGUI_COMPOSABLE_UI_TEXT)
    candidate.targetSceneVersion = 6u64
    candidate.targetProjectionVersion = 6u64
    candidate.targetAnchor16 = 4u32
    candidate.targetFocus16 = 8u32
    var receipt = CjguiInternalSelectionTransferReceipt()
    receipt.transferId = 11u64
    receipt.nodeId = 107u64
    receipt.resourceId = 1
    receipt.nodeKind = UInt32(CJGUI_COMPOSABLE_UI_TEXT)
    receipt.sceneVersion = 6u64
    receipt.projectionVersion = 6u64
    receipt.bindingEpoch = 7u64
    receipt.proxyGeneration = 21u64
    receipt.selectionRevision = 9u64
    receipt.selectionStart16 = 4u32
    receipt.selectionEnd16 = 8u32
    receipt.firstResponder = 1u8
    return CjguiInstalledSelectionCompletion(1, 20u64, selected, semantic, candidate, receipt,
        "abcdefghijkl", "abcdefghijkl", sourceSemantic: Some(semantic))
}

private func candidateSelectionStateProjection(mapping: String,
    receipt: CjguiInstalledSelectionCompletion): CjguiComposableUiCandidateSelectionProjection {
    return CjguiComposableUiCandidateSelectionProjection(Some(receipt), receipt.sourceSelection,
        receipt.semantic, mapping, 107, 1, CJGUI_COMPOSABLE_UI_TEXT, "abcdefghijkl", 4, 8, 8)
}

@Test
func candidateSelectionStateDistinguishesAbsenceAndSupersededFocus(): Unit {
    let state = CjguiWindowCandidateSelectionState()
    let absent: ?CjguiCandidateSelectionDeclaration = Some(CjguiCandidateSelectionDeclaration(None))
    @Assert(state.matchesAccepted(None), true)
    @Assert(state.matchesAccepted(absent), false)
    state.publish(absent)
    @Assert(state.current().isSome(), true)
    @Assert(state.matchesAccepted(absent), true)
    @Assert(state.matchesAccepted(None), false)
    let present = candidateSelectionFixture("owner:1:source=0")
    state.publish(present, focusSuperseded: true)
    @Assert(state.current().isNone(), true)
    @Assert(state.matchesAccepted(None), true)
    @Assert(state.matchesAccepted(absent), false)
}

@Test
func candidateSelectionStateReusesReceiptOnlyForSameMapping(): Unit {
    let state = CjguiWindowCandidateSelectionState()
    let receipt = candidateSelectionStateReceipt()
    let original = candidateSelectionStateProjection("owner:1:source=0", receipt)
    state.publish(Some(CjguiCandidateSelectionDeclaration(Some(original))))
    @Assert(state.needsInstall(original, false, 20u64), false)
    let remapped = candidateSelectionStateProjection("owner:1:source=64", receipt)
    @Assert(state.needsInstall(remapped, false, 20u64), true)
    @Assert(state.needsInstall(original, true, 20u64), true)
}
