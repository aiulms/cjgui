package cjgui

/// Copied once at the start of a drain. Each invocation, including a nested drain, has its own ordinal
/// and batch trace. The immutable references point to this window's live native and observation owners.
struct CjguiWindowNativeInputPoll {
    private var lastOrdinal: UInt64 = 0u64
    prop ordinal: UInt64 { get() { return lastOrdinal } }
    private var traceBatch = CjguiInputLinkPumpBatch(false, -1)
    prop batch: CjguiInputLinkPumpBatch { get() { return traceBatch } }

    private let outcome: CjguiWindowNativeOutcome
    private let lifetime: CjguiWindowNativeLifetime
    private let turns: CjguiWindowOwnerTurns
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let focusScrollTrace: CjguiWindowFocusScrollTracer
    private let refreshState: CjguiWindowRefreshState
    private let diagnostics: CjguiWindowDiagnostics
    private let feedback: CjguiWindowInputFeedback

    init(outcome: CjguiWindowNativeOutcome, lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns,
        inputLinkTrace: CjguiWindowInputLinkTracer, focusScrollTrace: CjguiWindowFocusScrollTracer,
        refreshState: CjguiWindowRefreshState, diagnostics: CjguiWindowDiagnostics,
        feedback: CjguiWindowInputFeedback) {
        this.outcome = outcome
        this.lifetime = lifetime
        this.turns = turns
        this.inputLinkTrace = inputLinkTrace
        this.focusScrollTrace = focusScrollTrace
        this.refreshState = refreshState
        this.diagnostics = diagnostics
        this.feedback = feedback
    }

    mut func beginBatch(): Unit {
        traceBatch = inputLinkTrace.beginPumpBatch(refreshState)
    }

    mut func next(waitMs: UInt32): InternalRendererPumpResult {
        let pollStarted = turns.ownerPhaseStarted()
        let nativeEvent = internalRendererPumpEvent(lifetime.sessionToken, waitMs, budget: turns.budget,
            inputLinkTrace: inputLinkTrace.isEnabled())
        if (focusScrollTrace.isFocusScrollEnabled()) {
            focusScrollTrace.onInterveningEvent(nativeEvent.eventKind, nativeEvent.traceRawId,
                lifetime.windowIdentity, lifetime.sessionToken, cjguiFocusScrollTurnIdentity(turns.budget),
                refreshState.epoch)
        }
        lastOrdinal = inputLinkTrace.nextPumpOrdinal(nativeEvent.eventKind)
        if (inputLinkTrace.canRecordPumpRow(ordinal)) {
            inputLinkTrace.recordPumpEvent(nativeEvent, ordinal, lifetime.sessionToken)
        } else if (inputLinkTrace.canRecordPumpTruncation(ordinal)) {
            inputLinkTrace.recordPumpTruncation(lifetime.sessionToken)
        }
        traceBatch = batch.recording(ordinal)
        inputLinkTrace.tryBeginTarget(nativeEvent.traceRawId, nativeEvent.traceReceivedNs, lifetime.sessionToken)
        if (inputLinkTrace.isEnabled() && nativeEvent.status != CJGUI_INTERNAL_RENDERER_OK) {
            inputLinkTrace.trace("failure", "kind=pump status=${nativeEvent.status}", lifetime.sessionToken)
        }
        cjguiOwnerTraceBoundary(lifetime.sessionToken, 0u64, 305u32, nativeEvent.eventKind, 0u32,
            nativeEvent.inputSequence, UInt64.Max)
        turns.traceOwnerPhase("pump_native_poll", pollStarted)
        cjguiOwnerTraceBoundary(lifetime.sessionToken, 0u64, 306u32, nativeEvent.eventKind, 0u32,
            nativeEvent.inputSequence, UInt64.Max)
        if ((nativeEvent.eventKind == 27u32 || (nativeEvent.eventKind >= 45u32 && nativeEvent.eventKind <= 47u32)) &&
            diagnostics.sceneWriteTraceEnabled()) {
            feedback.traceConsumedTabPointer(diagnostics, nativeEvent)
        }
        outcome.recordStatus(nativeEvent.status)
        return nativeEvent
    }
}
