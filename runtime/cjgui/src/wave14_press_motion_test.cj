package cjgui

import std.collection.*
import std.time.*

private let WAVE14_PRESS_MOTION_CONTAINER_KEY = "semantic:wave14-motion-list"

private func wave14PressMotionContainer(translateY: Float64): CjguiComposableUiLayoutNode {
    let declaration = CjguiComposableUiNode(7301, "wave14-motion-list", CJGUI_COMPOSABLE_UI_VERTICAL,
        "", "", "", -1, CjguiComposableUiStyle(fixedWidth: 300, fixedHeight: 400, translateY: translateY))
    let bounds = CjguiComposableUiRect(0, 0, 300, 400)
    return CjguiComposableUiLayoutNode(declaration, bounds, bounds)
}

private func wave14PressMotionRow(semanticId!: String = "wave14-motion-row-title",
    incarnation!: Int64 = 1, clip!: ?CjguiComposableUiRect = None,
    enabled!: Bool = true): CjguiComposableUiLayoutNode {
    let declaration = CjguiComposableUiNode(7302, semanticId, CJGUI_COMPOSABLE_UI_BUTTON,
        "Wave 14 row", "", "HOME_ROW", 7303, CjguiComposableUiStyle(fixedWidth: 200, fixedHeight: 40),
        enabled: enabled, semanticKey: semanticId, semanticIncarnation: incarnation)
    let bounds = CjguiComposableUiRect(10, 10, 200, 40)
    let clipRect = clip ?? CjguiComposableUiRect(0, 0, 300, 400)
    let clips = ArrayList<CjguiComposableUiClipConstraint>()
    clips.add(CjguiComposableUiClipConstraint(clipRect, ownerIdentity: "semantic:wave14-motion-list"))
    return CjguiComposableUiLayoutNode(declaration, bounds, clipRect, clipConstraints: clips)
}

private func wave14PressMotionScene(version: Int64, containerY: Float64,
    rowSemanticId!: String = "wave14-motion-row-title", rowIncarnation!: Int64 = 1,
    rowClip!: ?CjguiComposableUiRect = None, rowEnabled!: Bool = true): CjguiComposableUiScene {
    let container = wave14PressMotionContainer(containerY)
    container.subtreeNodeCount = 2
    let row = wave14PressMotionRow(semanticId: rowSemanticId, incarnation: rowIncarnation, clip: rowClip,
        enabled: rowEnabled)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    nodes.add(container)
    nodes.add(row)
    return CjguiComposableUiScene(version, CjguiComposableUiRect(0, 0, 300, 500), nodes)
}

/// The same owner and row, but the row is clipped by a STATIONARY aperture
/// above it. A dock frame can transiently move the row past the aperture edge
/// while the exact clip chain stays unchanged; the compensated point must
/// still be accepted for the same displayed target.
private func wave14PressMotionApertureScene(version: Int64, containerY: Float64): CjguiComposableUiScene {
    let apertureDeclaration = CjguiComposableUiNode(7300, "wave14-motion-aperture", CJGUI_COMPOSABLE_UI_VERTICAL,
        "", "", "", -1, CjguiComposableUiStyle(fixedWidth: 300, fixedHeight: 200))
    let aperture = CjguiComposableUiLayoutNode(apertureDeclaration,
        CjguiComposableUiRect(0, 50, 300, 200), CjguiComposableUiRect(0, 50, 300, 200))
    aperture.subtreeNodeCount = 3
    let container = wave14PressMotionContainer(containerY)
    container.subtreeNodeCount = 2
    let declaration = CjguiComposableUiNode(7302, "wave14-motion-row-title", CJGUI_COMPOSABLE_UI_BUTTON,
        "Wave 14 row", "", "HOME_ROW", 7303, CjguiComposableUiStyle(fixedWidth: 200, fixedHeight: 40),
        semanticKey: "wave14-motion-row-title", semanticIncarnation: 1)
    let bounds = CjguiComposableUiRect(10, 80, 200, 40)
    let clips = ArrayList<CjguiComposableUiClipConstraint>()
    clips.add(CjguiComposableUiClipConstraint(CjguiComposableUiRect(0, 50, 300, 200),
        ownerIdentity: "semantic:wave14-motion-aperture"))
    let row = CjguiComposableUiLayoutNode(declaration, bounds, CjguiComposableUiRect(0, 50, 300, 200),
        clipConstraints: clips)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    nodes.add(aperture)
    nodes.add(container)
    nodes.add(row)
    return CjguiComposableUiScene(version, CjguiComposableUiRect(0, 0, 300, 500), nodes)
}

