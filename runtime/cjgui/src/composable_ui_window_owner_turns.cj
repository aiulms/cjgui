package cjgui

/// Admission and trace identities for work on this window's current owner turn.
/// The application can attach a different budget from inside any controller callback.
class CjguiWindowOwnerTurns {
    private var currentBudget: ?CjguiOwnerTurnBudget = None
    private var explicitlyAttached = false
    private let lifetime: CjguiWindowNativeLifetime
    private let layoutSliceTrace: CjguiWindowLayoutSliceTrace
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let candidateBasis: CjguiWindowCandidateBasis
    private let preparationCorrelation: CjguiWindowPreparationCorrelation

    init(lifetime: CjguiWindowNativeLifetime, layoutSliceTrace: CjguiWindowLayoutSliceTrace,
        layoutPreparation: CjguiWindowLayoutPreparation, candidateBasis: CjguiWindowCandidateBasis,
        preparationCorrelation: CjguiWindowPreparationCorrelation) {
        this.lifetime = lifetime
        this.layoutSliceTrace = layoutSliceTrace
        this.layoutPreparation = layoutPreparation
        this.candidateBasis = candidateBasis
        this.preparationCorrelation = preparationCorrelation
    }

    prop budget: ?CjguiOwnerTurnBudget { get() { return currentBudget } }
    prop hasExplicitBudget: Bool { get() { return explicitlyAttached } }

    func useExplicitBudget(budget: CjguiOwnerTurnBudget, cancellation: CjguiWindowCandidateCancellation): Unit {
        cancellation.cancel("owner_budget_changed")
        this.attachExplicit(budget)
    }

    func installDefaultBudget(budget: CjguiOwnerTurnBudget, cancellation: CjguiWindowCandidateCancellation): Unit {
        if (explicitlyAttached) { return }
        if (let Some(previous) <- currentBudget) {
            if (refEq(previous,budget)) { return }
            cancellation.cancel("owner_budget_changed")
        }
        this.adoptDefault(budget)
    }

    func attachExplicit(value: CjguiOwnerTurnBudget): Unit {
        currentBudget = Some(value)
        explicitlyAttached = true
    }

    func adoptDefault(value: CjguiOwnerTurnBudget): Unit { currentBudget = Some(value) }

    @When[os == "macOS"]
    func preparationCorrelationThread(): UInt64 {
        return unsafe { cjgui_internal_renderer_owner_thread_id() }
    }

    @When[os != "macOS"]
    func preparationCorrelationThread(): UInt64 { return UInt64.Max }

    func recordPreparationCorrelation(key: String, facts: String): Unit {
        if (!preparationCorrelation.shouldRecord()) { return }
        let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
        let beforeThread = preparationCorrelationThread()
        let cpu = unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
        let afterThread = preparationCorrelationThread()
        let thread = if (beforeThread == afterThread) { beforeThread } else { UInt64.Max }
        let trace = this.beginOwnerTracePhase(399u32)
        this.endOwnerTracePhase(399u32, trace)
        if (!preparationCorrelation.prepareToAppend(key, now, cpu, trace, thread)) { return }
        let deadline = match (currentBudget) { case Some(value) => value.deadlineNs(); case None => 0u64 }
        preparationCorrelation.append(key, facts, now, cpu, trace, thread, deadline)
    }

    func ownerPhaseStarted(): UInt64 {
        return unsafe { cjgui_internal_renderer_owner_trace_ns() }
    }

    func traceInputActivationPrefix(phase: UInt32, prefix: InternalRendererActivationPrefix): Unit {
        if (prefix.nonce == 0u64) { return }
        let span = cjguiOwnerTraceRecord(3u32, lifetime.sessionToken, this.ownerTraceTurnIdentity(), prefix.nonce,
            0u64, prefix.sessionGeneration, phase, 0u64)
        let _ = cjguiOwnerTraceRecord(4u32, lifetime.sessionToken, this.ownerTraceTurnIdentity(), prefix.nonce,
            0u64, prefix.sessionGeneration, phase, span)
    }

    func ownerTraceTurnIdentity(): UInt64 {
        if (let Some(budget) <- currentBudget) {
            if (budget.isActive()) { return UInt64(budget.turnIdentity()) }
        }
        return cjguiOrdinaryOwnerCostObservation.identity()
    }

