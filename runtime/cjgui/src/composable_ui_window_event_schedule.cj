package cjgui

import std.env.*
import std.time.*

// Upper bound of one keyboard hold. It is a release valve for an owner whose
// declared and accepted scenes never meet again, not part of the normal path.
let CJGUI_KEYBOARD_HOLD_LIMIT_MS: Int64 = 4000

/// Tracks work that survives an input drain and decides when an idle window needs its next turn.
class CjguiWindowEventSchedule {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let ownerTurns: CjguiWindowOwnerTurns
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let scrollState: CjguiWindowScrollState
    private let preparation: CjguiWindowPreparationState
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let presentSettlement: CjguiWindowPresentSettlement
    private let refreshState: CjguiWindowRefreshState
    private let focusRequests: CjguiWindowFocusRequests
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let scenes: CjguiWindowScenePublication
    private var paintPending = false
    private var eventPending = false
    private var draining = false
    private var waitTail = false
    private var keyboardHoldArmed = false
    private var keyboardHoldArmedAt = MonoTime.now()
    private var keyboardHoldExpiredCount: Int64 = 0

    init(nativeLifetime: CjguiWindowNativeLifetime, ownerTurns: CjguiWindowOwnerTurns,
        animationDriver: CjguiComposableUiAnimationDriver, scrollState: CjguiWindowScrollState,
        preparation: CjguiWindowPreparationState, layoutPreparation: CjguiWindowLayoutPreparation,
        presentSettlement: CjguiWindowPresentSettlement, refreshState: CjguiWindowRefreshState,
        focusRequests: CjguiWindowFocusRequests, activationPrefixGate: CjguiMacActivationPrefixGate,
        nativeOutcome: CjguiWindowNativeOutcome, scenes: CjguiWindowScenePublication) {
        this.nativeLifetime = nativeLifetime
        this.ownerTurns = ownerTurns
        this.animationDriver = animationDriver
        this.scrollState = scrollState
        this.preparation = preparation
        this.layoutPreparation = layoutPreparation
        this.presentSettlement = presentSettlement
        this.refreshState = refreshState
        this.focusRequests = focusRequests
        this.activationPrefixGate = activationPrefixGate
        this.nativeOutcome = nativeOutcome
        this.scenes = scenes
    }

    prop hasPaint: Bool { get() { return paintPending } }
    prop hasEvents: Bool { get() { return eventPending } }
    prop isDraining: Bool { get() { return draining } }
    prop inSharedWaitTail: Bool { get() { return waitTail } }
    prop keyboardHoldActive: Bool { get() { return keyboardHoldArmed } }
    prop keyboardHoldExpiries: Int64 { get() { return keyboardHoldExpiredCount } }

    /// A keyboard event wrote the owner and ended its drain. Keys that arrive
    /// before the scene showing that write is accepted belong to that scene.
    func noteKeyboardOwnerWork(): Unit {
        keyboardHoldArmed = true
        keyboardHoldArmedAt = MonoTime.now()
    }

    /// Ends the hold once the declared scene is the accepted scene. An owner
    /// that never brings them back together must not keep its keyboard: the
    /// bound only releases the hold, and the expiry stays observable.
    func releaseKeyboardHold(sceneCurrent: Bool): Bool {
        if (!keyboardHoldArmed) { return false }
        let expired = (MonoTime.now() - keyboardHoldArmedAt).toMilliseconds() >= CJGUI_KEYBOARD_HOLD_LIMIT_MS
        if (!sceneCurrent && !expired) { return false }
        keyboardHoldArmed = false
        if (expired && !sceneCurrent) {
            keyboardHoldExpiredCount += 1
            println("CJGUI_KEYBOARD_HOLD_EXPIRED count=${keyboardHoldExpiredCount} scene=${scenes.input.version}")
            getStdOut().flush()
        }
        return true
    }

