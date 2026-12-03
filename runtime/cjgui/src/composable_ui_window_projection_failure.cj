package cjgui

import std.env.*

/// Records the refusal at its terminal boundary, after a participant has had
/// the opportunity to reenter during rollback.
class CjguiWindowProjectionFailure {
    private var lastReportedSceneRejection = ""
    private var lastRefusedEffectPathValue = ""
    prop refusedEffectPath: String { get() { return lastRefusedEffectPathValue } }

    private let candidateObserver: CjguiWindowCandidateObserver
    private let candidateRollback: CjguiWindowCandidateRollback
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let modalReturns: CjguiWindowModalReturn
    private let pointerInput: CjguiWindowPointerInput
    private let pointerAccess: CjguiWindowPointerContext
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let startup: CjguiWindowStartupProgress
    private let displayEffects: CjguiWindowDisplayProgressState
    private let refreshState: CjguiWindowRefreshState
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let preparation: CjguiWindowPreparationState

    init(candidateObserver: CjguiWindowCandidateObserver, candidateRollback: CjguiWindowCandidateRollback,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle, modalReturns: CjguiWindowModalReturn,
        pointerInput: CjguiWindowPointerInput, pointerAccess: CjguiWindowPointerContext,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        startup: CjguiWindowStartupProgress, displayEffects: CjguiWindowDisplayProgressState,
        refreshState: CjguiWindowRefreshState, inputLinkTrace: CjguiWindowInputLinkTracer,
        preparation: CjguiWindowPreparationState) {
        this.candidateObserver = candidateObserver
        this.candidateRollback = candidateRollback
        this.selectionRestoration = selectionRestoration
        this.modalReturns = modalReturns
        this.pointerInput = pointerInput
        this.pointerAccess = pointerAccess
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.startup = startup
        this.displayEffects = displayEffects
        this.refreshState = refreshState
        this.inputLinkTrace = inputLinkTrace
        this.preparation = preparation
    }

    func rollbackPendingTransaction(tx: CjguiComposableUiPendingPresentTransaction,
        receipt: InternalRendererPresentReceipt): Bool {
        if (let Some(intent) <- tx.modalReturn) {
            selectionRestoration.terminateModalCandidate(intent, "present_settlement_rejected")
        }
        let selectionTransferAbortOutcome: ?Bool = match (tx.selectionTransfer) {
            case Some(value) => Some(selectionRestoration.abortTransfer(value.context.candidate.transferId))
            case None => None
        }
        if (CJGUI_WINDOW_GATE_ROLLBACK_THROW) {
            CJGUI_WINDOW_GATE_ROLLBACK_THROW = false
            throw Exception("gate_injected_rollback_exception")
        }
        if (tx.kind == 1) {
            return this.noteInteractionPaintFailure(receipt.terminalStatus)
        }
        return this.rejectParticipantCandidate(tx.participant, receipt.terminalStatus,
            selectionTransfer: tx.selectionTransfer, reason: "present_settlement_rejected",
            terminalPresentRejected: true, selectionTransferAbortOutcome: selectionTransferAbortOutcome)
    }

