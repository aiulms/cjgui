package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class InputEventRoutingController <: CjguiComposableUiController {
    var applied = 0
    var lastKind: Int64 = -1
    var lastStart: Int64 = -1
    var lastEnd: Int64 = -1
    var navigationShouldClose = false
    var windowCloseCalls = 0
    var windowCloseApplied = false
    var windowCloseDecision = false
    var rejected = 0
    var rejectedKind: Int64 = -1
    var rejectedNode: Int64 = -1
    var lastNode: Int64 = -1
    var lastInputSequence: UInt64 = 0u64
    var lastText: String = ""

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9900, "input-routing-test", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        applied += 1
        lastKind = event.eventKind
        lastStart = event.selectionStart
        lastEnd = event.selectionEnd
        lastNode = event.node.nodeId
        lastInputSequence = event.inputSequence
        lastText = event.text
        return CjguiComposableUiDispatchResult(true, shouldClose: event.eventKind == 35 && navigationShouldClose)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        rejected += 1
        rejectedKind = eventKind
        rejectedNode = nodeId
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        windowCloseCalls += 1
        return CjguiComposableUiDispatchResult(windowCloseApplied, shouldClose: windowCloseDecision)
    }
}

private func routingTextNode(): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 180, 28)
    let field = cjguiComposableTextInput(9901, "routing-field", "Text", "abc", 9902,
        CjguiComposableUiStyle(fixedWidth: 180, fixedHeight: 28))
    return CjguiComposableUiLayoutNode(field, bounds, bounds)
}

private func routingBooleanNode(): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 180, 28)
    let declaration = CjguiComposableUiNode(9911, "routing-flag", CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT,
        "Flag", "false", "toggle", 9912, CjguiComposableUiStyle(fixedWidth: 180, fixedHeight: 28),
        fieldId: "flag", operationActionName: "WRITE_BOOLEAN", operationResourceId: 9913,
        semanticKey: "routing-flag", semanticIncarnation: 1)
    return CjguiComposableUiLayoutNode(declaration, bounds, bounds)
}

private func routingScene(node: CjguiComposableUiLayoutNode): CjguiComposableUiScene {
    return CjguiComposableUiScene(17, CjguiComposableUiRect(0, 0, 200, 80),
        ArrayList<CjguiComposableUiLayoutNode>([node]))
}

private func routingEvent(kind: UInt32, node: CjguiComposableUiLayoutNode,
    sceneVersion: UInt64, bindingEpoch!: UInt64 = 0u64, gestureEpoch!: UInt64 = 0u64,
    acceptedBindingEpoch!: UInt64 = 0u64, textNotificationPair!: UInt32 = 0u32): InternalRendererPumpResult {
    return InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, kind, 0u32, 1u32, 2u32,
        UInt64(node.nodeId), sceneVersion, node.resourceId, UInt32(node.nodeKind), 10, 10,
        10.0, 10.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0, 0u64,
        bindingEpoch, 0u64, 11u64, 12u64, 13u64, 4, gestureEpoch, acceptedBindingEpoch,
        textNotificationPair: textNotificationPair)
}

@Test
func refusedSingleLineCompanionNeedsItsOwnAcceptedWholeNotification(): Unit {
    let state = CjguiWindowLocalTextState()
    let node = routingTextNode()
    let whole = routingEvent(28u32, node, 17u64, textNotificationPair: 21u32)
    let companion = routingEvent(51u32, node, 17u64, textNotificationPair: 21u32)
    let differentPair = routingEvent(51u32, node, 17u64, textNotificationPair: 22u32)
    let differentScene = routingEvent(51u32, node, 18u64, textNotificationPair: 21u32)
    @Assert(state.settleTextNotification(whole, 1u64, 6u64, 17u64, true), false)
    @Assert(state.settleTextNotification(companion, 1u64, 6u64, 17u64, false), true)
    @Assert(state.settleTextNotification(companion, 1u64, 6u64, 17u64, false), false)

    @Assert(state.settleTextNotification(whole, 1u64, 6u64, 17u64, true), false)
    @Assert(state.settleTextNotification(differentPair, 1u64, 6u64, 17u64, false), false)
    @Assert(state.settleTextNotification(whole, 1u64, 6u64, 17u64, true), false)
    @Assert(state.settleTextNotification(differentScene, 1u64, 6u64, 17u64, false), false)
    @Assert(state.settleTextNotification(whole, 1u64, 6u64, 17u64, true), false)
    @Assert(state.settleTextNotification(companion, 1u64, 6u64, 18u64, false), false)
    @Assert(state.settleTextNotification(whole, 1u64, 6u64, 17u64, false), false)
    @Assert(state.settleTextNotification(companion, 1u64, 6u64, 17u64, false), false)
}