/// One deterministic coasting owner, its accepted displayed picture, and the
/// press that docks it. The driver sample is accepted at t=100 ms and then
/// advanced to t=160 ms, so the displayed scene (the accepted checkpoint) and
/// the speculative animation value are deliberately different.
private class Wave14PressMotionFixture {
    let driver: CjguiComposableUiAnimationDriver
    let binding: CjguiComposableUiAnimationBinding
    let displayedY: Float64
    let pendingFinalY: Float64
    let scene: CjguiComposableUiScene
    let bindings: CjguiWindowSemanticBindings
    let layer = CjguiWindowLayerFocus()
    let press = CjguiWindowPressState()
    let motion: CjguiWindowPressMotionState
    let docks: ArrayList<CjguiComposableUiPressMotionDock>
    let usesAperture: Bool
    var handoffStarted: Bool = false

    init(registerParticipant!: Bool = true, apertureClip!: Bool = false, finalizing!: Bool = false) {
        let animationDriver = CjguiComposableUiAnimationDriver(7300)
        let animationBinding = CjguiComposableUiAnimationBinding(7301, windowInstanceToken: 7300,
            acceptedBindingEpoch: 1)
        let targetY = if (finalizing) { -10.0 } else { -100.0 }
        let endMs = if (finalizing) { 1100.0 } else { 160.0 }
        let _ = animationDriver.animatePosition(WAVE14_PRESS_MOTION_CONTAINER_KEY, animationBinding,
            CjguiComposableUiPositionValue(0.0, 0.0), CjguiComposableUiPositionValue(0.0, targetY),
            CjguiComposableUiAnimationSpec.tween(durationMs: 1000), 0.0)
        let _ = animationDriver.advance(100.0)
        let sample = animationDriver.positionSampleFor(WAVE14_PRESS_MOTION_CONTAINER_KEY, animationBinding) ??
            CjguiComposableUiPositionSample("", animationBinding, CjguiComposableUiPositionValue(0.0, 0.0),
                CjguiComposableUiPositionValue(0.0, 0.0), 0)
        let accepted = HashMap<String, CjguiComposableUiPositionSample>()
        accepted.add(WAVE14_PRESS_MOTION_CONTAINER_KEY, sample)
        animationDriver.markPositionSamplesAccepted(accepted, animationDriver.positionRevision())
        let _ = animationDriver.advance(endMs)
        let displayed = animationDriver.positionAcceptedFor(WAVE14_PRESS_MOTION_CONTAINER_KEY) ??
            CjguiComposableUiPositionValue(0.0, 0.0)
        let finalTarget = animationDriver.positionTargetFor(WAVE14_PRESS_MOTION_CONTAINER_KEY) ?? displayed
        let sceneValue = if (apertureClip) {
            wave14PressMotionApertureScene(10, displayed.y)
        } else {
            wave14PressMotionScene(10, displayed.y)
        }
        let semanticBindings = CjguiWindowSemanticBindings()
        semanticBindings.publishAccepted(sceneValue)
        let motionState = CjguiWindowPressMotionState(animationDriver)
        let dockList = ArrayList<CjguiComposableUiPressMotionDock>()
        if (registerParticipant) {
            let _ = motionState.register(WAVE14_PRESS_MOTION_CONTAINER_KEY, { _ => true },
                { dock => let _ = dockList.add(dock) })
        }
        motionState.bindStopPositionHandler({ containerKey, _ =>
            animationDriver.stopPositionAtAccepted(containerKey, endMs)
        })
        this.driver = animationDriver
        this.binding = animationBinding
        this.displayedY = displayed.y
        this.pendingFinalY = finalTarget.y
        this.scene = sceneValue
        this.bindings = semanticBindings
        this.motion = motionState
        this.docks = dockList
        this.usesAperture = apertureClip
    }

