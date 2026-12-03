package cjgui

import std.env.*

enum CjguiWindowCloseDecision {
    | Refused | Pending | Refresh | Commit
}

enum CjguiWindowCloseCommit {
    | Wait | Discard | Retire
}

/// Owns application and native close decisions, including the identity that a deferred decision observed.
class CjguiWindowCloseRequests {
    private var applicationExitRequested: Bool = false
    private var deferredSafeClose: Bool = false
    private var hostDeferredCloseDecisionEnabled: Bool = false
    private var hostCloseDecisionRequested: Bool = false
    private var deferredSafeCloseDecision: ?(Int64, Int64) = None
    private var windowCloseLifecycleFailure: String = ""
    private var testCloseReason: String = ""
    private var testCloseEventKind: Int64 = -1
    private var testCloseNativeStatus: Int32 = 0

    private let controller: CjguiComposableUiController
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let refreshState: CjguiWindowRefreshState
    private let closeLifecycleTrace: CjguiCloseLifecycleTrace

    init(controller: CjguiComposableUiController, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, refreshState: CjguiWindowRefreshState,
        closeLifecycleTrace: CjguiCloseLifecycleTrace) {
        this.controller = controller
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.refreshState = refreshState
        this.closeLifecycleTrace = closeLifecycleTrace
    }

    prop deferred: Bool { get() { return deferredSafeClose } }
    prop hostDefersDecision: Bool { get() { return hostDeferredCloseDecisionEnabled } }
    prop hostDecisionPending: Bool { get() { return hostCloseDecisionRequested } }
    prop tracing: Bool { get() { return closeLifecycleTrace.isEnabled() } }

    func clearDecisions(): Unit {
        deferredSafeClose = false
        deferredSafeCloseDecision = None
        hostCloseDecisionRequested = false
    }

    func requestHostDecision(): Unit {
        hostCloseDecisionRequested = true
        cjguiNotifySchedulingWork()
    }

    func rememberCurrentDecision(): Unit { deferredSafeCloseDecision = Some(applicationExitDecisionVersion()) }

    func observeCloseEvent(kind: Int64, status: Int32): Unit {
        testCloseEventKind = kind
        testCloseNativeStatus = status
    }

    func recordFirstRetirement(reason: String): Unit {
        if (testCloseReason.size == 0) { testCloseReason = reason }
    }

    func recordLifecycleFailure(): Unit { windowCloseLifecycleFailure = "window_close_lifecycle_exception" }

    func resetObservation(): Unit {
        testCloseReason = ""
        testCloseEventKind = -1
        testCloseNativeStatus = 0
        windowCloseLifecycleFailure = ""
    }

    func applicationExitDecisionVersion(): (Int64, Int64) {
        return (controller.uiSceneVersion(), cjguiCurrentBusinessOwnerRevision(controller))
    }

    func retainApplicationExitRequest(): Unit { applicationExitRequested = true }

    func consumeApplicationExitRequest(): Bool {
        if (!applicationExitRequested) {
            return false
        }
        applicationExitRequested = false
        internalRendererCompleteApplicationExitRequest()
        return true
    }

    func enableDeferredHostCloseDecision(): Unit { hostDeferredCloseDecisionEnabled = true }

    func testCloseTrace(): String {
        if (testCloseReason.size == 0) {
            if (nativeLifetime.discardReason.size > 0 || nativeLifetime.hasCloseIntent) {
                return "pending reason=${nativeLifetime.discardReason} close_intent=${nativeLifetime.hasCloseIntent} " +
                    "refresh=${refreshState.reason} event_kind=${testCloseEventKind} " +
                    "native_status=${testCloseNativeStatus} last_status=${nativeOutcome.status}"
            }
            return "open"
        }
        return "reason=${testCloseReason} event_kind=${testCloseEventKind} native_status=${testCloseNativeStatus} " +
            "lifecycle_error=${windowCloseLifecycleFailure}"
    }

    func trace(state: String): Unit {
        if (!closeLifecycleTrace.recordIfNew(state)) { return }
        println("CJGUI_CLOSE_LIFECYCLE scope=window session=${nativeLifetime.sessionToken} ${state}")
        getStdOut().flush()
    }

