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
}