    func down(sequence!: UInt64 = 41u64, pointX!: Float64 = 20.0, pointY!: Float64 = 5.0): Bool {
        let target = scene.nodeForId(7302)
        if (!press.beginPress(target, sequence: sequence, pointX: pointX, pointY: pointY, scene: scene,
            layerFocus: layer, bindings: bindings)) { return false }
        handoffStarted = motion.beginHandoff(sequence, target, pointX, pointY, scene, MonoTime.now(), press)
        return true
    }

    func row(): CjguiComposableUiLayoutNode { return scene.nodeForId(7302) }

    func target(): (Int64, Int64, Int64) { return (7302, 7303, CJGUI_COMPOSABLE_UI_BUTTON) }

    func dockedScene(version!: Int64 = 11, deltaY!: Float64 = -4.0): CjguiComposableUiScene {
        if (usesAperture) {
            return wave14PressMotionApertureScene(version, displayedY + deltaY)
        }
        return wave14PressMotionScene(version, displayedY + deltaY)
    }

    /// The final paint frame the animation had already scheduled when the
    /// owner became inactive. It is captured before the handoff stops the
    /// channel, so it still carries the old final target.
    func finalScene(version!: Int64 = 11): CjguiComposableUiScene {
        return wave14PressMotionScene(version, pendingFinalY)
    }
}

@Test
func Wave14PressMotionDocksCoastingContainerAndActivatesOnce(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.driver.isPositionActiveFor(WAVE14_PRESS_MOTION_CONTAINER_KEY), true)
    @Assert(fixture.down(), true)
    @Assert(fixture.handoffStarted, true)
    // The stop is at the displayed (accepted) picture, never at the
    // speculative value the next animation frame would have produced.
    @Assert(fixture.driver.isPositionActiveFor(WAVE14_PRESS_MOTION_CONTAINER_KEY), false)
    let stopped = fixture.driver.positionTargetFor(WAVE14_PRESS_MOTION_CONTAINER_KEY) ??
        CjguiComposableUiPositionValue(0.0, 0.0)
    @Assert(stopped.y, fixture.displayedY)
    @Assert(fixture.docks.size, 1)
    let receipt = fixture.docks[0]
    @Assert(receipt.containerKey, WAVE14_PRESS_MOTION_CONTAINER_KEY)
    @Assert(receipt.nodeId, 7302)
    @Assert(receipt.displayedTranslateY, fixture.displayedY)

    // A bounded dock correction frame moves only the participating owner.
    // The lease stays live and the pressed slot stays owned.
    let docked = fixture.dockedScene()
    @Assert(fixture.press.reconcileAcceptedScene(docked, fixture.layer, fixture.bindings), false)
    @Assert(fixture.press.isPressed(fixture.row()), true)
    @Assert(fixture.press.finishLease(eventKind: 46u32, sequence: 41u64, target: fixture.target(),
        point: (20.0, 5.0), scene: docked, layerFocus: fixture.layer, bindings: fixture.bindings), true)
    let first = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 5.0), scene: docked, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(first.nodeId, 7302)
    let duplicate = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 5.0), scene: docked, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(duplicate.nodeId, -1)
    @Assert(fixture.press.lastActivationSuppressed(), false)
}