    func traceOwnerPhase(name: String, started: UInt64): Unit {
        if (started == 0u64) { return }
        let phase = if (name == "pump_native_poll") { 9u32 }
            else if (name == "pump_fifo_drain") { 9u32 }
            else if (name == "sync_projection") { 4u32 }
            else if (name == "refresh") { 19u32 }
            else if (name == "pump_refused_proxy_recovery") { 317u32 }
            else { 0u32 }
        cjguiOwnerTraceLegacySpan(lifetime.sessionToken, ownerTraceTurnIdentity(), 0u64, 0u64, phase, started)
    }

    @When[os == "macOS"]
    private func endLayoutSliceObservation(): Unit {
        let sample = match (layoutSliceTrace.sampleEnd()) {
            case Some(value) => value
            case None => return
        }
        let request = if (let Some(candidate) <- layoutPreparation.staticLayout()) { candidate.attemptId } else { 0u64 }
        let index = layoutSliceTrace.nextRecordIndex()
        layoutSliceTrace.finishRow("session=${lifetime.sessionToken} turn=${ownerTraceTurnIdentity()} " +
            "request=${request} index=${index} " + layoutSliceTrace.timingDetails(sample) +
            " prepared=${layoutPreparation.staticLayout().isSome()} movement_idle=${candidateBasis.staticLayoutMovementIdle()}")
    }

    @When[os != "macOS"]
    private func endLayoutSliceObservation(): Unit {}

    func ownerBudgetAdmits(reserveUs: Int64, phase: String): Bool {
        if (let Some(budget) <- currentBudget) {
            let admitted = if (phase == "refresh" || phase == "layout_advance" || phase == "layout_finish" ||
                phase == "prepared_advance" || phase == "prepared_submit") {
                budget.admitsRefresh(lifetime.sessionToken, reserveUs)
            } else { budget.admits(reserveUs) }
            if (!admitted) {
                budget.needsReadyContinuation()
                recordPreparationCorrelation("budget:${phase}:${reserveUs}",
                    "turn=${ownerTraceTurnIdentity()} phase=budget_yield reserve_us=${reserveUs} " +
                        "budget_us=${budget.remainingMicroseconds()} original_phase=${phase}")
                traceOwnerPhase("budget_defer_${phase}", ownerPhaseStarted())
                return false
            }
        }
        return true
    }

    func beginOwnerTraceTurn(turn: Int64): UInt64 {
        cjguiOwnerTraceBoundary(lifetime.sessionToken, UInt64(turn), 144u32, 1u32, 0u32, 0u64, UInt64.Max)
        return cjguiOwnerTraceRecord(1u32, lifetime.sessionToken, UInt64(turn), 0u64, 0u64,
            UInt64.Max, 0u32, 0u64)
    }

    func endOwnerTraceTurn(turn: Int64, span: UInt64): Unit {
        let _ = cjguiOwnerTraceRecord(2u32, lifetime.sessionToken, UInt64(turn), 0u64, 0u64,
            UInt64.Max, 0u32, span)
    }

    func recordOwnerTraceBoundary(turn: Int64, phase: UInt32): Unit {
        cjguiOwnerTraceBoundary(lifetime.sessionToken, UInt64(turn), phase, 0u32, 0u32, 0u64, UInt64.Max)
    }

    func consumedPointerTraceIdentity(expectedEventKind: Int64): String {
        let fifo = internalRendererConsumedPointerFifo(lifetime.sessionToken)
        if (fifo.generation == 0u64 || fifo.binding == 0u64 || fifo.first == 0u64 ||
            fifo.last < fifo.first || Int64(fifo.phase) != expectedEventKind) { return "" }
        return "${lifetime.sessionToken}:${fifo.generation}:${fifo.binding}:${fifo.first}:${fifo.last}"
    }

    func recordOwnerTraceLegacyPhase(phase: UInt32, startedNs: UInt64): Unit {
        cjguiOwnerTraceLegacySpan(lifetime.sessionToken, ownerTraceTurnIdentity(), 0u64, UInt64.Max,
            phase, startedNs)
    }

    func beginOwnerTracePhase(phase: UInt32, request!: UInt64 = 0u64): UInt64 {
        if (phase == 63u32) { layoutSliceTrace.beginSampling() }
        return cjguiOwnerTraceRecord(3u32, lifetime.sessionToken, ownerTraceTurnIdentity(), request,
            0u64, UInt64.Max, phase, 0u64)
    }

    func endOwnerTracePhase(phase: UInt32, span: UInt64, request!: UInt64 = 0u64): Unit {
        if (phase == 63u32) { endLayoutSliceObservation() }
        let _ = cjguiOwnerTraceRecord(4u32, lifetime.sessionToken, ownerTraceTurnIdentity(), request,
            0u64, UInt64.Max, phase, span)
    }
}