@Test
func selectionInputOwnerDispatchesAcceptedSelectionWithoutNativeWindow(): Unit {
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)
    let node = routingTextNode()
    let result = window.selectionInputProbe().testRouteSelectionInputWithoutWindow(routingScene(node),
        routingEvent(33u32, node, 17u64))

    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(result.didApply, true)
    @Assert(result.shouldClose, false)
    @Assert(result.acceptedOriginalSourceChoice, false)
    @Assert(controller.applied, 1)
    @Assert(controller.lastKind, 33)
    @Assert(controller.lastStart, 1)
    @Assert(controller.lastEnd, 2)
}

@Test
func nodeInputOwnerRejectsStaleGestureBindingThroughWindowWithoutOpeningSession(): Unit {
    let node = routingBooleanNode()
    let scene = routingScene(node)
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)
    let staleEvent = routingEvent(30u32, node, 17u64,
        gestureEpoch: 4u64, acceptedBindingEpoch: 999u64)
    let stale = window.nodeInputProbe().testAdmitNodeInputWithoutWindow(scene, staleEvent, node, "")

    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(stale.target.nodeId, node.nodeId)
    @Assert(stale.gestureBindingReady, false)
    @Assert(stale.wantsWheelDelta, false)
    @Assert(controller.applied, 0)
}

@Test
func nodeInputOwnerRejectsStaleGestureBindingAndConsumesPairedPressOnce(): Unit {
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)
    let node = routingBooleanNode()
    let scene = routingScene(node)
    let stale = window.nodeInputProbe().testAdmitNodeInputWithoutWindow(scene,
        routingEvent(30u32, node, 17u64, gestureEpoch: 4u64, acceptedBindingEpoch: 999u64), node, "")
    @Assert(stale.gestureBindingReady, false)
    @Assert(window.interactionProbe().testApplyInteractionIntent(45u32, node.nodeId, pressSequence: 51u64, pointX: 10.0, pointY: 10.0), true)
    @Assert(window.interactionProbe().testApplyInteractionIntent(46u32, node.nodeId, pressSequence: 51u64, pointX: 10.0, pointY: 10.0), true)
    let activation = routingEvent(29u32, node, 17u64, bindingEpoch: 51u64)
    let paired = window.nodeInputProbe().testAdmitNodeInputWithoutWindow(scene, activation, node, "true")
    @Assert(paired.isPressActivation, true)
    @Assert(paired.target.nodeId, node.nodeId)
    @Assert(window.nodeInputProbe().testAdmitNodeInputWithoutWindow(scene, activation, node, "true").target.nodeId, -1)
    @Assert(controller.applied, 0)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

@Test
func nodeEventDispatchOwnerRoutesAcceptedNodeAndRefusesStaleBindingWithoutWindow(): Unit {
    let node = routingBooleanNode()
    let scene = routingScene(node)
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)

    let accepted = window.nodeInputProbe().testDispatchNodeInputWithoutWindow(scene,
        routingEvent(27u32, node, 17u64), node, "")
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(accepted.didApply, true)
    @Assert(accepted.requiresProjection, true)
    @Assert(accepted.shouldClose, false)
    @Assert(controller.applied, 1)
    @Assert(controller.lastKind, 27)

    let stale = window.nodeInputProbe().testDispatchNodeInputWithoutWindow(scene,
        routingEvent(27u32, node, 17u64, gestureEpoch: 4u64, acceptedBindingEpoch: 999u64), node, "")
    @Assert(stale.didApply, false)
    @Assert(stale.shouldClose, false)
    @Assert(controller.applied, 1)
    @Assert(controller.rejected, 1)
}

