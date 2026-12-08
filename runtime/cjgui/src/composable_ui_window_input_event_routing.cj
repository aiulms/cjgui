// Stateful event-routing owners called from the window's FIFO pump.
package cjgui

import std.env.*

struct CjguiSelectionInputOutcome {
    let didApply: Bool
    let shouldClose: Bool
    let acceptedOriginalSourceChoice: Bool
    init(didApply: Bool, shouldClose: Bool, acceptedOriginalSourceChoice: Bool) {
        this.didApply = didApply
        this.shouldClose = shouldClose
        this.acceptedOriginalSourceChoice = acceptedOriginalSourceChoice
    }
}

/// Selection event 33: the actual read/commit/dispatch transaction. Only pump
/// close/return and the outer catch/finally stay with the window.
class CjguiWindowSelectionInput {
    private let textBinding: CjguiWindowTextBinding
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let turns: CjguiWindowOwnerTurns
    private let restoration: CjguiWindowSelectionRestoreLifecycle
    private let focusRegistration: CjguiWindowFocusRegistration
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let completion: CjguiSelectionCompletionPublication
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let initialTextFocus: CjguiWindowInitialTextFocus
    private let focusPublication: CjguiWindowFocusPublication
    private let controller: CjguiComposableUiController
    private let selectionGeometry: CjguiWindowSelectionGeometryState
    private let textPositions: CjguiWindowTextPositions
    private let instanceToken: Int64
    private var staleOwnedSelectionEvents: Int64 = 0
    private var stalePresentationSelectionEvents: Int64 = 0

    init(textBinding: CjguiWindowTextBinding, nativeLifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication, turns: CjguiWindowOwnerTurns,
        restoration: CjguiWindowSelectionRestoreLifecycle, focusRegistration: CjguiWindowFocusRegistration,
        projectionRefresh: CjguiWindowProjectionRefresh, completion: CjguiSelectionCompletionPublication,
        textSelectionTransfer: CjguiWindowSelectionTransfer, ownerHandoff: CjguiWindowOwnerHandoff,
        initialTextFocus: CjguiWindowInitialTextFocus, focusPublication: CjguiWindowFocusPublication,
        controller: CjguiComposableUiController, selectionGeometry: CjguiWindowSelectionGeometryState,
        textPositions: CjguiWindowTextPositions, instanceToken: Int64) {
        this.textBinding = textBinding
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.turns = turns
        this.restoration = restoration
        this.focusRegistration = focusRegistration
        this.projectionRefresh = projectionRefresh
        this.completion = completion
        this.textSelectionTransfer = textSelectionTransfer
        this.ownerHandoff = ownerHandoff
        this.initialTextFocus = initialTextFocus
        this.focusPublication = focusPublication
        this.controller = controller
        this.selectionGeometry = selectionGeometry
        this.textPositions = textPositions
        this.instanceToken = instanceToken
    }

    func resetForOpen(): Unit { staleOwnedSelectionEvents = 0; stalePresentationSelectionEvents = 0 }
    func staleCount(): Int64 { return staleOwnedSelectionEvents }
    func stalePresentationCount(): Int64 { return stalePresentationSelectionEvents }

    @When[os == "Windows"]
    func finishWindowsSelectionGestureDecision(event: InternalRendererPumpResult,
        acceptedSourceChoice: Bool): Unit {
        selectionGeometry.finishWindowsSelectionGestureDecision(textBinding, nativeLifetime, instanceToken,
            event, acceptedSourceChoice)
    }

    func deliverConsumed(event: InternalRendererPumpResult): CjguiSelectionInputOutcome {
        let result = this.route(event)
        if (!result.shouldClose) { cjguiFinishWindowSelectionGesture(this, event, result.acceptedOriginalSourceChoice) }
        return result
    }

