package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class SemanticPublicationThrowController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    var window: ?CjguiComposableUiWindow = None
    var shouldThrow = true
    var calls: Int64 = 0
    var observedRendered: Int64 = -1
    var observedInput: Int64 = -1
    var observedCommands: Int64 = -1
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9960, "semantic-throw", CjguiComposableUiStyle())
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
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> { return ArrayList() }
    public func rollbackSceneRefresh(): Unit {}
    public func commitSceneRefresh(): Unit {
        calls += 1
        let value = window.getOrThrow()
        observedRendered = value.displayedSceneVersion()
        observedInput = value.inputSceneVersion()
        observedCommands = value.commandPublicationRevision()
        if (shouldThrow) { throw Exception("semantic_publication_probe") }
    }
}

@Test
func semanticPublisherCallbackThrowKeepsLaterCommandsUnpublishedWithoutWindow(): Unit {
    let controller = SemanticPublicationThrowController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let oldInput = window.inputSceneVersion()
    let oldCommands = window.commandPublicationRevision()
    let root = controller.buildUi()
    let bounds = CjguiComposableUiRect(0, 0, 100, 30)
    let scene = CjguiComposableUiScene(19, bounds, ArrayList<CjguiComposableUiLayoutNode>())
    let commands = ArrayList<CjguiComposableUiCommand>([CjguiComposableUiCommand("probe", 9960,
        CjguiComposableUiShortcut("x"))])
    var caught = false
    try { let _ = window.closedProjectionProbe().testSemanticPublicationClosedWithoutWindow(root, scene, controller, commands) }
    catch (_: Exception) { caught = true }
    @Assert(caught, true)
    @Assert(controller.calls, 1)
    @Assert(controller.observedRendered, 19)
    @Assert(controller.observedInput, oldInput)
    @Assert(controller.observedCommands, oldCommands)
    @Assert(window.displayedSceneVersion(), 19)
    @Assert(window.inputSceneVersion(), oldInput)
    @Assert(window.commandPublicationRevision(), oldCommands)
    controller.window = None

    let control = SemanticPublicationThrowController()
    control.shouldThrow = false
    let controlWindow = CjguiComposableUiWindow(control)
    control.window = Some(controlWindow)
    let beforeControl = controlWindow.commandPublicationRevision()
    let controlRoot = control.buildUi()
    let controlScene = CjguiComposableUiScene(20, bounds, ArrayList<CjguiComposableUiLayoutNode>())
    @Assert(controlWindow.closedProjectionProbe().testSemanticPublicationClosedWithoutWindow(controlRoot, controlScene, control, commands), true)
    @Assert(control.calls, 1)
    @Assert(control.observedCommands, beforeControl)
    @Assert(controlWindow.commandPublicationRevision() > beforeControl, true)
    control.window = None
}
