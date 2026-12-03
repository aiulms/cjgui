package cjgui

import std.env.*

/// Range-edit, captured selection-transfer and captured installed-range
/// routing extracted from `CjguiComposableUiWindow`.
///
/// The window stays the single owner of every mutable scalar it declares. Each
/// helper either decides one contiguous, host-write-free leaf, or performs the
/// exact capture/ack/settlement sequence at the point the host performed it in
/// the original method and returns only the values the host still has to
/// publish (accepted counters, last-decision shadow, held settlement, refused
/// proxy recovery, debug traces). Nothing here registers a callback or
/// allocates a closure.

// -------------------------------------------------------------------------
// Owned range edits (eventKind 51): presentation surface decision.
// -------------------------------------------------------------------------

/// Decide one range edit against the presentation TEXT surface of the existing
/// source session. The host reaches this only after the owned-kind, binding,
/// ownership and continuation guards, so no provider cast or composition probe
/// happens for an unrelated wheel/node event. Mapped edits go through the owner
/// provider; a missing mapper is named instead of borrowing the mirror.
func cjguiPresentationRangeEditDecision(session: CjguiTextSession,
    continuation: CjguiComposableUiLayoutNode, nativeEvent: InternalRendererPumpResult,
    eventText: String, presentationCompositionActive: Bool,
    provider: ?CjguiComposableUiCompositionRangeProvider): CjguiTextSessionEdit {
    if (presentationCompositionActive) {
        let snapshot = session.mirrorSnapshot()
        return CjguiTextSessionEdit(-1, -1, false, snapshot.contentVersion,
            snapshot.mirrorRevision, snapshot.contextEpoch, "composition_busy")
    }
    let mapped = match (provider) {
        case Some(mapper) => mapper.prepareCompositionSourceRange(continuation,
            Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd),
            Int64(nativeEvent.projectionVersion))
        case None => CjguiMappedCompositionRange(None, reason: "visual_mapper_missing")
    }
    return match (mapped.prepared) {
        case Some(prepared) => prepared.replace(eventText, sourceProxyChanged: false)
        case None =>
            let snapshot = session.mirrorSnapshot()
            CjguiTextSessionEdit(-1, -1, false, snapshot.contentVersion,
                snapshot.mirrorRevision, snapshot.contextEpoch,
                if (mapped.reason == "") { "visual_range_refused" } else { mapped.reason })
    }
}

// -------------------------------------------------------------------------
// Captured selection-transfer input (one authorized A-to-B install).
// -------------------------------------------------------------------------

/// Outcome of authorizing one captured selection-transfer input. `Refused`
/// carries the session's own refusal decision and the identity the host must
/// publish with it; `Authorized` carries the exact frozen choice the owner
/// accepted, so the host can submit it against the same live snapshot.
enum CjguiSelectionTransferInputPlan {
    | TransferRefused(CjguiTextSessionEdit, UInt64, UInt64)
    | TransferAuthorized(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionInputProof,
        CjguiOwnerSelectionChoice, ?CjguiComposableUiInstalledSelectionInputProvider)
}

/// Freeze the owner choice for one captured transfer input. Every refusal is
/// the session's own named refusal; nothing here writes text or borrows
/// coordinates from the current mirror. The caller still owns the ACK/counters
/// through `holdCapturedSelectionDecision` at its original point.
func cjguiAuthorizeCapturedSelectionTransferInput(claim: InternalRendererInstalledRangeClaim,
    context: CjguiSelectionTransferProofContext, session: CjguiTextSession, inputId: UInt64,
    provider: ?CjguiComposableUiInstalledSelectionInputProvider): CjguiSelectionTransferInputPlan {
    let proof = context.proof(claim, inputId)
    if (proof.isNone()) {
        let rejected = session.refuseCapturedInstalledRange()
        return CjguiSelectionTransferInputPlan.TransferRefused(rejected, context.candidate.transferId, inputId)
    }
    let captured = proof.getOrThrow()
    let snapshot = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None =>
            let rejected = session.refuseCapturedInstalledRange()
            return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId,
                captured.inputId)
    }
    if (snapshot.documentId.size == 0 || snapshot.sessionEpoch <= 0 || snapshot.version < 0 ||
        snapshot.revision < 0 || snapshot.anchorByte < 0 || snapshot.focusByte < 0) {
        let rejected = session.refuseCapturedInstalledRange()
        return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId, captured.inputId)
    }
    let ownerChoice = match (provider) {
        case Some(owner) =>
            match (owner.authorizeInstalledSelectionInput(captured)) {
                case Some(value) => value
                case None =>
                    getStdOut().writeln("CJGUI_SELECTION_INPUT_REFUSED stage=owner_authorization " +
                        "transfer=${captured.transferId} source_version=${captured.sourceOwnerVersion} " +
                        "owner_version=${snapshot.version} node=${captured.targetNodeId}")
                    let rejected = session.refuseCapturedInstalledRange()
                    return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId,
                        captured.inputId)
        }
        case None => CjguiOwnerSelectionChoice(snapshot.documentId, snapshot.sessionEpoch,
            snapshot.version, captured.targetProjectionVersion, session.contextEpochValue(), snapshot.revision,
            Int64(captured.inputId), snapshot.anchorByte, snapshot.focusByte)
    }
    let liveTicket = session.freezeSelectionTicket()
    if (ownerChoice.documentId != snapshot.documentId || ownerChoice.sessionEpoch != snapshot.sessionEpoch ||
        ownerChoice.contentVersion != snapshot.version ||
        ownerChoice.choiceId == 0 || ownerChoice.contextEpoch != session.contextEpochValue() ||
        ownerChoice.selectionRevision != snapshot.revision || ownerChoice.anchorByte != snapshot.anchorByte ||
        ownerChoice.focusByte != snapshot.focusByte || ownerChoice.contentVersion != liveTicket.sourceVersion ||
        ownerChoice.contextEpoch != session.contextEpochValue() ||
        ownerChoice.selectionRevision != liveTicket.selectionRevision ||
        ownerChoice.anchorByte < 0 || ownerChoice.focusByte < 0) {
        let rejected = session.refuseCapturedInstalledRange()
        return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId, captured.inputId)
    }
    return CjguiSelectionTransferInputPlan.TransferAuthorized(snapshot, captured, ownerChoice, provider)
}

