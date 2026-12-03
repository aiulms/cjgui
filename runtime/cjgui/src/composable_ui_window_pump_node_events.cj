package cjgui

import cjgui_shared_operation_core.*
import std.env.*

/// Planning, validation and dispatch helpers for the generic node-intent kinds
/// (`27..31`, `36`, `51`) that `pumpWithRefreshPolicy` routes to one owner.
///
/// These functions own no window state. Every fact they read arrives as an
/// argument, and the window keeps the decisions that need its private parser
/// (`resolveLocalTextContinuation`, `consumePressActivation`, `close`) plus the
/// final `didApply`/`requiresProjection` bookkeeping. Nothing here allocates a
/// closure, so a drain turn stays allocation-free apart from the event it must
/// hand to the owner.

/// An Escape key while a context menu is open dismisses through the menu's own
/// reason path, so the presentation and its owner read one classification.
func cjguiPumpNodeContextMenuEscape(contextMenu: CjguiWindowContextMenu, eventKind: UInt32,
    text: String): Unit {
    if (eventKind != 36u32) { return }
    if (let Some(request) <- contextMenu.currentRequest()) {
        if (text == "escape:${request.requestId}") { contextMenu.setDismissReason("escape") }
    }
}

/// Resolve the routing target of one plain node intent. A wheel packet resolves
/// through its accepted scroll binding; every other kind resolves through the
/// scene's input identity, then through the two declaration-only fallbacks: a
/// pointer-reporting presentation fragment resolves as a pointer target, and a
/// plain container that declared `wheelScrollable` resolves as a wheel target.
/// Both keep the same identity checks, and an unmatched target stays `missing()`
/// so the caller refuses the intent instead of guessing.
func cjguiPumpResolveNodeEventTarget(event: InternalRendererPumpResult,
    wheel: CjguiWindowWheelPayload, scene: CjguiComposableUiScene,
    scrollState: CjguiWindowScrollState, sceneWriteTraceEnabled: Bool): CjguiComposableUiLayoutNode {
    let nodeId = Int64(event.nodeId)
    var resolved = if (wheel.ordinary) {
        scrollState.resolveAcceptedWheelTarget(event, wheel.delta.isSome(), scene, sceneWriteTraceEnabled)
    } else if (event.nodeId == 0u64) {
        CjguiComposableUiLayoutNode.missing()
    } else {
        scene.resolveInput(nodeId, event.resourceId, Int64(event.nodeKind), Int64(event.projectionVersion))
    }
    if (wheel.ordinary || event.nodeId == 0u64 || resolved.nodeId == nodeId) {
        return resolved
    }
    resolved = scene.resolvePointerTarget(nodeId, event.resourceId, Int64(event.nodeKind),
        Int64(event.projectionVersion))
    if (resolved.nodeId != nodeId && wheel.isWheel) {
        // A wheel gesture resolves by DECLARATION, not by node kind: native
        // routing already admits a plain container that declared
        // wheelScrollable, and this is the other half of that capability.
        // Without it the intent dies here even though the framework routed it
        // (B, 2026-09-28). This resolver is scroll-only: such a container is
        // still not a click/keyboard/focus input target.
        resolved = scene.resolveWheelTarget(nodeId, event.resourceId, Int64(event.nodeKind),
            Int64(event.projectionVersion))
    }
    return resolved
}

/// Only the paired terminal of an admitted physical control press may bypass the
/// ordinary version rules: it is the one intent whose binding epoch names the
/// press lease instead of a scene version. Keyboard, AX, text, wheel and
/// pointer-capture events all keep `gestureEpoch` or a zero binding epoch.
func cjguiPumpIsPressActivation(event: InternalRendererPumpResult): Bool {
    return (event.eventKind == 27u32 || event.eventKind == 29u32) &&
        event.bindingEpoch != 0u64 && event.gestureEpoch == 0u64
}

