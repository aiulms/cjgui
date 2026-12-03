package cjgui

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

    func deferPaint(): Unit { paintPending = true }
    func completePaint(): Unit { paintPending = false }
    func deferEvents(): Unit { eventPending = true }
    func completeEvents(): Unit { eventPending = false }
    func beginDrain(): Unit { draining = true }
    func endDrain(): Unit { draining = false }

    func enterWaitTail(afterSharedWait: Bool): Bool {
        let previous = waitTail
        waitTail = previous || afterSharedWait
        return previous
    }

    func leaveWaitTail(previous: Bool): Unit { waitTail = previous }

    func resetDeferredWork(): Unit {
        paintPending = false
        eventPending = false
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
            presentSettlement.hasPending() || preparation.nativeCandidate().isSome() || eventPending ||
            nativeLifetime.hasCloseIntent || nativeLifetime.discardReason.size > 0 || focusRequests.hasPendingSemanticFocus()) {
            return min(requestedMs, 16u32)
        }
        return requestedMs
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