    func route(event: InternalRendererPumpResult): CjguiSelectionInputOutcome {
        var didApply = false
        var acceptedOriginalSourceChoice = false
        let nodeId = Int64(event.nodeId)
        let resolved = this.resolveSelectionEvent(event, nodeId)
        if (resolved.nodeId == nodeId) {
            var acceptSelection = true
            if (resolved.nodeId == textBinding.surface.nodeId &&
                resolved.resourceId == textBinding.surface.resourceId) {
                if (let Some(session) <- textBinding.session) {
                    // Budget is read at the original adoption point, after target
                    // resolution. Do not cache it before native/session callbacks.
                    let adoption = cjguiAdoptNativeSelection(event, session, resolved, scenes.input,
                        nativeLifetime.sessionToken, turns.budget.isSome())
                    acceptSelection = adoption.accepted
                    if (adoption.needsPacedCommit) {
                        let semantic = session.freezeSelectionTicket()
                        let start16 = Int64(event.selectionStart)
                        let end16 = Int64(event.selectionEnd)
                        let reversed = adoption.humanSourceSelection && this.nativeSourceDragIsReversed(event)
                        let anchor16 = if (reversed) { end16 } else { start16 }
                        let focus16 = if (reversed) { start16 } else { end16 }
                        // Keep the real native readback inside the existing ticket
                        // commit guard; callback reentry is checked against live scene.
                        acceptSelection = session.commitSelectionTicket(semantic, anchor16, focus16, { =>
                            let current = internalRendererReadComposableSelection(nativeLifetime.sessionToken,
                                resolved.nodeId, resolved.resourceId, resolved.nodeKind,
                                scenes.input.version, resolved.value)
                            return current[0] == CJGUI_INTERNAL_RENDERER_OK &&
                                current[1] == Int64(event.selectionStart) &&
                                current[2] == Int64(event.selectionEnd)
                        })
                        if (acceptSelection && adoption.humanSourceSelection) {
                            let pending = restoration.pendingId()
                            if (pending >= 0) { restoration.finish(pending, "human_selection_superseded") }
                            textPositions.invalidatePlainAffinity()
                        }
                    }
                    if (!acceptSelection) { staleOwnedSelectionEvents += 1 }
                }
            }
            if (acceptSelection) {
                acceptedOriginalSourceChoice = resolved.nodeId == textBinding.surface.nodeId &&
                    resolved.resourceId == textBinding.surface.resourceId && textBinding.session.isSome()
                focusPublication.rememberInteraction(resolved, 33,
                    Int64(event.selectionStart), Int64(event.selectionEnd))
                focusRegistration.registerInstalledRangeForNativeFocus(projectionRefresh, resolved,
                    acceptedSourceSelection: true, selectionStart16: Int64(event.selectionStart),
                    selectionEnd16: Int64(event.selectionEnd), traceOrigin: "native_selection")
                let selectionBindingEpoch = textBinding.nativeEpoch
                let selectionText = if (internalRendererVisualTextDragCrossFragment(nativeLifetime.sessionToken)) {
                    "native_visual_cross"
                } else {
                    ""
                }
                let selection = controller.applyUiEvent(CjguiComposableUiEvent(resolved, 33, selectionText,
                    Int64(event.selectionStart), Int64(event.selectionEnd), Int64(event.projectionVersion)))
                didApply = didApply || selection.didApply
                if (selection.shouldClose) {
                    return CjguiSelectionInputOutcome(didApply, true, acceptedOriginalSourceChoice)
                }
                if (acceptedOriginalSourceChoice &&
                    resolved.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                    textBinding.nativeEpoch == selectionBindingEpoch &&
                    resolved.nodeId == textBinding.surface.nodeId &&
                    resolved.resourceId == textBinding.surface.resourceId &&
                    textSelectionTransfer.active().isSome() &&
                    !ownerHandoff.installationPending(initialTextFocus) &&
                    completion.installedSelectionCompletion(textBinding, nativeLifetime, textSelectionTransfer).isNone()) {
                    let _ = restoration.enqueueOwned(false, traceOrigin: "native_source_choice")
                }
            }
        }
        return CjguiSelectionInputOutcome(didApply, false, acceptedOriginalSourceChoice)
    }

    /// The accepted node a selection event is about: an input field by its own identity, or a
    /// pointer-interactive presentation TEXT node through the proxy readback below.
    private func resolveSelectionEvent(event: InternalRendererPumpResult,
        nodeId: Int64): CjguiComposableUiLayoutNode {
        if (event.nodeId == 0u64) { return CjguiComposableUiLayoutNode.missing() }
        let input = scenes.input.resolveSelection(nodeId, event.resourceId, Int64(event.nodeKind),
            Int64(event.projectionVersion))
        if (input.nodeId != nodeId && internalRendererReportsProxySelectionChanges()) {
            return this.resolveProxySelectionChange(event, nodeId)
        }
        return input
    }

    /// A selection change made on the native text proxy of a pointer-interactive presentation
    /// TEXT node. It is the person's choice only while the proxy still holds exactly that
    /// selection on that accepted node: an event queued before a framework installation no
    /// longer matches the proxy and is dropped here, so an installation never reads as a choice.
    private func resolveProxySelectionChange(event: InternalRendererPumpResult,
        nodeId: Int64): CjguiComposableUiLayoutNode {
        let target = scenes.input.resolvePresentationTextSelection(nodeId, event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId != nodeId || textBinding.session.isNone()) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let current = internalRendererReadComposableSelection(nativeLifetime.sessionToken, target.nodeId,
            target.resourceId, target.nodeKind, scenes.input.version, target.value)
        if (current[0] != CJGUI_INTERNAL_RENDERER_OK || current[1] != Int64(event.selectionStart) ||
            current[2] != Int64(event.selectionEnd)) {
            stalePresentationSelectionEvents += 1
            if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
                getStdOut().writeln("CJGUI_PRESENTATION_SELECTION_STALE node=${nodeId} " +
                    "event=${event.selectionStart}:${event.selectionEnd} current=${current[1]}:${current[2]} " +
                    "status=${current[0]} count=${stalePresentationSelectionEvents}")
            }
            return CjguiComposableUiLayoutNode.missing()
        }
        return target
    }

    @When[os == "macOS"]
    private func nativeSourceDragIsReversed(event: InternalRendererPumpResult): Bool {
        return event.selectionStart < event.selectionEnd &&
            internalRendererFormEventText(nativeLifetime.sessionToken) == "native_source_drag_reverse"
    }
    @When[os != "macOS"]
    private func nativeSourceDragIsReversed(_: InternalRendererPumpResult): Bool { false }

}

enum CjguiKeyPrefixKind {
    | ContinuePlainKey
    | SourceMirrorClick
    | SourceReadingClick
    | SelectionInstallPending
}

/// Synchronous bridge for the two visual navigation handlers already owned by
/// the window. KeyInput borrows this interface for one dispatch and never stores it.
interface CjguiWindowPlainKeyNavigation {
    func handlePlainHorizontalIntent(left: Bool, shift: Bool): CjguiPlainIntentDisposition
    func handlePlainVerticalIntent(down: Bool, shift: Bool): CjguiPlainIntentDisposition
    func resetPlainVerticalPreferredX(): Unit
}

enum CjguiKeyPumpAction {
    | NextEvent
    | BreakDrain
    | StopPump
    | CloseWindow
}

/// Small stack result returned to the FIFO; no callback or event is retained.
struct CjguiKeyPumpOutcome {
    let action: CjguiKeyPumpAction
    let didApply: Bool
    let requiresProjection: Bool
    let finishCaretAtBoundary: Bool

    init(action: CjguiKeyPumpAction, didApply!: Bool = false, requiresProjection!: Bool = false,
        finishCaretAtBoundary!: Bool = false) {
        this.action = action
        this.didApply = didApply
        this.requiresProjection = requiresProjection
        this.finishCaretAtBoundary = finishCaretAtBoundary
    }
}

