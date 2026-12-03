package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private let SEMANTIC_BINDING_TEST_NODE: Int64 = 9501
private let SEMANTIC_BINDING_TEST_RESOURCE: Int64 = 9502

private func semanticBindingTestNode(field: String): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 120, 28)
    let declaration = cjguiComposableTextInput(SEMANTIC_BINDING_TEST_NODE, "stable-text-field", "Title",
        "same body", SEMANTIC_BINDING_TEST_RESOURCE, CjguiComposableUiStyle(fixedWidth: 120, fixedHeight: 28),
        fieldId: field, operationActionName: "WRITE_TEXT", operationResourceId: SEMANTIC_BINDING_TEST_RESOURCE)
    return CjguiComposableUiLayoutNode(declaration, bounds, bounds)
}

private func semanticBindingTestScene(version: Int64,
    nodes: ArrayList<CjguiComposableUiLayoutNode>): CjguiComposableUiScene {
    return CjguiComposableUiScene(version, CjguiComposableUiRect(0, 0, 200, 100), nodes)
}

private func semanticBindingTestSceneWith(version: Int64,
    node: CjguiComposableUiLayoutNode): CjguiComposableUiScene {
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    nodes.add(node)
    return semanticBindingTestScene(version, nodes)
}

@Test
func semanticBindingsKeepStableKeyAndRetireAcceptedAba(): Unit {
    let bindings = CjguiWindowSemanticBindings()
    let nodeA = semanticBindingTestNode("title")
    bindings.publishAccepted(semanticBindingTestSceneWith(10, nodeA))
    @Assert(bindings.currentEpoch(nodeA), 10u64)

    let redrawA = semanticBindingTestNode("title")
    @Assert(bindings.candidateEpoch(redrawA, 11), 10u64)
    bindings.publishAccepted(semanticBindingTestSceneWith(11, redrawA))
    @Assert(bindings.currentEpoch(redrawA), 10u64)

    let nodeB = semanticBindingTestNode("subtitle")
    @Assert(bindings.candidateEpoch(nodeB, 12), 12u64)
    // A prepared candidate must not mutate the last accepted identity.
    @Assert(bindings.currentEpoch(nodeA), 10u64)
    bindings.publishAccepted(semanticBindingTestSceneWith(12, nodeB))
    @Assert(bindings.currentEpoch(nodeA), 0u64)
    @Assert(bindings.currentEpoch(nodeB), 12u64)

    let returnedA = semanticBindingTestNode("title")
    @Assert(bindings.candidateEpoch(returnedA, 13), 13u64)
    bindings.publishAccepted(semanticBindingTestSceneWith(13, returnedA))
    @Assert(bindings.currentEpoch(returnedA), 13u64)
}

@Test
func semanticBindingsRetireRemovedNodeAndClearAllEpochs(): Unit {
    let bindings = CjguiWindowSemanticBindings()
    let node = semanticBindingTestNode("title")
    bindings.publishAccepted(semanticBindingTestSceneWith(20, node))
    @Assert(bindings.currentEpoch(node), 20u64)

    bindings.publishAccepted(semanticBindingTestScene(21, ArrayList<CjguiComposableUiLayoutNode>()))
    @Assert(bindings.currentEpoch(node), 0u64)
    @Assert(bindings.candidateEpoch(node, 22), 22u64)
    bindings.publishAccepted(semanticBindingTestSceneWith(22, node))
    @Assert(bindings.currentEpoch(node), 22u64)

    bindings.clear()
    @Assert(bindings.currentEpoch(node), 0u64)
    @Assert(bindings.candidateEpoch(node, 23), 23u64)
}
