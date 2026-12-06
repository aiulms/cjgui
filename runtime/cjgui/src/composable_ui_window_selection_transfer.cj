package cjgui

import cjgui_shared_operation_core.*
import std.env.*

/// Owns capture of the real installed source, staged target transfer, native
/// cleanup and exactly-once acknowledgement of a captured source input.
/// Final publication of an accepted installation remains an owner-turn action.
class CjguiWindowSelectionTransfer {
    private var selectionInputIdSequence: UInt64 = 0u64
    private var pendingSelectionTransferProof: ?CjguiSelectionTransferProofContext = None
    private var activeSelectionTransferProof: ?CjguiSelectionTransferProofContext = None
    private var selectionTransferRetirement: UInt64 = 0u64
    private var selectionTransferOwnerRevision: Int64 = -1
    private var selectionCommitActive: Bool = false
    private var selectionAbortRefusalRecorded: Bool = false
    private var selectionPreparationRefusalRecorded: Bool = false
    private var selectionCandidateCaptureFailureRecorded: Bool = false
    private var selectionAssociationTraceSignature = ""
    private var selectionAssociationTraceCount: Int64 = 0
    private var heldInstalledRangeSettlement: ?CjguiHeldInstalledRangeSettlement = None

    private var selectionCommitFailureStage: String = ""

    func authorizeCapturedInput(claim: InternalRendererInstalledRangeClaim,
        context: CjguiSelectionTransferProofContext, session: CjguiTextSession, controller: CjguiComposableUiController):
        CjguiSelectionTransferInputPlan {
        if (selectionInputIdSequence == UInt64.Max) {
            let reject = session.refuseCapturedInstalledRange()
            return CjguiSelectionTransferInputPlan.TransferRefused(reject, context.candidate.transferId, 0u64)
        }
        selectionInputIdSequence += 1u64
        let inputId = selectionInputIdSequence
        return this.authorizeCapturedChoice(claim, context, session, inputId,
            (controller as CjguiComposableUiInstalledSelectionInputProvider))
    }

