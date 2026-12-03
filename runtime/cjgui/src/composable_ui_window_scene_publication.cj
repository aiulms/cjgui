package cjgui

import std.collection.*

/// The rendered tree can advance on semantic-only changes. Native events use
/// their accepted input scene; a queued pointer begin may still use its predecessor.
class CjguiWindowScenePublication {
    private var rootValue: CjguiComposableUiNode
    private var renderedValue: CjguiComposableUiScene
    private var inputValue: CjguiComposableUiScene
    private var previousInputValue: CjguiComposableUiScene

    init() {
        rootValue = CjguiWindowScenePublication.inactiveRoot()
        renderedValue = CjguiWindowScenePublication.emptyScene()
        inputValue = CjguiWindowScenePublication.emptyScene()
        previousInputValue = CjguiWindowScenePublication.emptyScene()
    }

    prop root: CjguiComposableUiNode { get() { return rootValue } }
    prop rendered: CjguiComposableUiScene { get() { return renderedValue } }
    prop input: CjguiComposableUiScene { get() { return inputValue } }
    prop previousInput: CjguiComposableUiScene { get() { return previousInputValue } }

    func resetForOpen(): Unit {
        rootValue = CjguiWindowScenePublication.inactiveRoot()
        renderedValue = CjguiWindowScenePublication.emptyScene()
        retireInput()
    }

    func publishRendered(root: CjguiComposableUiNode, scene: CjguiComposableUiScene): Unit {
        rootValue = root
        renderedValue = scene
    }

    func publishPaint(scene: CjguiComposableUiScene): Unit { renderedValue = scene }

    /// Called only once the accepted semantic bindings for this scene have published.
    func acceptInput(scene: CjguiComposableUiScene): Unit {
        previousInputValue = inputValue
        inputValue = scene
    }

    /// The existing window fixtures supply input alone without accepting a frame.
    func setFixtureInput(scene: CjguiComposableUiScene): Unit { inputValue = scene }

    func inputSceneNodeValue(nodeId: Int64, resourceId: Int64): ?String {
        let node = inputValue.resolvePointerTarget(nodeId, resourceId,
            CJGUI_COMPOSABLE_UI_TEXT, inputValue.version)
        if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) {
            return None
        }
        return node.value
    }

    func retireInput(): Unit {
        inputValue = CjguiWindowScenePublication.emptyScene()
        previousInputValue = inputValue
    }

    private static func inactiveRoot(): CjguiComposableUiNode {
        return cjguiComposableVertical(-1, "inactive-window", CjguiComposableUiStyle())
    }

    private static func emptyScene(): CjguiComposableUiScene {
        return CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
    }
}
