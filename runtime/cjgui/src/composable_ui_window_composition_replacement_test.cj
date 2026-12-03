package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private func compositionReplacementNode(id: Int64, value: String): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 100, 30)
    let node = cjguiComposableTextInput(id, "composition-source", "Text", value, 44,
        CjguiComposableUiStyle(fixedWidth: 100, fixedHeight: 30))
    return CjguiComposableUiLayoutNode(node, bounds, bounds)
}

@Test
func compositionReplacementNotesOnlyChangedActiveClaimWithoutWindow(): Unit {
    let source = FakeClaimOwner("abc")
    let session = makeClaimSession(source, nodeId: 1001)
    session.setSelection16(0, 2)
    @Assert(session.updateComposition("ni", 0, 2, 0, 2, 2).accepted, true)
    let binding = CjguiWindowTextBinding()
    binding.publishSource(session, 1001, 44, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let old = compositionReplacementNode(1001, "abc")
    scenes.setFixtureInput(CjguiComposableUiScene(1, CjguiComposableUiRect(0, 0, 100, 30),
        ArrayList<CjguiComposableUiLayoutNode>([old])))
    let composition = CjguiWindowComposition()
    composition.prepareReplacement(compositionReplacementNode(1001, "abcd"), lifetime, scenes, binding)
    @Assert(composition.hasPendingDisruption(), false)
    lifetime.publishCreated(1u64)
    composition.prepareReplacement(old, lifetime, scenes, binding)
    @Assert(composition.hasPendingDisruption(), false)
    composition.prepareReplacement(compositionReplacementNode(1002, "abcd"), lifetime, scenes, binding)
    @Assert(composition.hasPendingDisruption(), false)
    composition.prepareReplacement(compositionReplacementNode(1001, "abcd"), lifetime, scenes, binding)
    @Assert(composition.hasPendingDisruption(), true)
    composition.prepareReplacement(old, lifetime, scenes, binding)
    @Assert(composition.hasPendingDisruption(), true)
}