    /// Freeze the owner choice for one captured transfer input. Every refusal is
    /// the session's own named refusal; nothing here writes text or borrows
    /// coordinates from the current mirror. The caller still owns the ACK/counters
    /// through `holdCapturedSelectionDecision` at its original point.
    private func authorizeCapturedChoice(claim: InternalRendererInstalledRangeClaim,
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

    func submitCapturedInput(session: CjguiTextSession, snapshot: CjguiSourceSelectionSnapshot,
        captured: CjguiInstalledSelectionInputProof, choice: CjguiOwnerSelectionChoice,
        provider: ?CjguiComposableUiInstalledSelectionInputProvider): (CjguiTextSessionEdit, Bool) {
        let isCurrent = { =>
            let now = session.sourceSelectionSnapshot()
            let snapshotMatches = match (now) {
                case Some(value) => value.documentId == choice.documentId &&
                    value.sessionEpoch == choice.sessionEpoch && value.version == choice.contentVersion &&
                    value.revision == choice.selectionRevision && value.anchorByte == choice.anchorByte &&
                    value.focusByte == choice.focusByte && session.contextEpochValue() == choice.contextEpoch
                case None => false
            }
            let providerMatches = match (provider) {
                case Some(owner) => owner.installedSelectionChoiceIsCurrent(choice)
                case None => true
            }
            return snapshotMatches && providerMatches
        }
        let decision = session.submitAuthorizedSelectionRange(
            captured.transferId, captured.inputId, captured.inputSequence, captured.previousInputSequence,
            choice.contentVersion, choice.selectionRevision,
            choice.anchorByte, choice.focusByte, captured.replacement, isCurrent,
            frozenSourceChoice: Some(snapshot))
        let hasMemo = session.hasAuthorizedSelectionInputMemo(captured.transferId, captured.inputId)
        return (decision, decision.accepted || hasMemo)
    }

    func lastCommitFailure(): String { return selectionCommitFailureStage }
    func prepared(): ?CjguiSelectionTransferProofContext { return pendingSelectionTransferProof }
    func active(): ?CjguiSelectionTransferProofContext { return activeSelectionTransferProof }
    func installedRangeSettlement(): ?CjguiHeldInstalledRangeSettlement { return heldInstalledRangeSettlement }
    func retirementId(): UInt64 { return selectionTransferRetirement }
    func deferRetirement(id: UInt64): Unit { selectionTransferRetirement = id }
    func invalidateActive(): Unit { activeSelectionTransferProof = None }
    func adoptActivated(proof: CjguiSelectionTransferProofContext): Unit { activeSelectionTransferProof = Some(proof) }
    func clearPrepared(): Unit { pendingSelectionTransferProof = None }
    func installInProgress(): Bool { return selectionCommitActive }
    func beginInstall(): Unit { selectionCommitActive = true }
    func endInstall(): Unit { selectionCommitActive = false }
    func reservationRevision(): Int64 { return selectionTransferOwnerRevision }
    func clearReservationRevision(): Unit { selectionTransferOwnerRevision = -1 }
    func recordReservationRevision(revision: Int64): Unit { selectionTransferOwnerRevision = revision }

    func refusePreparation(stage: String, status: Int32, textSessionBindingEpoch: UInt64,
        caretInput: CjguiWindowCaretInput): ?UInt64 {
        if (!selectionPreparationRefusalRecorded && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
            selectionPreparationRefusalRecorded = true
            let sequence = match (caretInput.prefix()) {
                case Some(input) => input.sequence;
                case None => 0u64
            }
            getStdOut().writeln(
                "CJGUI_SELECTION_PREPARATION_FIRST_REFUSAL stage=${stage} status=${status} " +
                    "caret_sequence=${sequence} binding=${textSessionBindingEpoch} retirement=${selectionTransferRetirement}")
        }
        return None
    }

    private func traceAssociation(capture: Int32, ownerBind: Int32, caretBind: Int32,
        publish: Int32, pointerMatches: Bool, caretInput: CjguiWindowCaretInput): Unit {
        if (getVariable("CJGUI_TRACE_IME_PUMP") != Some("1")) { return }
        let seq = match (caretInput.prefix()) { case Some(v) => v.sequence; case None => 0u64 }
        let prev = match (caretInput.prefix()) { case Some(v) => v.previousSequence; case None => 0u64 }
        let gen = match (caretInput.prefix()) { case Some(v) => v.sessionGeneration; case None => 0u64 }
        let signature = "${gen}:${seq}:${prev}:${capture}:${ownerBind}:${caretBind}:${publish}:${pointerMatches}"
        if (signature == selectionAssociationTraceSignature || selectionAssociationTraceCount >= 16) { return }
        selectionAssociationTraceSignature = signature
        selectionAssociationTraceCount++
        // -1 means not_called, never a native status. New transfer IDs do not
        // make an unchanged request/state produce another diagnostic record.
        getStdOut().writeln("CJGUI_SELECTION_ASSOCIATION generation=${gen} sequence=${seq} previous=${prev} " +
            "capture=${capture} owner_bind=${ownerBind} caret_bind=${caretBind} publish=${publish} " +
            "pointer_matches=${pointerMatches} restore=${caretInput.restoreRequestId()} not_called=-1")
        getStdOut().flush()
    }

    private func refuseAbort(transferId: UInt64, stage: String, status: Int32,
        sessionToken: UInt64, caretInput: CjguiWindowCaretInput): Bool {
        if (!selectionAbortRefusalRecorded && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
            selectionAbortRefusalRecorded = true
            let state = internalRendererSelectionTransferState(sessionToken, transferId)
            let sequence = match (caretInput.prefix()) { case Some(input) => input.sequence; case None => 0u64 }
            getStdOut().writeln(
                "CJGUI_SELECTION_ABORT_FIRST_REFUSAL stage=${stage} status=${status} " +
                    "transfer=${transferId} cell_status=${state[0]} state=${state[1]} cancelled=${state[2]} " +
                    "references=${state[3]} caret_sequence=${sequence}")
        }
        return false
    }

    func abort(transferId: UInt64, sessionToken: UInt64, caretInput: CjguiWindowCaretInput): Bool {
        let state = internalRendererSelectionTransferState(sessionToken, transferId)
        if (state[0] != CJGUI_INTERNAL_RENDERER_OK) {
            return refuseAbort(transferId, "cell_identity", state[0], sessionToken, caretInput)
        }
        if (state[1] == CJGUI_SELECTION_TRANSFER_FINALIZING || state[1] == CJGUI_SELECTION_TRANSFER_RECOVERY_BLOCKED) {
            if (internalRendererRestoreSelectionTransferA(sessionToken, transferId) != CJGUI_INTERNAL_RENDERER_OK) {
                let _ = internalRendererBlockSelectionTransferRecovery(sessionToken, transferId)
                return false
            }
            if (internalRendererFinishSelectionTransferAbort(sessionToken, transferId) != CJGUI_INTERNAL_RENDERER_OK) {
                let _ = internalRendererBlockSelectionTransferRecovery(sessionToken, transferId)
                return false
            }
        } else if (state[1] == CJGUI_SELECTION_TRANSFER_PENDING || state[1] == CJGUI_SELECTION_TRANSFER_PREPARING) {
            let _ = internalRendererAdmitSelectionTransferInput(sessionToken, transferId)
            let after = internalRendererSelectionTransferState(sessionToken, transferId)
            if (after[0] != CJGUI_INTERNAL_RENDERER_OK || after[1] != CJGUI_SELECTION_TRANSFER_ABORTED) {
                return false
            }
        } else if (state[1] != CJGUI_SELECTION_TRANSFER_ABORTED) {
            return refuseAbort(transferId, "terminal_state", CJGUI_INTERNAL_RENDERER_SCENE_STALE, sessionToken, caretInput)
        }
        // Fold the original owner while its actual decision remains observable.
        // Releasing the cell first would lose the terminal behind a new slot.
        if (let Some(context) <- pendingSelectionTransferProof) {
            if (context.candidate.transferId == transferId) {
                if (let Some(reservation) <- context.reservation) { let _ = reservation.settle() }
            }
        }
        let replayStatus = internalRendererReplaySelectionTransferInput(sessionToken, transferId)
        if (replayStatus != CJGUI_INTERNAL_RENDERER_OK) {
            let _ = internalRendererBlockSelectionTransferRecovery(sessionToken, transferId)
            return refuseAbort(transferId, "native_replay", replayStatus, sessionToken, caretInput)
        }
        let _ = internalRendererReleaseSelectionTransfer(sessionToken, transferId)
        return true
    }

    func retireCommitted(context: CjguiSelectionTransferProofContext, sessionToken: UInt64,
        reportFailure: (String) -> Unit): Bool {
        let transfer = context.candidate.transferId
        if (!context.nativeCapsuleRetired) {
            let cleanup = internalRendererDiscardSelectionTransferCapsule(sessionToken, transfer)
            if (cleanup != CJGUI_INTERNAL_RENDERER_OK) {
                reportFailure("selection_native_retirement:${cleanup}")
                return false
            }
            context.nativeCapsuleRetired = true
        }
        if (!context.ownerDescriptorReleased) {
            let released = internalRendererReleaseSelectionTransfer(sessionToken, transfer)
            if (released != CJGUI_INTERNAL_RENDERER_OK) {
                reportFailure("selection_owner_reference_release:${released}")
                return false
            }
            context.ownerDescriptorReleased = true
        }
        return true
    }

    func retryRecovery(sessionToken: UInt64, ownedTextSession: ?CjguiTextSession,
        selectionRestore: CjguiWindowSelectionRestoreState, caretInput: CjguiWindowCaretInput): Bool {
        let proof = match (pendingSelectionTransferProof) {
            case Some(value) => value;
            case None => return true
        }
        if (selectionCommitActive) {
            return false
        }
        // A retained selection owns this Pending resource preparation. It is
        // not failed-finalization recovery; A remains the admitted input route.
        if (selectionRestore.pending().isSome() && selectionRestore.transferId() == proof.candidate.transferId) {
            return true
        }
        if (!abort(proof.candidate.transferId, sessionToken, caretInput)) { return false }
        if (let Some(session) <- ownedTextSession) {
            session.settleReservedSelectionRevision(selectionTransferOwnerRevision)
        }
        selectionTransferOwnerRevision = -1
        pendingSelectionTransferProof = None
        return true
    }

    func retryInstalledRangeSettlement(lifetime: CjguiWindowNativeLifetime, ownerHandoff: CjguiWindowOwnerHandoff,
        textOwnerOperations: CjguiWindowTextOwnerOperations): Bool {
        let sessionToken = lifetime.sessionToken
        let held = match (heldInstalledRangeSettlement) { case Some(value) => value; case None => return true }
        if (!held.nativeAckConfirmed) {
            let status = internalRendererAckInstalledRange(sessionToken, held.claim,
                held.decision.accepted, held.decision.versionAfter)
            held.lastNativeAckStatus = status
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                cjguiTraceCaretInputSettlement(
                    "CJGUI_INSTALLED_RANGE_ACK_RETRY seq=${held.claim.raw.seq} transfer=${held.transferId} input=${held.inputId} ownerAccepted=${held.decision.accepted} status=${status} memoPending=${held.needsMemoRetirement}")
                return false
            }
            held.nativeAckConfirmed = true
            cjguiTraceCaretInputSettlement(
                "CJGUI_INSTALLED_RANGE_ACK_CONFIRMED seq=${held.claim.raw.seq} transfer=${held.transferId} input=${held.inputId} ownerAccepted=${held.decision.accepted}")
        }
        if (held.needsMemoRetirement &&
            !held.session.acknowledgeAuthorizedSelectionInput(held.transferId, held.inputId)) {
            cjguiTraceCaretInputSettlement(
                "CJGUI_INSTALLED_RANGE_MEMO_RETIRE_PENDING seq=${held.claim.raw.seq} transfer=${held.transferId} input=${held.inputId}")
            return false
        }
        if (let Some(context) <- held.proofContext) {
            if (held.decision.accepted) {
                if (held.claim.raw.flags != cjguiInstalledRangeOwnerFirstPasteWithChoice) {
                    context.currentTargetBody = held.claim.postBody
                }
                context.lastInputSequence = held.claim.raw.seq
            } else {
                context.active = false
                if (let Some(active) <- activeSelectionTransferProof) {
                    if (active.candidate.transferId == context.candidate.transferId) {
                        activeSelectionTransferProof = None
                    }
                }
            }
        }
        cjguiTraceCaretInputSettlement(
            "CJGUI_INSTALLED_RANGE_SETTLED seq=${held.claim.raw.seq} transfer=${held.transferId} input=${held.inputId} ownerAccepted=${held.decision.accepted} memoRetired=${held.needsMemoRetirement}")
        if (held.ownerHandoffId != 0u64) {
            if (held.decision.accepted) {
                textOwnerOperations.sealOwnerSelectionHandoff(held.ownerHandoffId, held.ownerHandoffTarget, held.decision.ticket)
            } else { ownerHandoff.retire("captured_owner_refused") }
        }
        heldInstalledRangeSettlement = None
        return true
    }