@Test
func keyInputOwnerResolvesEventThirtyFiveAgainstAcceptedSceneWithoutWindow(): Unit {
    let node = routingTextNode()
    let window = CjguiComposableUiWindow(InputEventRoutingController())
    let result = window.testRouteKeyPrefixWithoutWindow(routingScene(node),
        routingEvent(35u32, node, 17u64)).getOrThrow()
    let isPlain = match (result.kind) {
        case CjguiKeyPrefixKind.ContinuePlainKey => true
        case _ => false
    }
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(isPlain, true)
    @Assert(result.resolved.nodeId, node.nodeId)
    @Assert(result.resolvedNavigate.nodeId, node.nodeId)
    @Assert(result.selectionStart, 1)
    @Assert(result.selectionEnd, 2)
}

@Test
func keyInputOwnerReturnsTheOrdinaryRejectedKeyStepWithoutOpeningWindow(): Unit {
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)
    let node = routingBooleanNode()
    let outcome = window.testDispatchPlainEvent35WithoutWindow(routingScene(node),
        routingEvent(35u32, node, 17u64))
    let advancesDrain = match (outcome.action) {
        case CjguiKeyPumpAction.NextEvent => true
        case _ => false
    }
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(advancesDrain, true)
    @Assert(outcome.didApply, false)
    @Assert(outcome.requiresProjection, true)
    @Assert(controller.rejected, 1)
    @Assert(controller.rejectedKind, 35)
}

@Test
func unchangedInteractionStagesTheAcceptedPaintWithoutCreatingAWindow(): Unit {
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)
    let bounds = CjguiComposableUiRect(0, 0, 160, 24)
    let root = cjguiComposableVertical(9950, "paint-root", CjguiComposableUiStyle())
    let node = CjguiComposableUiLayoutNode(root, bounds, bounds)
    let scene = CjguiComposableUiScene(17, bounds, ArrayList<CjguiComposableUiLayoutNode>([node]))
    @Assert(window.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, 9951), false)
    @Assert(window.interactionProbe().testStageUnchangedInteractionWithoutWindow(), true)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(controller.applied, 0)
}

@Test
func textHitRejectsOldSceneBeforeNativeAndKeepsThePublicCaretIdentityWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(InputEventRoutingController())
    let bounds = CjguiComposableUiRect(0, 0, 160, 24)
    let input = CjguiComposableUiNode(9960, "text-query", CJGUI_COMPOSABLE_UI_TEXT_INPUT, "Body", "abc",
        "edit", 9961, CjguiComposableUiStyle(fixedWidth: 160, fixedHeight: 24))
    let node = CjguiComposableUiLayoutNode(input, bounds, bounds)
    let scene = routingScene(node)
    let _ = window.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, 9962)
    let stale = window.hitTestComposableTextDetailed(node.nodeId, 5.0, 5.0, sceneTicket: 16u64, clampToVisible: true)
    @Assert(stale[0], CJGUI_INTERNAL_RENDERER_SCENE_STALE)
    @Assert(stale[1], -1)
    let native = cjguiQueryAcceptedPosition(window.testSessionToken(), node.nodeId, 17u64, 1u32, 0, 2u32,
        0u64, 0u64, false, 5.0, 5.0)
    let current = window.hitTestComposableTextDetailed(node.nodeId, 5.0, 5.0, sceneTicket: 17u64)
    @Assert(current[0], native.status)
    @Assert(current[0] != stale[0], true)
    window.geometryTransformVersion = 37
    let caret = window.acceptedInputCaret(node.nodeId, 0, 1, 1)
    @Assert(caret.reason, "stale_layout")
    @Assert(caret.identity.transformVersion, 37)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

