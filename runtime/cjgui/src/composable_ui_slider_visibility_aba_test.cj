package cjgui

import std.collection.*
import std.convert.*
import std.env.*
import cjgui_shared_operation_core.*

// Deterministic joint counterexample for one active slider capture crossing a
// public visibility A->B->A transition. Verification level: core package
// integration test on the host testing archive — the framework
// admission/dispatch/owner path is real, the owner is a mirror of the packaged
// consumer's wiring whose public action entry uses the same shared-operation
// invocation contract as /tmp/CJGUI Slider Consumer
// entry/load_app/src/load_domain.cj (execute() TOGGLE_SLIDER branch +
// setSliderVisible; before-sha 1830beeb…, after-sha da4809e2…). The device
// late-ticket injection stays out of scope.
//
// Ordering: the two public toggles are dispatched while the capture is still
// active and before the next mapping query or scene publication — no settle,
// no pointer event between BEGIN and the old gesture's MOVE.

private class AbaSliderController <: CjguiComposableUiController &
    CjguiComposableUiPointerCaptureVersionProvider & CjguiComposableUiSliderCaptureProvider {

    static let rootNodeId: Int64 = 900
    static let sliderNodeId: Int64 = 901
    static let resourceId: Int64 = 9950
    static let minimum: Int64 = 0
    static let maximum: Int64 = 999

    // Owner facts (the properties the counterexample asserts).
    var ownerCount: Int64 = 0
    var ownerVersion: Int64 = 1
    var acceptedWrites: Int64 = 0
    // Controller-side capture bookkeeping (consumer shape).
    var captureSelfWrites: Int64 = 0
    var transitions: Int64 = 0
    var sliderVisible: Bool = true
    var wideTrack: Bool = true
    var revision: Int64 = 1
    var mappingRevision: Int64 = 1
    var seenTransitions: Int64 = 0
    var lastTransfer: String = ""
    var receipt: ?CjguiComposableUiSliderCaptureReceipt = None
    var intentEvents: Int64 = 0
    var staleIntentEvents: Int64 = 0
    var committedReceipts: Int64 = 0
    // false = the pre-fix consumer branch (the round-88 leak): the public
    // action flips visibility and only advances the version, with no transfer
    // history. true = the fixed branch routing through the responsible entry.
    var transitionHistoryEnabled: Bool = true
    let phases = ArrayList<Int64>()

    public func uiSceneVersion(): Int64 { return revision }

    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(rootNodeId, "aba-root", CjguiComposableUiStyle())
        if (sliderVisible) {
            root.add(cjguiComposableSlider(sliderNodeId, "aba-slider", ownerCount, minimum, maximum, 1,
                CjguiComposableUiStyle(fixedHeight: 32, fixedWidth: if (wideTrack) { 200 } else { 120 }),
                fieldId: "count"))
        }
        return root
    }

    // Independent accepted writes advance the capture version; the capture's
    // own intent writes are excluded so one legal drag is not revoked by its
    // own import (consumer shape).
    public func pointerCaptureVersion(node: CjguiComposableUiLayoutNode): Int64 {
        if (node.nodeId == sliderNodeId) { return acceptedWrites - captureSelfWrites }
        return revision
    }

    public func sliderCaptureMapping(node: CjguiComposableUiLayoutNode): ?CjguiComposableUiSliderCaptureMapping {
        if (node.nodeId != sliderNodeId) { return None }
        // Responsible-entry history: the mapping revision advances by the
        // transition delta at the QUERY, so an A->B->A that happened between
        // two queries still advances the revision by two at the next one.
        if (transitions > seenTransitions) {
            mappingRevision += transitions - seenTransitions
            seenTransitions = transitions
        }
        let accepted = Int64.tryParse(node.value) ?? minimum
        let value = if (accepted < minimum) { minimum } else if (accepted > maximum) { maximum } else { accepted }
        let thumb = cjguiSliderThumbBounds(node.bounds, value, minimum, maximum,
            thumbDiameter: node.pointerControlHandleThickness)
        let transfer = "${node.bounds.x},${node.bounds.width},${node.bounds.height},${thumb.width}"
        if (transfer != lastTransfer) {
            lastTransfer = transfer
            mappingRevision += 1
        }
        return Some(CjguiComposableUiSliderCaptureMapping(mappingRevision,
            Float64(node.bounds.x), Float64(node.bounds.width), Float64(thumb.width),
            Float64(thumb.x), value, isVertical: false,
            outputReceipt: receipt,
            outputReadback: Some({=> ownerCount})))
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if ((event.eventKind == 37 || event.eventKind == 38 || event.eventKind == 39) &&
            event.node.nodeId == sliderNodeId) {
            phases.add(event.eventKind)
            if (let Some(intent) <- event.sliderCaptureIntent) {
                intentEvents += 1
                // Validity is decided before any owner write (consumer shape).
                if (!intent.isCurrent()) {
                    staleIntentEvents += 1
                    return CjguiComposableUiDispatchResult(false)
                }
                let span = maximum - minimum
                let rounded = Int64(intent.fraction() * Float64(span) + 0.5)
                let value = if (rounded < minimum) { minimum } else if (rounded > maximum) { maximum } else { rounded }
                let arguments = ArrayList<CjguiSharedOperationActionArgument>()
                arguments.add(CjguiSharedOperationActionArgument("value",
                    CjguiSharedOperationValue.integer(value)))
                let write = executeFromHuman(CjguiSharedOperationActionInvocation("SET_COUNT",
                    ownerVersion, ArrayList<Int64>([AbaSliderController.resourceId]), arguments))
                if (!write.applied) {
                    return CjguiComposableUiDispatchResult(false)
                }
                captureSelfWrites += 1
                revision += 1
                if (let Some(next) <- intent.commit(value)) {
                    receipt = next
                    committedReceipts += 1
                    return CjguiComposableUiDispatchResult(true)
                }
                return CjguiComposableUiDispatchResult(false)
            }
            revision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    // ---- Public action entry (shared-operation contract, consumer shape) ----

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        if (invocation.actionName == "TOGGLE_SLIDER") {
            return executeToggleAction(invocation.expectedVersion)
        }
        return CjguiSharedOperationActionResult(false, false, ownerVersion, ownerVersion, "unknown_action")
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        if (invocation.actionName == "SET_COUNT") {
            var value: Int64 = -1
            for (argument in invocation.arguments) {
                if (argument.name == "value" && argument.value.valueType == "INTEGER") {
                    value = argument.value.integerValue
                }
            }
            return executeSetCountAction(invocation.expectedVersion, value)
        }
        return CjguiSharedOperationActionResult(false, false, ownerVersion, ownerVersion, "unknown_action")
    }

    private func executeToggleAction(expected: Int64): CjguiSharedOperationActionResult {
        let before = ownerVersion
        if (expected != before) {
            return CjguiSharedOperationActionResult(false, true, before, ownerVersion, "version_conflict")
        }
        if (transitionHistoryEnabled) {
            // Fixed consumer branch: the public action routes through the
            // responsible visibility entry, which counts the transfer only
            // when the visibility actually changes.
            let _ = setVisibleEntry(!sliderVisible)
        } else {
            // Pre-fix consumer branch (the round-88 leak): bare flip with
            // only the version moving, no transfer history.
            sliderVisible = !sliderVisible
            ownerVersion += 1
        }
        revision += 1
        return CjguiSharedOperationActionResult(true, false, before, ownerVersion,
            if (sliderVisible) { "slider_shown" } else { "slider_hidden" })
    }

    private func executeSetCountAction(expected: Int64, value: Int64): CjguiSharedOperationActionResult {
        let before = ownerVersion
        if (expected != before) {
            return CjguiSharedOperationActionResult(false, true, before, ownerVersion, "version_conflict")
        }
        ownerCount = value
        acceptedWrites += 1
        ownerVersion += 1
        return CjguiSharedOperationActionResult(true, false, before, ownerVersion, "count_set")
    }

    // The responsible visibility transition entry (consumer setSliderVisible
    // shape): a same-value write is not a transfer.
    private func setVisibleEntry(visible: Bool): Bool {
        if (sliderVisible == visible) { return false }
        sliderVisible = visible
        transitions += 1
        ownerVersion += 1
        return true
    }
}

