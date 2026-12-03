package cjgui

import std.collection.*
import std.env.*

private class GestureTerminalController <: CjguiComposableUiController {
    public var fieldId: String = "A"
    public var invalidDuplicate: Bool = false
    public var targetOffsetY: Int64 = 0
    public var revision: Int64 = 1
    public let phases = ArrayList<Int64>()

    public func uiSceneVersion(): Int64 { return revision }
    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(800, "gesture-root", CjguiComposableUiStyle())
        root.add(cjguiComposableText(801, "gesture-target", "target",
            CjguiComposableUiStyle(fixedWidth: 180, fixedHeight: 50, pointerInteractive: true,
                offsetY: targetOffsetY),
            fieldId: fieldId))
        if (invalidDuplicate) {
            root.add(cjguiComposableText(801, "duplicate-gesture-target", "duplicate",
                CjguiComposableUiStyle(fixedWidth: 180, fixedHeight: 50)))
        }
        return root
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        phases.add(event.eventKind)
        return CjguiComposableUiDispatchResult(true)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func frozenPointerEvent(kind: Int64, gestureEpoch: UInt64, bindingEpoch: UInt64,
    sceneVersion: Int64): InternalRendererPumpResult {
    return InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, UInt32(kind), 0u32, 0u32, 0u32,
        801u64, UInt64(sceneVersion), -1, UInt32(CJGUI_COMPOSABLE_UI_TEXT), 20, 20,
        20.0, 20.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0,
        0u64, 0u64, 0u64, 11u64, 12u64, 13u64, 0, gestureEpoch, bindingEpoch)
}

private func countPointerPhase(phases: ArrayList<Int64>, kind: Int64): Int64 {
    var count: Int64 = 0
    for (phase in phases) { if (phase == kind) { count += 1 } }
    return count
}

// 与 refresh() 同一入口语义（requestRefresh + 结算），按既有窗口测试的
// settle 模式跨 owner 轮推进：首帧走原生异步准备，单次 refresh 在准备未完成
// 时为假。传入 budget 时按 translation 系测试的既有协议（budget.begin →
// refreshIfNeeded/pump → finishScheduling → end）显式推进保留候选——无 budget
// 的 pump 唤醒服务在宿主进程里不确定（第 88 轮实测同流程跨进程一会聚一挂起）。
// 不睡眠、不放宽原断言。
private func settleTouchIdentityRefresh(window: CjguiComposableUiWindow,
    budget!: ?CjguiOwnerTurnBudget = None): Bool {
    window.requestRefresh()
    var turns: Int64 = 0
    while (turns < 240) {
        if (window.refreshIfNeeded()) { return true }
        let _ = window.pump(0u32)
        if (let Some(owner) <- budget) {
            @Assert(owner.begin(), true)
            try {
                let _ = window.refreshIfNeeded()
                let _ = window.pump(0u32)
                let _ = owner.finishScheduling()
            } finally {
                owner.end()
            }
        }
        turns += 1
    }
    getStdOut().writeln("SETTLE_DIAG exhausted ${window.schedulingObservation()}")
    getStdOut().flush()
    return false
}

