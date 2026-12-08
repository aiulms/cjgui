package cjgui

interface CjguiWindowInputActions <: CjguiWindowPlainKeyNavigation {
    func close(): Unit
}

/// A terminal receipt is settled before the dispatch cleanup. Only an ordinary drain continues
/// with the local wheel and tracing facts. Keep this a value on the per-pump stack.
struct CjguiInputDrainOutcome {
    let terminal: ?CjguiComposableUiWindowPumpResult
    let didApply: Bool
    let requiresProjection: Bool
    let requiresInteractionPaint: Bool
    let wheel: CjguiWindowWheelBatch
    let trace: CjguiInputLinkPumpBatch
    let targetApplied: Bool

    init(applied: Bool, projection: Bool, paint: Bool, wheel: CjguiWindowWheelBatch,
        trace: CjguiInputLinkPumpBatch, targetApplied: Bool, terminal!: ?CjguiComposableUiWindowPumpResult = None) {
        this.terminal = terminal
        didApply = applied
        requiresProjection = projection
        requiresInteractionPaint = paint
        this.wheel = wheel
        this.trace = trace
        this.targetApplied = targetApplied
    }
}

/// Consumes the native FIFO against its original displayed scene. Publication starts only after the
/// complete drain, except when a callback or native failure has already produced a terminal result.
class CjguiWindowInputDrain {
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let focusScrollTrace: CjguiWindowFocusScrollTracer
    private let refreshState: CjguiWindowRefreshState
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let inputFeedback: CjguiWindowInputFeedback
    private let inputReceipts: CjguiWindowInputReceipts
    private let keyInput: CjguiWindowKeyInput
    private let nodeInput: CjguiWindowNodeInput
    private let nativeEvents: CjguiWindowNativeEventDispatch
    private let eventSchedule: CjguiWindowEventSchedule
    private let ownerTurns: CjguiWindowOwnerTurns
    private let lifetime: CjguiWindowNativeLifetime
    private let wheelPreparation: CjguiWindowWheelPreparation
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let diagnostics: CjguiWindowDiagnostics
    private let contextMenu: CjguiWindowContextMenu
    private let focusRequests: CjguiWindowFocusRequests
    private let scrollState: CjguiWindowScrollState
    private let selectionSubmission: CjguiWindowSelectionSubmission
    private let retirement: CjguiWindowSessionRetirement

    init(inputReceipts: CjguiWindowInputReceipts,
        keyInput: CjguiWindowKeyInput, nodeInput: CjguiWindowNodeInput,
        nativeEvents: CjguiWindowNativeEventDispatch, eventSchedule: CjguiWindowEventSchedule,
        ownerTurns: CjguiWindowOwnerTurns, lifetime: CjguiWindowNativeLifetime,
        wheelPreparation: CjguiWindowWheelPreparation,
        candidateCancellation: CjguiWindowCandidateCancellation, diagnostics: CjguiWindowDiagnostics,
        contextMenu: CjguiWindowContextMenu, focusRequests: CjguiWindowFocusRequests,
        scrollState: CjguiWindowScrollState, selectionSubmission: CjguiWindowSelectionSubmission,
        retirement: CjguiWindowSessionRetirement, inputLinkTrace: CjguiWindowInputLinkTracer,
        focusScrollTrace: CjguiWindowFocusScrollTracer, refreshState: CjguiWindowRefreshState,
        nativeOutcome: CjguiWindowNativeOutcome, inputFeedback: CjguiWindowInputFeedback) {
        this.inputLinkTrace = inputLinkTrace
        this.focusScrollTrace = focusScrollTrace
        this.refreshState = refreshState
        this.nativeOutcome = nativeOutcome
        this.inputFeedback = inputFeedback
        this.inputReceipts = inputReceipts
        this.keyInput = keyInput
        this.nodeInput = nodeInput
        this.nativeEvents = nativeEvents
        this.eventSchedule = eventSchedule
        this.ownerTurns = ownerTurns
        this.lifetime = lifetime
        this.wheelPreparation = wheelPreparation
        this.candidateCancellation = candidateCancellation
        this.diagnostics = diagnostics
        this.contextMenu = contextMenu
        this.focusRequests = focusRequests
        this.scrollState = scrollState
        this.selectionSubmission = selectionSubmission
        this.retirement = retirement
    }