// -------------------------------------------------------------------------
// Captured installed ranges (claimed source delivery).
// -------------------------------------------------------------------------

/// The decision a claimed installed range produced, plus the owner version the
/// claim was read against so the host can emit the same trace line.
struct CjguiCapturedInstalledRangePlan {
    let decision: ?CjguiTextSessionEdit
    let expectedOwnerVersion: Int64

    init(decision: ?CjguiTextSessionEdit, expectedOwnerVersion!: Int64 = -1) {
        this.decision = decision
        this.expectedOwnerVersion = expectedOwnerVersion
    }
}

/// An owned event whose sideband is invalid or already released is still an
/// owned event: the session refuses it by name, and no coordinates from the
/// current mirror are interpreted or replayed.
func cjguiRefuseSidebandOnlyCapturedRange(nativeEvent: InternalRendererPumpResult, session: CjguiTextSession,
    bindingEpoch: UInt64, surface: CjguiOwnedTextSurface): ?CjguiTextSessionEdit {
    if (nativeEvent.bindingEpoch != bindingEpoch || Int64(nativeEvent.nodeId) != surface.nodeId ||
        nativeEvent.resourceId != surface.resourceId) {
        return None
    }
    let decision = session.refuseCapturedInstalledRange()
    let _ = session.acknowledge(decision.ticket, decision.contextEpoch)
    return Some(decision)
}

/// Settle one claim that still has to prove it names this exact window, binding
/// and accepted source node. A claim from another identity is acknowledged
/// false without touching the mirror; a matching one submits exactly once and
/// keeps its exact accepted/rejected decision until native ACK succeeds.
func cjguiSettleCapturedInstalledRange(claim: InternalRendererInstalledRangeClaim, session: CjguiTextSession,
    scene: CjguiComposableUiScene, sessionToken: UInt64, bindingEpoch: UInt64,
    surface: CjguiOwnedTextSurface, installedGeneration: UInt64,
    windowInstance: UInt64): CjguiCapturedInstalledRangePlan {
    let current = scene.nodeForId(surface.nodeId)
    let sameBinding = claim.raw.rendererSessionGeneration == installedGeneration &&
        claim.raw.windowInstanceToken == windowInstance &&
        claim.raw.bindingEpoch == bindingEpoch &&
        claim.raw.nodeId == UInt64(surface.nodeId) &&
        claim.raw.resourceId == surface.resourceId &&
        current.nodeId == surface.nodeId && current.resourceId == surface.resourceId &&
        current.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && current.isEnabled
    if (!sameBinding) {
        let _ = internalRendererAckInstalledRange(sessionToken, claim, false, session.contentVersion())
        return CjguiCapturedInstalledRangePlan(None)
    }
    let expectedOwnerVersion = session.installedRangeExpectedVersion()
    let decision = if (claim.raw.flags != 0u32) { session.refuseCapturedInstalledRange() } else {
        session.submitInstalledRange16(claim.input, claim.replacement, actualPostBody: Some(claim.postBody))
    }
    if (decision.ticket >= 0) { let _ = session.acknowledge(decision.ticket, decision.contextEpoch) }
    return CjguiCapturedInstalledRangePlan(Some(decision), expectedOwnerVersion: expectedOwnerVersion)
}

/// The owner-side trace line for one settled claim. The host still owns the
/// trace phase bracket and the ACK flag, which only its held settlement knows.
func cjguiInstalledRangeTraceLine(claim: InternalRendererInstalledRangeClaim, decision: CjguiTextSessionEdit,
    expectedOwnerVersion: Int64, ack: Int32): String {
    let localStart = cjguiUtf16OffsetToUtf8(claim.input.preBody, claim.input.start16)
    let localEnd = cjguiUtf16OffsetToUtf8(claim.input.preBody, claim.input.end16)
    let start = if (let Some(b) <- localStart) { claim.input.basis.sourceStart + b } else { -1 }
    let end = if (let Some(b) <- localEnd) { claim.input.basis.sourceStart + b } else { -1 }
    return "CJGUI_INSTALLED_RANGE seq=${claim.raw.seq} previous=${claim.raw.previousSeq} nonce=${claim.raw.nonce} binding=${claim.raw.bindingEpoch} proxy=${claim.raw.proxyGeneration} base=${claim.raw.ownerVersion} owner_before=${expectedOwnerVersion} source=[${start},${end}) insert_bytes=${cjguiUtf8Length(claim.replacement)} accepted=${decision.accepted} version=${decision.versionAfter} ticket=${decision.ticket} ack=${ack} reason=${decision.reason}"
}