/// Immediate key prefix. Source-click decisions go back to the window because
/// their concrete product/installed-source actions still live there; no scene
/// snapshot crosses that single synchronous action.
struct CjguiKeyPrefix {
    let kind: CjguiKeyPrefixKind
    let resolved: CjguiComposableUiLayoutNode
    let resolvedNavigate: CjguiComposableUiLayoutNode
    let text: String
    let nodeId: Int64
    let selectionStart: Int64
    let selectionEnd: Int64
    init(kind: CjguiKeyPrefixKind, resolved: CjguiComposableUiLayoutNode,
        resolvedNavigate: CjguiComposableUiLayoutNode, text: String, nodeId: Int64,
        selectionStart: Int64, selectionEnd: Int64) {
        this.kind = kind
        this.resolved = resolved
        this.resolvedNavigate = resolvedNavigate
        this.text = text
        this.nodeId = nodeId
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
    }
}

struct CjguiKeyPlainIntentOutcome {
    let handled: Bool
    let wroteOwner: Bool
    let selectionChanged: Bool
    let requiresProjection: Bool
    let continuePump: Bool
    init(handled: Bool, wroteOwner: Bool, selectionChanged: Bool, requiresProjection: Bool,
        continuePump: Bool) {
        this.handled = handled
        this.wroteOwner = wroteOwner
        this.selectionChanged = selectionChanged
        this.requiresProjection = requiresProjection
        this.continuePump = continuePump
    }
}

struct CjguiKeySourceClickOutcome {
    let consumed: Bool
    let applied: Bool
    init(consumed: Bool, applied: Bool) {
        this.consumed = consumed
        this.applied = applied
    }
}

class CjguiWindowKeyInput {
    private let scenes: CjguiWindowScenePublication
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let textBinding: CjguiWindowTextBinding
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let composition: CjguiWindowComposition
    private let detachedSourceReading: CjguiWindowDetachedSourceReading
    private let inputFeedback: CjguiWindowInputFeedback
    private let pointerInput: CjguiWindowPointerInput
    private let scrollState: CjguiWindowScrollState
    private let controller: CjguiComposableUiController
    private let textOwnerOperations: CjguiWindowTextOwnerOperations
    private let caretInput: CjguiWindowCaretInput
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let textPositions: CjguiWindowTextPositions
    private let focusPublication: CjguiWindowFocusPublication

    init(scenes: CjguiWindowScenePublication, nativeLifetime: CjguiWindowNativeLifetime,
        textBinding: CjguiWindowTextBinding, textSessionCounters: CjguiWindowTextSessionCounters,
        composition: CjguiWindowComposition, detachedSourceReading: CjguiWindowDetachedSourceReading,
        inputFeedback: CjguiWindowInputFeedback, pointerInput: CjguiWindowPointerInput,
        scrollState: CjguiWindowScrollState, controller: CjguiComposableUiController,
        textOwnerOperations: CjguiWindowTextOwnerOperations, caretInput: CjguiWindowCaretInput,
        nativeOutcome: CjguiWindowNativeOutcome, textPositions: CjguiWindowTextPositions,
        focusPublication: CjguiWindowFocusPublication) {
        this.scenes = scenes
        this.nativeLifetime = nativeLifetime
        this.textBinding = textBinding
        this.textSessionCounters = textSessionCounters
        this.composition = composition
        this.detachedSourceReading = detachedSourceReading
        this.inputFeedback = inputFeedback
        this.pointerInput = pointerInput
        this.scrollState = scrollState
        this.controller = controller
        this.textOwnerOperations = textOwnerOperations
        this.caretInput = caretInput
        this.nativeOutcome = nativeOutcome
        this.textPositions = textPositions
        this.focusPublication = focusPublication
    }

    /// Apply one already-classified owned-session intent. The host keeps its
    /// keyboard navigation and FIFO continue/break decisions, while the key
    /// owner controls caret admission, text mutation and position retirement.
    func dispatchOwnedPlainIntent(session: CjguiTextSession, plain: ?CjguiTextPlainIntent,
        sessionSurface: Bool, titleKeyboardText: String):
        CjguiKeyPlainIntentOutcome {
        if (caretInput.isDispatching() && caretInput.prefix().isSome() &&
            (titleKeyboardText == "deleteBackward" || titleKeyboardText == "deleteForward")) {
            if (!textOwnerOperations.preparePlainCaretMutation(nativeOutcome)) {
                return CjguiKeyPlainIntentOutcome(false, false, false, true, true)
            }
        }
        if (!sessionSurface || plain.isNone()) {
            return CjguiKeyPlainIntentOutcome(false, false, false, false, false)
        }
        let (outcome, selectionChanged) = textOwnerOperations.applyPlainKeyIntent(session, plain.getOrThrow(),
            titleKeyboardText, textSessionCounters, composition, focusPublication)
        if (outcome.wroteOwner) { textPositions.invalidatePlainAffinity() }
        return CjguiKeyPlainIntentOutcome(outcome.handled, outcome.wroteOwner, selectionChanged, false, false)
    }

    func dispatchSourceClick(prefix: CjguiKeyPrefix): CjguiKeySourceClickOutcome {
        if (let CjguiKeyPrefixKind.SourceMirrorClick <- prefix.kind) {
            let applied = prefix.resolved.nodeId == prefix.nodeId && detachedSourceReading.applyInstalledSourceClick(
                prefix.resolved, prefix.selectionStart, prefix.selectionEnd, caretInput, textOwnerOperations)
            return CjguiKeySourceClickOutcome(true, applied)
        }
        if (let CjguiKeyPrefixKind.SourceReadingClick <- prefix.kind) {
            let applied = prefix.resolved.nodeId == prefix.nodeId && detachedSourceReading.applyDetachedSourceClick(
                prefix.text, caretInput, textOwnerOperations)
            return CjguiKeySourceClickOutcome(true, applied)
        }
        return CjguiKeySourceClickOutcome(false, false)
    }

