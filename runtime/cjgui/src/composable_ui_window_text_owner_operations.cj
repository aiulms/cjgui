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

    init(nativeLifetime: CjguiWindowNativeLifetime, textBinding: CjguiWindowTextBinding,
        ownerHandoff: CjguiWindowOwnerHandoff, caretInput: CjguiWindowCaretInput,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle, candidateObserver: CjguiWindowCandidateObserver,
        projectionRefresh: CjguiWindowProjectionRefresh, initialTextFocus: CjguiWindowInitialTextFocus) {
        this.nativeLifetime = nativeLifetime
        this.textBinding = textBinding
        this.ownerHandoff = ownerHandoff
        this.caretInput = caretInput
        this.selectionRestoration = selectionRestoration
        this.candidateObserver = candidateObserver
        this.projectionRefresh = projectionRefresh
        this.initialTextFocus = initialTextFocus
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