    func commitIfReady(readiness: CjguiWindowExitReadiness): CjguiWindowCloseCommit {
        if (!nativeLifetime.isOpen) { return CjguiWindowCloseCommit.Wait }
        if (!internalRendererAtomicExitCommitSupported()) {
            return CjguiWindowCloseCommit.Discard
        }
        if (closeLifecycleTrace.isEnabled() && !deferredSafeClose) {
            trace("stage=close_attempt draining=${readiness.isDraining}")
        }
        // Single-window close uses the same atomic native preflight and commit
        // as application exit. If accepted input or settlement is pending,
        // retain the request while ordinary owner turns continue to run.
        let (token, generation) = match (readiness.preflight(this)) {
            case Some(value) => value
            case None =>
                deferredSafeClose = true
                return CjguiWindowCloseCommit.Wait
        }
        let status = internalRendererExitCommit([token], [generation])
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            if (closeLifecycleTrace.isEnabled()) { trace("stage=commit_refused status=${status}") }
            nativeOutcome.recordStatus(status)
            deferredSafeClose = true
            return CjguiWindowCloseCommit.Wait
        }
        deferredSafeClose = false
        deferredSafeCloseDecision = None
        if (closeLifecycleTrace.isEnabled()) { trace("stage=commit_success") }
        return CjguiWindowCloseCommit.Retire
    }

    func routeConsumedCloseIntent(kind: UInt32): ?CjguiComposableUiDispatchResult {
        if (kind == 42u32) {
            // The native AppKit delegate already returned NSTerminateCancel.
            // Quit stays an application-level intent, outside content routing.
            this.retainApplicationExitRequest()
            return None
        }
        if (hostDeferredCloseDecisionEnabled) {
            this.requestHostDecision()
            return None
        }
        let decision = controller.requestWindowClose()
        if (decision.shouldClose) { this.rememberCurrentDecision() }
        return Some(decision)
    }

    func requestFromApplication(): CjguiWindowCloseDecision {
        if (!nativeLifetime.isOpen) {
            return CjguiWindowCloseDecision.Refused
        }
        if (hostDeferredCloseDecisionEnabled) {
            hostCloseDecisionRequested = true
            cjguiNotifySchedulingWork()
            return CjguiWindowCloseDecision.Pending
        }
        let closeResult = controller.requestWindowClose()
        if (closeResult.shouldClose) {
            deferredSafeCloseDecision = Some(applicationExitDecisionVersion())
            return CjguiWindowCloseDecision.Commit
        }
        return if (closeResult.didApply) { CjguiWindowCloseDecision.Refresh } else { CjguiWindowCloseDecision.Refused }
    }

    func serviceHostDecision(readiness: CjguiWindowExitReadiness): CjguiWindowCloseDecision {
        if (!hostCloseDecisionRequested || !nativeLifetime.isOpen) { return CjguiWindowCloseDecision.Refused }
        if (readiness.preflight(this, ignoreHostCloseDecision: true).isNone()) { return CjguiWindowCloseDecision.Pending }
        let basis = applicationExitDecisionVersion()
        let decision = controller.requestWindowClose()
        if (!nativeLifetime.isOpen) { hostCloseDecisionRequested = false; return CjguiWindowCloseDecision.Refused }
        if (decision.shouldClose) {
            if (basis != applicationExitDecisionVersion() ||
                readiness.preflight(this, ignoreHostCloseDecision: true).isNone()) {
                cjguiNotifySchedulingWork()
                return CjguiWindowCloseDecision.Pending
            }
            hostCloseDecisionRequested = false
            deferredSafeCloseDecision = Some(basis)
            return CjguiWindowCloseDecision.Commit
        }
        hostCloseDecisionRequested = false
        return if (decision.didApply) { CjguiWindowCloseDecision.Refresh } else { CjguiWindowCloseDecision.Refused }
    }

    func recheckDeferredDecision(): Bool {
        if (let Some(previous) <- deferredSafeCloseDecision) {
            if (previous != applicationExitDecisionVersion()) {
                let decision = controller.requestWindowClose()
                if (!decision.shouldClose) {
                    deferredSafeClose = false
                    deferredSafeCloseDecision = None
                    return decision.didApply
                } else {
                    deferredSafeCloseDecision = Some(applicationExitDecisionVersion())
                }
            }
        }
        return false
    }
}

