package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class ReentrantEffectRollback <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    var window: ?CjguiComposableUiWindow = None
    var calls: Int64 = 0
    var outerPath = ""
    var innerPath = ""
    var beforeInner = ""
    var afterInner = ""
    var failNext = false

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode { return cjguiComposableVertical(6310, "effect", CjguiComposableUiStyle()) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> { return ArrayList<CjguiComposableUiCommand>() }
    public func commitSceneRefresh(): Unit {}
    public func rollbackSceneRefresh(): Unit { rollbackSceneRefresh("unspecified") }
    public func rollbackSceneRefresh(reason: String): Unit {
        let host = window.getOrThrow()
        calls += 1
        if (failNext) { throw Exception("effect rollback") }
        if (reason == "shadow_value_invalid") {
            outerPath = host.lastRefusedEffectPath()
            beforeInner = host.windowProgress().lastNativeFailure
            let _ = host.closedProjectionProbe().testRejectEffectWithoutWindow(CjguiComposableUiEffectRejection("gradient_value_invalid", "/gradient"), this)
            afterInner = host.lastRefusedEffectPath()
        } else {
            innerPath = host.lastRefusedEffectPath()
        }
    }
}

@Test
func effectRejectionPublishesThePathBeforeRollbackAndKeepsTheReentrantPathWithoutWindow(): Unit {
    let participant = ReentrantEffectRollback()
    let window = CjguiComposableUiWindow(participant)
    participant.window = Some(window)
    try {
        let shadow = CjguiComposableUiStyle(shadow: Some(CjguiComposableUiShadowStyle(offsetX: 99999)))
        @Assert(window.closedProjectionProbe().testRejectEffectWithoutWindow(shadow.effectRejection.getOrThrow(), participant), false)
        @Assert(participant.calls, 2)
        @Assert(participant.outerPath, "/shadow")
        @Assert(participant.beforeInner, "none")
        @Assert(participant.innerPath, "/gradient")
        @Assert(participant.afterInner, "/gradient")
        @Assert(window.lastRefusedEffectPath(), "/gradient")
        @Assert(window.windowProgress().lastNativeFailure, "none_gradient_value_invalid")
        participant.failNext = true
        var threw = false
        try {
            let _ = window.closedProjectionProbe().testRejectEffectWithoutWindow(shadow.effectRejection.getOrThrow(), participant)
        } catch (error: Exception) { threw = true }
        @Assert(threw, true)
        @Assert(participant.calls, 3)
        @Assert(window.lastRefusedEffectPath(), "/shadow")
        @Assert(window.windowProgress().lastNativeFailure, "none_gradient_value_invalid")
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    } finally {
        participant.window = None
    }
}
