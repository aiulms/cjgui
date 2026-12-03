package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class ProjectionBasisReentryController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant & CjguiComposableUiWindowBackgroundProvider {
    var window: ?CjguiComposableUiWindow = None
    var backgroundCalls: Int64 = 0
    var scrollCalls: Int64 = 0
    var offered = false
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode { return cjguiComposableVertical(9950, "basis-reentry", CjguiComposableUiStyle()) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func commitSceneRefresh(): Unit {}
    public func rollbackSceneRefresh(): Unit {}
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> { return ArrayList() }
    public func candidateWindowBackground(): String {
        backgroundCalls += 1
        offered = window.getOrThrow().offerPlatformColorScheme(CjguiComposableUiColorScheme.Light)
        return CjguiWindowBackgroundPolicy.OPAQUE
    }
    public func candidateScrollContentLayout(): ?(Int64, Int64) {
        scrollCalls += 1
        return if (offered) { Some((42, 84)) } else { Some((1, 2)) }
    }
}

@Test
func projectionBackgroundCallbackUpdatesSchemeBeforeLayoutFreezeWithoutWindow(): Unit {
    let controller = ProjectionBasisReentryController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let basis = window.closedProjectionProbe().testProjectionLayoutBasisClosedWithoutWindow(controller.buildUi(), controller).getOrThrow()
    @Assert(controller.backgroundCalls, 1)
    @Assert(controller.scrollCalls, 1)
    @Assert(controller.offered, true)
    @Assert(basis[0], CjguiWindowBackgroundPolicy.OPAQUE)
    @Assert(basis[1], 1u32)
    let scroll = basis[3].getOrThrow()
    @Assert(scroll[0], 42)
    @Assert(scroll[1], 84)
    controller.window = None
}