private func abaSliderPointer(kind: Int64, scene: Int64, binding: UInt64,
    x: Float64): InternalRendererPumpResult {
    return InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, UInt32(kind), 0u32, 0u32, 0u32,
        UInt64(AbaSliderController.sliderNodeId), UInt64(scene), -1, UInt32(CJGUI_COMPOSABLE_UI_SLIDER),
        Int64(x), 20, x, 20.0, 0.0, 0.0, true, 0, 0u32, -1, 0, -1, 0,
        0u64, binding, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
}

// Same settle contract as the touch-identity tests: requestRefresh + bounded
// owner-turn servicing. No sleep, no loosened assertions.
private func abaSettle(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget): Bool {
    window.requestRefresh()
    var turns: Int64 = 0
    while (turns < 240) {
        if (window.refreshIfNeeded()) { return true }
        let _ = window.pump(0u32)
        @Assert(budget.begin(), true)
        try {
            let _ = window.refreshIfNeeded()
            let _ = window.pump(0u32)
            let _ = budget.finishScheduling()
        } finally {
            budget.end()
        }
        turns += 1
    }
    getStdOut().writeln("ABA_SETTLE_DIAG exhausted ${window.schedulingObservation()}")
    getStdOut().flush()
    return false
}

private func abaDispatch(window: CjguiComposableUiWindow, kind: Int64, x: Float64,
    first: UInt64, previous: UInt64): CjguiComposableUiDispatchResult {
    let scene = window.windowProgress().acceptedSceneVersion
    let binding = window.pointerProbe().acceptedBindingEpochForTest(AbaSliderController.sliderNodeId)
    let (generation, coordinate) = window.pointerProbe().macTextCoordinateLifetimeForTest()
    let event = abaSliderPointer(kind, scene, binding, x)
    return window.pointerProbe().dispatchSliderPointerWithProvenanceForTest(event, generation, coordinate,
        first, first, previous)
}