    func holdInstalledRangeSettlement(claim: InternalRendererInstalledRangeClaim, decision: CjguiTextSessionEdit,
        session: CjguiTextSession, transferId: UInt64, inputId: UInt64, needsMemoRetirement: Bool,
        proofContext: ?CjguiSelectionTransferProofContext, lifetime: CjguiWindowNativeLifetime,
        ownerHandoff: CjguiWindowOwnerHandoff, textOwnerOperations: CjguiWindowTextOwnerOperations): Int32 {
        let handoffIdentity = this.currentHandoffIdentity(ownerHandoff)
        if (heldInstalledRangeSettlement.isSome()) {
            // pumpWithRefreshPolicy gates all dequeues while a settlement is
            // held. Keep the original owner decision if that invariant breaks.
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        }
        let held = CjguiHeldInstalledRangeSettlement(claim, decision, session,
            transferId, inputId, needsMemoRetirement, proofContext)
        if (handoffIdentity != 0u64) {
            held.ownerHandoffId = handoffIdentity
            if (decision.accepted) {
                let selected = session.sourceSelectionSnapshot()
                if (selected.isSome() && selected.getOrThrow().version == decision.versionAfter) {
                    held.ownerHandoffTarget = selected
                }
            }
        }
        heldInstalledRangeSettlement = Some(held)
        cjguiTraceCaretInputSettlement(
            "CJGUI_INSTALLED_RANGE_HELD seq=${claim.raw.seq} transfer=${transferId} input=${inputId} ownerAccepted=${decision.accepted} memoRetire=${needsMemoRetirement}")
        let _ = this.retryInstalledRangeSettlement(lifetime, ownerHandoff, textOwnerOperations)
        return held.lastNativeAckStatus
    }

    private func currentHandoffIdentity(ownerHandoff: CjguiWindowOwnerHandoff): UInt64 {
        return match (ownerHandoff.current()) { case Some(value) => value.identity; case None => 0u64 }
    }

