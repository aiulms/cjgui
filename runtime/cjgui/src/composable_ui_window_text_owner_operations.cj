package cjgui

/// Runs a bound source owner's operation with the exact selection handoff and
/// native input receipt that protect the next mutation.
class CjguiWindowTextOwnerOperations {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let textBinding: CjguiWindowTextBinding
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let caretInput: CjguiWindowCaretInput
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let candidateObserver: CjguiWindowCandidateObserver
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let initialTextFocus: CjguiWindowInitialTextFocus
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let controller: CjguiComposableUiController

    init(nativeLifetime: CjguiWindowNativeLifetime, textBinding: CjguiWindowTextBinding,
        ownerHandoff: CjguiWindowOwnerHandoff, caretInput: CjguiWindowCaretInput,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle, candidateObserver: CjguiWindowCandidateObserver,
        projectionRefresh: CjguiWindowProjectionRefresh, initialTextFocus: CjguiWindowInitialTextFocus,
        textSelectionTransfer: CjguiWindowSelectionTransfer, candidateCancellation: CjguiWindowCandidateCancellation,
        nativeOutcome: CjguiWindowNativeOutcome, controller: CjguiComposableUiController) {
        this.nativeLifetime = nativeLifetime
        this.textBinding = textBinding
        this.ownerHandoff = ownerHandoff
        this.caretInput = caretInput
        this.selectionRestoration = selectionRestoration
        this.candidateObserver = candidateObserver
        this.projectionRefresh = projectionRefresh
        this.initialTextFocus = initialTextFocus
        this.textSelectionTransfer = textSelectionTransfer
        this.candidateCancellation = candidateCancellation
        this.nativeOutcome = nativeOutcome
        this.controller = controller
    }

    func selectionInstallationPending(): Bool {
        return ownerHandoff.installationPending(initialTextFocus)
    }