    func routePrefix(event: InternalRendererPumpResult): CjguiKeyPrefix {
        let nodeId = Int64(event.nodeId)
        let resolved = cjguiPumpKeyNavigationTarget(scenes.input, event)
        let resolvedNavigate = cjguiPumpKeyNavigateOwnedTarget(scenes.input, event, resolved)
        let text = internalRendererFormEventText(nativeLifetime.sessionToken)
        let kind = match (cjguiPumpKeyTextRoute(text)) {
            case CjguiPumpKeyTextRoute.SourceMirrorClick => CjguiKeyPrefixKind.SourceMirrorClick
            case CjguiPumpKeyTextRoute.SourceReadingClick => CjguiKeyPrefixKind.SourceReadingClick
            case CjguiPumpKeyTextRoute.SelectionInstallPending =>
                textSessionCounters.recordRefusedDecision()
                composition.noteReason("selection_install_pending")
                cjguiPumpKeyTraceSelectionInstallPending(event)
                CjguiKeyPrefixKind.SelectionInstallPending
            case CjguiPumpKeyTextRoute.Plain => CjguiKeyPrefixKind.ContinuePlainKey
        }
        return CjguiKeyPrefix(kind, resolved, resolvedNavigate, text, nodeId,
            Int64(event.selectionStart), Int64(event.selectionEnd))
    }

    /// A tab title, bound divider or scrollbar can consume a navigation
    /// key after the owned text path declines. Re-read native text at each
    /// original read because an earlier focus callback can change it.
    func dispatchUnclaimedNavigation(event: InternalRendererPumpResult,
        prefix: CjguiKeyPrefix): (Bool, Bool) {
        let node = prefix.resolved
        let nodeId = prefix.nodeId
        let text = prefix.text
        let titleOwnsKeyboard = cjguiPumpKeyTabsTitleOwned(node, nodeId, text)
        let titleStepApplied = titleOwnsKeyboard && inputFeedback.applyTabsTitleNavigation(node, text)
        let splitKeyboardText = internalRendererFormEventText(nativeLifetime.sessionToken)
        let splitOwnsKeyboard = node.nodeId == nodeId && inputFeedback.isSplitSizeNavigation(splitKeyboardText) &&
            cjguiWindowSplitStateForDivider(node).isSome()
        let splitStepApplied = splitOwnsKeyboard && inputFeedback.applySplitStateKeyboardStep(node, splitKeyboardText)
        let scrollbarStep = cjguiPumpKeyScrollbarStep(pointerInput, scrollState, node, nodeId,
            internalRendererFormEventText(nativeLifetime.sessionToken))
        if (cjguiPumpKeyCaretIntentOwned(prefix.resolvedNavigate, nodeId, text)) {
            // The product resolves this intent against its own SourceMap;
            // the framework only reports which key was pressed.
            let dispatch = controller.applyUiEvent(cjguiPumpKeyNavigationEvent(prefix.resolvedNavigate, text, event))
            return (dispatch.didApply, dispatch.shouldClose)
        } else if (titleOwnsKeyboard) {
            return (titleStepApplied, false)
        } else if (splitOwnsKeyboard) {
            return (splitStepApplied, false)
        } else if (scrollbarStep.owns) {
            return (scrollbarStep.applied, false)
        } else if (cjguiPumpKeyPresentationOwned(node, nodeId, nativeLifetime.sessionToken)) {
            let dispatch = controller.applyUiEvent(cjguiPumpKeyNavigationEvent(node,
                internalRendererFormEventText(nativeLifetime.sessionToken), event))
            return (dispatch.didApply, dispatch.shouldClose)
        } else {
            let rejection = controller.rejectUiEvent(35, nodeId)
            return (rejection.didApply, rejection.shouldClose)
        }
    }

    /// Dispatch the ordinary event-35 path in original order: freeze its text
    /// prefix, settle source clicks, honor install deferral, route owned-session
    /// navigation/editing, then give the live fallback to the product.
    func finishBoundaryCaret(): Bool { return textOwnerOperations.finishBoundaryCaret() }

    func dispatchPlainEvent35(event: InternalRendererPumpResult,
        navigation: CjguiWindowPlainKeyNavigation): CjguiKeyPumpOutcome {
        let prefix = this.routePrefix(event)
        let sourceClick = this.dispatchSourceClick(prefix)
        if (sourceClick.consumed) {
            return CjguiKeyPumpOutcome(CjguiKeyPumpAction.StopPump, didApply: sourceClick.applied)
        }
        if (let CjguiKeyPrefixKind.SelectionInstallPending <- prefix.kind) {
            return CjguiKeyPumpOutcome(CjguiKeyPumpAction.NextEvent)
        }

        if (let Some(session) <- textBinding.session) {
            let sessionSurface = cjguiPumpKeySessionSurface(event, prefix.resolved,
                textBinding.surface.nodeId, textBinding.surface.resourceId, textBinding.surface.nodeKind)
            let shiftHeld = (event.modifierFlags & 0x020000) != 0
            let plainIntent = cjguiPumpKeyPlainIntent(prefix.text, sessionSurface, shiftHeld,
                event.modifierFlags, prefix.resolved.nodeKind)

            // Keep the native support read behind the same key/session short
            // circuit and at the same point after plain-intent classification.
            let horizontalVisualSupported = ((prefix.text == "left" || prefix.text == "right") &&
                sessionSurface) && internalRendererSelectionTransferSupported()
            let visualStep = this.dispatchSessionVisualNavigation(sessionSurface, plainIntent,
                prefix.text, shiftHeld, horizontalVisualSupported, navigation)
            if (visualStep.terminate) {
                return CjguiKeyPumpOutcome(CjguiKeyPumpAction.StopPump, didApply: true,
                    finishCaretAtBoundary: visualStep.atBoundary)
            }
            if (!shiftHeld && plainIntent.isSome() &&
                (prefix.text == "left" || prefix.text == "right")) {
                navigation.resetPlainVerticalPreferredX()
            }

            let routed = this.dispatchOwnedPlainIntent(session, plainIntent, sessionSurface, prefix.text)
            let requiresProjection = routed.requiresProjection ||
                (routed.handled && !routed.wroteOwner && routed.selectionChanged) || routed.wroteOwner
            if (routed.continuePump) {
                return CjguiKeyPumpOutcome(CjguiKeyPumpAction.NextEvent,
                    requiresProjection: requiresProjection)
            }
            if (routed.handled) {
                return CjguiKeyPumpOutcome(
                    if (routed.wroteOwner) { CjguiKeyPumpAction.BreakDrain }
                    else { CjguiKeyPumpAction.NextEvent },
                    didApply: true, requiresProjection: requiresProjection)
            }
        }

        let (navigationApplied, navigationClose) = this.dispatchUnclaimedNavigation(event, prefix)
        if (navigationClose) {
            return CjguiKeyPumpOutcome(CjguiKeyPumpAction.CloseWindow, didApply: navigationApplied)
        }
        return CjguiKeyPumpOutcome(CjguiKeyPumpAction.NextEvent,
            didApply: navigationApplied, requiresProjection: true)
    }