    /// Only the native FIFO owner can claim demand from this turn. Retain a wheel continuation
    /// at the same failed claim so the caller can settle it against the request it consumed.
    func admitProjectionDemand(windowBackground: CjguiWindowBackgroundState, inputLinkTrace: CjguiWindowInputLinkTracer,
        projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        if (activationPrefixGate.pending()) { projectionRefresh.traceGate("activation_prefix"); return false }
        // A Ready result owns an actual event removed from the FIFO. Pending
        // is only an acquisition request; Present rechecks the real FIFO and
        // exact B dependency atomically on main before publication. The gate
        // decides and records demand in one ticket lock, so a completion
        // published during this gate cannot be notified twice.
        let ownerInputGate = internalRendererOwnerPumpClaimRefreshDemand(nativeLifetime.sessionToken,
            refreshState.requested || windowBackground.recoveryRequested() || this.hasEvents ||
            this.hasPaint || hasRetainedSceneContinuation())
        if (ownerInputGate == 1u32 || ownerInputGate == 2u32) {
            this.rememberWheelGate(ownerInputGate, inputLinkTrace)
            projectionRefresh.traceGate("owner_input"); return false
        }
        return true
    }

    private func rememberWheelGate(status: UInt32, inputLinkTrace: CjguiWindowInputLinkTracer): Unit {
        if (!refreshState.requested || hasRetainedSceneContinuation() || this.isDraining) { return }
        scrollState.rememberWheelEndInputGate(status, refreshState.epoch, nativeLifetime.sessionToken, scenes.input.version,
            ownerTurns.budget, inputLinkTrace, nativeLifetime)
    }

    /// A retained full projection and an input prefix each own their original turn.
    func gateInteractionPaint(): ?Bool {
        if (nativeLifetime.closeStopsNewOwnerWork()) { return Some(false) }
        if (activationPrefixGate.pending()) { this.deferPaint(); return Some(false) }
        let interactionGate = internalRendererOwnerPumpClaimRefreshDemand(nativeLifetime.sessionToken, true)
        if (interactionGate == 1u32 || interactionGate == 2u32) {
            this.deferPaint()
            return Some(false)
        }
        if (!nativeLifetime.isOpen || scenes.input.version <= 0) {
            return Some(true)
        }
        // A paint opportunity is not a new semantic intent. Advancing it by
        // retiring the full candidate starves a moving origin rebase until
        // the spring rests. Keep that frozen candidate and its native source
        // scene intact; its acceptance merges the staged animation sample,
        // and the remaining channel/deferred paint still owns the next tick.
        // Real input, rebinding, owner/viewport changes and close retain their
        // existing explicit cancellation paths.
        if (preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome()) {
            this.deferPaint()
            return Some(false)
        }
        return None
    }

    func deferPaint(): Unit { paintPending = true }
    func completePaint(): Unit { paintPending = false }
    func deferEvents(): Unit { eventPending = true }
    func completeEvents(): Unit { eventPending = false }
    func beginDrain(): Unit { draining = true }
    func endDrain(): Unit { draining = false }

    func completeInput(open: Bool, didApply: Bool, submission: CjguiWindowSelectionSubmission): CjguiComposableUiWindowPumpResult {
        if (open && !nativeLifetime.closeStopsNewOwnerWork()) {
            // Automatic restore checks compare against the accepted body.
            // Let this paced candidate reach acceptance before signing another
            // automatic request against its still-old projection. Existing
            // tickets retain their original identity and continue pumping.
            let deferAutomaticRestore = ownerTurns.budget.isSome() &&
                (preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome())
            submission.finishInput(deferAutomaticRestore, refreshState)
        }
        return CjguiComposableUiWindowPumpResult(open, didApply, nativeOutcome.status, scenes.rendered.version)
    }

    /// Pick the next native FIFO wait from live retained work and frame
    /// activity. This is evaluated once before the drain; later callbacks may
    /// still change the owner budget, so per-event admission stays separate.
    func inputDrainWait(requestedMs: UInt32): UInt32 {
        var waitMs = requestedMs
        if (let Some(budget) <- ownerTurns.budget) {
            if (budget.hasPreparedWork()) { waitMs = 0u32 }
            if (animationDriver.needsTick() || scrollState.hasActiveWindowActivities()) {
                budget.limitSchedulingWait(Int64(CJGUI_COMPOSABLE_UI_ANIMATION_FRAME_WAIT_MS) * 1000)
            }
        }
        // Keep active animation turns bounded to one frame while allowing an
        // idle window to retain its ordinary native wait.
        if ((animationDriver.needsTick() || paintPending) && waitMs > CJGUI_COMPOSABLE_UI_ANIMATION_FRAME_WAIT_MS) {
            waitMs = CJGUI_COMPOSABLE_UI_ANIMATION_FRAME_WAIT_MS
        }
        return waitMs
    }