@Test
func Wave14PressMotionFinalFrameDockKeepsLease(): Unit {
    let fixture = Wave14PressMotionFixture(finalizing: true)
    @Assert(fixture.driver.isPositionActiveFor(WAVE14_PRESS_MOTION_CONTAINER_KEY), false)
    @Assert(fixture.down(pointY: 20.0), true)
    // The channel is already inactive, but its final queued frame is the
    // animation tail the stationary press must survive.
    @Assert(fixture.handoffStarted, true)
    let pending = fixture.finalScene()
    @Assert(fixture.press.reconcileAcceptedScene(pending, fixture.layer, fixture.bindings), false)
    @Assert(fixture.press.isPressed(fixture.row()), true)
    @Assert(fixture.press.finishLease(eventKind: 46u32, sequence: 41u64, target: fixture.target(),
        point: (20.0, 20.0), scene: pending, layerFocus: fixture.layer, bindings: fixture.bindings), true)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 20.0), scene: pending, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, 7302)
}

@Test
func Wave14PressMotionStationaryClipDockFrameKeepsLease(): Unit {
    let fixture = Wave14PressMotionFixture(apertureClip: true)
    @Assert(fixture.down(pointY: 62.0), true)
    @Assert(fixture.handoffStarted, true)
    // The row moves 13 pt under a stationary aperture: the exact clip chain is
    // unchanged, but the compensated point is a single point above its top.
    let docked = fixture.dockedScene(deltaY: -13.0)
    @Assert(fixture.press.reconcileAcceptedScene(docked, fixture.layer, fixture.bindings), false)
    @Assert(fixture.press.isPressed(fixture.row()), true)
    @Assert(fixture.press.finishLease(eventKind: 46u32, sequence: 41u64, target: fixture.target(),
        point: (20.0, 62.0), scene: docked, layerFocus: fixture.layer, bindings: fixture.bindings), true)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 62.0), scene: docked, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, 7302)
}

@Test
func Wave14PressMotionTrueDragStillCancels(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.down(), true)
    @Assert(fixture.press.finishLease(eventKind: 46u32, sequence: 41u64, target: fixture.target(),
        point: (24.0, 5.0), scene: fixture.scene, layerFocus: fixture.layer,
        bindings: fixture.bindings), true)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (24.0, 5.0), scene: fixture.scene, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, -1)
    @Assert(fixture.press.lastActivationSuppressed(), true)
}

@Test
func Wave14PressMotionChangedRowIdentityCancels(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.down(), true)
    let changed = wave14PressMotionScene(11, fixture.displayedY, rowSemanticId: "wave14-motion-row-other",
        rowIncarnation: 2)
    @Assert(fixture.press.reconcileAcceptedScene(changed, fixture.layer, fixture.bindings), true)
    @Assert(fixture.press.isPressed(fixture.row()), false)
    @Assert(fixture.press.finishLease(eventKind: 46u32, sequence: 41u64, target: fixture.target(),
        point: (20.0, 5.0), scene: changed, layerFocus: fixture.layer, bindings: fixture.bindings), true)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 5.0), scene: changed, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, -1)
}

@Test
func Wave14PressMotionChangedClipCancels(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.down(), true)
    let changed = wave14PressMotionScene(11, fixture.displayedY,
        rowClip: CjguiComposableUiRect(0, 0, 100, 20))
    @Assert(fixture.press.reconcileAcceptedScene(changed, fixture.layer, fixture.bindings), true)
    @Assert(fixture.press.isPressed(fixture.row()), false)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 5.0), scene: changed, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, -1)
}

@Test
func Wave14PressMotionDisabledTargetCancels(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.down(), true)
    let disabled = wave14PressMotionScene(11, fixture.displayedY, rowEnabled: false)
    @Assert(fixture.press.reconcileAcceptedScene(disabled, fixture.layer, fixture.bindings), true)
    @Assert(fixture.press.isPressed(fixture.row()), false)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 5.0), scene: disabled, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, -1)
}

