package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class CandidateCancelReentryController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    var window: ?CjguiComposableUiWindow = None
    var next: ?CjguiComposableUiStaticLayoutPreparation = None
    let replacement = CjguiOwnerTurnBudget()
    var rollbacks: Int64 = 0
    var acceptedReplacement = false
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9740, "cancel-reentry", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func commitSceneRefresh(): Unit {}
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> { return ArrayList() }
    public func rollbackSceneRefresh(): Unit {
        rollbacks += 1
        if (let Some(candidate) <- next) {
            next = None
            let active = window.getOrThrow()
            active.useOwnerTurnBudget(replacement)
            acceptedReplacement = active.projectionProbe().testRetainStaticLayoutWithoutWindow(candidate)
        }
    }
}

private func candidateCancelFixture(controller: CandidateCancelReentryController): CjguiComposableUiStaticLayoutPreparation {
    let token = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64)
    return CjguiComposableUiStaticLayoutPreparation(Some(controller), controller.buildUi(), 0, 1, 0, viewport,
        1, "", 0u32, ArrayList<CjguiComposableUiCommand>(), 0, token, 0u64, (-1, -1, -1), None,
        ArrayList<CjguiStaticLayoutViewportBasis>(),
        CjguiPreparedStaticTextMeasurer(CjguiInternalRendererTextMeasurer(token), CjguiOwnerTurnBudget()))
}

@Test
func staticCandidateRollbackCanInstallReplacementAndBudgetWithoutWindow(): Unit {
    let controller = CandidateCancelReentryController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let first = candidateCancelFixture(controller)
    let replacement = candidateCancelFixture(controller)
    @Assert(window.projectionProbe().testRetainStaticLayoutWithoutWindow(first), true)
    controller.next = Some(replacement)
    window.requestRefresh()
    @Assert(controller.rollbacks, 1)
    @Assert(controller.acceptedReplacement, true)
    @Assert(refEq(window.attachedOwnerTurnBudget().getOrThrow(), controller.replacement), true)
    @Assert(window.projectionProbe().testRetainStaticLayoutWithoutWindow(candidateCancelFixture(controller)), false)
    window.requestRefresh()
    @Assert(controller.rollbacks, 2)
    @Assert(window.projectionProbe().testRetainStaticLayoutWithoutWindow(candidateCancelFixture(controller)), true)
    window.requestRefresh()
    controller.window = None
}