/// The exact accepted window-content point when native delivered geometry, and
/// the integer compatibility projection otherwise.
func cjguiPumpEventPointX(event: InternalRendererPumpResult): Float64 {
    return if (event.pointerGeometryAccepted) { event.pointerVisualX } else { Float64(event.pointerX) }
}

func cjguiPumpEventPointY(event: InternalRendererPumpResult): Float64 {
    return if (event.pointerGeometryAccepted) { event.pointerVisualY } else { Float64(event.pointerY) }
}

/// A gesture-bound intent is only trustworthy when native reports the whole
/// app/component/surface/pointer identity the binding was admitted under.
func cjguiPumpGestureIdentityComplete(event: InternalRendererPumpResult): Bool {
    return event.gestureAppInstance != 0u64 && event.gestureComponentInstance != 0u64 &&
        event.gestureSurfaceGeneration != 0u64 && event.gesturePointerId >= 0 &&
        event.acceptedBindingEpoch != 0u64
}

/// A controller that opted into precise wheel deltas consumes the displacement
/// itself, so the framework must not also apply it to a viewport.
func cjguiPumpWantsWheelDelta(wheel: CjguiWindowWheelPayload,
    controller: CjguiComposableUiController, target: CjguiComposableUiLayoutNode): Bool {
    if (!wheel.isWheel) { return false }
    if (let Some(consumer) <- (controller as CjguiComposableUiWheelDeltaConsumer)) {
        return consumer.consumesWheelDelta(target)
    }
    return false
}

/// The command sequence a press activation or an admitted prefix member carries;
/// zero means this turn admits no command text context.
func cjguiPumpCommandActionSequence(event: InternalRendererPumpResult, isPressActivation: Bool,
    prefixMember: Int64, textSessionBindingEpoch: UInt64,
    gate: CjguiMacActivationPrefixGate): UInt64 {
    if (isPressActivation) { return event.bindingEpoch }
    if (prefixMember == 2) {
        return gate.commandActionSequence(event, prefixMember, textSessionBindingEpoch)
    }
    return 0u64
}

/// One bounded diagnostic line per early activation attempt: which member of a
/// physical prefix produced the command and which epoch admitted it.
func cjguiPumpTraceActivateCall(event: InternalRendererPumpResult, prefixMember: Int64,
    isPressActivation: Bool, commandSequence: UInt64, target: CjguiComposableUiLayoutNode): Unit {
    if (event.eventKind != 27u32 || getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isNone() ||
        event.inputSequence > 64u64) { return }
    println("CJGUI_ACTIVATE_CALL seq=${event.inputSequence} prefix_member=${prefixMember} " +
        "physical=${isPressActivation} action=${commandSequence} epoch=${event.bindingEpoch} " +
        "prefix_nonce=${event.activationPrefix.nonce} target=${target.nodeId}")
}

/// The single owner-facing event for one node intent. A pointer activation must
/// carry WHERE it happened, because a pointer-reporting, non-input node resolves
/// the clicked display offset from that point through the framework hit test;
/// keyboard/AX activations keep the native bridge's zero and are unaffected. A
/// queued pointer activation keeps the modifier state observed when that pointer
/// event happened, while keyboard/AX activations are enqueued with zero and
/// therefore never inherit a previous mouse gesture's Command/Shift.
func cjguiPumpNodeDispatchEvent(event: InternalRendererPumpResult,
    target: CjguiComposableUiLayoutNode, text: String, wheel: CjguiWindowWheelPayload,
    wheelDispatch: CjguiWindowWheelDispatch, scrollState: CjguiWindowScrollState): CjguiComposableUiEvent {
    return CjguiComposableUiEvent(target, Int64(event.eventKind), text, Int64(event.selectionStart),
        Int64(event.selectionEnd), Int64(event.projectionVersion),
        pointerX: Int64(event.pointerX),
        pointerY: Int64(event.pointerY),
        pointerVisualX: event.pointerVisualX,
        pointerVisualY: event.pointerVisualY,
        pointerTranslateX: event.pointerTranslateX,
        pointerTranslateY: event.pointerTranslateY,
        pointerGeometryAccepted: event.pointerGeometryAccepted,
        modifierFlags: Int64(event.modifierFlags),
        wheelDelta: wheel.delta,
        wheelEventSerial: scrollState.observationSerial(wheel),
        frameworkScrollApplied: wheelDispatch.applied,
        scrollRequestedBefore: wheelDispatch.before.requested,
        scrollRequestedAfter: wheelDispatch.after.requested,
        scrollAcceptedBefore: wheelDispatch.before.accepted,
        scrollAcceptedAfter: wheelDispatch.after.accepted)
}