@Test
func acceptedInteractionRetainsNewDemandButRetiresTheEpochItsReceiptConsumedWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(InputEventRoutingController())
    let node = routingBooleanNode()
    let first = routingScene(node)
    @Assert(window.testFinishInteractionAfterNewRefreshWithoutWindow(first, Some(0)), true)
    @Assert(window.inputSceneVersion(), first.version)
    @Assert(window.projectionProbe().testSelectionRefreshIdentity()[0], 1)
    @Assert(window.projectionProbe().testSelectionRefreshIdentity()[3], 1)
    let second = CjguiComposableUiScene(18, CjguiComposableUiRect(0, 0, 200, 80), ArrayList<CjguiComposableUiLayoutNode>([node]))
    @Assert(window.testFinishInteractionAfterNewRefreshWithoutWindow(second, Some(2)), true)
    @Assert(window.inputSceneVersion(), 18)
    @Assert(window.projectionProbe().testSelectionRefreshIdentity()[3], 0)
    let third = CjguiComposableUiScene(19, CjguiComposableUiRect(0, 0, 200, 80), ArrayList<CjguiComposableUiLayoutNode>([node]))
    @Assert(window.testFinishInteractionAfterNewRefreshWithoutWindow(third, None), true)
    @Assert(window.inputSceneVersion(), 19)
    @Assert(window.projectionProbe().testSelectionRefreshIdentity()[0], 3)
    @Assert(window.projectionProbe().testSelectionRefreshIdentity()[3], 1)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

