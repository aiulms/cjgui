package cjgui

import std.collection.*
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

private class ManagedRetirementProbe <: CjguiComposableUiController & CjguiComposableUiWindowCloseLifecycle &
    CjguiComposableUiSceneRefreshParticipant {
    var window: ?CjguiComposableUiWindow = None
    var calls = ""
    var sawClosedIdentity = false
    var sawLiveBindingInClose = false
    var sawLiveBindingInDispose = false
    var restarted = false
    var closeAcceptedDuringDisposal = false
    var fileCompletionObserved = false

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(1, "managed-retirement-fixture", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(kind: Int64, node: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        calls += "request"
        return CjguiComposableUiDispatchResult(false)
    }
    public func windowCloseDidCommit(): Unit {
        calls += "close"
        let host = window.getOrThrow()
        sawClosedIdentity = !host.isOpen() && host.liveWindowSessionIdentity().isNone() &&
            host.testSessionToken() == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        sawLiveBindingInClose = host.textSession().isSome()
        restarted = host.start()
        throw Exception("close-callback-fixture")
    }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        return ArrayList<CjguiComposableUiCommand>()
    }
    public func commitSceneRefresh(): Unit {}
    public func rollbackSceneRefresh(): Unit {}
    public func disposeSceneRefreshResources(): Unit {
        calls += "dispose"
        let host = window.getOrThrow()
        sawLiveBindingInDispose = host.textSession().isSome()
        closeAcceptedDuringDisposal = host.requestCloseFromApplication()
        throw Exception("participant-disposal-fixture")
    }
}

@When[os == "macOS"]
@Test
func managedWindowRetirementNotifiesBeforeUnbindingWithoutNativeWindow(): Unit {
    let probe = ManagedRetirementProbe()
    // An erroneous attempt to restart from a callback cannot create a window.
    let host = CjguiComposableUiWindow(probe, configuration:
        CjguiMacosApplicationWindowConfiguration("retirement fixture", 0u32, 100u32))
    probe.window = Some(host)
    let source = FakeTextOwner("closing body")
    let session = host.bindRangeTextSession(901, "retiring-source", source, source, 902,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)

    @Assert(host.nativeControlProbe().testRetireCommittedWindowWithoutNativeWindow(), true)
    @Assert(probe.calls, "closedispose")
    @Assert(probe.sawClosedIdentity, true)
    @Assert(probe.sawLiveBindingInClose, true)
    @Assert(probe.sawLiveBindingInDispose, true)
    @Assert(probe.restarted, false)
    @Assert(probe.closeAcceptedDuringDisposal, false)
    @Assert(host.textSession().isNone(), true)
    @Assert(session.isBound(), false)
    @Assert(host.testCloseTrace().contains("window_close_lifecycle_exception"), true)
    @Assert(host.windowProgress().lastNativeFailure, "participant_dispose_exception")
    @Assert(host.diagnosticScalarSnapshot().status, "closed")
    let commands = host.diagnosticCommandSnapshot()
    @Assert(commands.status, "closed")
    @Assert(commands.totalCommands, 0)
    // Failing the managed gate would reach a different named refusal for
    // this unusable basename before any native file dialog is attempted.
    let tooLong = String.fromUtf8(Array<Byte>(256, repeat: 97u8))
    let file = host.beginSaveFileChoice(tooLong, { _ => probe.fileCompletionObserved = true })
    let fileReason = match (file) {
        case Failed(reason) => reason
        case _ => "unexpected_admission"
    }
    @Assert(fileReason, "window_not_ready")
    @Assert(probe.fileCompletionObserved, false)
    @Assert(source.writeCalls, 0)
    @Assert(host.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(host.nativeControlProbe().testRetireCommittedWindowWithoutNativeWindow(), false)
    @Assert(host.finishCommittedApplicationExit(1u64), false)
    @Assert(probe.calls, "closedispose")
}