    func dispatchSessionVisualNavigation(sessionSurface: Bool, plainIntent: ?CjguiTextPlainIntent,
        keyText: String, shiftHeld: Bool, horizontalVisualSupported: Bool,
        navigation: CjguiWindowPlainKeyNavigation): CjguiPumpKeyCaretStep {
        if (horizontalVisualSupported) {
            return cjguiPumpKeyCaretStep(navigation.handlePlainHorizontalIntent(keyText == "left", shiftHeld))
        }
        if (sessionSurface && plainIntent.isNone() && (keyText == "up" || keyText == "down")) {
            return cjguiPumpKeyCaretStep(navigation.handlePlainVerticalIntent(keyText == "down", shiftHeld))
        }
        return CjguiPumpKeyCaretStep(false, false)
    }
}

/// The owner-resolved part of node routing. The two-stage boundary is required
/// because the window's existing `resolveLocalTextContinuation` reads its
/// callback-local event text; the owner receives that live result, not a saved
/// pointer/binding/scene context. It then owns press pairing and the admission
/// gate before the host enters wheel lifecycle / dispatch.
struct CjguiNodeInputGate {
    let target: CjguiComposableUiLayoutNode
    let isPressActivation: Bool
    let gestureBindingReady: Bool
    let wantsWheelDelta: Bool
    init(target: CjguiComposableUiLayoutNode, isPressActivation: Bool,
        gestureBindingReady: Bool, wantsWheelDelta: Bool) {
        this.target = target
        this.isPressActivation = isPressActivation
        this.gestureBindingReady = gestureBindingReady
        this.wantsWheelDelta = wantsWheelDelta
    }
}

class CjguiWindowNodeInput {
    private let scenes: CjguiWindowScenePublication
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let pressState: CjguiWindowPressState
    private let controller: CjguiComposableUiController
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let focusPublication: CjguiWindowFocusPublication
    private let projectedFocus: CjguiWindowFocusState
    private let focusRegistration: CjguiWindowFocusRegistration
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let inputFeedback: CjguiWindowInputFeedback
    private let textBinding: CjguiWindowTextBinding
    private let composition: CjguiWindowComposition
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let proxyRecovery: CjguiWindowProxyRecovery
    private let modalReturns: CjguiWindowModalReturn
    private let layerFocus: CjguiWindowLayerFocus
    private let commandState: CjguiWindowCommandState
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let scrollState: CjguiWindowScrollState
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let focusScrollTrace: CjguiWindowFocusScrollTracer
    private let refreshState: CjguiWindowRefreshState
    private let ownerTurns: CjguiWindowOwnerTurns
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let localText: CjguiWindowLocalTextState

    init(scenes: CjguiWindowScenePublication, acceptedSemanticBindings: CjguiWindowSemanticBindings,
        pressState: CjguiWindowPressState, controller: CjguiComposableUiController,
        nativeLifetime: CjguiWindowNativeLifetime, focusPublication: CjguiWindowFocusPublication,
        projectedFocus: CjguiWindowFocusState, focusRegistration: CjguiWindowFocusRegistration,
        projectionRefresh: CjguiWindowProjectionRefresh,
        inputFeedback: CjguiWindowInputFeedback, textBinding: CjguiWindowTextBinding,
        composition: CjguiWindowComposition, textSessionCounters: CjguiWindowTextSessionCounters,
        proxyRecovery: CjguiWindowProxyRecovery, modalReturns: CjguiWindowModalReturn,
        layerFocus: CjguiWindowLayerFocus, commandState: CjguiWindowCommandState,
        activationPrefixGate: CjguiMacActivationPrefixGate, scrollState: CjguiWindowScrollState,
        inputLinkTrace: CjguiWindowInputLinkTracer, focusScrollTrace: CjguiWindowFocusScrollTracer,
        refreshState: CjguiWindowRefreshState, ownerTurns: CjguiWindowOwnerTurns,
        animationDriver: CjguiComposableUiAnimationDriver,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle, localText: CjguiWindowLocalTextState) {
        this.scenes = scenes
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.pressState = pressState
        this.controller = controller
        this.nativeLifetime = nativeLifetime
        this.focusPublication = focusPublication
        this.projectedFocus = projectedFocus
        this.focusRegistration = focusRegistration
        this.projectionRefresh = projectionRefresh
        this.inputFeedback = inputFeedback
        this.textBinding = textBinding
        this.composition = composition
        this.textSessionCounters = textSessionCounters
        this.proxyRecovery = proxyRecovery
        this.modalReturns = modalReturns
        this.layerFocus = layerFocus
        this.commandState = commandState
        this.activationPrefixGate = activationPrefixGate
        this.scrollState = scrollState
        this.inputLinkTrace = inputLinkTrace
        this.focusScrollTrace = focusScrollTrace
        this.refreshState = refreshState
        this.ownerTurns = ownerTurns
        this.animationDriver = animationDriver
        this.selectionRestoration = selectionRestoration
        this.localText = localText
    }