    private func returned(open: Bool, didApply: Bool, wheel: CjguiWindowWheelBatch,
        trace: CjguiInputLinkPumpBatch): CjguiInputDrainOutcome {
        let result = eventSchedule.completeInput(open, didApply, selectionSubmission)
        return CjguiInputDrainOutcome(didApply, false, false, wheel, trace, false, terminal: Some(result))
    }

    func consume(timeoutMs: UInt32, surface: CjguiWindowInputActions): CjguiInputDrainOutcome {
        var didApply = false
        var requiresProjection = false
        let wheelBatch = scrollState.beginWheelBatch()
        var requiresInteractionPaint = eventSchedule.hasPaint
        var waitMs = eventSchedule.inputDrainWait(timeoutMs)
        eventSchedule.completePaint()
        let drainBudget = CjguiComposableUiEventDrainBudget()
        // The input trace follows one native FIFO drain as a local batch. The
        // request epoch is sampled before pumping because projection requests
        // are issued only after this drain completes.
        var inputLinkBatch = inputLinkTrace.beginPumpBatch(refreshState)
        var ownerTraceTargetApplied = false
        // Consume the complete FIFO against its original rendered snapshot,
        // then publish once. Rebuilding after each event used to invalidate
        // later accepted keystrokes from that same displayed scene.
        eventSchedule.beginDrain()
        let drainStarted = ownerTurns.ownerPhaseStarted()
        try {
            while (drainBudget.consumeOne()) {
                // Leave the next event in the native FIFO when the outer owner
                // allowance is nearly spent. Accepted callbacks finish atomically;
                // a fast producer cannot reopen a budget or discard an input.
                if (!eventSchedule.admitsNextInputEvent()) { break }
                if (!inputReceipts.mayDequeueNext()) { break }
                let pollStarted = ownerTurns.ownerPhaseStarted()
                let nativeEvent = internalRendererPumpEvent(lifetime.sessionToken, waitMs, budget: ownerTurns.budget,
                    inputLinkTrace: inputLinkTrace.isEnabled())
                if (focusScrollTrace.isFocusScrollEnabled()) {
                    focusScrollTrace.onInterveningEvent(nativeEvent.eventKind, nativeEvent.traceRawId,
                        lifetime.windowIdentity, lifetime.sessionToken, cjguiFocusScrollTurnIdentity(ownerTurns.budget),
                        refreshState.epoch)
                }
                let inputLinkOrdinal = inputLinkTrace.nextPumpOrdinal(nativeEvent.eventKind)
                if (inputLinkTrace.canRecordPumpRow(inputLinkOrdinal)) {
                    inputLinkTrace.recordPumpEvent(nativeEvent, inputLinkOrdinal, lifetime.sessionToken)
                } else if (inputLinkTrace.canRecordPumpTruncation(inputLinkOrdinal)) {
                    inputLinkTrace.recordPumpTruncation(lifetime.sessionToken)
                }
                inputLinkBatch = inputLinkBatch.recording(inputLinkOrdinal)
                inputLinkTrace.tryBeginTarget(nativeEvent.traceRawId, nativeEvent.traceReceivedNs, lifetime.sessionToken)
                if (inputLinkTrace.isEnabled() && nativeEvent.status != CJGUI_INTERNAL_RENDERER_OK) {
                    inputLinkTrace.trace("failure", "kind=pump status=${nativeEvent.status}", lifetime.sessionToken)
                }
                cjguiOwnerTraceBoundary(lifetime.sessionToken, 0u64, 305u32, nativeEvent.eventKind, 0u32,
                    nativeEvent.inputSequence, UInt64.Max)
                ownerTurns.traceOwnerPhase("pump_native_poll", pollStarted)
                cjguiOwnerTraceBoundary(lifetime.sessionToken, 0u64, 306u32, nativeEvent.eventKind, 0u32,
                    nativeEvent.inputSequence, UInt64.Max)
                if ((nativeEvent.eventKind == 27u32 || (nativeEvent.eventKind >= 45u32 && nativeEvent.eventKind <= 47u32)) &&
                    diagnostics.sceneWriteTraceEnabled()) {
                    inputFeedback.traceConsumedTabPointer(diagnostics, nativeEvent)
                }
                nativeOutcome.recordStatus(nativeEvent.status)
                waitMs = 0u32
                if (nativeEvent.eventKind == 1u32 || nativeEvent.status != CJGUI_INTERNAL_RENDERER_OK) {
                    let open = retirement.finishNativePumpFailure(nativeEvent.eventKind, nativeEvent.status)
                    return this.returned(open, didApply, wheelBatch, inputLinkBatch)
                }
                if (nativeEvent.eventKind == 0u32) {
                    inputReceipts.noteInputBoundary(wheelBatch)
                    break
                }
                let admitted = match (inputReceipts.admitDequeued(nativeEvent, wheelBatch)) {
                    case Some(value) => value
                    case None => continue
                }
                if (admitted.owesModalProjection) { requiresProjection = true }
                let prefixTarget = admitted.target
                let prefixMember = admitted.prefixMember
                if (prefixMember < 0) {
                    let refusal = nativeEvents.rejectPrefix(nativeEvent)
                    requiresInteractionPaint = requiresInteractionPaint || refusal.requiresPaint
                    didApply = didApply || refusal.didApply
                    requiresProjection = requiresProjection || refusal.requiresProjection
                    if (refusal.shouldClose) { surface.close(); return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch) }
                    continue
                }
                var dragEdgeFractionConsumed = false
                try {
                    if ((nativeEvent.eventKind == 35u32 || nativeEvent.eventKind == 34u32) && nativeEvent.inputSequence != 0u64) {
                        if (let Some(resident) <- nativeEvents.beginCaretDispatch(nativeEvent, prefixTarget)) {
                            didApply = didApply || resident.didApply
                            if (resident.shouldClose) { surface.close() }
                            return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch)
                        }
                    }
                    if (inputReceipts.retireCommandIfRequired(admitted.retiredCommand, nativeEvent.eventKind,
                        nativeEvent.projectionVersion)) { continue }
                    // Owner/selection input retires an unsubmitted candidate before its
                    // callback. A proven framework viewport wheel only requests a new
                    // position; its post-dispatch generation chain decides whether A
                    // may finish. No incomplete layout or accepted event is reused.
                    let deferOwnerDisplayRetirement = nativeEvent.eventKind == 34u32 &&
                        internalRendererOwnerCommandReceiptSupported() &&
                        admitted.commandPolicy == 1u32
                    if (!deferOwnerDisplayRetirement && !wheelPreparation.canRetainPreparationForFrameworkWheel(nativeEvent, wheelBatch)) {
                        candidateCancellation.cancel("accepted_input")
                    }
                    if (nativeEvent.eventKind == 51u32 && nativeEvent.installedRangeOwned) {
                        let accepted = inputReceipts.dispatchCapturedRange(nativeEvent)
                        didApply = didApply || accepted
                        requiresProjection = true
                        // A refused capture changed nothing owed to a later scene.
                        if (accepted && cjguiKeyboardWorkEndsDrain(51u32)) {
                            eventSchedule.noteKeyboardOwnerWork()
                            break
                        }
                        continue
                    }
                    if (nativeEvent.eventKind == 35u32) {
                        let routed = keyInput.dispatchPlainEvent35(nativeEvent, surface)
                        if (routed.finishCaretAtBoundary) { let _ = keyInput.finishBoundaryCaret() }
                        didApply = didApply || routed.didApply
                        requiresProjection = requiresProjection || routed.requiresProjection
                        match (routed.action) {
                            case CjguiKeyPumpAction.NextEvent => ()
                            case CjguiKeyPumpAction.BreakDrain =>
                                if (cjguiKeyboardWorkEndsDrain(35u32)) { eventSchedule.noteKeyboardOwnerWork() }
                                break
                            case CjguiKeyPumpAction.StopPump => return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch)
                            case CjguiKeyPumpAction.CloseWindow =>
                                surface.close()
                                return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch)
                        }
                    } else if (nativeEvent.eventKind == 36u32 && nativeEvents.routeContextMenuDismiss(nativeEvent, surface)) {
                        didApply = true
                        requiresProjection = true
                    } else if (nativeEvent.eventKind == 31u32 && nativeEvents.routeContextMenuOutsideFocus(nativeEvent, surface)) {
                        // The outside focus and its paired activation come from the
                        // same physical click. Dismiss through event 36, then suppress
                        // only that target's activation for this FIFO turn.
                        didApply = true
                        requiresProjection = true
                    } else if (nativeEvent.eventKind == 27u32 && contextMenu.consumeOutsideActivation(nativeEvent)) {
                        // Deliberately consumed: a click outside dismisses the menu
                        // without activating the underlying node on the same press.
                    } else if ((nativeEvent.eventKind == 27u32 || nativeEvent.eventKind == 31u32) &&
                        nativeEvents.routeAnchoredMenuOutside(nativeEvent, surface)) {
                        didApply = true
                        requiresProjection = true
                    } else if ((nativeEvent.eventKind >= 27u32 && nativeEvent.eventKind <= 31u32) || nativeEvent.eventKind ==
                        36u32 || nativeEvent.eventKind == 51u32) {
                        let wheel = CjguiWindowWheelPayload(nativeEvent, internalRendererFormEventText(lifetime.sessionToken))
                        let gate = nodeInput.admitConsumedNode(nativeEvent, wheel, contextMenu, diagnostics)
                        if (wheel.malformed()) {
                            let refusal = nodeInput.rejectMalformedWheel(Int64(nativeEvent.nodeId))
                            didApply = didApply || refusal.didApply
                            if (refusal.shouldClose) { surface.close(); return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch) }
                            continue
                        }
                        let wheelDispatch = match (nodeInput.beginAdmittedWheel(nativeEvent, gate, wheel, wheelBatch)) {
                            case Some(value) => value
                            case None => continue
                        }
                        // An exception or an early result below still owes this acquired drag-edge receipt.
                        dragEdgeFractionConsumed = wheelDispatch.dragEdgeFractionConsumed
                        let routed = nodeInput.dispatchAfterWheel(nativeEvent, gate, wheel, wheelDispatch, wheelBatch,
                            prefixMember, inputLinkOrdinal, focusRequests)
                        didApply = didApply || routed.didApply
                        requiresProjection = requiresProjection || routed.requiresProjection
                        requiresInteractionPaint = requiresInteractionPaint || routed.requiresInteractionPaint
                        ownerTraceTargetApplied = ownerTraceTargetApplied || routed.ownerTraceTargetApplied
                        if (routed.shouldClose) { surface.close(); return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch) }
                        if (routed.didApply && nativeEvent.eventKind == 51u32 && cjguiKeyboardWorkEndsDrain(51u32)) {
                            eventSchedule.noteKeyboardOwnerWork()
                            break
                        }
                    } else {
                        let effect = nativeEvents.dispatch(nativeEvent, inputLinkOrdinal, deferOwnerDisplayRetirement, requiresProjection)
                        didApply = didApply || effect.didApply
                        requiresProjection = requiresProjection || effect.requiresProjection
                        requiresInteractionPaint = requiresInteractionPaint || effect.requiresPaint
                        if (effect.shouldClose) {
                            surface.close()
                            return this.returned(lifetime.isOpen, didApply, wheelBatch, inputLinkBatch)
                        }
                        // A command may change the owner without reporting an applied
                        // edit; the next drain releases the hold at once when nothing is owed.
                        if (nativeEvent.eventKind == 34u32 && cjguiKeyboardWorkEndsDrain(34u32)) {
                            eventSchedule.noteKeyboardOwnerWork()
                            break
                        }
                        if (effect.didApply && cjguiKeyboardWorkEndsDrain(nativeEvent.eventKind)) {
                            eventSchedule.noteKeyboardOwnerWork()
                            break
                        }
                    }
                } catch (error: Exception) {
                    inputReceipts.abandonDispatch(prefixMember)
                    throw error
                } finally {
                    inputReceipts.finishDispatch(nativeEvent, dragEdgeFractionConsumed, prefixMember)
                }
            }
        } finally {
            eventSchedule.endDrain()
            ownerTurns.traceOwnerPhase("pump_fifo_drain", drainStarted)
        }
        return CjguiInputDrainOutcome(didApply, requiresProjection, requiresInteractionPaint,
            wheelBatch, inputLinkBatch, ownerTraceTargetApplied)
    }
}
