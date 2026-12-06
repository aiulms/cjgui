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

func cjguiLiveCandidateModalTraceBasis(modalReturns: CjguiWindowModalReturn, layerFocus: CjguiWindowLayerFocus,
    textBinding: CjguiWindowTextBinding, lifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
    projectedFocus: CjguiWindowFocusState): CjguiCandidateModalTraceBasis {
    return CjguiCandidateModalTraceBasis(modalReturns, layerFocus, textBinding.session, lifetime.sessionToken,
        scenes.input.version, (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind),
        textBinding.nativeEpoch, textBinding.surface.nodeId, textBinding.surface.resourceId, textBinding.surface.nodeKind)
}

/// Routes and settles the exact range claimed by the native renderer. Its
/// managed owner choice is final before an ACK can be held for the next pump.
class CjguiWindowCapturedRangeInput {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let instanceToken: Int64
    private let textBinding: CjguiWindowTextBinding
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let textOwnerOperations: CjguiWindowTextOwnerOperations
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let controller: CjguiComposableUiController
    private let scenes: CjguiWindowScenePublication
    private let installedSource: CjguiWindowInstalledSource
    private let localText: CjguiWindowLocalTextState
    private let proxyRecovery: CjguiWindowProxyRecovery
    private let ownerTurns: CjguiWindowOwnerTurns

    init(nativeLifetime: CjguiWindowNativeLifetime, instanceToken: Int64, textBinding: CjguiWindowTextBinding,
        textSelectionTransfer: CjguiWindowSelectionTransfer, ownerHandoff: CjguiWindowOwnerHandoff,
        textOwnerOperations: CjguiWindowTextOwnerOperations, textSessionCounters: CjguiWindowTextSessionCounters,
        controller: CjguiComposableUiController, scenes: CjguiWindowScenePublication,
        installedSource: CjguiWindowInstalledSource, localText: CjguiWindowLocalTextState,
        proxyRecovery: CjguiWindowProxyRecovery, ownerTurns: CjguiWindowOwnerTurns) {
        this.nativeLifetime = nativeLifetime
        this.instanceToken = instanceToken
        this.textBinding = textBinding
        this.textSelectionTransfer = textSelectionTransfer
        this.ownerHandoff = ownerHandoff
        this.textOwnerOperations = textOwnerOperations
        this.textSessionCounters = textSessionCounters
        this.controller = controller
        this.scenes = scenes
        this.installedSource = installedSource
        this.localText = localText
        this.proxyRecovery = proxyRecovery
        this.ownerTurns = ownerTurns
    }

    func traceConsumedRange(nativeEvent: InternalRendererPumpResult): Unit {
        println("CJGUI_EVENT51_PUMPED epoch=${nativeEvent.bindingEpoch} " +
            "node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
            "scene=${nativeEvent.projectionVersion} installedOwned=${nativeEvent.installedRangeOwned}")
    }

    func routeCapturedInstalledRange(nativeEvent: InternalRendererPumpResult): Bool {
        let session = match (textBinding.session) { case Some(s) => s; case None => return false }
        let claim = match (nativeEvent.installedRangeClaim) {
            case Some(c) => c
            case None =>
                // Invalid/released sidebands remain owned events and are
                // consumed here. No coordinates are interpreted or replayed.
                if (let Some(decision) <- cjguiRefuseSidebandOnlyCapturedRange(nativeEvent, session,
                    textBinding.nativeEpoch, textBinding.surface)) {
                    textSessionCounters.recordRefusedDecision(decision)
                    this.scheduleRefusedRangeTextRecovery(textBinding.surface.nodeId, textBinding.surface.resourceId,
                        textBinding.surface.nodeKind)
                }
                return false
        }
        if (let Some(context) <- textSelectionTransfer.active()) {
            if (claim.raw.nodeId == context.candidate.targetNodeId) {
                return this.routeCapturedSelectionTransferInput(claim, context)
            }
        }
        if (claim.raw.flags == cjguiInstalledRangeOwnerFirstPasteWithChoice) {
            let _ = internalRendererAckInstalledRange(nativeLifetime.sessionToken, claim, false, session.contentVersion())
            return false
        }
        let plan = cjguiSettleCapturedInstalledRange(claim, session, scenes.input, nativeLifetime.sessionToken,
            textBinding.nativeEpoch,
            textBinding.surface,
            installedSource.generation(), UInt64(instanceToken))
        let decision = match (plan.decision) { case Some(value) => value; case None => return false }
        textSessionCounters.recordDecision(decision)
        let ack = this.beginHeldInstalledRangeSettlement(claim, decision, session,
            0u64, 0u64, false, None)
        if (!decision.accepted && decision.proxyRecoveryRequired) {
            localText.clearPending()
            this.scheduleRefusedRangeTextRecovery(textBinding.surface.nodeId, textBinding.surface.resourceId,
                textBinding.surface.nodeKind)
        }
        let ownerTrace = match (getVariable("CJGUI_TRACE_IME_PUMP")) {
            case Some(v) => v == "1"
            case None => false
        }
        if (ownerTrace) {
            let writeSpan = ownerTurns.beginOwnerTracePhase(7u32, request: claim.raw.seq)
            getStdOut().writeln(cjguiInstalledRangeTraceLine(claim, decision, plan.expectedOwnerVersion, ack))
            ownerTurns.endOwnerTracePhase(7u32, writeSpan, request: claim.raw.seq)
        }
        return decision.accepted
    }