    func rejectMalformedWheel(nodeId: Int64): CjguiComposableUiDispatchResult {
        return controller.rejectUiEvent(30, nodeId)
    }

    func admitConsumedNode(event: InternalRendererPumpResult, wheel: CjguiWindowWheelPayload,
        contextMenu: CjguiWindowContextMenu, diagnostics: CjguiWindowDiagnostics): CjguiNodeInputGate {
        let nodeId = Int64(event.nodeId)
        cjguiPumpNodeContextMenuEscape(contextMenu, event.eventKind, wheel.text)
        let resolved = cjguiPumpResolveNodeEventTarget(event, wheel, scenes.input, scrollState,
            diagnostics.sceneWriteTraceEnabled())
        let continuation = if (resolved.nodeId == nodeId || wheel.ordinary) {
            resolved
        } else {
            localText.resolveContinuation(Int64(event.eventKind), nodeId, event.resourceId, Int64(event.nodeKind),
                wheel.text, Int64(event.projectionVersion), scenes.input, projectedFocus.nodeId, projectedFocus.resourceId,
                projectedFocus.nodeKind, controller)
        }
        return this.admit(event, nodeId, continuation, wheel, layerFocus)
    }

    func beginAdmittedWheel(event: InternalRendererPumpResult, gate: CjguiNodeInputGate,
        wheel: CjguiWindowWheelPayload, wheelBatch: CjguiWindowWheelBatch): ?CjguiWindowWheelDispatch {
        if (wheel.isWheel && scrollState.consumeWheelLifecycle(event, gate.target, wheel, gate.wantsWheelDelta,
            wheelBatch, refreshState.epoch, inputLinkTrace, nativeLifetime)) {
            return None
        }
        return Some(scrollState.beginWheelDispatch(event, scenes.input, scenes.root, gate.target, wheel,
            gate.gestureBindingReady, gate.wantsWheelDelta, wheelBatch))
    }

    func dispatchAfterWheel(event: InternalRendererPumpResult, gate: CjguiNodeInputGate,
        wheel: CjguiWindowWheelPayload, wheelDispatch: CjguiWindowWheelDispatch, wheelBatch: CjguiWindowWheelBatch,
        prefixMember: Int64, inputLinkOrdinal: UInt64, focusRequests: CjguiWindowFocusRequests): CjguiNodeEventDispatchOutcome {
        let nodeId = Int64(event.nodeId)
        let viewportFocusRevealed = inputFeedback.revealPumpedNodeFocus(event.eventKind, nodeId,
            gate.target, gate.gestureBindingReady, activationPrefixGate, focusRequests)
        return this.dispatchAdmitted(event, nodeId, gate.target, wheel.text, wheel, wheelDispatch, wheelBatch,
            gate.gestureBindingReady, gate.isPressActivation, gate.wantsWheelDelta, prefixMember, inputLinkOrdinal,
            viewportFocusRevealed)
    }

    func admit(event: InternalRendererPumpResult, nodeId: Int64,
        continuation: CjguiComposableUiLayoutNode, wheel: CjguiWindowWheelPayload,
        layerFocus: CjguiWindowLayerFocus): CjguiNodeInputGate {
        let isPressActivation = cjguiPumpIsPressActivation(event)
        var target = continuation
        if (isPressActivation) {
            target = pressState.consumeActivation(event.bindingEpoch,
                target: (nodeId, event.resourceId, Int64(event.nodeKind)),
                eventKind: Int64(event.eventKind), text: wheel.text,
                point: (cjguiPumpEventPointX(event), cjguiPumpEventPointY(event)),
                scene: scenes.input, layerFocus: layerFocus, bindings: acceptedSemanticBindings)
        }
        let gestureBindingReady = event.gestureEpoch == 0u64 ||
            cjguiPumpGestureIdentityComplete(event) &&
            acceptedSemanticBindings.currentEpoch(target) == event.acceptedBindingEpoch
        let wantsWheelDelta = cjguiPumpWantsWheelDelta(wheel, controller, target)
        return CjguiNodeInputGate(target, isPressActivation, gestureBindingReady, wantsWheelDelta)
    }

