package cjgui

/// The scalar changes produced by one consumed native event, before FIFO terminal acknowledgement.
struct CjguiWindowNativeEventEffect {
    let didApply: Bool
    let requiresProjection: Bool
    let requiresPaint: Bool
    let shouldClose: Bool

    init(applied!: Bool = false, projection!: Bool = false, paint!: Bool = false, close!: Bool = false) {
        didApply = applied
        requiresProjection = projection
        requiresPaint = paint
        shouldClose = close
    }
}

/// Dispatches native signals against this window's live input owners. The drain combines the returned
/// flags and performs a requested close before settling the original native FIFO item.
class CjguiWindowNativeEventDispatch {
    private let selectionInput: CjguiWindowSelectionInput
    private let closeRequests: CjguiWindowCloseRequests
    private let inputFeedback: CjguiWindowInputFeedback
    private let pointerInput: CjguiWindowPointerInput
    private let pointerAccess: CjguiWindowPointerContext
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let ownerTurns: CjguiWindowOwnerTurns
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let controller: CjguiComposableUiController
    private let dataTransferState: CjguiWindowDataTransferState
    private let transferLedger: CjguiComposableUiTransferLedger
    private let commandState: CjguiWindowCommandState
    private let contextMenu: CjguiWindowContextMenu
    private let focusPublication: CjguiWindowFocusPublication
    private let caretInput: CjguiWindowCaretInput
    private let compositionDelivery: CjguiWindowCompositionDelivery
    private let textSelectionTransfer: CjguiWindowSelectionTransfer

    init(selectionInput: CjguiWindowSelectionInput, closeRequests: CjguiWindowCloseRequests, inputFeedback: CjguiWindowInputFeedback,
        pointerInput: CjguiWindowPointerInput, pointerAccess: CjguiWindowPointerContext,
        inputLinkTrace: CjguiWindowInputLinkTracer, ownerTurns: CjguiWindowOwnerTurns,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        controller: CjguiComposableUiController, dataTransferState: CjguiWindowDataTransferState,
        transferLedger: CjguiComposableUiTransferLedger,
        commandState: CjguiWindowCommandState, contextMenu: CjguiWindowContextMenu,
        focusPublication: CjguiWindowFocusPublication, caretInput: CjguiWindowCaretInput,
        compositionDelivery: CjguiWindowCompositionDelivery, textSelectionTransfer: CjguiWindowSelectionTransfer) {
        this.selectionInput = selectionInput
        this.closeRequests = closeRequests
        this.inputFeedback = inputFeedback
        this.pointerInput = pointerInput
        this.pointerAccess = pointerAccess
        this.inputLinkTrace = inputLinkTrace
        this.ownerTurns = ownerTurns
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.controller = controller
        this.dataTransferState = dataTransferState
        this.transferLedger = transferLedger
        this.commandState = commandState
        this.contextMenu = contextMenu
        this.focusPublication = focusPublication
        this.caretInput = caretInput
        this.compositionDelivery = compositionDelivery
        this.textSelectionTransfer = textSelectionTransfer
    }

    func rejectPrefix(event: InternalRendererPumpResult): CjguiWindowNativeEventEffect {
        if (event.eventKind == 47u32 && event.bindingEpoch != 0u64) {
            let paint = inputFeedback.dispatchPumpedInteraction(event, consumeHelpRefresh: false)[0]
            return CjguiWindowNativeEventEffect(paint: paint)
        }
        let refused = controller.rejectUiEvent(Int64(event.eventKind), Int64(event.nodeId))
        return CjguiWindowNativeEventEffect(applied: refused.didApply, projection: true, close: refused.shouldClose)
    }

    func beginCaretDispatch(event: InternalRendererPumpResult,
        target: CjguiComposableUiLayoutNode): ?CjguiWindowNativeEventEffect {
        caretInput.beginPumpedDispatch(event, target)
        if (event.eventKind == 35u32 && target.nodeId != Int64(event.nodeId)) {
            if (let Some(result) <- caretInput.dispatchResidentTextIntent(event, controller)) {
                return Some(CjguiWindowNativeEventEffect(applied: result.didApply, close: result.shouldClose))
            }
            return Some(CjguiWindowNativeEventEffect())
        }
        return None
    }

    func routeContextMenuDismiss(event: InternalRendererPumpResult, surface: CjguiWindowInputActions): Bool {
        let dispatch = match (contextMenu.dispatchDismiss(event, focusPublication)) {
            case Some(value) => value
            case None => return false
        }
        if (dispatch.shouldClose) { surface.close() }
        return dispatch.didApply || dispatch.shouldClose
    }