@Test
func stalePlatformCancelDoesNotEndNewCoreCapture(): Unit {
    // 首帧投影的原生准备推进依赖 AppKit 主循环服务；标准运行器不泵送主循环，
    // 直接调用的窗口测试必须经共享 owner fixture（同 translation 系测试），
    // 并按既有协议接 owner turn budget：无 budget 的 pump 唤醒服务不确定
    // （named-runs-4/round89-evidence5 各有一次同流程挂起实测）。
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = GestureTerminalController()
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(settleTouchIdentityRefresh(window, budget: Some(budget)), true)
            let version = window.windowProgress().acceptedSceneVersion
            let binding = window.pointerProbe().acceptedBindingEpochForTest(801)
            @Assert(binding != 0u64, true)

            let aBegin = frozenPointerEvent(CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN, 71u64, binding, version)
            let bBegin = frozenPointerEvent(CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN, 72u64, binding, version)
            let aCancel = frozenPointerEvent(CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL, 71u64, binding, version)
            let bEnd = frozenPointerEvent(CJGUI_COMPOSABLE_UI_EVENT_POINTER_END, 72u64, binding, version)
            @Assert(window.pointerProbe().dispatchPointerEventForTest(aBegin).didApply, true)
            @Assert(window.pointerProbe().dispatchPointerEventForTest(bBegin).didApply, true)
            @Assert(countPointerPhase(controller.phases, CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL), 1)
            let _ = window.pointerProbe().dispatchPointerEventForTest(aCancel)
            @Assert(countPointerPhase(controller.phases, CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL), 1)
            @Assert(window.pointerProbe().dispatchPointerEventForTest(bEnd).didApply, true)
            @Assert(countPointerPhase(controller.phases, CJGUI_COMPOSABLE_UI_EVENT_POINTER_END), 1)
            let _ = window.pointerProbe().dispatchPointerEventForTest(aCancel)
            @Assert(countPointerPhase(controller.phases, CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL), 1)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}

@Test
func acceptedBindingAbaRejectsOldPointerBeforeController(): Unit {
    // 同上：经共享 owner fixture 提供主循环服务；本测试含被拒候选后的再投影，
    // 按 translation 系既有协议接 owner turn budget 显式推进保留候选。
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = GestureTerminalController()
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(settleTouchIdentityRefresh(window, budget: Some(budget)), true)
            let firstVersion = window.windowProgress().acceptedSceneVersion
            let firstEpoch = window.pointerProbe().acceptedBindingEpochForTest(801)
            @Assert(firstEpoch != 0u64, true)
            controller.invalidDuplicate = true
            controller.fieldId = "REJECTED"
            controller.revision += 1
            let _ = window.refresh()
            @Assert(window.pointerProbe().acceptedBindingEpochForTest(801), firstEpoch)
            controller.invalidDuplicate = false
            controller.fieldId = "B"
            controller.revision += 1
            @Assert(settleTouchIdentityRefresh(window, budget: Some(budget)), true)
            let secondEpoch = window.pointerProbe().acceptedBindingEpochForTest(801)
            @Assert(secondEpoch != firstEpoch, true)
            controller.fieldId = "A"
            controller.revision += 1
            @Assert(settleTouchIdentityRefresh(window, budget: Some(budget)), true)
            let restoredEpoch = window.pointerProbe().acceptedBindingEpochForTest(801)
            @Assert(restoredEpoch != firstEpoch && restoredEpoch != secondEpoch, true)

            let stale = frozenPointerEvent(CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN, 73u64,
                firstEpoch, firstVersion)
            @Assert(window.pointerProbe().dispatchPointerEventForTest(stale).didApply, false)
            @Assert(controller.phases.size, 0)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}

@Test
func acceptedBindingEpochSurvivesSameBindingGeometryChange(): Unit {
    // 同上：经共享 owner fixture 提供主循环服务，接 owner turn budget。
    cjguiMacosOwnerTestOrDirect({ =>
        let controller = GestureTerminalController()
        let window = CjguiComposableUiWindow(controller)
        let budget = CjguiOwnerTurnBudget()
        try {
            window.useOwnerTurnBudget(budget)
            @Assert(window.start(), true)
            @Assert(settleTouchIdentityRefresh(window, budget: Some(budget)), true)
            let initialVersion = window.windowProgress().acceptedSceneVersion
            let bindingEpoch = window.pointerProbe().acceptedBindingEpochForTest(801)
            @Assert(bindingEpoch != 0u64, true)

            controller.targetOffsetY = 12
            controller.revision += 1
            @Assert(settleTouchIdentityRefresh(window, budget: Some(budget)), true)
            @Assert(window.windowProgress().acceptedSceneVersion > initialVersion, true)
            @Assert(window.pointerProbe().acceptedBindingEpochForTest(801), bindingEpoch)
            window.close()
        } finally {
            let _ = budget.finishScheduling()
        }
    })
}
