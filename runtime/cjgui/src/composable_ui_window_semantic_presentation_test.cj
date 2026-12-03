package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class SemanticPresentationController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9970, "semantic-presentation", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func semanticPresentationKeepsInputAndAcceptsRenderedSceneWithoutWindow(): Unit {
    let controller = SemanticPresentationController()
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let oldInput = scenes.input
    let binding = CjguiWindowTextBinding()
    let pointer = CjguiWindowPointerInput(lifetime, CjguiWindowPointerCapture(), CjguiWindowLayerFocus(),
        binding, controller, scenes)
    let effects = CjguiWindowDisplayProgressState()
    let presentation = CjguiWindowSemanticPresentation(CjguiWindowViewState(1), pointer, scenes, lifetime,
        effects, CjguiWindowDiagnostics(), CjguiWindowPlatformAppearance(), CjguiWindowInteractionPaint(),
        CjguiComposableUiAnimationDriver(1))
    let root = controller.buildUi()
    let scene = CjguiComposableUiScene(17, CjguiComposableUiRect(0, 0, 100, 30),
        ArrayList<CjguiComposableUiLayoutNode>())
    scenes.publishRendered(root, scene)
    presentation.publishLayout(root)
    presentation.finishVisuals()
    @Assert(effects.acceptedSceneVersion, 17)
    @Assert(refEq(scenes.input, oldInput), true)
    @Assert(refEq(scenes.rendered, scene), true)
    @Assert(lifetime.isOpen, false)
}
