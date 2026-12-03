package cjgui

interface CjguiWindowInputActions <: CjguiWindowPlainKeyNavigation {
    func close(): Unit
}

struct CjguiDrainedInput {
    let didApply: Bool
    let requiresProjection: Bool
    let requiresInteractionPaint: Bool
    let wheel: CjguiWindowWheelBatch
    let trace: CjguiInputLinkPumpBatch
    let targetApplied: Bool

    init(applied: Bool, projection: Bool, paint: Bool, wheel: CjguiWindowWheelBatch,
        trace: CjguiInputLinkPumpBatch, targetApplied: Bool) {
        didApply = applied
        requiresProjection = projection
        requiresInteractionPaint = paint
        this.wheel = wheel
        this.trace = trace
        this.targetApplied = targetApplied
    }
}

enum CjguiInputDrainOutcome {
    | Returned(CjguiComposableUiWindowPumpResult)
    | Drained(CjguiDrainedInput)
}

/// Consumes the native FIFO against its original displayed scene. Publication starts only after the
/// complete drain, except when a callback or native failure has already produced a terminal result.
class CjguiWindowInputDrain {
    private let polling: CjguiWindowNativeInputPoll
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

    init(polling: CjguiWindowNativeInputPoll, inputReceipts: CjguiWindowInputReceipts,
        keyInput: CjguiWindowKeyInput, nodeInput: CjguiWindowNodeInput,
        nativeEvents: CjguiWindowNativeEventDispatch, eventSchedule: CjguiWindowEventSchedule,
        ownerTurns: CjguiWindowOwnerTurns, lifetime: CjguiWindowNativeLifetime,
        wheelPreparation: CjguiWindowWheelPreparation,
        candidateCancellation: CjguiWindowCandidateCancellation, diagnostics: CjguiWindowDiagnostics,
        contextMenu: CjguiWindowContextMenu, focusRequests: CjguiWindowFocusRequests,
        scrollState: CjguiWindowScrollState, selectionSubmission: CjguiWindowSelectionSubmission,
        retirement: CjguiWindowSessionRetirement) {
        this.polling = polling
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

    private func returned(open: Bool, didApply: Bool): CjguiInputDrainOutcome {
        return CjguiInputDrainOutcome.Returned(eventSchedule.completeInput(open, didApply, selectionSubmission))
    }

    func consume(timeoutMs: UInt32, surface: CjguiWindowInputActions): CjguiInputDrainOutcome {
        var didApply = false
        var requiresProjection = false
        let wheelBatch = scrollState.beginWheelBatch()
        var requiresInteractionPaint = eventSchedule.hasPaint
        eventSchedule.completePaint()
        var waitMs = eventSchedule.inputDrainWait(timeoutMs)
        let drainBudget = CjguiComposableUiEventDrainBudget()
        // The input trace follows one native FIFO drain as a local batch. The
        // request epoch is sampled before pumping because projection requests
        // are issued only after this drain completes.
        var poll = polling
        poll.beginBatch()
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
                let nativeEvent = poll.next(waitMs)
                let inputLinkOrdinal = poll.ordinal
                waitMs = 0u32
                if (nativeEvent.eventKind == 1u32 || nativeEvent.status != CJGUI_INTERNAL_RENDERER_OK) {
                    let open = retirement.finishNativePumpFailure(nativeEvent.eventKind, nativeEvent.status)
                    return this.returned(open, didApply)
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
                    if (refusal.shouldClose) { surface.close(); return this.returned(lifetime.isOpen, didApply) }
                    continue
                }
                var dragEdgeFractionConsumed = false
                try {
                    if (let Some(resident) <- nativeEvents.beginCaretDispatch(nativeEvent, prefixTarget)) {
                        didApply = didApply || resident.didApply
                        if (resident.shouldClose) { surface.close() }
                        return this.returned(lifetime.isOpen, didApply)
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
                        continue
                    }
                    if (nativeEvent.eventKind == 35u32) {
                        let routed = keyInput.dispatchPlainEvent35(nativeEvent, surface)
                        if (routed.finishCaretAtBoundary) { let _ = keyInput.finishBoundaryCaret() }
                        didApply = didApply || routed.didApply
                        requiresProjection = requiresProjection || routed.requiresProjection
                        match (routed.action) {
                            case CjguiKeyPumpAction.NextEvent => ()
                            case CjguiKeyPumpAction.BreakDrain => break
                            case CjguiKeyPumpAction.StopPump => return this.returned(lifetime.isOpen, didApply)
                            case CjguiKeyPumpAction.CloseWindow =>
                                surface.close()
                                return this.returned(lifetime.isOpen, didApply)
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
                    } else if ((nativeEvent.eventKind >= 27u32 && nativeEvent.eventKind <= 31u32) || nativeEvent.eventKind ==
                        36u32 || nativeEvent.eventKind == 51u32) {
                        let wheel = CjguiWindowWheelPayload(nativeEvent, internalRendererFormEventText(lifetime.sessionToken))
                        let gate = nodeInput.admitConsumedNode(nativeEvent, wheel, contextMenu, diagnostics)
                        if (wheel.malformed()) {
                            let refusal = nodeInput.rejectMalformedWheel(Int64(nativeEvent.nodeId))
                            didApply = didApply || refusal.didApply
                            if (refusal.shouldClose) { surface.close(); return this.returned(lifetime.isOpen, didApply) }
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
                        if (routed.shouldClose) { surface.close(); return this.returned(lifetime.isOpen, didApply) }
                    } else {
                        let effect = nativeEvents.dispatch(nativeEvent, inputLinkOrdinal, deferOwnerDisplayRetirement, requiresProjection)
                        didApply = didApply || effect.didApply
                        requiresProjection = requiresProjection || effect.requiresProjection
                        requiresInteractionPaint = requiresInteractionPaint || effect.requiresPaint
                        if (effect.shouldClose) {
                            surface.close()
                            return this.returned(lifetime.isOpen, didApply)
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
        return CjguiInputDrainOutcome.Drained(CjguiDrainedInput(didApply, requiresProjection,
            requiresInteractionPaint, wheelBatch, poll.batch, ownerTraceTargetApplied))
    }
}
