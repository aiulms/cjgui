package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*

/// Owns an admitted physical caret prefix, the corresponding owner edit or
/// command receipt, and the FIFO of visual inputs that wait on installation.
/// Native confirmation, owner adoption and recovery have separate terminals.
class CjguiWindowCaretInput {
    // One actual native caret key owns its prefix until its owner/native
    // transaction, retained restore or product FIFO head reaches a terminal.
    private var macCaretInput: ?InternalRendererInputProvenance = None
    private var macCaretInputTicket: ?CjguiTextSelectionTicket = None
    private var macCaretInitialEditSeq: Int64 = -1
    private var macCaretOwnerReceiptPolicy: Bool = false
    private var macCaretDeclaredBusinessRevision: Int64 = -1
    private var macCaretDispatchActive: Bool = false
    private var macCaretEditApplied: Bool = false
    private var macCaretRestoreId: Int64 = -1
    private var heldCaretOwnerReceipt: ?CjguiHeldCaretOwnerReceipt = None
    private var macCaretOwnerHandoffId: UInt64 = 0u64
    private var macCaretCompletionTransfer: UInt64 = 0u64
    // Status belongs to this existing physical-caret completion slot.
    private var macCaretConfirmationStatus: Int32 = CJGUI_INTERNAL_RENDERER_OK

    private let visualInputQueue = CjguiVisualInputQueue()
    // A successor document never inherits the original context's refused keys.
    private let retiredCaretRecoverySessions = ArrayList<CjguiTextSession>()

    private let lifetime: CjguiWindowNativeLifetime
    private let instanceToken: Int64
    private let textBinding: CjguiWindowTextBinding
    private let transfer: CjguiWindowSelectionTransfer
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let scenes: CjguiWindowScenePublication
    private let completionPublication: CjguiSelectionCompletionPublication
    private let projectedFocus: CjguiWindowFocusState
    private var residentInstalledSelectionSource: ?CjguiResidentInstalledSelectionSource = None

    init(lifetime: CjguiWindowNativeLifetime, instanceToken: Int64, textBinding: CjguiWindowTextBinding,
        transfer: CjguiWindowSelectionTransfer, nativeOutcome: CjguiWindowNativeOutcome,
        scenes: CjguiWindowScenePublication, completionPublication: CjguiSelectionCompletionPublication,
        projectedFocus: CjguiWindowFocusState) {
        this.lifetime = lifetime
        this.instanceToken = instanceToken
        this.textBinding = textBinding
        this.transfer = transfer
        this.nativeOutcome = nativeOutcome
        this.scenes = scenes
        this.completionPublication = completionPublication
        this.projectedFocus = projectedFocus
    }