    /// Dispatches an already-admitted node event after the window has prepared
    /// its wheel lifecycle. All callback-dependent observations stay on this
    /// live owner path; only scalar results return to the FIFO scheduler.
    func dispatchAdmitted(event: InternalRendererPumpResult, nodeId: Int64,
        continuation: CjguiComposableUiLayoutNode, eventText: String, wheel: CjguiWindowWheelPayload,
        wheelDispatch: CjguiWindowWheelDispatch, wheelBatch: CjguiWindowWheelBatch,
        gestureBindingReady: Bool, isPressActivation: Bool, wantsWheelDelta: Bool,
        prefixMember: Int64, inputLinkOrdinal: UInt64, viewportFocusRevealed: Bool): CjguiNodeEventDispatchOutcome {
        var didApply = false
        var requiresProjection = false
        var requiresInteractionPaint = false
        var ownerTraceTargetApplied = false
        let tabsIntentConsumed = gestureBindingReady && event.eventKind == 27u32 && continuation.nodeId == nodeId &&
            continuation.isTabTitle() && continuation.isEnabled && inputFeedback.applyTabsActivationStep(continuation)
        if (tabsIntentConsumed) { didApply = true; requiresProjection = true }
        let rejectsReboundPressActivation = !isPressActivation && gestureBindingReady && event.eventKind == 27u32 &&
            pressState.consumeSuppressedActivation(continuation)
        if (gestureBindingReady && continuation.nodeId == nodeId && !rejectsReboundPressActivation && !tabsIntentConsumed) {
            scrollState.recordDispatch(wheel)
            let controllerVersionBefore = controller.uiSceneVersion()
            let businessVersionBefore = cjguiCurrentBusinessOwnerRevision(controller)
            let positionRevisionBefore = animationDriver.positionRevision()
            let bindingBeforeDispatch = textBinding.nativeEpoch
            let notificationEpoch = if (event.textNotificationPair != 0u32) {
                acceptedSemanticBindings.currentEpoch(continuation)
            } else { 0u64 }
            var inputDispatchScope: ?CjguiInputLinkDispatchScope = None
            var inputDispatchExact = false
            focusPublication.rememberInteraction(continuation, Int64(event.eventKind),
                Int64(event.selectionStart), Int64(event.selectionEnd))
            if (event.eventKind == 31u32) {
                if (continuation.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) { composition.retirePointerPresentationCommit() }
                focusRegistration.registerInstalledRangeForNativeFocus(projectionRefresh, continuation,
                    traceOrigin: "native_focus")
            }
            let rangeResult: ?CjguiComposableUiDispatchResult = if (event.eventKind == 51u32) {
                textBinding.routeRangeEdit(event, continuation, eventText, composition, controller,
                    textSessionCounters, proxyRecovery, modalReturns, layerFocus, nativeLifetime, scenes, projectedFocus)
            } else { None }
            let dispatch = match (rangeResult) {
                case Some(sessionDispatch) => sessionDispatch
                case None =>
                    let commandSequence = cjguiPumpCommandActionSequence(event, isPressActivation, prefixMember,
                        textBinding.nativeEpoch, activationPrefixGate)
                    cjguiPumpTraceActivateCall(event, prefixMember, isPressActivation, commandSequence, continuation)
                    let admittedSerial = if (event.eventKind == 27u32 && commandSequence != 0u64) {
                        commandState.admitActivatedTextCommand(event, continuation, commandSequence) } else { 0u64 }
                    if (event.eventKind == 27u32 && commandSequence != 0u64) {
                        let _ = internalRendererFinishCommandTextContextAdmission(nativeLifetime.sessionToken,
                            commandSequence, UInt64(continuation.nodeId), continuation.resourceId,
                            UInt32(continuation.nodeKind), admittedSerial)
                    }
                    commandState.beginTextCommandDispatch(admittedSerial)
                    try {
                        let dispatchEvent = cjguiPumpNodeDispatchEvent(event, continuation, eventText, wheel,
                            wheelDispatch, scrollState)
                        if (inputLinkTrace.isEnabled()) {
                            inputDispatchScope = cjguiInputLinkBeginDispatch(dispatchEvent,
                                nativeLifetime.windowIdentity, nativeLifetime.sessionToken,
                                cjguiInputLinkTraceGeneration(nativeLifetime.sessionToken), event.traceRawId,
                                inputLinkOrdinal)
                            if (inputLinkOrdinal != 0u64 && inputLinkTrace.isActive()) {
                                let identity = inputDispatchScope.getOrThrow().snapshot
                                let exact = cjguiInputLinkCurrentDispatch(dispatchEvent).isSome()
                                inputLinkTrace.trace("dispatch_begin", "ordinal=${inputLinkOrdinal} " +
                                    "dispatch_scope=${if (exact) { "exact" } else { "unknown" }} " +
                                    "cookie=${identity.cookie} window=${identity.windowIdentity} raw=${identity.raw} " +
                                    "managed_thread=${identity.managedThread} managed_thread_available=true " +
                                    "controller_before=${controllerVersionBefore} owner_before=${businessVersionBefore} " +
                                    "request_before=${refreshState.epoch}", nativeLifetime.sessionToken)
                            }
                        }
                        if (focusScrollTrace.isFocusScrollEnabled() && event.eventKind == 30u32) {
                            focusScrollTrace.beginWheel(event.traceRawId, inputLinkOrdinal, continuation.nodeId)
                            this.traceFocusScrollScene("wheel_before", scenes.input, scenes.root)
                        }
                        try { controller.applyUiEvent(dispatchEvent) } finally {
                            if (focusScrollTrace.isFocusScrollEnabled() && event.eventKind == 30u32) {
                                this.traceFocusScrollScene("wheel_after", scenes.input, scenes.root)
                            }
                            if (inputLinkTrace.isEnabled()) {
                                inputDispatchExact = cjguiInputLinkEndDispatch(inputDispatchScope)
                            }
                        }
                    } finally {
                        commandState.endTextCommandDispatch()
                    }
            }
            let viewportScrollApplied = scrollState.finishWheelDispatch(scenes.input, continuation, wheel,
                wheelDispatch, wheelBatch)
            if (inputLinkTrace.matchesChosenTarget(event.traceRawId, nativeLifetime.sessionToken) && dispatch.didApply) {
                ownerTraceTargetApplied = true
            }
            didApply = didApply || dispatch.didApply || viewportScrollApplied
            if (inputLinkOrdinal != 0u64 && inputLinkTrace.isActive()) {
                let controllerVersionAfter = controller.uiSceneVersion()
                let businessVersionAfter = cjguiCurrentBusinessOwnerRevision(controller)
                let requestEpochAfter = refreshState.epoch
                let identity = if (let Some(value) <- inputDispatchScope) { value.snapshot }
                    else { CjguiInputLinkDispatchSnapshot.unknown() }
                inputLinkTrace.trace("dispatch_end", "ordinal=${inputLinkOrdinal} " +
                    "dispatch_scope=${if (inputDispatchExact) { "exact" } else { "unknown" }} " +
                    "cookie=${identity.cookie} window=${identity.windowIdentity} raw=${identity.raw} " +
                    "managed_thread=${identity.managedThread} managed_thread_available=${inputDispatchScope.isSome()} " +
                    "applied=${dispatch.didApply} scroll_applied=${viewportScrollApplied} " +
                    "controller_after=${controllerVersionAfter} owner_after=${businessVersionAfter} " +
                    "request_after=${requestEpochAfter} request_phase=pre_batch_tail " +
                    "scroll_viewport=${wheelDispatch.viewport.isSome()} " +
                    "scroll_requested_before=${wheelDispatch.before.requested} scroll_requested_after=${wheelDispatch.after.requested} " +
                    "scroll_generation_before=${wheelDispatch.before.generation} scroll_generation_after=${wheelDispatch.after.generation} " +
                    "scroll_accepted_before=${wheelDispatch.before.accepted} scroll_accepted_after=${wheelDispatch.after.accepted}",
                    nativeLifetime.sessionToken)
            }
            if (modalReturns.traceEnabled()) {
                selectionRestoration.traceModalReturn("event_settled",
                    cjguiPumpEventSettledDetail(event, continuation, dispatch, eventText))
            }
            if (wheel.ordinary && !wantsWheelDelta && (viewportScrollApplied || !dispatch.didApply) &&
                controller.uiSceneVersion() == controllerVersionBefore &&
                cjguiCurrentBusinessOwnerRevision(controller) == businessVersionBefore &&
                animationDriver.positionRevision() == positionRevisionBefore) {
                wheelDispatch.recordRequest(wheelBatch)
            }
            if (viewportScrollApplied || viewportFocusRevealed) { requiresProjection = true }
            if (dispatch.shouldClose) {
                return CjguiNodeEventDispatchOutcome(didApply, requiresProjection,
                    requiresInteractionPaint, ownerTraceTargetApplied, true)
            }
            let ordinaryTextNotification = notificationEpoch != 0u64 && rangeResult.isNone() &&
                !event.installedRangeOwned && event.bindingEpoch == 0u64 &&
                (continuation.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                 continuation.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT) &&
                !(textBinding.session.isSome() && continuation.nodeId == textBinding.surface.nodeId &&
                    continuation.resourceId == textBinding.surface.resourceId &&
                    continuation.nodeKind == textBinding.surface.nodeKind) &&
                bindingBeforeDispatch == textBinding.nativeEpoch &&
                notificationEpoch == acceptedSemanticBindings.currentEpoch(continuation)
            let companionAlreadyApplied = (event.eventKind == 28u32 || event.eventKind == 51u32) &&
                localText.settleTextNotification(event, nativeLifetime.sessionToken,
                    bindingBeforeDispatch, if (ordinaryTextNotification) { notificationEpoch } else { 0u64 },
                    dispatch.didApply)
            if (!companionAlreadyApplied &&
                cjguiPumpRefusedEditableTextEdit(event.eventKind, dispatch.didApply, continuation)) {
                localText.clearPending()
            }
            if (!companionAlreadyApplied && cjguiPumpRefusedRangeEdit(event.eventKind, dispatch.didApply, continuation,
                textBinding.rangeDeltaDeliveryEnabled, bindingBeforeDispatch == textBinding.nativeEpoch,
                event.bindingEpoch, textBinding.nativeEpoch)) {
                proxyRecovery.schedule(continuation.nodeId, continuation.resourceId, continuation.nodeKind,
                    textBinding.nativeEpoch)
            }
            if (event.eventKind == 28u32 && dispatch.didApply && cjguiEditableTextFocusKind(continuation.nodeKind)) {
                localText.rememberHumanValueFromController(continuation, eventText, controller)
            } else if (event.eventKind == 31u32) {
                localText.clearContinuation()
            }
            if (controller.uiSceneVersion() == controllerVersionBefore &&
                (event.eventKind == 31u32 || animationDriver.positionRevision() != positionRevisionBefore)) {
                requiresInteractionPaint = true
            } else {
                requiresProjection = true
            }
            return CjguiNodeEventDispatchOutcome(didApply, requiresProjection,
                requiresInteractionPaint, ownerTraceTargetApplied, false)
        } else {
            let rejection = cjguiPumpRejectUngatedNodeEvent(event, nodeId, continuation, scenes.input,
                gestureBindingReady, rejectsReboundPressActivation, tabsIntentConsumed, controller)
            didApply = didApply || rejection.didApply
            requiresProjection = true
            return CjguiNodeEventDispatchOutcome(didApply, requiresProjection,
                false, false, rejection.shouldClose)
        }
    }

    private func traceFocusScrollScene(stage: String, scene: CjguiComposableUiScene,
        root: CjguiComposableUiNode): Unit {
        focusScrollTrace.traceFocusScrollScene(stage, scene, root, nativeLifetime.windowIdentity,
            nativeLifetime.sessionToken, cjguiFocusScrollTurnIdentity(ownerTurns.budget), refreshState.epoch,
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }
}

struct CjguiNodeEventDispatchOutcome {
    let didApply: Bool
    let requiresProjection: Bool
    let requiresInteractionPaint: Bool
    let ownerTraceTargetApplied: Bool
    let shouldClose: Bool

    init(didApply: Bool, requiresProjection: Bool, requiresInteractionPaint: Bool,
        ownerTraceTargetApplied: Bool, shouldClose: Bool) {
        this.didApply = didApply
        this.requiresProjection = requiresProjection
        this.requiresInteractionPaint = requiresInteractionPaint
        this.ownerTraceTargetApplied = ownerTraceTargetApplied
        this.shouldClose = shouldClose
    }
}
