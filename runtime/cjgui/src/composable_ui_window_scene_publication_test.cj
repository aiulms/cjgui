package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private func scenePublicationTestScene(version: Int64): CjguiComposableUiScene {
    return CjguiComposableUiScene(version, CjguiComposableUiRect(0, 0, 0, 0),
        ArrayList<CjguiComposableUiLayoutNode>())
}

@Test
func scenePublicationKeepsInputUntilAccepted(): Unit {
    let state = CjguiWindowScenePublication()
    let inputA = scenePublicationTestScene(1)
    let fixtureB = scenePublicationTestScene(2)
    let semantic = scenePublicationTestScene(3)
    let paint = scenePublicationTestScene(4)
    let accepted = scenePublicationTestScene(5)
    let root = cjguiComposableVertical(9601, "scene-test", CjguiComposableUiStyle())
    state.acceptInput(inputA)
    let previous = state.previousInput
    state.publishRendered(root, semantic)
    @Assert(refEq(state.root, root), true)
    @Assert(refEq(state.rendered, semantic), true)
    @Assert(refEq(state.input, inputA), true)
    @Assert(refEq(state.previousInput, previous), true)
    state.setFixtureInput(fixtureB)
    @Assert(refEq(state.input, fixtureB), true)
    @Assert(refEq(state.previousInput, previous), true)
    @Assert(refEq(state.rendered, semantic), true)
    state.publishPaint(paint)
    @Assert(refEq(state.rendered, paint), true)
    @Assert(refEq(state.root, root), true)
    @Assert(refEq(state.input, fixtureB), true)
    @Assert(refEq(state.previousInput, previous), true)
    state.acceptInput(accepted)
    @Assert(refEq(state.input, accepted), true)
    @Assert(refEq(state.previousInput, fixtureB), true)
    @Assert(refEq(state.rendered, paint), true)
}

@Test
func scenePublicationResetAndRetirePreserveAliases(): Unit {
    let state = CjguiWindowScenePublication()
    @Assert(refEq(state.rendered, state.input), false)
    @Assert(refEq(state.rendered, state.previousInput), false)
    @Assert(refEq(state.input, state.previousInput), false)
    state.resetForOpen()
    @Assert(refEq(state.input, state.previousInput), true)
    @Assert(refEq(state.rendered, state.input), false)
    let root = cjguiComposableVertical(9602, "scene-retire", CjguiComposableUiStyle())
    let rendered = scenePublicationTestScene(8)
    let input = scenePublicationTestScene(9)
    state.publishRendered(root, rendered)
    state.acceptInput(input)
    state.retireInput()
    @Assert(refEq(state.root, root), true)
    @Assert(refEq(state.rendered, rendered), true)
    @Assert(refEq(state.input, state.previousInput), true)
    @Assert(refEq(state.input, input), false)
    @Assert(state.input.version, 0)
}
