package cjgui

import std.unittest.*
import std.unittest.testmacro.*

@Test
func nativeLifetimeOrdinaryRetirementAllowsReopen(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    @Assert(lifetime.canStart(), true)
    @Assert(lifetime.isOpen, false)
    @Assert(lifetime.sessionToken, 0u64)
    lifetime.publishCreated(41u64)
    @Assert(lifetime.isOpen, true)
    @Assert(lifetime.sessionToken, 41u64)
    lifetime.retireNativeIdentity()
    @Assert(lifetime.isOpen, false)
    @Assert(lifetime.sessionToken, 0u64)
    @Assert(lifetime.canStart(), true)
    lifetime.publishCreated(41u64)
    @Assert(lifetime.isOpen, true)
    @Assert(lifetime.sessionToken, 41u64)
}

@Test
func nativeLifetimeCommittedExitRetainsExactTokenAndBlocksRestart(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    @Assert(lifetime.markApplicationExit(0u64), false)
    @Assert(lifetime.markApplicationExit(41u64), false)
    lifetime.publishCreated(41u64)
    @Assert(lifetime.markApplicationExit(0u64), false)
    @Assert(lifetime.markApplicationExit(42u64), false)
    @Assert(lifetime.isOpen, true)
    @Assert(lifetime.sessionToken, 41u64)
    @Assert(lifetime.markApplicationExit(41u64), true)
    @Assert(lifetime.isOpen, false)
    @Assert(lifetime.sessionToken, 0u64)
    @Assert(lifetime.canStart(), false)
    @Assert(lifetime.matchesCommittedRetirement(41u64), true)
    @Assert(lifetime.matchesCommittedRetirement(0u64), false)
    @Assert(lifetime.matchesCommittedRetirement(42u64), false)
    @Assert(lifetime.markApplicationExit(41u64), false)
    lifetime.completeCommittedRetirement()
    @Assert(lifetime.matchesCommittedRetirement(41u64), false)
    @Assert(lifetime.canStart(), false)
}

private class InvalidWindowStartController <: CjguiComposableUiController {
    var builds: Int64 = 0
    var closeRequests: Int64 = 0

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        builds += 1
        return cjguiComposableVertical(1, "invalid-window-start", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(kind: Int64, node: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        closeRequests += 1
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

@Test
func invalidWindowConfigurationLeavesNoNativeIdentityOrCloseRequest(): Unit {
    let controller = InvalidWindowStartController()
    let window = CjguiComposableUiWindow(controller, configuration:
        CjguiMacosApplicationWindowConfiguration("Invalid configuration", 0u32, 300u32))
    let failed = match (window.startWithOutcome()) {
        case CjguiComposableUiWindowStartOutcome.StartFailed => true
        case _ => false
    }
    @Assert(failed, true)
    @Assert(window.nativeStatus(), CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
    let progress = window.windowProgress()
    @Assert(progress.lastNativeFailure, "invalid_configuration")
    @Assert(progress.pendingRefreshReason, "start_invalid_configuration")
    @Assert(window.isOpen(), false)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(window.applicationExitPreflight().isNone(), true)
    @Assert(window.requestCloseFromApplication(), false)
    window.close()
    @Assert(controller.builds, 0)
    @Assert(controller.closeRequests, 0)
}

@When[os == "macOS"]
@Test
func nativeLifetimeKeepsCloseIntentThroughRetryAndRetiresIdentityInOrder(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    lifetime.publishCreated(82u64)
    @Assert(lifetime.liveWindowIdentity().isNone(), true)
    lifetime.publishWindowIdentity("session-a")
    lifetime.deferDiscard("awaiting_ack")
    @Assert(lifetime.closeStopsNewOwnerWork(), true)
    @Assert(lifetime.takeDiscardRetry(), "awaiting_ack")
    @Assert(lifetime.discardReason, "")
    @Assert(lifetime.closeStopsNewOwnerWork(), true)
    @Assert(lifetime.liveWindowIdentity().getOrThrow(), "session-a")
    lifetime.completeDiscard()
    @Assert(lifetime.closeStopsNewOwnerWork(), false)
    lifetime.retireNativeIdentity()
    @Assert(lifetime.liveWindowIdentity().isNone(), true)
    @Assert(lifetime.windowIdentity, "session-a")
    lifetime.publishWindowIdentity("")
    lifetime.publishCreated(83u64)
    @Assert(lifetime.liveWindowIdentity().isNone(), true)
}
