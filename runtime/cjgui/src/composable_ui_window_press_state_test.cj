package cjgui

import std.collection.*

private func pressStateTestNode(action!: String = "toggle"): CjguiComposableUiLayoutNode {
    let rect = CjguiComposableUiRect(10, 10, 80, 30)
    let declaration = CjguiComposableUiNode(9101, "press-state-flag", CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT,
        "Flag", "false", action, 9102, CjguiComposableUiStyle(fixedWidth: 80, fixedHeight: 30),
        fieldId: "flag", operationActionName: "WRITE_BOOLEAN", operationResourceId: 9103,
        semanticKey: "press-state-flag", semanticIncarnation: 1)
    return CjguiComposableUiLayoutNode(declaration, rect, rect)
}

private func pressStateTestScene(version: Int64, node: CjguiComposableUiLayoutNode): CjguiComposableUiScene {
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    nodes.add(node)
    return CjguiComposableUiScene(version, CjguiComposableUiRect(0, 0, 200, 100), nodes)
}

private func pressStateTestBindings(node: CjguiComposableUiLayoutNode, epoch: UInt64): HashMap<Int64, (String, UInt64)> {
    let bindings = HashMap<Int64, (String, UInt64)>()
    bindings[node.nodeId] = (cjguiWindowNativeSemanticBindingKey(node), epoch)
    return bindings
}

@Test
func windowPressStateIgnoresOldTerminalSequence(): Unit {
    let node = pressStateTestNode()
    let scene = pressStateTestScene(4, node)
    let bindings = pressStateTestBindings(node, 7u64)
    let state = CjguiWindowPressState()
    @Assert(state.beginPress(node, sequence: 12u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    @Assert(state.beginPress(node, sequence: 13u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    @Assert(state.finishLease(eventKind: 46u32, sequence: 12u64, target: (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT),
        point: (20.0, 20.0), scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), false)
    @Assert(state.hasLease(), true)
    @Assert(state.isPressed(node), true)
}

@Test
func windowPressStateConsumesPairedBooleanActivationOnce(): Unit {
    let node = pressStateTestNode()
    let scene = pressStateTestScene(5, node)
    let bindings = pressStateTestBindings(node, 8u64)
    let state = CjguiWindowPressState()
    @Assert(state.beginPress(node, sequence: 21u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    @Assert(state.finishLease(eventKind: 46u32, sequence: 21u64,
        target: (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT), point: (20.0, 20.0),
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    let first = state.consumeActivation(21u64, target: (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT),
        eventKind: 29, text: "true", point: (20.0, 20.0), scene: scene,
        layerFocus: CjguiWindowLayerFocus(), bindings: bindings)
    @Assert(first.nodeId, 9101)
    let duplicate = state.consumeActivation(21u64, target: (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT),
        eventKind: 29, text: "true", point: (20.0, 20.0), scene: scene,
        layerFocus: CjguiWindowLayerFocus(), bindings: bindings)
    @Assert(duplicate.nodeId, -1)
    @Assert(state.lastActivationSuppressed(), false)
}

@Test
func windowPressStateDoesNotReviveAfterBindingOrGeometryRefusal(): Unit {
    let node = pressStateTestNode()
    let scene = pressStateTestScene(6, node)
    let bindings = pressStateTestBindings(node, 9u64)
    let state = CjguiWindowPressState()
    @Assert(state.beginPress(node, sequence: 31u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    let rebound = pressStateTestBindings(node, 10u64)
    @Assert(state.reconcileAcceptedScene(scene, CjguiWindowLayerFocus(), rebound), true)
    @Assert(state.isPressed(node), false)
    let (hadLease, liveLease) = state.paintLease()
    @Assert(hadLease && liveLease.isNone(), true)
    @Assert(state.reconcileAcceptedScene(scene, CjguiWindowLayerFocus(), bindings), false)
    @Assert(state.finishLease(eventKind: 46u32, sequence: 31u64,
        target: (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT), point: (20.0, 20.0),
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    let revoked = state.consumeActivation(31u64, target: (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT),
        eventKind: 29, text: "true", point: (20.0, 20.0), scene: scene,
        layerFocus: CjguiWindowLayerFocus(), bindings: bindings)
    @Assert(revoked.nodeId, -1)
    @Assert(state.lastActivationSuppressed(), true)
    @Assert(state.beginPress(node, sequence: 32u64, pointX: 150.0, pointY: 80.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), false)
    @Assert(state.hasLease(), false)
}

@Test
func windowPressStateDiscardIsIdempotentAndRetireResetsOpenState(): Unit {
    let node = pressStateTestNode()
    let scene = pressStateTestScene(7, node)
    let bindings = pressStateTestBindings(node, 11u64)
    let state = CjguiWindowPressState()
    @Assert(state.beginPress(node, sequence: 41u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    @Assert(state.discardRefusedPress(), true)
    @Assert(state.discardRefusedPress(), false)
    @Assert(state.hasLease(), false)
    @Assert(state.beginPress(node, sequence: 41u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), false)

    // A release on a recycled action leaves a one-shot suppression. Refusal
    // with no lease and closing the window preserve the observed result.
    @Assert(state.beginPress(node, sequence: 0u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: CjguiWindowLayerFocus(), bindings: bindings), true)
    let replacement = pressStateTestNode(action: "replacement")
    state.releaseUnsequencedPress(replacement, cancelled: false)
    @Assert(state.lastTerminalIdentityChanged(), true)
    @Assert(state.discardRefusedPress(), false)
    @Assert(state.consumeSuppressedActivation(replacement), true)
    @Assert(state.consumeSuppressedActivation(replacement), false)
    state.retire()
    @Assert(state.lastTerminalIdentityChanged(), true)
    @Assert(state.lastActivationSuppressed(), true)
    state.resetForOpen()
    @Assert(state.lastTerminalIdentityChanged(), false)
    @Assert(state.lastActivationSuppressed(), false)
    @Assert(state.hasLease(), false)
}

@Test
func windowPressStateRejectsMismatchedBooleanActivation(): Unit {
    let node = pressStateTestNode()
    let scene = pressStateTestScene(8, node)
    let layer = CjguiWindowLayerFocus()
    let bindings = pressStateTestBindings(node, 12u64)
    let state = CjguiWindowPressState()
    let target = (9101, 9102, CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT)
    let point = (20.0, 20.0)
    @Assert(state.beginPress(node, sequence: 51u64, pointX: 20.0, pointY: 20.0,
        scene: scene, layerFocus: layer, bindings: bindings), true)
    @Assert(state.finishLease(eventKind: 46u32, sequence: 51u64, target: target, point: point,
        scene: scene, layerFocus: layer, bindings: bindings), true)
    let stale = state.consumeActivation(50u64, target: target, eventKind: 29, text: "true", point: point,
        scene: scene, layerFocus: layer, bindings: bindings)
    @Assert(stale.nodeId, -1)
    @Assert(state.hasLease(), true)
    let wrong = state.consumeActivation(51u64, target: target, eventKind: 29, text: "false", point: point,
        scene: scene, layerFocus: layer, bindings: bindings)
    @Assert(wrong.nodeId, -1)
    @Assert(state.lastActivationSuppressed(), true)
    @Assert(state.hasLease(), false)
}