    /// Admission is checked at the start of each FIFO iteration. A callback
    /// can consume the remaining budget, so callers must ask again per item.
    func admitsNextInputEvent(): Bool {
        return ownerTurns.ownerBudgetAdmits(4000, "input_event")
    }

    func enterWaitTail(afterSharedWait: Bool): Bool {
        let previous = waitTail
        waitTail = previous || afterSharedWait
        return previous
    }

    func finishWaitTail(refreshed: Bool): Unit {
        if (!activationPrefixGate.pending() && !paintPending && refreshed) { this.completeEvents() }
    }

    func leaveWaitTail(previous: Bool): Unit { waitTail = previous }

    func resetDeferredWork(): Unit {
        paintPending = false
        eventPending = false
        keyboardHoldArmed = false
    }

    @When[os != "macOS"]
    func hasActiveOwnerSchedulingRound(): Bool { return false }

    @When[os == "macOS"]
    func hasActiveOwnerSchedulingRound(): Bool {
        return match (ownerTurns.budget) { case Some(budget) => budget.isActive(); case None => false }
    }

    func ownerIdleWaitAllowance(requestedMs: UInt32, frameworkOwnsTurn!: Bool = false): UInt32 {
        if (!nativeLifetime.isOpen || (!frameworkOwnsTurn && hasActiveOwnerSchedulingRound())) { return 0u32 }
        if (frameworkOwnsTurn) {
            if (let Some(budget) <- ownerTurns.budget) {
                if (budget.hasReadyContinuation()) { return 0u32 }
            }
            // A held candidate awaiting a worker/native completion already
            // has a wake source. Its mere existence is not a polling deadline.
            if (hasRetainedSceneContinuation() && !animationDriver.needsTick() &&
                !scrollState.hasActiveWindowActivities() && !eventPending && !nativeLifetime.hasCloseIntent) {
                return requestedMs
            }
        }
        if (animationDriver.needsTick() || scrollState.hasActiveWindowActivities() || refreshState.requested ||
            presentSettlement.hasPending() || preparation.nativeCandidate().isSome() ||
            // A coalesced interaction paint keeps its own bounded fallback
            // turn even when no animation channel and no native ticket exists.
            eventPending || paintPending ||
            // Held keys wait for an accepted scene, which only an owner turn produces.
            keyboardHoldArmed ||
            nativeLifetime.hasCloseIntent || nativeLifetime.discardReason.size > 0 || focusRequests.hasPendingSemanticFocus()) {
            return min(requestedMs, 16u32)
        }
        return requestedMs
    }

    func blocksMultilineSelection(selectionRestore: CjguiWindowSelectionRestoreState,
        transfer: CjguiWindowSelectionTransfer): Bool {
        return presentSettlement.hasPending() || preparation.nativeCandidate().isSome() ||
            layoutPreparation.staticLayout().isSome() || selectionRestore.pending().isSome() ||
            transfer.installInProgress() || activationPrefixGate.pending()
    }

    func hasRetainedSceneContinuation(): Bool {
        return preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome() || presentSettlement.hasPending()
    }

    func schedulingObservation(): String {
        var packet = "none"
        if (let Some(value) <- preparation.nativeCandidate()) {
            packet = "${value.preparationId}:${value.packet.remainingRunSources()}:" +
                "${value.packet.nextLocalNode()}:${value.packet.nextNativeNode()}:${value.packet.imageCursor}:" +
                "${value.packet.ready}:${value.packet.nativeBegun}:${value.packet.syncFallback}"
        }
        return "session=${nativeLifetime.sessionToken} scene=${scenes.input.version} epoch=${refreshState.epoch} " +
            "refresh=${refreshState.requested} deferred=${eventPending}:${paintPending} " +
            "prefix=${activationPrefixGate.pending()} packet=${packet} static=${layoutPreparation.staticLayout().isSome()} " +
            "present=${presentSettlement.hasPending()} focus_pending=${focusRequests.hasPendingSemanticFocus()} " +
            "close=${nativeLifetime.hasCloseIntent} status=${nativeOutcome.status} discard=${nativeLifetime.discardReason} failure=${nativeOutcome.failure} " +
            "animation=${animationDriver.needsTick()} activity=${scrollState.hasActiveWindowActivities()}"
    }

    func hasDeferredEventWork(): Bool {
        return eventPending || paintPending || hasRetainedSceneContinuation()
    }

}
