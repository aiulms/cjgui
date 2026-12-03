package cjgui

import std.collection.*
import std.convert.*
import std.env.*
import cjgui_shared_operation_core.*

// Deterministic capture-external-write boundary against the REAL packaged load
// example owner (full byte copy in
// composable_ui_load_app_real_domain_capture_write_test.cj, source
// examples/load_app_application/src/load_domain.cj, sha256 91644cb19ae4a1e9…).
//
// The controller here mirrors the packaged load_controller.cj capture write
// path line-for-line (its lines are noted per segment; that file carries the
// OHOS logger dependency and cannot compile in this package), driven through
// the production window dispatch and the domain's own public action entries:
//   - pointerCaptureVersion  (real controller :530)
//   - sliderCaptureMapping   (real controller :558-578)
//   - intent.isCurrent guard (real controller :595)
//   - SET_COUNT via executeFromHuman + commit + readback (real :619-645)
//
// Level: core package integration (host testing archive). Not a device
// late-ticket injection; that boundary stays reserved.

private class RealLoadCaptureController <: CjguiComposableUiController &
    CjguiComposableUiPointerCaptureVersionProvider & CjguiComposableUiSliderCaptureProvider {

    static let rootNodeId: Int64 = 900
    static let sliderNodeId: Int64 = 901

    let domain: CjguiLoadDomain
    var captureSelfWrites: Int64 = 0
    var mappingRevision: Int64 = 1
    var seenTransitions: Int64 = 0
    var lastTransfer: String = ""
    var receipt: ?CjguiComposableUiSliderCaptureReceipt = None
    var intentEvents: Int64 = 0
    var staleIntentEvents: Int64 = 0
    var committedReceipts: Int64 = 0
    let phases = ArrayList<Int64>()

    init() {
        this.domain = CjguiLoadDomain()
    }

    public func uiSceneVersion(): Int64 { return domain.snapshot().version }

    public func buildUi(): CjguiComposableUiNode {
        let snapshot = domain.snapshot()
        let root = cjguiComposableVertical(rootNodeId, "load-real-root", CjguiComposableUiStyle())
        if (snapshot.sliderVisible) {
            // 与真实示例 buildUi 的差别：不带 operationActionName/resourceId。
            // 带 operation 绑定的滑块捕获由 OHOS cfg（设备 on）门控，macOS
            // testing 档案恒 off，故此处用普通滑块节点走 legacy 捕获路径；
            // 被测的 owner 写边界（domain 公开入口 + intent 守卫 + commit/readback）
            // 语义不受该声明差别影响。
            root.add(cjguiComposableSlider(sliderNodeId, "load-real-slider", snapshot.count,
                CjguiLoadDomain.countMinimum, CjguiLoadDomain.countMaximum, 1,
                CjguiComposableUiStyle(fixedHeight: 32, growX: 1), fieldId: "count"))
        }
        return root
    }

    // real load_controller.cj :530 — independent accepted writes advance the
    // capture version; the capture's own intent writes are excluded.
    public func pointerCaptureVersion(node: CjguiComposableUiLayoutNode): Int64 {
        if (node.nodeId == sliderNodeId) {
            return domain.acceptedCountWrites() - captureSelfWrites
        }
        return domain.snapshot().version
    }

    // real load_controller.cj :558-578 — responsible-entry transition history
    // consumed at query time, plus the external-geometry fallback.
    public func sliderCaptureMapping(node: CjguiComposableUiLayoutNode): ?CjguiComposableUiSliderCaptureMapping {
        if (node.nodeId != sliderNodeId) { return None }
        let transitions = domain.sliderTransferTransitions()
        if (transitions > seenTransitions) {
            mappingRevision += transitions - seenTransitions
            seenTransitions = transitions
        }
        let accepted = Int64.tryParse(node.value) ?? CjguiLoadDomain.countMinimum
        let value = if (accepted >= CjguiLoadDomain.countMinimum && accepted <= CjguiLoadDomain.countMaximum) {
            accepted
        } else {
            CjguiLoadDomain.countMinimum
        }
        let thumb = cjguiSliderThumbBounds(node.bounds, value, CjguiLoadDomain.countMinimum,
            CjguiLoadDomain.countMaximum, thumbDiameter: node.pointerControlHandleThickness)
        let transfer = "${node.bounds.x},${node.bounds.width},${node.bounds.height},${thumb.width}"
        if (transfer != lastTransfer) {
            lastTransfer = transfer
            mappingRevision += 1
        }
        return Some(CjguiComposableUiSliderCaptureMapping(mappingRevision,
            Float64(node.bounds.x), Float64(node.bounds.width), Float64(thumb.width),
            Float64(thumb.x), value, isVertical: false,
            outputReceipt: receipt, outputReadback: Some({=> domain.snapshot().count})))
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if ((event.eventKind == 37 || event.eventKind == 38 || event.eventKind == 39) &&
            event.node.nodeId == sliderNodeId) {
            phases.add(event.eventKind)
            if (let Some(intent) <- event.sliderCaptureIntent) {
                intentEvents += 1
                // real load_controller.cj :595 — validity decided before any
                // owner write; a stale intent writes nothing and counts nothing.
                if (!intent.isCurrent()) {
                    staleIntentEvents += 1
                    return CjguiComposableUiDispatchResult(false)
                }
                let span = CjguiLoadDomain.countMaximum - CjguiLoadDomain.countMinimum
                let rounded = Int64(intent.fraction() * Float64(span) + 0.5)
                let value = if (rounded < CjguiLoadDomain.countMinimum) {
                    CjguiLoadDomain.countMinimum
                } else if (rounded > CjguiLoadDomain.countMaximum) {
                    CjguiLoadDomain.countMaximum
                } else {
                    rounded
                }
                // real load_controller.cj :619 — the owner write goes through
                // the domain's own human entry with the expected version.
                let arguments = ArrayList<CjguiSharedOperationActionArgument>()
                arguments.add(CjguiSharedOperationActionArgument("value",
                    CjguiSharedOperationValue.integer(value)))
                let written = domain.executeFromHuman(
                    CjguiSharedOperationActionInvocation("SET_COUNT", domain.snapshot().version,
                        ArrayList<Int64>([CjguiLoadDomain.resourceId]), arguments))
                if (!written.applied) {
                    return CjguiComposableUiDispatchResult(false)
                }
                captureSelfWrites += 1
                if (let Some(next) <- intent.commit(value)) {
                    receipt = next
                    committedReceipts += 1
                    return CjguiComposableUiDispatchResult(true)
                }
                return CjguiComposableUiDispatchResult(false)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func realLoadPointer(kind: Int64, scene: Int64, binding: UInt64,
    x: Float64): InternalRendererPumpResult {
    return InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, UInt32(kind), 0u32, 0u32, 0u32,
        UInt64(RealLoadCaptureController.sliderNodeId), UInt64(scene), -1,
        UInt32(CJGUI_COMPOSABLE_UI_SLIDER), Int64(x), 20, x, 20.0, 0.0, 0.0, true, 0, 0u32, -1,
        0, -1, 0, 0u64, binding, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
}

private func realLoadSettle(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget): Bool {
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
    getStdOut().writeln("REALLOAD_SETTLE_DIAG exhausted ${window.schedulingObservation()}")
    getStdOut().flush()
    return false
}

private func realLoadDispatch(window: CjguiComposableUiWindow, kind: Int64, x: Float64,
    first: UInt64, previous: UInt64): CjguiComposableUiDispatchResult {
    let scene = window.windowProgress().acceptedSceneVersion
    let binding = window.pointerProbe().acceptedBindingEpochForTest(RealLoadCaptureController.sliderNodeId)
    let (generation, coordinate) = window.pointerProbe().macTextCoordinateLifetimeForTest()
    let event = realLoadPointer(kind, scene, binding, x)
    return window.pointerProbe().dispatchSliderPointerWithProvenanceForTest(event, generation, coordinate,
        first, first, previous)
}

@Test
func activeLoadCaptureExternalCountWriteCancelsOldGestureWithoutOwnerWrite(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = RealLoadCaptureController()
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(realLoadSettle(window, budget), true)
            // 1) admitted BEGIN; the capture is recorded alive with its intent
            //    and receipt.
            let begin = realLoadDispatch(window, 37, 40.0, 1u64, 0u64)
            getStdOut().writeln("REALLOAD_BEGIN_DIAG didApply=${begin.didApply} " +
                "intentEvents=${controller.intentEvents} phases=${controller.phases.size} " +
                "count=${controller.domain.snapshot().count} v=${controller.domain.snapshot().version} " +
                "capture=${window.pointerProbe().pointerCaptureActiveForTest()} obs=${window.schedulingObservation()}")
            getStdOut().flush()
            @Assert(begin.didApply, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            @Assert(controller.intentEvents, 1)
            @Assert(controller.committedReceipts, 1)
            let ownerAfterBegin = controller.domain.snapshot().count
            let acceptedAfterBegin = controller.domain.acceptedCountWrites()
            let receiptsAfterBegin = controller.committedReceipts
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            // 2) while the capture is still active, the external public entry
            //    writes the target count (accepted, owner advances).
            let write = controller.domain.executeFromExternal(
                CjguiSharedOperationActionInvocation("SET_COUNT", controller.domain.snapshot().version,
                    ArrayList<Int64>([CjguiLoadDomain.resourceId]),
                    ArrayList<CjguiSharedOperationActionArgument>([
                        CjguiSharedOperationActionArgument("value",
                            CjguiSharedOperationValue.integer(555))
                    ])))
            @Assert(write.applied, true)
            @Assert(controller.domain.snapshot().count, 555)
            @Assert(controller.domain.acceptedCountWrites(), acceptedAfterBegin + 1)
            // 3) the SAME old gesture's MOVE and END through real admission:
            //    neither writes the owner nor the accepted-write counter.
            let ownerBeforeOldStream = controller.domain.snapshot().count
            let acceptedBeforeOldStream = controller.domain.acceptedCountWrites()
            @Assert(realLoadDispatch(window, 38, 90.0, 2u64, 1u64).didApply, false)
            @Assert(realLoadDispatch(window, 39, 90.0, 3u64, 2u64).didApply, false)
            getStdOut().writeln("REALLOAD_PROVENANCE intentEvents=${controller.intentEvents} " +
                "staleIntentEvents=${controller.staleIntentEvents} phases=${controller.phases.size}")
            getStdOut().flush()
            @Assert(controller.domain.snapshot().count, ownerBeforeOldStream)
            @Assert(controller.domain.acceptedCountWrites(), acceptedBeforeOldStream)
            // 4) a new press rebuilds a capture and commits normally.
            @Assert(realLoadDispatch(window, 37, 60.0, 1u64, 0u64).didApply, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            @Assert(realLoadDispatch(window, 39, 60.0, 2u64, 1u64).didApply, true)
            @Assert(controller.committedReceipts, receiptsAfterBegin + 2)
            @Assert(controller.domain.snapshot().count != ownerAfterBegin, true)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}

// Positive control: an UNRELATED external field write through the public
// entry must NOT revoke the capture — the same gesture keeps committing to
// its END (the real packaged behavior: acceptedCountWrites only moves for
// count writes, so an unrelated field edit leaves the capture version alone).
@Test
func externalUnrelatedFieldWriteDuringLoadCaptureLetsSameGestureContinue(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = RealLoadCaptureController()
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(realLoadSettle(window, budget), true)
            @Assert(realLoadDispatch(window, 37, 40.0, 1u64, 0u64).didApply, true)
            @Assert(window.pointerProbe().pointerCaptureActiveForTest(), true)
            let receiptsAfterBegin = controller.committedReceipts
            // unrelated external field write through the public entry
            let edit = controller.domain.executeFromExternal(
                CjguiSharedOperationActionInvocation("EDIT_FIELD", controller.domain.snapshot().version,
                    ArrayList<Int64>([CjguiLoadDomain.resourceId]),
                    ArrayList<CjguiSharedOperationActionArgument>([
                        CjguiSharedOperationActionArgument("fieldIndex",
                            CjguiSharedOperationValue.integer(0)),
                        CjguiSharedOperationActionArgument("text",
                            CjguiSharedOperationValue.string("probed"))
                    ])))
            @Assert(edit.applied, true)
            // same gesture continues: MOVE then END still commit through the
            // live capture
            @Assert(realLoadDispatch(window, 38, 120.0, 2u64, 1u64).didApply, true)
            @Assert(realLoadDispatch(window, 39, 120.0, 3u64, 2u64).didApply, true)
            @Assert(controller.committedReceipts, receiptsAfterBegin + 2)
            @Assert(controller.domain.snapshot().count != 0, true)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}