    func routeAnchoredMenuOutside(event: InternalRendererPumpResult, surface: CjguiWindowInputActions): Bool {
        if (let Some(dispatch) <- contextMenu.dispatchAnchoredMenuOutside(event, focusPublication)) {
            if (dispatch.shouldClose) { surface.close() }
            return dispatch.didApply || dispatch.shouldClose
        }
        return false
    }

    func routeContextMenuOutsideFocus(event: InternalRendererPumpResult, surface: CjguiWindowInputActions): Bool {
        let dispatch = match (contextMenu.dispatchOutsideFocus(event, focusPublication)) {
            case Some(value) => value
            case None => return false
        }
        if (dispatch.shouldClose) { surface.close() }
        return true
    }

    func dispatch(event: InternalRendererPumpResult, inputOrdinal: UInt64, deferOwnerDisplayRetirement: Bool,
        projectionRequested: Bool): CjguiWindowNativeEventEffect {
        let kind = event.eventKind
        if (kind == 24u32 || kind == 42u32) {
            if (let Some(decision) <- closeRequests.routeConsumedCloseIntent(kind)) {
                return CjguiWindowNativeEventEffect(applied: decision.didApply, projection: !decision.shouldClose,
                    close: decision.shouldClose)
            }
        } else if (kind == 11u32) {
            let (rejection, paint) = inputFeedback.rejectRefusedInput(caretInput)
            return CjguiWindowNativeEventEffect(applied: rejection.didApply, projection: !rejection.shouldClose,
                paint: paint, close: rejection.shouldClose)
        } else if (kind >= 37u32 && kind <= 40u32) {
            if (inputLinkTrace.isEnabled() && event.nodeKind == UInt32(CJGUI_COMPOSABLE_UI_TEXT)) {
                inputLinkTrace.traceConsumedTextPointer(ownerTurns, nativeLifetime, inputOrdinal,
                    kind, event.nodeId, event.projectionVersion)
            }
            let (delivery, painted) = pointerInput.dispatchPumpPointerEvent(pointerAccess, event)
            return CjguiWindowNativeEventEffect(applied: delivery.didApply, projection: !delivery.shouldClose && !painted,
                close: delivery.shouldClose)
        } else if (kind >= 43u32 && kind <= 47u32) {
            let (paint, help) = inputFeedback.dispatchPumpedInteraction(event)
            return CjguiWindowNativeEventEffect(projection: help, paint: paint)
        } else if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_OWNED_TEXT_CLIPBOARD_PASTE) {
            if (let Some(provider) <- (controller as CjguiComposableUiOwnedTextClipboardProvider)) {
                if (let Some(paste) <- cjguiOwnedTextClipboardPaste(event, nativeLifetime)) {
                    let dispatched = provider.applyOwnedTextClipboardPaste(paste)
                    return CjguiWindowNativeEventEffect(applied: dispatched.didApply,
                        projection: dispatched.didApply && !dispatched.shouldClose, close: dispatched.shouldClose)
                }
            }
            return CjguiWindowNativeEventEffect()
        } else if ((kind >= 48u32 && kind <= 50u32) || kind == 53u32 || kind == 54u32) {
            let transfer = dataTransferState.dispatchPumpEvent(event, nativeLifetime, nativeOutcome, controller, transferLedger)
            if (let Some(delivery) <- transfer.dispatch) {
                return CjguiWindowNativeEventEffect(applied: delivery.didApply, projection: transfer.requiresProjection,
                    close: delivery.shouldClose)
            }
            return CjguiWindowNativeEventEffect(projection: transfer.requiresProjection)
        } else if (kind == 33u32) {
            let routed = selectionInput.deliverConsumed(event)
            return CjguiWindowNativeEventEffect(applied: routed.didApply, close: routed.shouldClose)
        } else if (kind == 41u32 || kind == 34u32) {
            let command = commandState.dispatchPumpCommand(internalRendererFormEventText(nativeLifetime.sessionToken), event,
                deferOwnerDisplayRetirement, contextMenu, focusPublication, caretInput)
            let close = match (command.dispatch) { case Some(value) => value.shouldClose; case None => false }
            return CjguiWindowNativeEventEffect(applied: command.didApply, projection: command.requiresProjection, close: close)
        } else if (kind == 52u32) {
            return compositionDelivery.dispatchInDrain(event, projectionRequested, ownerTurns, textSelectionTransfer)
        } else if (kind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST) {
            if (contextMenu.routeContextMenuRequest(event)) { return CjguiWindowNativeEventEffect(projection: true) }
            let rejection = controller.rejectUiEvent(Int64(kind), Int64(event.nodeId))
            return CjguiWindowNativeEventEffect(applied: rejection.didApply, close: rejection.shouldClose)
        } else if (kind == 32u32) {
            return CjguiWindowNativeEventEffect(projection: true)
        }
        return CjguiWindowNativeEventEffect()
    }
}