private func abaToggle(controller: AbaSliderController): CjguiSharedOperationActionResult {
    // The public action dispatch: an external invocation with the expected
    // owner version, exactly the entry an external protocol client uses.
    return controller.executeFromExternal(CjguiSharedOperationActionInvocation("TOGGLE_SLIDER",
        controller.ownerVersion, ArrayList<Int64>([AbaSliderController.resourceId]),
        ArrayList<CjguiSharedOperationActionArgument>()))
}

@Test
func activeSliderCaptureVisibilityAbaRejectsOldGestureWithoutOwnerWrite(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = AbaSliderController()
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(abaSettle(window, budget), true)
            // 1) admitted BEGIN through the production capture path: gesture,
            //    binding identity and the still-active capture are recorded.
            let begin = abaDispatch(window, 37, 40.0, 1u64, 0u64)
            @Assert(begin.didApply, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            @Assert(window.pointerProbe().acceptedBindingEpochForTest(AbaSliderController.sliderNodeId) != 0u64, true)
            @Assert(controller.intentEvents, 1)
            @Assert(controller.staleIntentEvents, 0)
            @Assert(controller.committedReceipts, 1)
            let ownerAfterBegin = controller.ownerCount
            let writesAfterBegin = controller.acceptedWrites
            let receiptsAfterBegin = controller.committedReceipts
            let mappingAtBegin = controller.mappingRevision
            // 2) the public visibility A->B->A while the capture is still
            //    active, before the next mapping query or scene publication:
            //    both toggles are dispatched back-to-back with no settle and
            //    no pointer event in between; each is accepted with exactly
            //    one transfer of history.
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            let hide = abaToggle(controller)
            @Assert(hide.applied, true)
            @Assert(hide.versionAfter, hide.versionBefore + 1)
            let show = abaToggle(controller)
            @Assert(show.applied, true)
            @Assert(show.versionAfter, show.versionBefore + 1)
            @Assert(controller.transitions, 2)
            @Assert(controller.sliderVisible, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            // 3) the SAME old gesture's MOVE and END through real admission:
            //    the next mapping query consumes both transfers at once, the
            //    BEGIN-era intent goes stale and neither event may write the
            //    owner value or the accepted-write counter.
            let ownerBeforeOldStream = controller.ownerCount
            let writesBeforeOldStream = controller.acceptedWrites
            let moved = abaDispatch(window, 38, 90.0, 2u64, 1u64)
            @Assert(moved.didApply, false)
            // The old gesture's MOVE triggered the next real mapping query: the
            // responsible-entry history is consumed there, BOTH transfers at
            // once (the refusal may happen at framework admission before any
            // intent delivery — the owner facts below are the property).
            @Assert(controller.seenTransitions, 2)
            @Assert(controller.mappingRevision, mappingAtBegin + 2)
            let ended = abaDispatch(window, 39, 90.0, 3u64, 2u64)
            @Assert(ended.didApply, false)
            getStdOut().writeln("ABA_PROVENANCE intentEvents=${controller.intentEvents} " +
                "staleIntentEvents=${controller.staleIntentEvents} phases=${controller.phases.size}")
            getStdOut().flush()
            @Assert(controller.ownerCount, ownerBeforeOldStream)
            @Assert(controller.ownerCount, ownerAfterBegin)
            @Assert(controller.acceptedWrites, writesBeforeOldStream)
            @Assert(controller.acceptedWrites, writesAfterBegin)
            // 4) a new press establishes a new capture and commits normally.
            let newBegin = abaDispatch(window, 37, 60.0, 1u64, 0u64)
            @Assert(newBegin.didApply, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            let newEnd = abaDispatch(window, 39, 60.0, 2u64, 1u64)
            @Assert(newEnd.didApply, true)
            @Assert(controller.committedReceipts, receiptsAfterBegin + 2)
            @Assert(controller.acceptedWrites, writesAfterBegin + 2)
            @Assert(controller.ownerCount != ownerAfterBegin, true)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}

// Isolated counterexample input: the SAME public action entry with the
// responsible-entry transition history removed (the pre-fix consumer branch).
// The old gesture then stays current and DOES write the owner — so this test
// pair discriminates the transfer-count fix instead of passing unconditionally.
@Test
func visibilityAbaWithoutTransitionHistoryWouldLetOldCaptureWriteOwner(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = AbaSliderController()
        controller.transitionHistoryEnabled = false
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(abaSettle(window, budget), true)
            @Assert(abaDispatch(window, 37, 40.0, 1u64, 0u64).didApply, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            let ownerAfterBegin = controller.ownerCount
            let hide = abaToggle(controller)
            @Assert(hide.applied, true)
            let show = abaToggle(controller)
            @Assert(show.applied, true)
            @Assert(controller.transitions, 0)
            let moved = abaDispatch(window, 38, 90.0, 2u64, 1u64)
            @Assert(moved.didApply, true)
            @Assert(controller.ownerCount != ownerAfterBegin, true)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}