/// The "event_settled" detail of one dispatch: the exact intent, the scene it
/// was projected from, the captured binding and whether the owner applied it.
func cjguiPumpEventSettledDetail(event: InternalRendererPumpResult,
    target: CjguiComposableUiLayoutNode, dispatch: CjguiComposableUiDispatchResult,
    text: String): String {
    return "kind=${event.eventKind} node=${target.nodeId} " +
        "event_scene=${event.projectionVersion} captured_binding=${event.bindingEpoch} " +
        "applied=${dispatch.didApply} text_hex=${CjguiSharedOperationFrame.encodeUtf8Hex(text)}"
}

/// The owner refused an edit whose accepted value native already applied locally,
/// so the next projection must write that value back instead of skipping it as
/// "same".
func cjguiPumpRefusedEditableTextEdit(eventKind: UInt32, applied: Bool,
    target: CjguiComposableUiLayoutNode): Bool {
    return (eventKind == 28u32 || eventKind == 51u32) && !applied &&
        cjguiEditableTextFocusKind(target.nodeKind)
}

/// A refused RANGE edit needs an explicit rollback intent: the Cangjie scene is
/// unchanged, so staging would skip the node, and native reads
/// "candidate == previous value" as a local edit to preserve. The binding must
/// still be the one the dispatch was enqueued under.
func cjguiPumpRefusedRangeEdit(eventKind: UInt32, applied: Bool,
    target: CjguiComposableUiLayoutNode, deltaDeliveryEnabled: Bool, bindingUnchanged: Bool,
    bindingEpoch: UInt64, textSessionBindingEpoch: UInt64): Bool {
    if (eventKind != 51u32 || !deltaDeliveryEnabled || applied) { return false }
    if (!cjguiEditableTextFocusKind(target.nodeKind) || !bindingUnchanged) { return false }
    return bindingEpoch == 0u64 || bindingEpoch == textSessionBindingEpoch
}

/// The dispatch gate refused this intent. A dropped ACTIVATE leaves one fact line
/// naming which of the four reasons closed the gate: the gesture binding epoch is
/// not ready, the resolved target is no longer the event's node (unresolved or
/// rebound), the press identity flipped and its activation is suppressed, or the
/// Tab title already consumed the intent as a framework-owned view switch.
func cjguiPumpRejectUngatedNodeEvent(event: InternalRendererPumpResult, nodeId: Int64,
    target: CjguiComposableUiLayoutNode, scene: CjguiComposableUiScene, bindingReady: Bool,
    reboundSuppressed: Bool, tabConsumed: Bool,
    controller: CjguiComposableUiController): CjguiComposableUiDispatchResult {
    if (event.eventKind == 27u32) {
        println("CJGUI_ACTIVATE_DROPPED evNode=${nodeId} evV=${event.projectionVersion} " +
            "evEpoch=${event.acceptedBindingEpoch} resolvedNode=${target.nodeId} " +
            "resolvedSceneV=${scene.version} bindingReady=${bindingReady} " +
            "reboundSuppress=${reboundSuppressed} tabConsumed=${tabConsumed} " +
            "sceneV=${scene.version}")
    }
    return controller.rejectUiEvent(Int64(event.eventKind), nodeId)
}