@Test
func unclaimedKeyRouteDeliversProductCaretAndRejectedKeysWithoutWindow(): Unit {
    let controller = InputEventRoutingController()
    let host = CjguiComposableUiWindow(controller)
    let bounds = CjguiComposableUiRect(0, 0, 180, 28)
    let text = cjguiComposableText(9921, "routing-presentation", "hello",
        CjguiComposableUiStyle(fixedWidth: 180, fixedHeight: 28, pointerInteractive: true), resourceId: 9922)
    let node = CjguiComposableUiLayoutNode(text, bounds, bounds)
    let event = routingEvent(35u32, node, 17u64)
    controller.navigationShouldClose = true
    let applied = host.testRouteUnclaimedKeyWithoutWindow(routingScene(node), event, "left")
    @Assert(applied[0], true)
    @Assert(applied[1], true)
    @Assert(controller.applied, 1)
    @Assert(controller.rejected, 0)
    @Assert(controller.lastKind, 35)
    @Assert(controller.lastNode, node.nodeId)
    @Assert(controller.lastInputSequence, event.inputSequence)
    @Assert(controller.lastText, "left")

    let rejected = host.testRouteUnclaimedKeyWithoutWindow(routingScene(node), event, "unrecognized")
    @Assert(rejected[0], false)
    @Assert(rejected[1], false)
    @Assert(controller.applied, 1)
    @Assert(controller.rejected, 1)
    @Assert(controller.rejectedKind, 35)
    @Assert(controller.rejectedNode, node.nodeId)
    @Assert(host.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

@Test
func consumedControlSignalsKeepCloseQuitAndInvalidationDistinctWithoutWindow(): Unit {
    let controller = InputEventRoutingController()
    let window = CjguiComposableUiWindow(controller)
    let node = routingTextNode()
    let invalidation = window.nativeControlProbe().testConsumedControlSignalWithoutWindow(routingEvent(32u32, node, 1u64)).getOrThrow()
    @Assert(invalidation.requiresProjection, true)
    @Assert(invalidation.didApply, false)
    @Assert(invalidation.requiresPaint, false)
    @Assert(invalidation.shouldClose, false)
    let refused = window.nativeControlProbe().testConsumedControlSignalWithoutWindow(routingEvent(11u32, node, 1u64)).getOrThrow()
    @Assert(controller.rejected, 1)
    @Assert(controller.rejectedKind, 11)
    @Assert(controller.rejectedNode, 0)
    @Assert(refused.didApply, false)
    @Assert(refused.requiresProjection, true)
    let quit = window.nativeControlProbe().testConsumedControlSignalWithoutWindow(routingEvent(42u32, node, 1u64)).getOrThrow()
    @Assert(quit.shouldClose, false)
    @Assert(quit.requiresProjection, false)
    @Assert(window.consumeApplicationExitRequest(), true)
    @Assert(window.consumeApplicationExitRequest(), false)
    @Assert(controller.windowCloseCalls, 0)
    controller.windowCloseApplied = true
    let retained = window.nativeControlProbe().testConsumedControlSignalWithoutWindow(routingEvent(24u32, node, 1u64)).getOrThrow()
    @Assert(retained.didApply, true)
    @Assert(retained.requiresProjection, true)
    @Assert(retained.shouldClose, false)
    controller.windowCloseDecision = true
    let closing = window.nativeControlProbe().testConsumedControlSignalWithoutWindow(routingEvent(24u32, node, 1u64)).getOrThrow()
    @Assert(controller.windowCloseCalls, 2)
    @Assert(closing.didApply, true)
    @Assert(closing.shouldClose, true)
    @Assert(closing.requiresProjection, false)
    @Assert(window.nativeControlProbe().testConsumedControlSignalWithoutWindow(routingEvent(52u32, node, 1u64)).isNone(), true)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

private class LocalTextContinuationController <: CjguiComposableUiController {
    let textState: CjguiWindowLocalTextState
    var reads: Int64 = 0
    var clearDuringRead = false

    init(textState: CjguiWindowLocalTextState) { this.textState = textState }

    public func uiSceneVersion(): Int64 {
        reads += 1
        if (clearDuringRead) { textState.clearContinuation() }
        return 3
    }

    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableTextInput(453, "local", "Local", "current", 90, CjguiComposableUiStyle())
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(kind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func localTextContinuationObservesItsOwnerOnlyAfterAdmissionWithoutWindow(): Unit {
    let textState = CjguiWindowLocalTextState()
    let owner = LocalTextContinuationController(textState)
    let box = CjguiComposableUiRect(0, 0, 50, 50)
    let node = CjguiComposableUiLayoutNode(owner.buildUi(), box, box)
    let scene = CjguiComposableUiScene(2, box, ArrayList<CjguiComposableUiLayoutNode>([node]))
    textState.rememberHumanValueFromController(node, node.value, owner)
    owner.reads = 0
    let stale = textState.resolveContinuation(28, node.nodeId, node.resourceId, node.nodeKind, "next",
        1, scene, node.nodeId + 1, node.resourceId, node.nodeKind, owner)
    @Assert(stale.nodeId, -1)
    @Assert(owner.reads, 0)
    let current = textState.resolveContinuation(28, node.nodeId, node.resourceId, node.nodeKind, "next",
        1, scene, node.nodeId, node.resourceId, node.nodeKind, owner)
    @Assert(current.nodeId, 453)
    @Assert(owner.reads, 1)
    owner.clearDuringRead = true
    let replaced = textState.resolveContinuation(28, node.nodeId, node.resourceId, node.nodeKind, "next",
        1, scene, node.nodeId, node.resourceId, node.nodeKind, owner)
    @Assert(replaced.nodeId, -1)
    @Assert(owner.reads, 2)
    @Assert(textState.continuation().nodeId, -1)
}

@Test
func nativeWheelTerminalRetainsItsViewportWithoutOwnerWrite(): Unit {
    let scroll = CjguiWindowScrollState()
    let lifetime = CjguiWindowNativeLifetime()
    let trace = CjguiWindowInputLinkTracer(enabled: false)
    let box = CjguiComposableUiRect(0, 0, 50, 50)
    let viewport = CjguiComposableUiScrollViewport()
    let target = CjguiComposableUiLayoutNode(cjguiComposableScrollArea(455, "wheel-terminal", viewport,
        CjguiComposableUiStyle()), box, box)
    let event = routingEvent(30u32, target, 17u64)
    let terminal = CjguiWindowWheelPayload(event, "cjgui-wheel-v1|0|0|1|8|0")
    let batch = CjguiWindowWheelBatch((8, 3, lifetime.sessionToken, 17))
    let generation = viewport.requestGeneration()
    batch.recordInput(event)
    @Assert(scroll.consumeWheelLifecycle(event, target, terminal, true, batch, 3, trace, lifetime), false)
    @Assert(batch.requestCount(), 0)
    @Assert(scroll.consumeWheelLifecycle(event, target, terminal, false, batch, 3, trace, lifetime), true)
    @Assert(batch.requestCount(), 1)
    @Assert(batch.usesViewportRefresh(false), true)
    @Assert(batch.mayResumeWheelEnd(false, false), false)
    batch.reachedInputBoundary()
    @Assert(batch.mayResumeWheelEnd(false, false), true)
    @Assert(viewport.requestGeneration(), generation)
    @Assert(lifetime.sessionToken, CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}