    func performTextOwnerSelectionChange(change: () -> (Bool, Int64, Int64),
        openingRecoveryDraft: UInt64): Bool {
        if (!internalRendererOwnerHandoffSupported() || textBinding.session.isNone()) {
            ownerHandoff.traceBoundary("unbound_direct", true)
            return change()[0]
        }
        if (textSelectionTransfer.installInProgress()) { ownerHandoff.traceBoundary("selection_commit_active", false); return false }
        if (nativeLifetime.closeStopsNewOwnerWork()) { ownerHandoff.traceBoundary("window_closing", false); return false }
        if (caretInput.isDispatching() && caretInput.prefix().isSome() && internalRendererOwnerHandoffSupported() &&
            caretInput.prefix().getOrThrow().eventKind == 34u32) {
            return this.performCaretOwnerSelectionChange(change)
        }
        if (!this.prepareOwnerSelectionChange()) { return false }
        let session = textBinding.session.getOrThrow()
        let before = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value;
            case None => ownerHandoff.traceBoundary("source_selection_unavailable", false); return false
        }
        let identity = match (ownerHandoff.beginSelectionChange(before)) {
            case CjguiOwnerChangeAdmission.Refused => return false
            case CjguiOwnerChangeAdmission.Uninstalled => return change()[0]
            case CjguiOwnerChangeAdmission.Prepared(value) => value
        }
        var returned = false
        try {
            ownerHandoff.traceBoundary("handoff_change", true)
            let outcome = change()
            returned = true
            return this.acceptOwnerSelectionChange(session, before, identity, openingRecoveryDraft, outcome)
        } finally {
            if (!returned) { ownerHandoff.retire("owner_operation_failed") }
        }
    }

    private func performCaretOwnerSelectionChange(change: () -> (Bool, Int64, Int64)): Bool {
        let input = caretInput.prefix().getOrThrow()
        let before = match (caretInput.sourceTicket()) { case Some(value) => value; case None => return false }
        let session = textBinding.session.getOrThrow()
        let receiptPolicy = caretInput.requiresOwnerCommandReceipt() && internalRendererOwnerCommandReceiptSupported()
        if (!input.isValidFor(34u32) || !session.selectionTicketMatches(before)) { return false }
        let source = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        let handoff = match (this.prepareCaretOwnerSelectionChange(input, session, source, receiptPolicy,
            candidateCancellation, nativeOutcome)) {
            case Some(value) => value
            case None => return false
        }
        let handoffIdentity = handoff.identity
        caretInput.associateHandoff(handoffIdentity)
        var returned = false
        try {
            let outcome = change()
            returned = true
            return this.acceptCaretOwnerSelectionChange(session, before, input, source, handoff,
                handoffIdentity, receiptPolicy, outcome, nativeOutcome, controller)
        } finally {
            if (!returned) {
                ownerHandoff.retire("owner_command_callback_exception")
                let _ = caretInput.finish(3u32, ownerHandoff)
                projectionRefresh.request(reason: "request_changed")
            }
        }
    }

    func prepareOwnerSelectionChange(): Bool {
        // Preserve an admitted original installation and its captured input/FIFO.
        // A completed recovery worker waits here; it cannot supersede startup focus.
        if (this.selectionInstallationPending()) {
            ownerHandoff.traceBoundary("original_install_or_input_pending", false)
            return false
        }
        if (!selectionRestoration.supersede()) {
            ownerHandoff.traceBoundary("pending_restore_retirement", false)
            return false
        }
        ownerHandoff.retire("new_owner_operation")
        if (caretInput.prefix().isSome()) { let _ = caretInput.finish(3u32, ownerHandoff) }
        return true
    }

    func prepareCaretOwnerSelectionChange(input: InternalRendererInputProvenance, session: CjguiTextSession,
        source: CjguiSourceSelectionSnapshot, receiptPolicy: Bool, candidateCancellation: CjguiWindowCandidateCancellation,
        nativeOutcome: CjguiWindowNativeOutcome): ?CjguiOwnerSelectionHandoff {
        if (receiptPolicy) {
            if (!cjguiOwnerCommandPredecessorRetired(ownerHandoff.current(), input.previousSequence, source,
                session.contextEpochValue(), textBinding.nativeEpoch, nativeLifetime.sessionToken)) { return None }
            if (!selectionRestoration.supersede(preserveOwnerHandoff: true, preserveCaretInput: true)) { return None }
            candidateCancellation.cancel("owner_command_supersedes_presentation")
        } else if (!selectionRestoration.supersede()) { return None }
        if (!ownerHandoff.begin(source, 0u64, input.sequence, CjguiOwnerHandoffPurpose.BodyMutation)) {
            nativeOutcome.recordFailure("caret_history_actual_A_unavailable_before_write")
            let _ = caretInput.finish(3u32, ownerHandoff)
            return None
        }
        let handoff = ownerHandoff.current().getOrThrow()
        return Some(handoff)
    }

    func preparePlainCaretMutation(nativeOutcome: CjguiWindowNativeOutcome): Bool {
        let before = textBinding.session.getOrThrow().sourceSelectionSnapshot()
        if (before.isNone() ||
            !ownerHandoff.begin(before.getOrThrow(), 0u64, caretInput.prefix().getOrThrow().sequence,
                CjguiOwnerHandoffPurpose.BodyMutation)) {
            nativeOutcome.recordFailure("caret_mutation_actual_A_unavailable_before_write")
            let _ = caretInput.finish(3u32, ownerHandoff)
            return false
        }
        // Keep the physical selector's actual A on its original native prefix.
        caretInput.associateHandoff(ownerHandoff.current().getOrThrow().identity)
        return true
    }

    func applyPlainKeyIntent(session: CjguiTextSession, plain: CjguiTextPlainIntent, titleKeyboardText: String,
        textSessionCounters: CjguiWindowTextSessionCounters, composition: CjguiWindowComposition,
        focusPublication: CjguiWindowFocusPublication): (CjguiPlainIntentOutcome, Bool) {
        let plainBinding = textBinding.nativeEpoch
        let plainSelectionBefore = session.freezeSelectionTicket()
        let plainSourceBefore = session.sourceSelectionSnapshot()
        let outcome = session.handlePlainIntent(plain)
        let plainSelectionChanged = outcome.handled && !outcome.wroteOwner &&
            cjguiPlainSelectionChangedInBinding(session, plainBinding, plainSelectionBefore, plainSourceBefore,
                textBinding.nativeEpoch, textBinding.surface.nodeId)
        // 票据先于 owner/恢复副作用计数；三类结果随后各记一次。
        textSessionCounters.recordDecisionTicket()
        if (outcome.wroteOwner) {
            // The old native proxy is retired through the same bounded
            // restore slot whether or not a caret prefix is installed.
            if (!caretInput.prefix().isSome() || caretInput.recordAppliedEdit(ownerHandoff, candidateObserver, textSessionCounters)) {
                let _ = selectionRestoration.enqueueOwned(false)
            } else {
                let _ = caretInput.finish(3u32, ownerHandoff)
            }
            textSessionCounters.noteAcceptedOutcome()
        } else if (outcome.handled) {
            textSessionCounters.noteZeroWriteOutcome()
        } else {
            textSessionCounters.noteRefusedOutcome()
        }
        composition.noteReason("plain_intent")
        cjguiPumpKeyTracePlainIntent(titleKeyboardText, outcome)
        if (outcome.handled && !outcome.wroteOwner) {
            // Push the accepted choice to the native proxy, then coalesce its projection.
            selectionRestoration.pushOwnedPlainSelectionToProxy(session, focusPublication, projectionRefresh)
        }
        return (outcome, plainSelectionChanged)
    }

    func performSourceSelectionMove(change: () -> Bool, clickSequence!: UInt64 = 0u64): Bool {
        if (!internalRendererOwnerHandoffSupported() || !nativeLifetime.isOpen ||
            textBinding.session.isNone() || nativeLifetime.closeStopsNewOwnerWork() ||
            ownerHandoff.installationPending(initialTextFocus, includeCaretPrefix: clickSequence == 0u64)) { return false }
        let session = textBinding.session.getOrThrow()
        let before = match (session.sourceSelectionSnapshot()) { case Some(v) => v; case None => return false }
        let context = session.contextEpochValue()
        if (!ownerHandoff.begin(before, 0u64, clickSequence,
            CjguiOwnerHandoffPurpose.SelectionOnly)) { return false }
        let identity = ownerHandoff.current().getOrThrow().identity
        var sealed = false
        try {
            if (!change()) { ownerHandoff.retire("selection_only_not_applied"); return false }
            let selected = match (session.sourceSelectionSnapshot()) {
                case Some(v) => v
                case None => ownerHandoff.retire("selection_only_target_missing"); return false
            }
            if (session.contextEpochValue() != context || session.contentVersion() != before.version ||
                !CjguiOwnerHandoffPurpose.SelectionOnly.acceptsTarget(before, selected)) {
                ownerHandoff.retire("selection_only_result_mismatch")
                return false
            }
            this.sealOwnerSelectionHandoff(identity, Some(selected), -1)
            sealed = cjguiOwnerHandoffSealed(ownerHandoff.current(), identity)
            if (sealed) {
                if (clickSequence != 0u64) { caretInput.associateHandoff(identity) }
                projectionRefresh.request()
            }
            return sealed
        } finally {
            if (!sealed && ownerHandoff.current().isSome() && ownerHandoff.current().getOrThrow().identity == identity) {
                ownerHandoff.retire("selection_only_operation_failed")
            }
        }
    }

    func sealOwnerSelectionHandoff(identity: UInt64, selected: ?CjguiSourceSelectionSnapshot, receipt: Int64): Unit {
        if (let Some(handoff) <- ownerHandoff.seal(identity, selected, receipt)) {
            candidateObserver.armOwnerCandidateFailureTrace(handoff, selected.getOrThrow())
        }
    }

    func finishPumpedInput(kind: UInt32, sequence: UInt64, previousSequence: UInt64,
        counters: CjguiWindowTextSessionCounters): Unit {
        if (caretInput.isDispatching()) {
            caretInput.finishPumpedDispatch(kind, sequence, previousSequence, ownerHandoff, candidateObserver, counters)
        }
    }

    func retryHeldCaretOwnerReceipt(): Bool {
        if (!caretInput.retryCandidateCompletion(ownerHandoff)) { return false }
        return caretInput.retryOwnerReceipt(ownerHandoff, selectionRestoration, projectionRefresh)
    }

    func acceptOwnerSelectionChange(session: CjguiTextSession, before: CjguiSourceSelectionSnapshot,
        identity: UInt64, openingRecoveryDraft: UInt64, outcome: (Bool, Int64, Int64)): Bool {
        let receipt = cjguiOwnerSelectionReceiptPlan(outcome[0], before.version, outcome[1], outcome[2])
        if (let Some(reason) <- receipt.retireReason) { ownerHandoff.retire(reason); return receipt.result }
        let _ = session.refreshMirror()
        let settlement = cjguiOwnerSelectionSettlement(session.sourceSelectionSnapshot(), outcome[2],
            openingRecoveryDraft, before)
        if (settlement.superseded) { ownerHandoff.retire("owner_result_superseded"); return true }
        if (settlement.draft) { let _ = internalRendererAssociateOpeningTextDraft(nativeLifetime.sessionToken, openingRecoveryDraft,
            identity, before.anchorByte, before.focusByte) }
        this.sealOwnerSelectionHandoff(identity, settlement.target, -1)
        if (cjguiOwnedSelectionRestoreRequired(textBinding.surface.nodeKind, textBinding.presentation.nodeId)) { let _ = selectionRestoration.enqueueOwned(false) }
        return true
    }

    func acceptCaretOwnerSelectionChange(session: CjguiTextSession, before: CjguiTextSelectionTicket,
        input: InternalRendererInputProvenance, source: CjguiSourceSelectionSnapshot,
        handoff: CjguiOwnerSelectionHandoff, handoffIdentity: UInt64, receiptPolicy: Bool, outcome: (Bool, Int64, Int64),
        nativeOutcome: CjguiWindowNativeOutcome, controller: CjguiComposableUiController): Bool {
        if (!outcome[0] && !receiptPolicy) {
            if (caretInput.finish(2u32, ownerHandoff)) { ownerHandoff.clearAfterBoundaryAcknowledgement() }
            else { ownerHandoff.retire("caret_history_no_change_unconfirmed") }
            return false
        }
        if (!cjguiCaretOwnerReceiptMatches(outcome[0], before.contentVersion, outcome[1], outcome[2])) {
            nativeOutcome.recordFailure("caret_history_owner_receipt_mismatch")
            ownerHandoff.retire("caret_history_owner_receipt_mismatch")
            let _ = caretInput.finish(3u32, ownerHandoff)
            projectionRefresh.request()
            return outcome[0]
        }
        let _ = session.refreshMirror()
        let selected = session.sourceSelectionSnapshot()
        if (!session.isBound() || session.contextEpochValue() != before.contextEpoch || selected.isNone() ||
            selected.getOrThrow().version != outcome[2] || session.contentVersion() != outcome[2]) {
            nativeOutcome.recordFailure("caret_history_owner_result_superseded")
            ownerHandoff.retire("caret_history_owner_result_superseded")
            let _ = caretInput.finish(3u32, ownerHandoff)
            projectionRefresh.request()
            return outcome[0]
        }
        this.sealOwnerSelectionHandoff(handoffIdentity, selected, -1)
        var commandReceipt: ?CjguiOwnerCommandReceipt = None
        if (receiptPolicy) {
            let receipt = CjguiOwnerCommandReceipt(handoffIdentity, input, source, selected.getOrThrow(),
                session.contextEpochValue(), textBinding.nativeEpoch, caretInput.declaredBusinessRevision(),
                cjguiCurrentBusinessOwnerRevision(controller), outcome[0], handoff.precedingOwnerReceipt)
            if (!cjguiOwnerCommandReceiptHeld(receipt.isValid(), ownerHandoff.current(), handoffIdentity)) {
                ownerHandoff.retire("owner_command_invalid_sealed_receipt")
                let _ = caretInput.finish(3u32, ownerHandoff)
            projectionRefresh.request()
                return outcome[0]
            }
            ownerHandoff.recordCommandReceipt(handoffIdentity, receipt)
            commandReceipt = Some(receipt)
        }
        caretInput.holdOwnerReceipt(CjguiHeldCaretOwnerReceipt(input, before,
            session.freezeSelectionTicket(), outcome[2], ownerCommandReceipt: commandReceipt), outcome[0])
        let _ = this.retryHeldCaretOwnerReceipt()
        return outcome[0]
    }
}