    func completeAcceptedScene(modalReturn: ?CjguiCandidateModalReturn, localText: CjguiWindowLocalTextState): Bool {
        if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            nativeOutcome.recordFailure(nativeStatusReason(nativeOutcome.status))
            return true
        }
        nativeOutcome.recordFailure(if (modalReturn.isSome() && modalReturns.outcome() != "installed") { modalReturns.outcome() } else { "none" })
        this.rememberReportedReason("")
        localText.clearPending()
        return true
    }

    func recordScrollPolicyResult(reason: String): Bool {
        if (reason.isEmpty()) { return true }
        this.rememberReportedReason(reason)
        return false
    }

    func rememberReportedReason(reason: String): Unit { lastReportedSceneRejection = reason }
    func clearEffectPath(): Unit { lastRefusedEffectPathValue = "" }

    private func recordStartupFailure(reason: String): Unit {
        startup.recordProjectionFailure(startup.phase, reason, displayEffects.acceptedSceneVersion)
    }

    private func reportSceneRejection(reason: String): Unit {
        if (reason.size == 0 || reason == "none" || reason == lastReportedSceneRejection) {
            return
        }
        lastReportedSceneRejection = reason
        println("CJGUI_SCENE_REJECTED reason=${reason}")
    }

    func rejectParticipantCandidate(participant: ?CjguiComposableUiSceneRefreshParticipant, status: Int32,
        reason!: String = "", selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        terminalPresentRejected!: Bool = false, selectionTransferAbortOutcome!: ?Bool = None): Bool {
        selectionRestoration.traceFirstSourceStale(status, "reject_participant", reason, preparation)
        candidateObserver.traceFallbackReject(status, reason, selectionTransfer)
        if (let Some(intent) <- modalReturns.carrier()) {
            selectionRestoration.terminateModalCandidate(intent,
                if (reason.size > 0) { reason } else { nativeStatusReason(status) })
        }
        // Synchronous rejection owns the same published transfer as PENDING
        // settlement. Retire its native capsule and original-input references
        // before discarding the candidate; otherwise ABORTED occupies the one
        // transfer slot and blocks the next real navigation event.
        let transferAbortOutcome: ?Bool = match (selectionTransferAbortOutcome) {
            case Some(value) => Some(value)
            case None => match (selectionTransfer) {
                case Some(value) => Some(selectionRestoration.abortCandidateTransfer(value.context.candidate.transferId))
                case None => None
            }
        }
        let transferAbortSucceeded = match (transferAbortOutcome) {
            case Some(value) => value
            case None => false
        }
        if (let Some(value) <- selectionTransfer) {
            if (terminalPresentRejected && transferAbortSucceeded && reason == "present_settlement_rejected") {
                selectionRestoration.retireTerminalPresentHandoff(value, reason)
            }
        }
        candidateObserver.recordCandidateLifecycle("reject", if (reason.size > 0) { reason } else { nativeStatusReason(status) },
            failure: true)
        pointerInput.terminateFailedDragEdgeRequest(pointerAccess)
        pointerInput.discardMacTextCaptureContinuation(pointerAccess)
        candidateRollback.discardNativeStage()
        candidateRollback.discardStaged()
        candidateRollback.rollbackRejectedParticipant(participant, status, reason)
        if (inputLinkTrace.isEnabled()) {
            inputLinkTrace.trace("failure", "kind=candidate status=${status}", nativeLifetime.sessionToken)
        }
        candidateRollback.finishRejectedAttempt()
        if (reason.size > 0) {
            nativeOutcome.recordStatus(status)
            nativeOutcome.recordFailure(reason)
            refreshState.recordReason("refresh_${reason}")
            recordStartupFailure(reason)
            reportSceneRejection(reason)
            refreshState.stop()
            return false
        }
        return noteRefreshFailure(status)
    }

    func noteIdentityRefreshFailure(issue: String): Bool {
        modalReturns.terminateExit("modal_exit_candidate_${issue}", nativeLifetime.sessionToken)
        candidateObserver.recordCandidateLifecycle("reject", issue, failure: true)
        pointerInput.terminateFailedDragEdgeRequest(pointerAccess)
        candidateRollback.discardStaged()
        nativeOutcome.recordStatus(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        let resolvedIssue = if (issue.size > 0) {
            issue
        } else {
            "identity_candidate_invalid"
        }
        nativeOutcome.recordFailure(resolvedIssue)
        refreshState.recordReason("refresh_${resolvedIssue}")
        recordStartupFailure(resolvedIssue)
        reportSceneRejection(resolvedIssue)
        refreshState.stop()
        return false
    }

    func noteEffectCandidateFailure(rejection: CjguiComposableUiEffectRejection,
        participant: ?CjguiComposableUiSceneRefreshParticipant): Bool {
        lastRefusedEffectPathValue = rejection.path
        candidateRollback.rollbackRejectedEffect(rejection, participant)
        return noteIdentityRefreshFailure(rejection.reason)
    }

    func noteInteractionPaintFailure(status: Int32): Bool {
        selectionRestoration.traceFirstSourceStale(status, "interaction_paint", "", preparation)
        candidateRollback.discardRejectedPaint(status)
        if (inputLinkTrace.isEnabled()) {
            inputLinkTrace.trace("failure", "kind=candidate status=${status}", nativeLifetime.sessionToken)
        }
        candidateRollback.finishRejectedAttempt()
        nativeOutcome.recordStatus(status)
        let reason = nativeStatusReason(status)
        nativeOutcome.recordFailure(reason)
        refreshState.recordReason("interaction_paint_${reason}")
        reportSceneRejection(reason)
        refreshState.stop()
        return false
    }

    func rejectStaticLayout(failure: CjguiLayoutPreparationFailure,
        candidateCancellation: CjguiWindowCandidateCancellation, startup: CjguiWindowStartupProgress): Bool {
        candidateCancellation.cancel("static_layout_failed")
        startup.recordPhase(failure.message)
        this.rememberReportedReason(failure.message)
        getStdOut().writeln("CJGUI_STATIC_LAYOUT_REFUSED stage=preparation reason=${failure.message}")
        return this.noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
    }

    func rejectStaticLayoutException(candidateCancellation: CjguiWindowCandidateCancellation): Bool {
        candidateCancellation.cancel("static_layout_exception")
        getStdOut().writeln("CJGUI_STATIC_LAYOUT_REFUSED stage=exception")
        return this.noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
    }

    func noteRefreshFailure(status: Int32): Bool {
        selectionRestoration.traceFirstSourceStale(status, "refresh", "", preparation)
        modalReturns.terminateExit("modal_exit_native_${status}", nativeLifetime.sessionToken)
        candidateObserver.recordCandidateLifecycle("reject", nativeStatusReason(status), failure: true)
        pointerInput.terminateFailedDragEdgeRequest(pointerAccess)
        if (status == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR) {
            candidateObserver.logInternalRefreshFailure()
        }
        candidateRollback.discardNativeStage()
        candidateRollback.discardRefreshPaintAndLayout()
        if (inputLinkTrace.isEnabled()) {
            inputLinkTrace.trace("failure", "kind=candidate status=${nativeOutcome.status}", nativeLifetime.sessionToken)
        }
        candidateRollback.finishRejectedAttempt()
        nativeOutcome.recordStatus(status)
        let reason = nativeStatusReason(status)
        nativeOutcome.recordFailure(reason)
        refreshState.recordReason("refresh_${reason}")
        recordStartupFailure(reason)
        reportSceneRejection(reason)
        // Do not turn a temporarily unavailable drawable into a 60 Hz retry
        // loop. The retained scene stays live until an explicit retry, a new
        // external mutation, resize, or human event marks refresh again.
        refreshState.stop()
        return false
    }
}