    private func routeCapturedSelectionTransferInput(claim: InternalRendererInstalledRangeClaim,
        context: CjguiSelectionTransferProofContext): Bool {
        let session = match (textBinding.session) { case Some(s) => s; case None => return false }
        let plan = textSelectionTransfer.authorizeCapturedInput(claim, context, session, controller)
        match (plan) {
            case TransferRefused(decision, transferId, refusedInputId) =>
                return this.holdCapturedSelectionDecision(claim, decision, session, context,
                    transferId, refusedInputId, false)
            case TransferAuthorized(snapshot, captured, choice, provider) =>
                // Presentation SourceMap publication is a separate input boundary from
                // the actual native range ACK. Close it before the genuine Sink call.
                if (internalRendererOwnerHandoffSupported() &&
                    (context.candidate.targetNodeKind == UInt32(CJGUI_COMPOSABLE_UI_TEXT) ||
                     context.candidate.targetNodeKind == UInt32(CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)) &&
                    !ownerHandoff.begin(snapshot, claim.raw.nonce, claim.raw.seq, CjguiOwnerHandoffPurpose.BodyMutation)) {
                    let rejected = session.refuseCapturedInstalledRange()
                    return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                        captured.transferId, captured.inputId, false)
                }
                let (decision, retireMemo) = textSelectionTransfer.submitCapturedInput(session, snapshot, captured, choice, provider)
                return this.holdCapturedSelectionDecision(claim, decision, session, context,
                    captured.transferId, captured.inputId, retireMemo)
        }
    }

    private func holdCapturedSelectionDecision(claim: InternalRendererInstalledRangeClaim,
        decision: CjguiTextSessionEdit, session: CjguiTextSession,
        context: CjguiSelectionTransferProofContext, transferId: UInt64, inputId: UInt64,
        needsMemoRetirement: Bool): Bool {
        if (decision.ticket >= 0) { let _ = session.acknowledge(decision.ticket, decision.contextEpoch) }
        textSessionCounters.recordDecision(decision)
        let _ = this.beginHeldInstalledRangeSettlement(claim, decision, session,
            transferId, inputId, needsMemoRetirement, Some(context))
        // Owner acceptance is final even when native ACK remains held. The
        // next pump is gated and retries only this claim's ACK.
        return decision.accepted
    }

    /// Retain an exact claim before attempting its first ACK so failure cannot
    /// permit another pump to overwrite the native sideband.
    private func beginHeldInstalledRangeSettlement(claim: InternalRendererInstalledRangeClaim,
        decision: CjguiTextSessionEdit, session: CjguiTextSession,
        transferId: UInt64, inputId: UInt64, needsMemoRetirement: Bool,
        proofContext: ?CjguiSelectionTransferProofContext): Int32 {
        return textSelectionTransfer.holdInstalledRangeSettlement(claim, decision, session, transferId, inputId,
            needsMemoRetirement, proofContext, nativeLifetime, ownerHandoff, textOwnerOperations)
    }

    func retryPendingInputSettlement(): Bool {
        return textSelectionTransfer.installedRangeSettlement().isNone() || this.retryHeldInstalledRangeSettlement()
    }

    /// Retry only the captured native ACK and its ledger retirement; the owner decision is immutable here.
    func retryHeldInstalledRangeSettlement(): Bool {
        return textSelectionTransfer.retryInstalledRangeSettlement(nativeLifetime, ownerHandoff, textOwnerOperations)
    }

    private func scheduleRefusedRangeTextRecovery(nodeId: Int64, resourceId: Int64, nodeKind: Int64): Unit {
        proxyRecovery.schedule(nodeId, resourceId, nodeKind, textBinding.nativeEpoch)
    }
}