    func beginPumpedDispatch(nativeEvent: InternalRendererPumpResult, prefixTarget: CjguiComposableUiLayoutNode): Unit {
        if (textBinding.session.isSome()) {
            this.beginDispatch(nativeEvent, textBinding.session.getOrThrow())
            if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                println("CJGUI_CARET_ROUTE seq=${nativeEvent.inputSequence} " +
                    "native=${nativeEvent.nodeId}:${nativeEvent.nodeKind} " +
                    "resolved=${prefixTarget.nodeId}:${prefixTarget.nodeKind} " +
                    "owned=${textBinding.surface.nodeId}:${textBinding.surface.nodeKind} " +
                    "presentation=${textBinding.presentation.nodeId} scene=${scenes.input.version}")
            }
        }
    }

    func dispatchResidentTextIntent(nativeEvent: InternalRendererPumpResult,
        controller: CjguiComposableUiController): ?CjguiComposableUiDispatchResult {
        let captured = this.captureResidentTextIntent(nativeEvent)
        let provider = controller as CjguiComposableUiInstalledTextIntentProvider
        if (captured.isSome() && provider.isSome()) {
            return Some(provider.getOrThrow().applyInstalledTextIntent(captured.getOrThrow()))
        }
        nativeOutcome.recordFailure("resident_text_intent_source_refused")
        println("CJGUI_INPUT_REFUSED reason=resident_text_intent_source_refused " +
            "sequence=${nativeEvent.inputSequence} wrote_owner=false")
        return None
    }

    /// A physical caret input keeps its own receipt through the callback.
    /// Ending a dispatch must release only the handoff that actually ran.
    func finishPumpedDispatch(kind: UInt32, sequence: UInt64, previousSequence: UInt64,
        ownerHandoff: CjguiWindowOwnerHandoff, observer: CjguiWindowCandidateObserver,
        counters: CjguiWindowTextSessionCounters): Unit {
        let _ = this.recordAppliedEdit(ownerHandoff, observer, counters)
        let sourceClick = ownerHandoff.isSelectionOnlyFor(this.handoffIdentity())
        if (!this.editApplied() && !sourceClick && this.handoffIdentity() != 0u64 && ownerHandoff.current().isSome() &&
            ownerHandoff.current().getOrThrow().identity == this.handoffIdentity()) {
            ownerHandoff.retire("caret_mutation_no_owner_receipt")
        }
        this.endDispatch()
        let retained = this.containsVisualHead(sequence)
        let arrivingIntent = if (kind == 35u32) {
            internalRendererFormEventText(lifetime.sessionToken)
        } else {
            ""
        }
        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
            let headSeq = this.visualHeadSequenceOr(UInt64.Max)
            println(
                "CJGUI_CARET_FINISH kind=${kind} " +
                    "intent=[${arrivingIntent}] seq=${sequence} " +
                    "prev=${previousSequence} head=${headSeq} " +
                    "retained=${retained} " +
                    "restoreId=${this.restoreRequestId()} hasInput=${this.prefix().isSome()}")
        }
        if (!retained && !this.editApplied() && !sourceClick && this.restoreRequestId() < 0 && this.prefix().isSome()) {
            let _ = this.finish(3u32, ownerHandoff)
        }
    }

    func beginDispatch(event: InternalRendererPumpResult, owner: CjguiTextSession): Unit {
        macCaretInput = Some(InternalRendererInputProvenance(event.inputSessionGeneration,
            event.inputSequence, event.inputPreviousSequence, event.eventKind))
        macCaretInputTicket = Some(owner.freezeSelectionTicket())
        macCaretInitialEditSeq = owner.currentEditSeq()
        macCaretDispatchActive = true
        macCaretOwnerReceiptPolicy = false
        macCaretDeclaredBusinessRevision = -1
        macCaretEditApplied = false
        macCaretOwnerHandoffId = 0u64
    }

    func endDispatch(): Unit { macCaretDispatchActive = false }
    func isDispatching(): Bool { return macCaretDispatchActive }
    func prefix(): ?InternalRendererInputProvenance { return macCaretInput }
    func sourceTicket(): ?CjguiTextSelectionTicket { return macCaretInputTicket }
    func editApplied(): Bool { return macCaretEditApplied }
    func restoreRequestId(): Int64 { return macCaretRestoreId }
    func heldOwnerReceipt(): ?CjguiHeldCaretOwnerReceipt { return heldCaretOwnerReceipt }
    func handoffIdentity(): UInt64 { return macCaretOwnerHandoffId }
    func completionTransferId(): UInt64 { return macCaretCompletionTransfer }
    func confirmationStatus(): Int32 { return macCaretConfirmationStatus }
    func requiresOwnerCommandReceipt(): Bool { return macCaretOwnerReceiptPolicy }
    func declaredBusinessRevision(): Int64 { return macCaretDeclaredBusinessRevision }
    func associateHandoff(identity: UInt64): Unit { macCaretOwnerHandoffId = identity }
    func associateRestore(id: Int64): Unit { macCaretRestoreId = id }
    func retainCompletionTransfer(id: UInt64): Unit { macCaretCompletionTransfer = id }

    func requireOwnerCommandReceipt(revision: Int64): Unit {
        macCaretOwnerReceiptPolicy = true
        macCaretDeclaredBusinessRevision = revision
    }

    func holdOwnerReceipt(receipt: CjguiHeldCaretOwnerReceipt, applied: Bool): Unit {
        heldCaretOwnerReceipt = Some(receipt)
        macCaretEditApplied = applied
    }

    func rememberRetiredRecovery(owner: CjguiTextSession): Unit {
        if (owner.hasCaretRecovery()) { retiredCaretRecoverySessions.add(owner) }
    }

    func pendingVisualIntent(): ?CjguiVisualInputIntent { return visualInputQueue.pending() }
    func containsVisualHead(sequence: UInt64): Bool { return visualInputQueue.containsHead(sequence) }
    func visualHeadSequenceOr(missing: UInt64): UInt64 { return visualInputQueue.headSequenceOr(missing) }
    func bindVisualTransfer(sequence: UInt64, transfer: UInt64): Bool { return visualInputQueue.bindTransfer(sequence, transfer) }

    func associateNativeVisualTransfer(sequence: UInt64, previousSequence: UInt64,
        generation: UInt64, transfer: UInt64): Unit {
        visualInputQueue.associateNativeTransfer(sequence, previousSequence, generation, transfer)
    }

    func retainInstalledIntent(proof: CjguiInstalledTextIntentProof, preferredX: Float64): Bool {
        return visualInputQueue.retainInstalled(proof, preferredX)
    }

    private func clearTerminalPrefix(): Unit {
        macCaretInput = None
        macCaretInputTicket = None
        macCaretInitialEditSeq = -1
        macCaretRestoreId = -1
        macCaretEditApplied = false
        macCaretOwnerHandoffId = 0u64
        macCaretCompletionTransfer = 0u64
        heldCaretOwnerReceipt = None
    }

    func recordAppliedEdit(ownerHandoff: CjguiWindowOwnerHandoff, observer: CjguiWindowCandidateObserver,
        counters: CjguiWindowTextSessionCounters): Bool {
        let sessionToken = lifetime.sessionToken
        let ownedTextSession = textBinding.session
        if (macCaretEditApplied) { return true }
        let input = match (macCaretInput) { case Some(value) => value; case None => return false }
        if (input.eventKind != 35u32) { return false }
        let before = match (macCaretInputTicket) { case Some(value) => value; case None => return false }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
        let applied = match (session.internalLatestAppliedEdit()) {
            case Some(value) => value
            case None =>
                if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                    println("CJGUI_CARET_EDIT_RESULT seq=${input.sequence} reason=receipt_absent " +
                        "initial_edit_seq=${macCaretInitialEditSeq} current_edit_seq=${session.currentEditSeq()} " +
                        "before=${before.contentVersion} owner=${session.contentVersion()}")
                }
                return false
        }
        if (!session.isBound() || applied.contextEpoch != before.contextEpoch ||
            applied.contextEpoch != session.contextEpochValue() || !applied.accepted || applied.ticket < 0 ||
            macCaretInitialEditSeq < 0 || macCaretInitialEditSeq == Int64.Max ||
            applied.seq != macCaretInitialEditSeq + 1 || applied.seq != session.currentEditSeq() ||
            before.contentVersion == Int64.Max || applied.versionAfter != before.contentVersion + 1 ||
            applied.versionAfter != session.contentVersion()) {
            if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                println("CJGUI_CARET_EDIT_RESULT seq=${input.sequence} reason=receipt_constraints " +
                    "bound=${session.isBound()} initial_edit_seq=${macCaretInitialEditSeq} " +
                    "applied_seq=${applied.seq} current_edit_seq=${session.currentEditSeq()} " +
                    "before=${before.contentVersion} source_before=${before.sourceVersion} " +
                    "after=${applied.versionAfter} owner=${session.contentVersion()} accepted=${applied.accepted} " +
                    "ticket=${applied.ticket} before_context=${before.contextEpoch} " +
                    "applied_context=${applied.contextEpoch} current_context=${session.contextEpochValue()}")
            }
            return false
        }
        let status = internalRendererMarkCaretEditApplied(sessionToken, input,
            before.contentVersion, applied.versionAfter, applied.contextEpoch, instanceToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            nativeOutcome.recordFailure("caret_edit_result:${status}")
            if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                println("CJGUI_CARET_EDIT_RESULT seq=${input.sequence} reason=native_receipt status=${status} " +
                    "before=${before.contentVersion} after=${applied.versionAfter}")
            }
            return false
        }
        macCaretEditApplied = true
        let handoffIdentity = macCaretOwnerHandoffId
        counters.noteDecision(applied)
        if (handoffIdentity != 0u64) {
            let selected = session.sourceSelectionSnapshot()
            if (let Some(sealed) <- ownerHandoff.seal(handoffIdentity, selected, applied.ticket)) {
                observer.armOwnerCandidateFailureTrace(sealed, selected.getOrThrow())
            }
        }
        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
            println(
                "CJGUI_CARET_EDIT_RESULT seq=${input.sequence} reason=applied " +
                    "before=${before.contentVersion} after=${applied.versionAfter} ticket=${applied.ticket}")
        }
        return true
    }

    func collectRecovery(): Bool {
        let sessionToken = lifetime.sessionToken
        let ownedTextSession = textBinding.session
        var count: Int64 = 0
        while (count < 64) {
            let (status, next) = internalRendererPeekCaretRecovery(sessionToken)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                nativeOutcome.recordFailure("input_recovery_read_failed:${status}")
                return false
            }
            let recovery = match (next) {
                case Some(value) => value;
                case None => return true
            }
            let owner = match (ownedTextSession) {
                case Some(value) => value
                case None =>
                    nativeOutcome.recordFailure("input_recovery_binding_absent")
                    return false
            }
            if (!owner.retainCaretRecovery(recovery)) {
                nativeOutcome.recordFailure("input_recovery_handoff_pending")
                return false
            }
            count += 1
        }
        let (status, tail) = internalRendererPeekCaretRecovery(sessionToken)
        return status == CJGUI_INTERNAL_RENDERER_OK && tail.isNone()
    }

    func acknowledgeRecovery(ownedTextSession: ?CjguiTextSession, draftId: Int64): Bool {
        if (let Some(owner) <- ownedTextSession) {
            if (owner.handoffCaretRecovery(draftId)) {
                return true
            }
        }
        var index: Int64 = 0
        while (index < retiredCaretRecoverySessions.size) {
            let owner = retiredCaretRecoverySessions[index]
            if (owner.handoffCaretRecovery(draftId)) {
                if (!owner.hasCaretRecovery()) {
                    retiredCaretRecoverySessions.remove(at: index)
                }
                return true
            }
            index += 1
        }
        return false
    }

    func retiredRecoveryDrafts(): Array<CjguiTextSessionRecoveryDraft> {
        let result = ArrayList<CjguiTextSessionRecoveryDraft>()
        for (owner in retiredCaretRecoverySessions) {
            result.add(all: owner.recoveryDraftsValue())
        }
        return result.toArray()
    }

    func hasUnclaimedRecovery(ownedTextSession: ?CjguiTextSession): Bool {
        if (let Some(owner) <- ownedTextSession) {
            if (owner.hasCaretRecovery()) {
                return true
            }
        }
        return !retiredCaretRecoverySessions.isEmpty()
    }

    func finish(outcome: UInt32, ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        let sessionToken = lifetime.sessionToken
        let ownedTextSession = textBinding.session
        let textSessionBindingEpoch = textBinding.nativeEpoch
        // Only an explicit native PENDING can retain a confirmation. Missing
        // receipts, retired prefixes and proof mismatches are refusals.
        macCaretConfirmationStatus = CJGUI_INTERNAL_RENDERER_SCENE_STALE
        let input = match (macCaretInput) {
            case Some(value) => value;
            case None => return true
        }
        if (internalRendererCaretInputWasRetired(sessionToken, input)) {
            // Native already terminated this exact prefix. Preserve the owner
            // transaction and recover held drafts, then retire confirmation
            // bookkeeping; never turn cancellation into a successful ACK.
            nativeOutcome.recordFailure("caret_input_native_retired:${input.sequence}")
            cjguiTraceCaretInputSettlement(
                "CJGUI_CARET_CONFIRMATION_TERMINAL seq=${input.sequence} previous=${input.previousSequence} " +
                    "owner_applied=${macCaretEditApplied} settled=false owner_reapplied=false")
            clearTerminalPrefix()
            ownerHandoff.retire("native_prefix_retired")
            let _ = this.collectRecovery()
            return false
        }
        // Discriminating record for "a delete lands one navigation behind": name
        // the outcome and the caret sequence at every finish, because the abort
        // (outcome 3) can be issued from several sites.
        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
            println("CJGUI_CARET_FINISH_IN outcome=${outcome} seq=${input.sequence} " +
                "prev=${input.previousSequence} restoreId=${macCaretRestoreId}")
        }
        var receipt: ?CjguiInternalInstalledRangeReceipt = None
        if (outcome != 3u32) {
            let session = match (ownedTextSession) {
                case Some(value) => value;
                case None => return false
            }
            if (outcome == 2u32) {
                let ticket = match (macCaretInputTicket) {
                    case Some(value) => value;
                    case None => return false
                }
                if (!session.selectionTicketMatches(ticket)) {
                    return false
                }
            }
            var nonce = match (transfer.active()) {
                case Some(context) => if (context.active) { context.candidate.transferId } else { 0u64 }
                case None => 0u64
            }
            if (nonce == 0u64) {
                if (let Some(source) <- session.freezeInstalledSelectionSource(UInt64(instanceToken),
                    textSessionBindingEpoch)) {
                    nonce = source.basis.nonce
                }
            }
            if (nonce != 0u64) {
                receipt = internalRendererActiveInstalledRangeReceipt(sessionToken, nonce)
            }
            let actual = match (receipt) {
                case Some(value) => value;
                case None => return false
            }
            if (actual.rendererSessionGeneration != input.sessionGeneration || actual.windowInstanceToken != UInt64(instanceToken) ||
                actual.contextEpoch != UInt64(session.contextEpochValue()) || actual.acceptedVersion !=
                session.contentVersion()) {
                return false
            }
        }
        let status = internalRendererFinishCaretInput(sessionToken, input, outcome, receipt)
        macCaretConfirmationStatus = status
        if (status == CJGUI_INTERNAL_RENDERER_OK || outcome == 3u32) {
            clearTerminalPrefix()
        }
        if (outcome == 3u32 && !this.collectRecovery()) {
            return false
        }
        return status == CJGUI_INTERNAL_RENDERER_OK
    }

    func performRetainedMutation(sequence: UInt64, mutation: () -> Unit,
        ownerHandoff: CjguiWindowOwnerHandoff, observer: CjguiWindowCandidateObserver,
        counters: CjguiWindowTextSessionCounters, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        let head = match (visualInputQueue.pending()) { case Some(v) => v; case None => return false }
        if (head.sequence != sequence || head.installedSource.isNone() ||
            !this.visualHeadIsCurrent(ownerHandoff)) { return false }
        macCaretDispatchActive = true
        try {
            mutation()
            if (this.recordAppliedEdit(ownerHandoff, observer, counters)) {
                visualInputQueue.pop()
                projectionRefresh.request()
                return true
            }
            return this.settleVisual(sequence, CjguiVisualInputIntentOutcome.AtBoundary, None, -1.0, ownerHandoff)
        } finally { macCaretDispatchActive = false }
    }

    func beginDeferredTextInput(): ?CjguiDeferredTextInputDraft {
        if (this.installedCompletion().isNone()) { return None }
        return internalRendererDeferredTextDraft(lifetime.sessionToken, textBinding.nativeEpoch, 0u32, 0u64, Array<UInt8>())[1]
    }

    func deferredTextInput(identity: UInt64, detach!: Bool = false): ?CjguiDeferredTextInputDraft {
        return internalRendererDeferredTextDraft(lifetime.sessionToken, textBinding.nativeEpoch,
            if (detach) { 3u32 } else { 1u32 }, identity, Array<UInt8>(8192, repeat: 0u8))[1]
    }

    func submitDeferredTextInput(identity: UInt64, successorTransfer: UInt64, ownerHandoff: CjguiWindowOwnerHandoff,
        initialTextFocus: CjguiWindowInitialTextFocus): Bool {
        if (ownerHandoff.installationPending(initialTextFocus) || lifetime.closeStopsNewOwnerWork()) { return false }
        if (successorTransfer != 0u64) {
            let current = match (this.installedCompletion()) { case Some(value) => value; case None => return false }
            if (current.transferId != successorTransfer) { return false }
        }
        return internalRendererDeferredTextDraft(lifetime.sessionToken, textBinding.nativeEpoch,
            2u32, identity, Array<UInt8>(), successorTransfer: successorTransfer)[0] == CJGUI_INTERNAL_RENDERER_OK
    }

    func clearDetachedTextInput(identity: UInt64): Bool {
        return internalRendererDeferredTextDraft(lifetime.sessionToken, textBinding.nativeEpoch,
            4u32, identity, Array<UInt8>())[0] == CJGUI_INTERNAL_RENDERER_OK
    }

    private func installedCompletion(): ?CjguiInstalledSelectionCompletion {
        return completionPublication.installedSelectionCompletion(textBinding, lifetime, transfer)
    }

    private func ticketMatches(ticket: CjguiAcceptedSelectionTicket): Bool {
        return transfer.acceptedSelectionTicketRefusal(textBinding, scenes, ticket).size == 0
    }

    private func currentSourceChoice(): ?CjguiSourceSelectionSnapshot {
        return match (textBinding.session) { case Some(owner) => owner.sourceSelectionSnapshot(); case None => None }
    }

    func publishResidentTextSource(source: ?CjguiResidentInstalledSelectionSource): Unit {
        residentInstalledSelectionSource = source
    }

    func retireResidentTextSource(): Unit {
        residentInstalledSelectionSource = None
    }

    private func residentInstalledSelectionSourceIsCurrent(): Bool {
        let resident = match (residentInstalledSelectionSource) { case Some(value) => value; case None => return false }
        let completion = this.installedCompletion()
        return cjguiResidentInstalledSelectionSourceIsCurrent(resident, completion, textBinding.nativeEpoch,
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind, instanceToken)
    }

    func residentSourceForCandidate(candidate: CjguiComposableUiPreparedCandidate,
        ownerHandoff: CjguiWindowOwnerHandoff, scrollState: CjguiWindowScrollState):
        ?CjguiResidentInstalledSelectionSource {
        if (!internalRendererResidentTextSourceSupported() ||
            candidate.bindingEpoch != textBinding.nativeEpoch || ownerHandoff.current().isSome() || this.editApplied()) {
            return None
        }
        let completed = match (this.installedCompletion()) { case Some(value) => value; case None => return None }
        let proof = match (transfer.active()) { case Some(value) => value; case None => return None }
        if (!proof.active || completed.transferId != proof.candidate.transferId ||
            completed.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            completed.targetNodeId != projectedFocus.nodeId || completed.targetResourceId != projectedFocus.resourceId ||
            completed.targetNodeKind != projectedFocus.nodeKind || completed.targetBindingEpoch != candidate.bindingEpoch ||
            completed.targetProxyGeneration != proof.receipt.proxyGeneration ||
            completed.targetSelectionRevision != proof.receipt.selectionRevision ||
            candidate.paintScene.nodeForId(completed.targetNodeId).nodeId >= 0) { return None }
        let oldResident: ?CjguiResidentInstalledSelectionSource = if (this.residentInstalledSelectionSourceIsCurrent()) {
            residentInstalledSelectionSource
        } else { None }
        return cjguiResolveResidentSourceLayout(candidate, completed, oldResident, instanceToken, scrollState)
    }

    func residentSourceCandidateStillCurrent(candidate: CjguiComposableUiPreparedCandidate): Bool {
        let resident = match (candidate.residentSource) { case Some(value) => value; case None => return true }
        return cjguiResidentSourceCandidateStillCurrent(resident, this.installedCompletion(),
            candidate.bindingEpoch, candidate.residentSourceGeneration, projectedFocus.nodeId, projectedFocus.resourceId,
            projectedFocus.nodeKind)
    }

    func hasParkedOwnerTextFocus(ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        // Presentation fragments legitimately carry resourceId=-1. The native
        // query checks the exact installed identity and actual first responder;
        // a numeric resource sign is not an input ownership test.
        if (projectedFocus.nodeId <= 0 || projectedFocus.nodeKind < 0 ||
            (!this.editApplied() && ownerHandoff.current().isNone() &&
                !this.residentInstalledSelectionSourceIsCurrent())) { return false }
        let session = match (textBinding.session) { case Some(value) => value; case None => return false }
        if (!session.isBound() || session.boundNode() != textBinding.surface.nodeId) { return false }
        return internalRendererHasParkedTextFocus(lifetime.sessionToken, instanceToken, session.contextEpochValue(),
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    func captureResidentTextIntent(event: InternalRendererPumpResult): ?CjguiInstalledTextIntentProof {
        if (!this.residentInstalledSelectionSourceIsCurrent()) { return None }
        let completed = residentInstalledSelectionSource.getOrThrow().completed
        let input = match (this.prefix()) { case Some(v) => v; case None => return None }
        let owner = match (textBinding.session) { case Some(v) => v; case None => return None }
        let selected = match (owner.sourceSelectionSnapshot()) { case Some(v) => v; case None => return None }
        let context = match (transfer.active()) { case Some(v) => v; case None => return None }
        let (status, meta, body) = internalRendererResidentCaretSource(lifetime.sessionToken, input, completed.targetBody.size)
        if (status != CJGUI_INTERNAL_RENDERER_OK || !context.active ||
            !cjguiSameSourceChoice(selected, completed.sourceSelection) ||
            completed.targetBindingEpoch != textBinding.nativeEpoch ||
            !owner.selectionTicketMatches(completed.semantic) ||
            context.candidate.transferId != completed.transferId ||
            context.receipt.proxyGeneration != completed.targetProxyGeneration ||
            context.receipt.selectionRevision != completed.targetSelectionRevision ||
            body != completed.targetBody || body != context.currentTargetBody ||
            UInt64(meta[0]) != input.sessionGeneration || UInt64(meta[1]) != input.sequence ||
            UInt64(meta[2]) != input.previousSequence || UInt64(meta[3]) != completed.transferId ||
            UInt64(meta[4]) != completed.targetProxyGeneration ||
            UInt64(meta[5]) != completed.windowInstanceToken || meta[6] != completed.semantic.contextEpoch ||
            UInt64(meta[7]) != completed.targetBindingEpoch || UInt64(meta[8]) != completed.targetSelectionRevision ||
            meta[9] != selected.version || meta[11] != completed.targetSceneVersion ||
            meta[12] != completed.targetNodeId || meta[13] != completed.targetResourceId ||
            meta[14] != completed.targetNodeKind || meta[15] != completed.targetSelectionStart16 ||
            meta[16] != completed.targetSelectionEnd16 ||
            Int64(event.nodeId) != completed.targetNodeId || event.resourceId != completed.targetResourceId ||
            Int64(event.nodeKind) != completed.targetNodeKind || Int64(event.projectionVersion) != completed.targetSceneVersion) {
            return None
        }
        return Some(CjguiInstalledTextIntentProof(completed, input,
            internalRendererFormEventText(lifetime.sessionToken), Int64(event.modifierFlags), meta))
    }

    // An accepted global choice may move to another SourceMap fragment while
    // its original navigation is still pending. This is not that key's result.
    func retainedCaretProjectionInput(projected: CjguiComposableUiCandidateSelectionProjection,
        source: CjguiInstalledSelectionCompletion, ownerHandoff: CjguiWindowOwnerHandoff): ?InternalRendererInputProvenance {
        if (this.editApplied() || ownerHandoff.current().isSome()) { return None }
        return cjguiCandidateRetainedCaretProjectionInput(projected, source, this.prefix(),
            this.pendingVisualIntent(), lifetime.sessionToken)
    }

    func residentTextIntentIsCurrent(proof: CjguiInstalledTextIntentProof): Bool {
        return cjguiResidentTextIntentIsCurrent(proof, this.prefix(), textBinding.session, lifetime.sessionToken)
    }

    func retainVisualIntent(inputSequence: UInt64, previousInputSequence: UInt64,
        rendererSessionGeneration: UInt64, sourceTicket: CjguiAcceptedSelectionTicket,
        direction: String, shift: Bool, preferredX: Float64, transferId: UInt64): Bool {
        let isWindowOpen = lifetime.isOpen
        let sessionToken = lifetime.sessionToken
        if (!isWindowOpen || (direction != "up" && direction != "down" && direction != "left" && direction != "right") ||
            inputSequence == 0u64 || rendererSessionGeneration == 0u64 ||
            previousInputSequence == UInt64.Max || previousInputSequence + 1u64 != inputSequence ||
            !this.ticketMatches(sourceTicket)) { return false }
        let (liveGeneration, _) = internalRendererCoordinateLifetime(sessionToken)
        if (liveGeneration != rendererSessionGeneration) { return false }
        return visualInputQueue.retain(inputSequence, previousInputSequence, rendererSessionGeneration,
            sourceTicket, direction, shift, preferredX, transferId,
            { => this.currentSourceChoice() })
    }

    func visualHeadIsCurrent(ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        let isWindowOpen = lifetime.isOpen
        let sessionToken = lifetime.sessionToken
        if (!isWindowOpen || visualInputQueue.isEmpty() ||
            visualInputQueue.rendererGeneration() == 0u64) { return false }
        let head = visualInputQueue.pending().getOrThrow()
        let (liveGeneration, _) = internalRendererCoordinateLifetime(sessionToken)
        if (head.rendererSessionGeneration != visualInputQueue.rendererGeneration() ||
            liveGeneration != visualInputQueue.rendererGeneration() ||
            (if (let Some(proof) <- head.installedSource) { !this.residentTextIntentIsCurrent(proof) }
             else { !this.ticketMatches(head.sourceTicket) })) {
            let _ = this.finish(3u32, ownerHandoff)
            visualInputQueue.clear()
            return false
        }
        return true
    }

    func retainedVisualRequestMatches(sequence: UInt64, ticket: CjguiAcceptedSelectionTicket): Bool {
        let ownedTextSession = textBinding.session
        let sessionToken = lifetime.sessionToken
        let input = match (macCaretInput) { case Some(v) => v; case None => return false }
        let head = match (visualInputQueue.pending()) { case Some(v) => v; case None => return false }
        let frozen = match (head.sourceChoice) { case Some(v) => v; case None => return false }
        let owner = match (ownedTextSession) { case Some(v) => v; case None => return false }
        let current = match (owner.sourceSelectionSnapshot()) { case Some(v) => v; case None => return false }
        let original = match (macCaretInputTicket) { case Some(v) => v; case None => return false }
        let (generation, _) = internalRendererCoordinateLifetime(sessionToken)
        if (head.installedSource.isSome() && !this.residentTextIntentIsCurrent(head.installedSource.getOrThrow())) { return false }
        return sequence != 0u64 && input.eventKind == 35u32 && head.sequence == sequence &&
            input.sequence == sequence && input.previousSequence == head.previousSequence &&
            input.sessionGeneration == head.rendererSessionGeneration && generation == input.sessionGeneration &&
            generation == visualInputQueue.rendererGeneration() && head.confirmationSource.isNone() &&
            original.contextEpoch == ticket.semantic.contextEpoch &&
            original.contentVersion == ticket.semantic.contentVersion && original.sourceVersion == ticket.semantic.sourceVersion &&
            original.selectionRevision == ticket.semantic.selectionRevision &&
            frozen.documentId == current.documentId && frozen.sessionEpoch == current.sessionEpoch &&
            frozen.viewGeneration == current.viewGeneration && frozen.version == current.version &&
            frozen.revision == current.revision && frozen.anchorByte == current.anchorByte && frozen.focusByte == current.focusByte &&
            !internalRendererCaretInputWasRetired(sessionToken, input)
    }

    func visualConfirmationPending(sequence: UInt64): Bool {
        let head = match (visualInputQueue.pending()) { case Some(v) => v; case None => return false }
        return head.sequence == sequence && head.confirmationSource.isSome() &&
            head.transferId != 0u64 && head.transferId == macCaretCompletionTransfer
    }

    func holdVisualConfirmation(sequence: UInt64, ticket: CjguiAcceptedSelectionTicket, preferred: Float64): Bool {
        if (macCaretConfirmationStatus != CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) { return false }
        let head = match (visualInputQueue.pending()) { case Some(v) => v; case None => return false }
        let input = match (macCaretInput) { case Some(v) => v; case None => return false }
        let completed = match (this.installedCompletion()) { case Some(v) => v; case None => return false }
        if (head.sequence != sequence || input.sequence != sequence ||
            input.previousSequence != head.previousSequence || input.sessionGeneration != head.rendererSessionGeneration ||
            completed.transferId == 0u64 || completed.targetNodeId != ticket.nodeId ||
            completed.targetBindingEpoch != ticket.bindingEpoch ||
            completed.semantic.contentVersion != ticket.semantic.contentVersion ||
            completed.semantic.selectionRevision != ticket.semantic.selectionRevision ||
            !this.ticketMatches(ticket)) { return false }
        macCaretCompletionTransfer = completed.transferId
        visualInputQueue.confirmHead(ticket, completed.transferId, preferred)
        nativeOutcome.recordFailure("caret_candidate_completion_ack_pending")
        cjguiTraceCaretInputSettlement("CJGUI_CARET_CONFIRMATION_PENDING sequence=${sequence} transfer=${completed.transferId} owner_reapplied=false")
        return true
    }

    func settleVisual(sequence: UInt64, outcome: CjguiVisualInputIntentOutcome,
        acceptedSource: ?CjguiAcceptedSelectionTicket, acceptedPreferredX: Float64,
        ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        if (visualInputQueue.isEmpty() || visualInputQueue.rendererGeneration() == 0u64) { return false }
        let head = visualInputQueue.pending().getOrThrow()
        if (head.sequence != sequence || head.rendererSessionGeneration != visualInputQueue.rendererGeneration()) {
            return false
        }
        let isCommitted = match (outcome) {
            case CjguiVisualInputIntentOutcome.Committed => true
            case _ => false
        }
        let isAborted = match (outcome) {
            case CjguiVisualInputIntentOutcome.Aborted => true
            case _ => false
        }
        if (isCommitted) {
            if (let Some(ticket) <- acceptedSource) {
                if (!this.ticketMatches(ticket)) { return false }
            } else { return false
            }
        }
        if (macCaretInput.isSome() && macCaretInput.getOrThrow().sequence == sequence) {
            if (!this.finish(if (isCommitted) {
                1u32
            } else {
                if (isAborted) {
                    3u32
                } else {
                    2u32
                }
            }, ownerHandoff)) {
                if (isCommitted && this.holdVisualConfirmation(sequence,
                    acceptedSource.getOrThrow(), acceptedPreferredX)) { return false }
                let _ = this.finish(3u32, ownerHandoff)
                return false
            }
        }
        return visualInputQueue.settle(sequence, isCommitted, isAborted, acceptedSource, acceptedPreferredX,
            { => this.currentSourceChoice() })
    }

    func retryCandidateCompletion(ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        let handoffPending = ownerHandoff.current().isSome()
        if (macCaretCompletionTransfer == 0u64) {
            return true
        }
        if (handoffPending) {
            return true
        }
        let completed = this.installedCompletion()
        if (completed.isNone() || completed.getOrThrow().transferId != macCaretCompletionTransfer) {
            nativeOutcome.recordFailure("caret_candidate_completion_superseded")
            return this.finish(3u32, ownerHandoff)
        }
        // This is the original physical selector's acknowledgement after the
        // actual B and participant map commit. The owner operation is final.
        let originalSequence = match (macCaretInput) { case Some(v) => v.sequence; case None => 0u64 }
        let head = visualInputQueue.pending()
        let settled = this.finish(1u32, ownerHandoff)
        if (!settled) {
            let status = macCaretConfirmationStatus
            if (status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
                nativeOutcome.recordFailure("caret_candidate_completion_ack_pending")
            } else {
                // B's owner decision remains final. Retire only this refused
                // original prefix and hand its held payloads to recovery.
                let _ = this.finish(3u32, ownerHandoff)
                if (head.isSome() && head.getOrThrow().sequence == originalSequence) {
                    let _ = this.settleVisual(originalSequence, CjguiVisualInputIntentOutcome.Aborted, None, -1.0, ownerHandoff)
                }
                nativeOutcome.recordFailure("caret_candidate_completion_rejected:${status}")
            }
        } else if (let Some(value) <- head) {
            if (value.sequence == originalSequence && value.confirmationSource.isSome()) {
                if (!this.settleVisual(originalSequence, CjguiVisualInputIntentOutcome.Committed,
                    value.confirmationSource, value.confirmationPreferredX, ownerHandoff)) {
                    let _ = this.settleVisual(originalSequence, CjguiVisualInputIntentOutcome.Aborted, None, -1.0, ownerHandoff)
                    nativeOutcome.recordFailure("caret_confirmation_choice_superseded")
                }
            }
        }
        return settled
    }

    func retryOwnerReceipt(ownerHandoff: CjguiWindowOwnerHandoff,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        let sessionToken = lifetime.sessionToken
        let ownedTextSession = textBinding.session
        let held = match (heldCaretOwnerReceipt) {
            case Some(value) => value;
            case None => return true
        }
        let input = match (macCaretInput) {
            case Some(value) => value;
            case None => return false
        }
        let session = match (ownedTextSession) {
            case Some(value) => value;
            case None => return false
        }
        if (input.sessionGeneration != held.input.sessionGeneration || input.sequence != held.input.sequence ||
            input.previousSequence != held.input.previousSequence || input.eventKind != held.input.eventKind ||
            !session.isBound() || session.contextEpochValue() != held.before.contextEpoch || session.contentVersion() != held
            .afterVersion || !session.selectionTicketMatches(held.target)) {
            nativeOutcome.recordFailure("caret_history_receipt_superseded")
            let _ = this.finish(3u32, ownerHandoff)
            return false
        }
        let status = if (let Some(receipt) <- held.ownerCommandReceipt) {
            internalRendererAcceptOwnerCommandReceipt(sessionToken, receipt)
        } else {
            internalRendererMarkCaretEditApplied(sessionToken, held.input, held.before.contentVersion,
                held.afterVersion, held.before.contextEpoch, instanceToken)
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            nativeOutcome.recordFailure("caret_history_receipt_ack:${status}")
            cjguiTraceCaretInputSettlement("CJGUI_CARET_HISTORY_ACK_PENDING seq=${held.input.sequence} " +
                "before=${held.before.contentVersion} after=${held.afterVersion} status=${status} owner_reapplied=false")
            return false
        }
        if (let Some(receipt) <- held.ownerCommandReceipt) {
            ownerHandoff.acknowledgeCommandReceipt(receipt.handoffIdentity)
            releaseOwnerAcceptedInput()
            if (!receipt.applied) {
                if (let Some(unchanged) <- this.installedCompletion()) { ownerHandoff.complete(unchanged, held.target) }
            }
        }
        heldCaretOwnerReceipt = None
        cjguiTraceCaretInputSettlement("CJGUI_CARET_HISTORY_ACK_CONFIRMED seq=${held.input.sequence} " +
            "before=${held.before.contentVersion} after=${held.afterVersion} owner_reapplied=false")
        if (cjguiOwnedSelectionRestoreRequired(textBinding.surface.nodeKind, textBinding.presentation.nodeId)) {
            let _ = (selectionRestoration.enqueueOwned(false, traceOrigin: "owner_receipt") >= 0)
        }
        projectionRefresh.request()
        return true
    }

    private func releaseOwnerAcceptedInput(): Unit {
        clearTerminalPrefix()
        macCaretOwnerReceiptPolicy = false
        macCaretDeclaredBusinessRevision = -1
    }

    func finishAfterRestore(id: Int64, reason: String, preserveCaretInput: Bool,
        ownerHandoff: CjguiWindowOwnerHandoff): Unit {
        let originalSequence = match (this.prefix()) { case Some(v) => v.sequence; case None => 0u64 }
        // The publication may have retained this exact B's confirmation. Leave
        // that ACK and FIFO retirement together in the existing retry entry.
        if (this.restoreRequestId() == id && !preserveCaretInput &&
            !this.visualConfirmationPending(originalSequence)) {
            if (!this.finish(if (reason == "installed") {
                1u32
            } else {
                3u32
            }, ownerHandoff)) {
                let sequence = match (this.prefix()) { case Some(v) => v.sequence; case None => 0u64 }
                let completed = this.installedCompletion()
                let ticket: ?CjguiAcceptedSelectionTicket = if (completed.isSome()) {
                    transfer.freezeAcceptedSelection(textBinding, scenes, completed.getOrThrow().targetNodeId)
                } else { None }
                let pendingAck = reason == "installed" && ticket.isSome() &&
                    this.holdVisualConfirmation(sequence, ticket.getOrThrow(), -1.0)
                if (!pendingAck) { let _ = this.finish(3u32, ownerHandoff) }
            }
        }
    }
}

func cjguiTraceCaretInputSettlement(message: String): Unit {
    if (match (getVariable("CJGUI_TRACE_IME_PUMP")) {
        case Some(v) => v == "1"
        case None => false
    }) {
        getStdOut().writeln(message)
    }
}