/// A close requires every outstanding input and present operation to settle. Read each gate
/// on the owner turn, including the second preflight after the application close callback.
class CjguiWindowExitReadiness {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let eventSchedule: CjguiWindowEventSchedule
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let caretInput: CjguiWindowCaretInput
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let modalReturns: CjguiWindowModalReturn
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let textBinding: CjguiWindowTextBinding
    private let presentSettlement: CjguiWindowPresentSettlement
    private let preparation: CjguiWindowPreparationState
    private let layoutPreparation: CjguiWindowLayoutPreparation

    init(nativeLifetime: CjguiWindowNativeLifetime, eventSchedule: CjguiWindowEventSchedule,
        textSelectionTransfer: CjguiWindowSelectionTransfer, caretInput: CjguiWindowCaretInput,
        selectionRestore: CjguiWindowSelectionRestoreState, modalReturns: CjguiWindowModalReturn,
        activationPrefixGate: CjguiMacActivationPrefixGate, textBinding: CjguiWindowTextBinding,
        presentSettlement: CjguiWindowPresentSettlement, preparation: CjguiWindowPreparationState,
        layoutPreparation: CjguiWindowLayoutPreparation) {
        this.nativeLifetime = nativeLifetime
        this.eventSchedule = eventSchedule
        this.textSelectionTransfer = textSelectionTransfer
        this.caretInput = caretInput
        this.selectionRestore = selectionRestore
        this.modalReturns = modalReturns
        this.activationPrefixGate = activationPrefixGate
        this.textBinding = textBinding
        this.presentSettlement = presentSettlement
        this.preparation = preparation
        this.layoutPreparation = layoutPreparation
    }

    prop isDraining: Bool { get() { return eventSchedule.isDraining } }

    func preflight(requests: CjguiWindowCloseRequests, ignoreHostCloseDecision!: Bool = false): ?(UInt64, UInt64) {
        if ((!ignoreHostCloseDecision && requests.hostDecisionPending) || !nativeLifetime.isOpen || nativeLifetime.sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ||
            nativeLifetime.hasCloseIntent || nativeLifetime.discardReason.size > 0 || eventSchedule.isDraining ||
            textSelectionTransfer.installedRangeSettlement().isSome() || caretInput.heldOwnerReceipt().isSome() ||
            caretInput.prefix().isSome() || caretInput.isDispatching() || selectionRestore.pending().isSome() ||
            modalReturns.carrier().isSome() || activationPrefixGate.pending() || caretInput.hasUnclaimedRecovery(textBinding.session) ||
            presentSettlement.hasPending() || preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome()) {
            if (requests.tracing) {
                let carrier = match (modalReturns.carrier()) {
                    case Some(value) => "${value.request}:${value.focusMode}:${value.scene}:${value.baseScene}:${value.binding}"
                    case None => "none"
                }
                requests.trace("stage=preflight_cj open=${nativeLifetime.isOpen} close=${nativeLifetime.hasCloseIntent} " +
                    "discard=${nativeLifetime.discardReason.size > 0} draining=${eventSchedule.isDraining} " +
                    "held_range=${textSelectionTransfer.installedRangeSettlement().isSome()} held_caret=${caretInput.heldOwnerReceipt().isSome()} " +
                    "caret=${caretInput.prefix().isSome()} caret_dispatch=${caretInput.isDispatching()} " +
                    "selection=${selectionRestore.pending().isSome()} modal=${modalReturns.carrier().isSome()} " +
                    "prefix=${activationPrefixGate.pending()} recovery=${caretInput.hasUnclaimedRecovery(textBinding.session)} " +
                    "present=${presentSettlement.hasPending()} candidate=${preparation.nativeCandidate().isSome()} " +
                    "layout=${layoutPreparation.staticLayout().isSome()} deferred=${requests.deferred} " +
                    "carrier=${carrier} carrier_result=${modalReturns.outcome()} restore_id=${modalReturns.restoreId()} " +
                    "restore_terminal=${selectionRestore.terminalId()} exit_interaction=${modalReturns.pendingExit()}")
            }
            return None
        }
        let (status, generation) = internalRendererExitPreflight(nativeLifetime.sessionToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK || generation == 0u64) {
            if (requests.tracing) { requests.trace("stage=preflight_native status=${status} generation=${generation}") }
            return None
        }
        return Some((nativeLifetime.sessionToken, generation))
    }
}