    func prepare(ticket: CjguiAcceptedSelectionTicket, targetAnchor16: Int64, targetFocus16: Int64,
        lifetime: CjguiWindowNativeLifetime, instanceToken: Int64, textBinding: CjguiWindowTextBinding,
        scenes: CjguiWindowScenePublication, selectionRestore: CjguiWindowSelectionRestoreState,
        caretInput: CjguiWindowCaretInput, pointerInput: CjguiWindowPointerInput, ownerHandoff: CjguiWindowOwnerHandoff,
        nativeOutcome: CjguiWindowNativeOutcome): ?UInt64 {
        // Transfer preparation retains these entry facts through its native capture.
        let sessionToken = lifetime.sessionToken
        let isWindowOpen = lifetime.isOpen
        let textRangeEditDeltaDeliveryEnabled = textBinding.rangeDeltaDeliveryEnabled
        let ownedTextSession = textBinding.session
        let textSessionBindingEpoch = textBinding.nativeEpoch
        if (selectionTransferRetirement != 0u64) {
            let context: ?CjguiSelectionTransferProofContext = match (activeSelectionTransferProof) {
                case Some(value) => if (value.candidate.transferId == selectionTransferRetirement) {
                    Some(value)
                } else { None }
                case None => None
            }
            let retired = if (let Some(value) <- context) {
                retireCommitted(value, sessionToken, { reason => nativeOutcome.recordFailure(reason) })
            } else {
                let cleanup = internalRendererDiscardSelectionTransferCapsule(sessionToken, selectionTransferRetirement)
                if (cleanup == CJGUI_INTERNAL_RENDERER_OK) {
                    let _ = internalRendererReleaseSelectionTransfer(sessionToken, selectionTransferRetirement)
                }
                cleanup == CJGUI_INTERNAL_RENDERER_OK
            }
            if (!retired) {
                return refusePreparation("capsule_retirement", CJGUI_INTERNAL_RENDERER_PRESENT_PENDING, textSessionBindingEpoch, caretInput)
            }
            selectionTransferRetirement = 0u64
        }
        if (!isWindowOpen || selectionCommitActive || pendingSelectionTransferProof.isSome() ||
            !internalRendererInstalledRangeSupported() || !textRangeEditDeltaDeliveryEnabled ||
            this.acceptedSelectionTicketRefusal(textBinding, scenes, ticket).size != 0 || targetAnchor16 < 0 || targetFocus16 < 0 || targetAnchor16 >
            cjguiUtf16Length(ticket.value) || targetFocus16 > cjguiUtf16Length(ticket.value) ||
            selectionRestore.pending().isSome()) {
            getStdOut().writeln("CJGUI_SELECTION_TRANSFER_REFUSED stage=entry")
            return None
        }
        let session = match (ownedTextSession) {
            case Some(value) => value;
            case None => return None
        }
        if (session.hasComposition() || session.awaitingCalibration()) {
            getStdOut().writeln("CJGUI_SELECTION_TRANSFER_REFUSED stage=composition_or_calibration")
            return None
        }
        if (session.sourceSelectionSnapshot().isNone()) {
            return refusePreparation("source_choice_absent", CJGUI_INTERNAL_RENDERER_SCENE_STALE, textSessionBindingEpoch, caretInput)
        }
        let (createStatus, transferId) = internalRendererCreateSelectionTransfer(sessionToken)
        if (createStatus == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) {
            getStdOut().writeln(
                "CJGUI_SELECTION_TRANSFER_REFUSED stage=producer_retention_unproven status=${createStatus}")
            return None
        }
        if (createStatus != CJGUI_INTERNAL_RENDERER_OK || transferId == 0u64) {
            return refusePreparation("transfer_create", createStatus, textSessionBindingEpoch, caretInput)
        }
        var wanted = CjguiInternalSelectionTransferCandidate()
        wanted.transferId = transferId
        wanted.sourceWindowInstanceToken = UInt64(instanceToken)
        wanted.sourceContextEpoch = UInt64(session.contextEpochValue())
        wanted.sourceMirrorRevision = UInt64(session.mirrorSnapshot().mirrorRevision)
        wanted.sourceOwnerVersion = session.contentVersion()
        wanted.targetNodeId = UInt64(ticket.nodeId)
        // An accepted scene may reuse an immutable node from an older native
        // projection. Resolve that actual payload identity inside the exact
        // accepted scene; capture returns it in the frozen proof for B.
        wanted.targetProjectionVersion = 0u64
        wanted.targetResourceId = ticket.resourceId
        wanted.targetNodeKind = UInt32(ticket.nodeKind)
        wanted.targetSceneVersion = UInt64(ticket.sceneVersion)
        wanted.targetAnchor16 = UInt32(targetAnchor16)
        wanted.targetFocus16 = UInt32(targetFocus16)
        let capture = internalRendererCaptureCurrentSelectionTransfer(sessionToken, wanted, ticket.value)
        let captured = capture.status
        let candidate = capture.candidate
        let sourceBody = capture.sourceBody
        let pointerRestoreSourceMatches = captured != CJGUI_INTERNAL_RENDERER_OK ||
            pointerInput.macTextRestoreSourceReceiptMatches(candidate, sourceBody)
        // A physical caret owner, including this same detached restore request,
        // identifies its candidate before publication. A pointer/external
        // choice supersedes that request and never inherits the native prefix.
        var caretAssociation = CJGUI_INTERNAL_RENDERER_OK
        var pointerBind: Int32 = -1
        var ownerBind: Int32 = -1
        var caretBind: Int32 = -1
        var publishStatus: Int32 = -1
        if (captured == CJGUI_INTERNAL_RENDERER_OK) {
            if (let Some(original) <- pointerInput.selectionDispatch()) {
                if (original.nativeIdentity != 0u64) {
                    pointerBind = internalRendererBindPointerSelectionDispatch(sessionToken,
                        original.nativeIdentity, transferId)
                    caretAssociation = pointerBind
                }
            }
        }
        if (captured == CJGUI_INTERNAL_RENDERER_OK && caretAssociation == CJGUI_INTERNAL_RENDERER_OK &&
            this.currentHandoffIdentity(ownerHandoff) != 0u64) {
            ownerBind = internalRendererBindOwnerHandoff(sessionToken, this.currentHandoffIdentity(ownerHandoff), transferId)
            caretAssociation = ownerBind
        }
        if (captured == CJGUI_INTERNAL_RENDERER_OK && caretAssociation == CJGUI_INTERNAL_RENDERER_OK && (caretInput.isDispatching() ||
            caretInput.restoreRequestId() >= 0)) {
            if (let Some(input) <- caretInput.prefix()) {
                caretBind = internalRendererBindCaretSelectionTransfer(sessionToken, transferId, input)
                caretAssociation = caretBind
                if (caretAssociation == CJGUI_INTERNAL_RENDERER_OK) {
                    caretInput.associateNativeVisualTransfer(input.sequence, input.previousSequence,
                        input.sessionGeneration, transferId)
                }
            }
        }
        if (captured == CJGUI_INTERNAL_RENDERER_OK && pointerRestoreSourceMatches &&
            caretAssociation == CJGUI_INTERNAL_RENDERER_OK) {
            publishStatus = internalRendererPublishSelectionTransferPending(sessionToken, transferId)
        }
        traceAssociation(captured, ownerBind, caretBind, publishStatus, pointerRestoreSourceMatches, caretInput)
        if (captured != CJGUI_INTERNAL_RENDERER_OK || !pointerRestoreSourceMatches ||
            caretAssociation != CJGUI_INTERNAL_RENDERER_OK || publishStatus != CJGUI_INTERNAL_RENDERER_OK) {
            let _ = internalRendererAdmitSelectionTransferInput(sessionToken, transferId)
            if (captured == CJGUI_INTERNAL_RENDERER_OK) {
                let _ = abort(transferId, sessionToken, caretInput)
            } else {
                let _ = internalRendererReleaseSelectionTransfer(sessionToken, transferId)
                let _ = internalRendererReleaseSelectionTransfer(sessionToken, transferId)
            }
            let refusedStage = if (captured != CJGUI_INTERNAL_RENDERER_OK) { "actual_A_capture" }
                else if (!pointerRestoreSourceMatches) { "pointer_restore_predecessor" }
                else if (pointerBind != -1 && pointerBind != CJGUI_INTERNAL_RENDERER_OK) { "pointer_bind" }
                else if (ownerBind != -1 && ownerBind != CJGUI_INTERNAL_RENDERER_OK) { "owner_bind" }
                else if (caretBind != -1 && caretBind != CJGUI_INTERNAL_RENDERER_OK) { "caret_bind" }
                else { "publish" }
            let status = if (captured != CJGUI_INTERNAL_RENDERER_OK) { captured }
                else if (!pointerRestoreSourceMatches) { CJGUI_INTERNAL_RENDERER_SCENE_STALE }
                else if (caretAssociation != CJGUI_INTERNAL_RENDERER_OK) { caretAssociation } else { publishStatus }
            nativeOutcome.recordStatus(status)
            nativeOutcome.recordFailure("selection_transfer_${refusedStage}")
            // The bounded association record carries the exact stage statuses.
            // Do not emit one misleading capture line on every owner turn.
            return None
        }
        nativeOutcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
        nativeOutcome.recordFailure("none")
        this.recordPreparedOrdinaryTransfer(candidate, sourceBody, ticket, pointerInput.selectionDispatch())
        return Some(transferId)
    }