@Test
func Wave14PressMotionInterveningModalCancels(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.down(), true)
    let dialog = cjguiComposableDialogLayer(7400, "wave14-dialog", "wave14-dialog-layer", "wave14-owner", -1,
        CjguiComposableUiStyle())
    let _ = fixture.layer.updateModal(Some(dialog))
    @Assert(fixture.press.reconcileAcceptedScene(fixture.scene, fixture.layer, fixture.bindings), true)
    @Assert(fixture.press.isPressed(fixture.row()), false)
    let activation = fixture.press.consumeActivation(41u64, target: fixture.target(), eventKind: 27, text: "",
        point: (20.0, 5.0), scene: fixture.scene, layerFocus: fixture.layer, bindings: fixture.bindings)
    @Assert(activation.nodeId, -1)
}

@Test
func Wave14PressMotionNewScrollGestureResetsMomentum(): Unit {
    let fixture = Wave14PressMotionFixture()
    @Assert(fixture.down(), true)
    let momentum = CjguiComposableUiWheelDelta(0.0, -6.0, true, 0, 2)
    @Assert(fixture.motion.admitsWheel(WAVE14_PRESS_MOTION_CONTAINER_KEY, momentum), false)
    let newGesture = CjguiComposableUiWheelDelta(0.0, -6.0, true, 1, 0)
    @Assert(fixture.motion.admitsWheel(WAVE14_PRESS_MOTION_CONTAINER_KEY, newGesture), true)
    @Assert(fixture.motion.admitsWheel(WAVE14_PRESS_MOTION_CONTAINER_KEY, momentum), true)

    let reset = Wave14PressMotionFixture()
    @Assert(reset.down(), true)
    @Assert(reset.motion.admitsWheel(WAVE14_PRESS_MOTION_CONTAINER_KEY, momentum), false)
    @Assert(reset.motion.resetMomentum(WAVE14_PRESS_MOTION_CONTAINER_KEY), true)
    @Assert(reset.motion.admitsWheel(WAVE14_PRESS_MOTION_CONTAINER_KEY, momentum), true)
}