    // Keep the original ticket with the native capture. The installed receipt
    // will pair it with the new selection revision after owner adoption.
    func recordPreparedOrdinaryTransfer(candidate: CjguiInternalSelectionTransferCandidate,
        sourceBody: String, ticket: CjguiAcceptedSelectionTicket,
        pointerDispatch: ?CjguiMacTextPointerSelectionDispatch): Unit {
        pendingSelectionTransferProof = Some(CjguiSelectionTransferProofContext(
            candidate, sourceBody, ticket.value, pointerDispatch: pointerDispatch,
            sourceSemantic: Some(ticket.semantic)))
    }

    /// Decide one exact prepared B against its actual A and owner reservation.
    /// After this decision the host publishes focus and accepted projection in
    /// one owner turn. Failed acknowledgement retains its original transfer.
    func commit(ticket: CjguiAcceptedSelectionTicket, sourceAnchorByte: Int64, sourceFocusByte: Int64,
        proxyStart16: Int64, proxyEnd16: Int64, selectionTransferId: UInt64, restoreRequestId: Int64,
        sessionToken: UInt64, caretInput: CjguiWindowCaretInput, currentSession: () -> ?CjguiTextSession,
        ticketMatches: () -> Bool, prepareTransfer: (Int64, Int64) -> ?UInt64,
        positionInLayout: (Int64) -> ?CjguiAcceptedTextPosition,
        adoptBinding: (CjguiInternalSelectionTransferReceipt, UInt64) -> Unit,
        publishAcceptedPosition: (CjguiTextSession, ?CjguiAcceptedTextPosition) -> Unit,
        requestRefresh: () -> Unit, prepareSourceHandoff: () -> Bool, reportFailure: (String) -> Unit,
        beginTrace: (UInt32, UInt64) -> UInt64, endTrace: (UInt32, UInt64, UInt64) -> Unit): CjguiAcceptedSelectionAttempt {
        if (selectionTransferId != 0u64 &&
            (prepared().isNone() ||
             prepared().getOrThrow().candidate.transferId != selectionTransferId)) {
            let restored = abort(selectionTransferId, sessionToken, caretInput)
            return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, restored)
        }
        let identitySpan = beginTrace(340u32, selectionTransferId)
        let irreversible = if (let Some(context) <- prepared()) {
            context.candidate.transferId == selectionTransferId && context.reservation.isSome() &&
                context.reservation.getOrThrow().decision.state() == 3 &&
                context.receipt.transferId == selectionTransferId && context.receipt.firstResponder == 1u8
        } else { false }
        let identityMatches = !installInProgress() && (irreversible || ticketMatches())
        endTrace(340u32, identitySpan, selectionTransferId)
        if (!identityMatches) {
            let entryReason = if (installInProgress()) { "commit_active" } else { "ticket_stale" }
            getStdOut().writeln("CJGUI_SELECTION_COMMIT_REFUSED stage=entry reason=${entryReason}")
            if (selectionTransferId != 0u64) {
                let rolledBack = abort(selectionTransferId, sessionToken, caretInput)
                // A failed rollback still owns its recovery capsule. Keep its
                // identity, and the last accepted proof, until recovery finishes.
                if (rolledBack) { clearPrepared() }
            }
            return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, false)
        }
        let session = currentSession().getOrThrow()
        // Even a collapsed or same-node choice uses the owner/native decision.
        // The caller may prepare explicitly; all ordinary public selections
        // otherwise take the same actual-A capture here.
        let transfer = if (selectionTransferId != 0u64) { selectionTransferId } else {
            match (prepareTransfer(
                if (sourceAnchorByte <= sourceFocusByte) { proxyStart16 } else { proxyEnd16 },
                if (sourceAnchorByte <= sourceFocusByte) { proxyEnd16 } else { proxyStart16 })) {
                case Some(id) => id
                case None => return CjguiAcceptedSelectionAttempt(false,
                    CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, false)
            }
        }
        let positionSpan = beginTrace(341u32, transfer)
        let candidate = positionInLayout(if (sourceFocusByte < sourceAnchorByte) { proxyStart16 } else { proxyEnd16 })
        endTrace(341u32, positionSpan, transfer)
        beginInstall()
        clearReservationRevision()
        selectionCommitFailureStage = ""
        let verified = CjguiSelectionTransferReceiptBox()
        let installStatus = CjguiSelectionInstallStatusBox()
        let context = prepared().getOrThrow()
        if (context.reservation.isNone()) {
            let decision = CjguiNativeSelectionDecision(sessionToken, transfer)
            context.reservation = session.reserveSourceSelectionTicket(ticket.semantic,
                sourceAnchorByte, sourceFocusByte, decision)
        }
        let reservation = match (context.reservation) {
            case Some(value) => value
            case None =>
                endInstall()
                let restored = abort(transfer, sessionToken, caretInput)
                if (restored) { clearPrepared() }
                return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_SCENE_STALE, restored)
        }
        if (!reservation.matches(ticket.semantic, sourceAnchorByte, sourceFocusByte)) {
            endInstall()
            let restored = abort(transfer, sessionToken, caretInput)
            if (restored) { clearPrepared() }
            return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_SCENE_STALE, restored)
        }
        recordReservationRevision(reservation.revision)
        let commitSpan = beginTrace(342u32, transfer)
        if (reservation.decision.state() == 3 && context.receipt.transferId == transfer) {
            verified.value = Some(context.receipt)
            installStatus.value = CJGUI_INTERNAL_RENDERER_OK
        } else {
            let result = internalRendererInstallSelectionTransferB(sessionToken, transfer)
            installStatus.value = result.status
            if (result.status == CJGUI_INTERNAL_RENDERER_OK) {
                context.receipt = result.receipt
                context.nativeCapsuleRetired = result.nativeCapsuleRetired
                verified.value = Some(result.receipt)
            } else {
                let state = internalRendererSelectionTransferState(sessionToken, transfer)
                let waiting = result.status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING && restoreRequestId >= 0 &&
                    state[0] == CJGUI_INTERNAL_RENDERER_OK && state[1] == CJGUI_SELECTION_TRANSFER_PENDING &&
                    ticketMatches()
                if (waiting) {
                    endInstall()
                    endTrace(342u32, commitSpan, transfer)
                    return CjguiAcceptedSelectionAttempt(false, result.status, false, pending: true)
                }
                if (state[0] == CJGUI_INTERNAL_RENDERER_OK &&
                    (state[1] == CJGUI_SELECTION_TRANSFER_PENDING || state[1] == CJGUI_SELECTION_TRANSFER_PREPARING)) {
                    let _ = internalRendererAdmitSelectionTransferInput(sessionToken, transfer)
                }
            }
        }
        let committed = session.settleSourceSelectionReservation(reservation)
        endTrace(342u32, commitSpan, transfer)
        if (committed) {
            // Native's terminal is final. Cleanup is retryable bookkeeping,
            // never a second decision on the accepted choice.
            if (let Some(context) <- prepared()) {
                if (let Some(receipt) <- verified.value) {
                    context.activate(receipt)
                    adoptActivated(context)
                    adoptBinding(receipt, context.candidate.sourceRendererSessionGeneration)
                }
            }
            let retirementSpan = beginTrace(343u32, transfer)
            if (!retireCommitted(context, sessionToken, reportFailure)) { deferRetirement(transfer) }
            clearPrepared()
            endTrace(343u32, retirementSpan, transfer)
            // Publication responsibility belongs to the window even when the
            // caller's declaration is byte-for-byte equal to the prior one.
            let publicationSpan = beginTrace(344u32, transfer)
            let current = session.freezeSelectionTicket()
            if (current.contentVersion == ticket.semantic.contentVersion &&
                current.sourceVersion == ticket.semantic.sourceVersion &&
                current.selectionRevision == reservationRevision()) {
                publishAcceptedPosition(session, candidate)
            } else { requestRefresh() }
            endInstall()
            endTrace(344u32, publicationSpan, transfer)
            // Preserve the pre-armed source receipt path used by ordinary
            // native source clicks. This is preparation only: it neither
            // moves focus nor changes the committed owner choice.
            let handoffSpan = beginTrace(345u32, transfer)
            let _ = prepareSourceHandoff()
            endTrace(345u32, handoffSpan, transfer)
            return CjguiAcceptedSelectionAttempt(true, CJGUI_INTERNAL_RENDERER_OK, true)
        } else {
            let restored = abort(transfer, sessionToken, caretInput)
            if (restored) { clearPrepared() }
            selectionCommitFailureStage = if (!restored) { "recovery_blocked" }
                else if (installStatus.value >= 0) { "install_or_restore:${installStatus.value}" }
                else { "owner_reservation_aborted" }
            getStdOut().writeln("CJGUI_SELECTION_COMMIT_REFUSED stage=${selectionCommitFailureStage}")
            endInstall()
            return CjguiAcceptedSelectionAttempt(false, installStatus.value, restored)
        }
    }

    func prepareCandidateSelection(candidate: CjguiComposableUiPreparedCandidate,
        ownerHandoff: CjguiWindowOwnerHandoff, caretInput: CjguiWindowCaretInput, textBinding: CjguiWindowTextBinding,
        candidateSelectionState: CjguiWindowCandidateSelectionState, selectionReceipts: CjguiWindowSelectionReceipts,
        submission: CjguiWindowSelectionSubmission, observer: CjguiWindowCandidateObserver, outcome: CjguiWindowNativeOutcome,
        lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns): Int64 {
        // Paint-only refreshes may omit a target. A sealed A -> B transfer
        // cannot reach Present while its real candidate target is absent.
        let sealedTargetPending = match (ownerHandoff.current()) {
            case Some(owner) => owner.target.isSome()
            case None => false
        }
        let declaration = match (candidate.candidateSelection) {
            case Some(value) => value
            case None =>
                if (sealedTargetPending) {
                    observer.recordCandidateLifecycle("retain", "owner_candidate_selection_declaration_missing")
                    return 0
                }
                return 1
        }
        let projected = match (declaration.projection) {
            case Some(value) => value
            case None =>
                if (sealedTargetPending) {
                    observer.recordCandidateLifecycle("retain", "owner_candidate_selection_target_missing")
                    return 0
                }
                return 1
        }
        if (!cjguiCandidateSelectionIsCurrent(projected, textBinding.session)) { outcome.recordStatus(CJGUI_INTERNAL_RENDERER_SCENE_STALE); return 3 }
        let target = candidate.paintScene.nodeForId(projected.targetNodeId)
        if (target.nodeId != projected.targetNodeId || target.resourceId != projected.targetResourceId ||
            target.nodeKind != projected.targetNodeKind || target.value != projected.targetBody ||
            projected.localAnchor16 < 0 || projected.localFocus16 < 0 ||
            max(projected.localAnchor16, projected.localFocus16) > cjguiUtf16Length(projected.targetBody)) {
            outcome.recordStatus(CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID)
            return 3
        }
        if (candidate.selectionTransfer.isNone() && !candidateSelectionState.needsInstall(projected, ownerHandoff.current().isSome(), lifetime.sessionToken)) {
            return 1
        }
        if (candidate.selectionTransfer.isNone()) {
            let handoff = ownerHandoff.current()
            var sourceValue = projected.sourceCompletion
            if (let Some(owner) <- handoff) {
                if (owner.sourceCompletion.isNone()) {
                    outcome.recordFailure("owner_candidate_actual_A_unavailable")
                    outcome.recordStatus(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
                    return 3
                }
                if (owner.target.isNone()) {
                    return 0
                }
                if (internalRendererOwnerHandoffState(candidate.session, owner.identity) != CJGUI_INTERNAL_RENDERER_OK) {
                    outcome.recordFailure("owner_candidate_handoff_retired")
                    outcome.recordStatus(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
                    return 3
                }
                sourceValue = owner.sourceForCandidate(projected.selection, projected.semantic, candidate.session)
            }
            let source = match (sourceValue) {
                case Some(value) => value;
                case None =>
                    outcome.recordFailure("candidate_actual_source_or_sealed_result_mismatch")
                    outcome.recordStatus(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
                    return 3
            }
            // A stays immutable. These preparation fields describe B's owner
            // result; native separately checks A's beforeVersion and receipt.
            let selected = if (handoff.isSome()) {
                projected.selection
            } else {
                source.sourceSelection
            }
            if ((handoff.isNone() && (!cjguiSameSourceChoice(selected, projected.selection) ||
                source.targetBindingEpoch != candidate.bindingEpoch)) || source.windowSession != candidate.session ||
                selectionReceipts.acceptedTransferId(source.targetNodeId, source.targetResourceId) != source.transferId) {
                outcome.recordStatus(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
                return 3
            }
            let continued = submission.currentCandidatePointerContinuation(source.transferId)
            let gesture = match (continued) { case Some(value) => value.capture.gestureEpoch; case None => 0u64 }
            let created = internalRendererCreateSelectionTransfer(candidate.session)
            if (created[0] == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) { return 0 }
            if (created[0] != CJGUI_INTERNAL_RENDERER_OK) { outcome.recordStatus(created[0]); return 3 }
            var raw = CjguiInternalSelectionTransferCandidate()
            raw.transferId = created[1]; raw.sourceWindowInstanceToken = source.windowInstanceToken
            raw.sourceOwnerVersion = selected.version; raw.sourceAcceptedVersion = selected.version
            raw.sourceContextEpoch = UInt64(source.sourceContextEpoch); raw.sourceMirrorRevision = UInt64(source.sourceMirrorRevision)
            raw.targetNodeId = UInt64(projected.targetNodeId); raw.targetResourceId = projected.targetResourceId
            raw.targetNodeKind = UInt32(projected.targetNodeKind); raw.targetSceneVersion = UInt64(candidate.paintScene.version)
            raw.targetAnchor16 = UInt32(projected.localAnchor16); raw.targetFocus16 = UInt32(projected.localFocus16)
            let captured = internalRendererCaptureCandidateSelection(candidate.session, raw, source,
                projected.targetBody, UInt64(projected.semantic.contextEpoch), UInt64(projected.semantic.mirrorRevision),
                selected.revision, gesture)
            observer.traceFallbackCandidate(5u32, captured.status, candidate, created[1])
            if (captured.status != CJGUI_INTERNAL_RENDERER_OK) {
                // Failed capture has never published a native capsule or
                // retained an input. Retire both references reserved by create,
                // exactly as the explicit-restore capture failure path does.
                // Replay requires a capsule and must not strand this empty A.
                let _ = internalRendererAdmitSelectionTransferInput(candidate.session, created[1])
                let _ = internalRendererReleaseSelectionTransfer(candidate.session, created[1])
                let _ = internalRendererReleaseSelectionTransfer(candidate.session, created[1])
                if (!selectionCandidateCaptureFailureRecorded && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                    selectionCandidateCaptureFailureRecorded = true
                    let state = internalRendererSelectionTransferState(candidate.session, created[1])
                    getStdOut().writeln(
                        "CJGUI_CANDIDATE_CAPTURE_FIRST_FAILURE status=${captured.status} " +
                            "transfer=${created[1]} source_transfer=${source.transferId} target=${projected.targetNodeId} " +
                            "proxy16=${projected.localAnchor16}:${projected.localFocus16} owner=${selected.version} " +
                            "revision=${selected.revision} cell_status=${state[0]} references=${state[3]}")
                }
                outcome.recordStatus(captured.status)
                return 3
            }
            let context = CjguiSelectionTransferProofContext(captured.candidate, captured.sourceBody,
                projected.targetBody, sourceSemantic: Some(source.semantic))
            var handoffIdentity = 0u64
            if (handoff.isNone()) {
                if (let Some(input) <- caretInput.retainedCaretProjectionInput(projected, source, ownerHandoff)) {
                    let binding = internalRendererBindCaretProjectionTransfer(candidate.session, created[1], input)
                    outcome.recordStatus(binding)
                    if (binding != CJGUI_INTERNAL_RENDERER_OK) {
                        let _ = this.abort(created[1], lifetime.sessionToken, caretInput)
                        return 3
                    }
                }
            }
            if (let Some(owner) <- handoff) {
                let binding = internalRendererBindOwnerHandoff(candidate.session, owner.identity, created[1])
                outcome.recordStatus(binding)
                observer.traceFallbackCandidate(6u32, binding, candidate, created[1])
                if (binding != CJGUI_INTERNAL_RENDERER_OK) {
                    let _ = this.abort(created[1], lifetime.sessionToken, caretInput);
                    return 3
                }
                handoffIdentity = owner.identity
                if (caretInput.handoffIdentity() == owner.identity && caretInput.prefix().isSome()) {
                    let caretBinding = internalRendererBindCaretSelectionTransfer(candidate.session, created[1],
                        caretInput.prefix().getOrThrow())
                    outcome.recordStatus(caretBinding)
                    if (caretBinding != CJGUI_INTERNAL_RENDERER_OK) {
                        let _ = this.abort(created[1], lifetime.sessionToken, caretInput);
                        return 3
                    }
                }
                cjguiTraceCaretInputSettlement(
                    "CJGUI_OWNER_CANDIDATE_BOUND id=${owner.identity} " +
                        "transfer=${created[1]} original_A_owner=${source.sourceSelection.version} " +
                        "target_owner=${selected.version} requested_revision=${projected.semantic.selectionRevision}")
            }
            candidate.attachSelectionTransfer(
                CjguiCandidateSelectionTransfer(projected, context, continued, ownerHandoffIdentity: handoffIdentity))
            let published = internalRendererPublishSelectionTransferPending(candidate.session, created[1])
            outcome.recordStatus(published)
            observer.traceFallbackCandidate(7u32, published, candidate, created[1])
            if (published != CJGUI_INTERNAL_RENDERER_OK) {
                return 3
            }
        }
        let transfer = candidate.selectionTransfer.getOrThrow().context.candidate.transferId
        let result = internalRendererPrepareCandidateSelection(candidate.session, transfer,
            match (turns.budget) { case Some(value) => value.deadlineNs(); case None => 0u64 })
        outcome.recordStatus(result[0])
        if (result[0] != CJGUI_INTERNAL_RENDERER_OK) { return 3 }
        return if (result[1]) { 1 } else { 0 }
    }

    func freezeAcceptedSelection(textBinding: CjguiWindowTextBinding, scenes: CjguiWindowScenePublication, nodeId: Int64): ?CjguiAcceptedSelectionTicket {
        // Read-only certificate: an accepted publication callback can freeze
        // its terminal choice for FIFO rebasing. Mutating entries still reject
        // reentry while textSelectionTransfer.installInProgress().
        let session = match (textBinding.session) { case Some(s) => s; case None => return None }
        let node = scenes.input.nodeForId(nodeId)
        if (!session.isBound() || node.nodeId != nodeId) { return None }
        return Some(CjguiAcceptedSelectionTicket(textBinding.nativeEpoch, session.freezeSelectionTicket(),
            scenes.input.version, node.nodeId, node.resourceId, node.nodeKind, node.value))
    }

    func acceptedSelectionTicketRefusal(textBinding: CjguiWindowTextBinding, scenes: CjguiWindowScenePublication,
        ticket: CjguiAcceptedSelectionTicket): String {
        let session = match (textBinding.session) { case Some(s) => s; case None => return "session_missing" }
        let node = scenes.input.nodeForId(ticket.nodeId)
        // Preserve the original short-circuit order and single semantic
        // observation. A negative admission now names the actual first guard.
        if (textBinding.nativeEpoch != ticket.bindingEpoch) { return "binding_epoch" }
        if (!session.selectionTicketMatches(ticket.semantic)) { return "semantic_ticket" }
        if (scenes.input.version != ticket.sceneVersion) { return "accepted_scene" }
        if (node.nodeId != ticket.nodeId) { return "target_node" }
        if (node.resourceId != ticket.resourceId) { return "target_resource" }
        if (node.nodeKind != ticket.nodeKind) { return "target_kind" }
        if (node.value != ticket.value) { return "target_body" }
        return ""
    }
}