@Test
func Wave14PressMotionUnregisteredContainerKeepsStrictContinuity(): Unit {
    let fixture = Wave14PressMotionFixture(registerParticipant: false)
    @Assert(fixture.down(), true)
    @Assert(fixture.handoffStarted, false)
    @Assert(fixture.press.reconcileAcceptedScene(fixture.dockedScene(), fixture.layer,
        fixture.bindings), true)
    @Assert(fixture.press.isPressed(fixture.row()), false)
}
private class Wave14PressMotionRecordingController <: CjguiComposableUiController {
    let events = ArrayList<CjguiComposableUiEvent>()

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode { return cjguiComposableVertical(-1, "press-motion-test", CjguiComposableUiStyle()) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        events.add(event)
        return CjguiComposableUiDispatchResult(true)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

private class Wave14PressMotionCancellationFixture {
    let press: Wave14PressMotionFixture
    let controller = Wave14PressMotionRecordingController()
    let feedback: CjguiWindowInputFeedback
    let caret: CjguiWindowCaretInput

    init(registerParticipant!: Bool = true) {
        let fixture = Wave14PressMotionFixture(registerParticipant: registerParticipant)
        let scenes = CjguiWindowScenePublication()
        scenes.setFixtureInput(fixture.scene)
        let lifetime = CjguiWindowNativeLifetime()
        let outcome = CjguiWindowNativeOutcome()
        let projected = CjguiWindowFocusState()
        let text = CjguiWindowTextBinding()
        let transfer = CjguiWindowSelectionTransfer()
        let completion = CjguiSelectionCompletionPublication()
        let display = CjguiWindowDisplayProgressState()
        let identity = CjguiComposableUiIdentityRegistry()
        let page = CjguiWindowPageFocus()
        let requests = CjguiWindowFocusRequests()
        let publication = CjguiWindowFocusPublication(controller, display, identity, fixture.layer,
            CjguiWindowModalReturn(), lifetime, page, projected, scenes, text)
        let registration = CjguiWindowFocusRegistration(CjguiMacActivationPrefixGate(), requests,
            CjguiWindowInstalledSource(), 7300, lifetime, outcome, scenes, completion,
            CjguiWindowSelectionRestoreState(), text, transfer)
        let navigation = CjguiWindowFocusNavigation(publication, registration, lifetime, outcome, page, projected,
            scenes, requests, CjguiWindowScrollState(), fixture.bindings, identity)
        this.press = fixture
        this.feedback = CjguiWindowInputFeedback(fixture.bindings, controller, display, navigation, publication,
            CjguiWindowHoverState(), fixture.layer, fixture.press, projected, scenes, fixture.motion)
        this.caret = CjguiWindowCaretInput(lifetime, 7300, text, transfer, outcome, scenes, completion, projected)
    }

    func cancel(sequence!: UInt64 = 41u64, kind!: UInt32 = 47u32, y!: Float64 = 5.0): Bool {
        return feedback.applyInteractionIntent(kind, 7302u64, 7303, UInt32(CJGUI_COMPOSABLE_UI_BUTTON),
            UInt64(press.scene.version), pressSequence: sequence, pointX: 20.0, pointY: y)
    }

    func cancelledOriginalRow(): Bool {
        return controller.events.size == 1 && controller.events[0].eventKind == 47 &&
            controller.events[0].node.semanticIncarnation == 1 &&
            controller.events[0].node.actionName == "HOME_ROW"
    }
}

@Test
func Wave14PressMotionCancelReachesControllerExactlyOnce(): Unit {
    let fixture = Wave14PressMotionCancellationFixture()
    @Assert(fixture.press.down(), true)
    @Assert(fixture.press.handoffStarted, true)
    @Assert(fixture.cancel(sequence: 40u64), false)
    @Assert(fixture.controller.events.size, 0)
    @Assert(fixture.cancel(), true)
    @Assert(fixture.cancel(), false)
    @Assert(fixture.cancelledOriginalRow(), true)
}

@Test
func Wave14PressMotionRefusedReleaseReachesController(): Unit {
    let fixture = Wave14PressMotionCancellationFixture()
    @Assert(fixture.press.down(), true)
    @Assert(fixture.press.handoffStarted, true)
    @Assert(fixture.cancel(kind: 46u32, y: 15.0), true)
    @Assert(fixture.cancelledOriginalRow(), true)
}

@Test
func Wave14PressMotionRefusedInputReachesController(): Unit {
    let fixture = Wave14PressMotionCancellationFixture()
    @Assert(fixture.press.down(), true)
    @Assert(fixture.press.handoffStarted, true)
    let (_, needsPaint) = fixture.feedback.rejectRefusedInput(fixture.caret)
    @Assert(needsPaint, true)
    let _ = fixture.feedback.rejectRefusedInput(fixture.caret)
    @Assert(fixture.cancelledOriginalRow(), true)
}

@Test
func Wave14PressMotionReconcileCancelReachesOriginalControllerTarget(): Unit {
    let fixture = Wave14PressMotionCancellationFixture()
    @Assert(fixture.press.down(), true)
    @Assert(fixture.press.handoffStarted, true)
    let replacement = wave14PressMotionScene(11, fixture.press.displayedY, rowIncarnation: 2)
    @Assert(fixture.press.press.reconcileAcceptedScene(replacement, fixture.press.layer, fixture.press.bindings), true)
    let _ = fixture.cancel()
    @Assert(fixture.cancelledOriginalRow(), true)
}

@Test
func Wave14PressMotionOrdinaryCancelDoesNotReachController(): Unit {
    let fixture = Wave14PressMotionCancellationFixture(registerParticipant: false)
    @Assert(fixture.press.down(), true)
    @Assert(fixture.press.handoffStarted, false)
    @Assert(fixture.cancel(), true)
    @Assert(fixture.controller.events.size, 0)
}

@Test
func Wave14PressMotionSuccessfulReleaseDoesNotSendCancel(): Unit {
    let fixture = Wave14PressMotionCancellationFixture()
    @Assert(fixture.press.down(), true)
    @Assert(fixture.press.handoffStarted, true)
    @Assert(fixture.cancel(kind: 46u32), true)
    @Assert(fixture.controller.events.size, 0)
}
