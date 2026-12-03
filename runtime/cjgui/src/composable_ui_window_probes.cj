package cjgui

import std.collection.*

/// Reports and exercises interaction state for the accepted scene of this window.
struct CjguiWindowInteractionProbe {
    private let scenes: CjguiWindowScenePublication
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let inputFeedback: CjguiWindowInputFeedback
    private let interactionPaint: CjguiWindowInteractionPaint
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let hoverState: CjguiWindowHoverState
    private let pressState: CjguiWindowPressState
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let interactionStage: CjguiWindowInteractionStage
    private let controller: CjguiComposableUiController

    init(scenes: CjguiWindowScenePublication, nativeLifetime: CjguiWindowNativeLifetime,
        inputFeedback: CjguiWindowInputFeedback, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver, hoverState: CjguiWindowHoverState,
        pressState: CjguiWindowPressState, acceptedSemanticBindings: CjguiWindowSemanticBindings,
        interactionStage: CjguiWindowInteractionStage, controller: CjguiComposableUiController) {
        this.scenes = scenes
        this.nativeLifetime = nativeLifetime
        this.inputFeedback = inputFeedback
        this.interactionPaint = interactionPaint
        this.animationDriver = animationDriver
        this.hoverState = hoverState
        this.pressState = pressState
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.interactionStage = interactionStage
        this.controller = controller
    }

    /// Package-only probe for the tab TITLE keyboard rule: it runs the SAME
    /// decision the native NAVIGATE branch takes (event 35 + left/right on a tab
    /// title), so the rule can be pinned without a native event. It is not a
    /// second input route: the production path is unchanged.
    func testNavigateTabTitle(nodeId: Int64, direction: String): Bool {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.isTabTitle() || !node.isEnabled) {
            return false
        }
        return inputFeedback.applyTabsTitleNavigation(node, direction)
    }

    /// Package-only probe for the tab TITLE activation rule: the same decision the
    /// native ACTIVATE branch (Enter/Space, AXPress, pointer) takes for a title.
    func testActivateTabTitle(nodeId: Int64): Bool {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return false
        }
        return inputFeedback.applyTabsActivationStep(node)
    }

    /// Package-only probe：用与真实事件循环相同的决策注入一个交互意图
    /// （43 hover / 44 leave / 45 press-down / 46 press-up / 47 cancel）。它不增加
    /// 第二条输入路由，只是让确定性测试能在离屏窗口上驱动同一状态机。
    func testApplyInteractionIntent(eventKind: UInt32, nodeId: Int64,
        pressSequence!: UInt64 = 0u64, pointX!: Float64 = 0.0, pointY!: Float64 = 0.0): Bool {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return false
        }
        return inputFeedback.applyInteractionIntent(eventKind, UInt64(nodeId), node.resourceId, UInt32(node.nodeKind),
            UInt64(scenes.input.version), pressSequence: pressSequence, pointX: pointX, pointY: pointY)
    }

    // Drive the real hover intent against one managed scene without creating a native session.
    func testApplyHoverIntentWithoutWindow(scene: CjguiComposableUiScene, eventKind: UInt32, nodeId: Int64): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ||
            (eventKind != 43u32 && eventKind != 44u32)) { return false }
        scenes.setFixtureInput(scene)
        return testApplyInteractionIntent(eventKind, nodeId)
    }

    /// Package-only probe：当前 hover 目标节点 id（未命中为 -1）。
    func testHoveredInteractionNodeId(): Int64 {
        return hoverState.node.nodeId
    }

    /// Package-only 诊断：把该节点交互颜色过渡的声明/绑定/活动/目标/呈现拼成
    /// 一行，供测试在不通关时直接读出原因。
    func testInteractionTransitionDiagnostic(nodeId: Int64): String {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return "node_absent"
        }
        let declares = CjguiWindowInteractionPaint.interactionStyleDeclaresPaint(node.interactionStyle)
        let bound = animationDriver.hasColorBinding(node.identityKey)
        let entryActive = animationDriver.hasActive()
        let epoch = match (interactionPaint.acceptedBinding(node.identityKey)) {
            case Some(value) => value.acceptedBindingEpoch
            case None => 0
        }
        let target = match (animationDriver.paintColorTargetFor(node.identityKey, node.nodeId,
            resourceId: node.resourceId, nodeKind: node.nodeKind, actionName: node.actionName,
            operationActionName: node.operationActionName, operationResourceId: node.operationResourceId,
            fieldId: node.fieldId, acceptedBindingEpoch: epoch)) {
            case Some(value) => value.background.red
            case None => -99.0
        }
        let presented = match (animationDriver.paintColorFor(node.identityKey, node.nodeId, resourceId: node.resourceId,
            nodeKind: node.nodeKind, actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, fieldId: node.fieldId, acceptedBindingEpoch: epoch)) {
            case Some(value) => value.background.red
            case None => -99.0
        }
        return "declares=${if (declares) { 1 } else { 0 }} bound=${if (bound) { 1 } else { 0 }} " +
            "active=${if (entryActive) { 1 } else { 0 }} target=${target} presented=${presented}"
    }

    /// Package-only probe：当前交互解析后的 paint 颜色目标（未过渡），供测试对照
    /// "过渡中间值落在起点与终点之间"。
    func testInteractionTargetColorFor(nodeId: Int64): ?CjguiComposableUiPaintColorSet {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return None
        }
        let style = node.interactionStyle.resolve(node.declaredStyle, inputFeedback.interactionStateFor(node))
        return Some(CjguiComposableUiPaintColorSet(style.background, style.border, style.textColor))
    }

    /// Package-only probe：该节点当前的颜色过渡呈现值（未绑定时为 None）。
    func testInteractionColorFor(nodeId: Int64): ?CjguiComposableUiPaintColorSet {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return None
        }
        let epoch = match (interactionPaint.acceptedBinding(node.identityKey)) {
            case Some(value) => value.acceptedBindingEpoch
            case None => 0
        }
        return animationDriver.paintColorFor(node.identityKey, node.nodeId, resourceId: node.resourceId,
            nodeKind: node.nodeKind, actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, fieldId: node.fieldId, acceptedBindingEpoch: epoch)
    }

    /// Package-only input provenance trace. It exposes copied action text and
    /// booleans only; no native handle or controller object reaches probes.
    func testPressedInteractionActionName(): String {
        return pressState.pressedActionName()
    }

    func testLastTerminalPressIdentityChanged(): Bool {
        return pressState.lastTerminalIdentityChanged()
    }

    func testLastPressActivationSuppressed(): Bool {
        return pressState.lastActivationSuppressed()
    }

    // Package-only copied acceptance facts for owner-lifecycle counterexamples.
    func testAcceptedTabsBinding(nodeId: Int64): (Int64, UInt64, Bool) {
        let node = scenes.input.nodeForId(nodeId)
        let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
        let (_, valid) = pressState.leaseObservation()
        return (owner, acceptedSemanticBindings.currentEpoch(node), valid)
    }

    func testRejectNextPositionPresentation(): Unit {
        interactionStage.rejectNextPositionPresentation()
    }

    func testStageUnchangedInteractionWithoutWindow(): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        match (interactionStage.resolveAndStage(cjguiCurrentBusinessOwnerRevision(controller))) {
            case CjguiWindowInteractionStageResult.Unchanged => return true
            case _ => return false
        }
    }
}

/// Observes retained projection data and controls the native test-present gate.
struct CjguiWindowProjectionProbe {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let preparation: CjguiWindowPreparationState
    private let presentSettlement: CjguiWindowPresentSettlement
    private let refreshState: CjguiWindowRefreshState
    private let diagnostics: CjguiWindowDiagnostics
    private let passMetrics: CjguiWindowPassMetrics

    init(nativeLifetime: CjguiWindowNativeLifetime, layoutPreparation: CjguiWindowLayoutPreparation,
        preparation: CjguiWindowPreparationState, presentSettlement: CjguiWindowPresentSettlement,
        refreshState: CjguiWindowRefreshState, diagnostics: CjguiWindowDiagnostics,
        passMetrics: CjguiWindowPassMetrics) {
        this.nativeLifetime = nativeLifetime
        this.layoutPreparation = layoutPreparation
        this.preparation = preparation
        this.presentSettlement = presentSettlement
        this.refreshState = refreshState
        this.diagnostics = diagnostics
        this.passMetrics = passMetrics
    }

    // A static candidate can exercise cancellation before it owns native work.
    func testRetainStaticLayoutWithoutWindow(candidate: CjguiComposableUiStaticLayoutPreparation): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ||
            candidate.session != nativeLifetime.sessionToken || layoutPreparation.staticLayout().isSome()) { return false }
        layoutPreparation.retainStaticLayout(candidate)
        return true
    }

    func testPreparedRunSourceCount(): Int64 {
        return match (preparation.nativeCandidate()) {
            case Some(candidate) => candidate.packet.remainingRunSources()
            case None => 0
        }
    }

    func testPreparedCandidateReady(): Bool {
        return match (preparation.nativeCandidate()) {
            case Some(candidate) => candidate.packet.ready
            case None => false
        }
    }

    // Read-only fixture observation of the real pending selection-bound menu.
    func testSelectionRefreshIdentity(): Array<Int64> {
        let preparation = match (preparation.nativeCandidate()) {
            case Some(value) => Int64(value.preparationId)
            case None => 0
        }
        return [Int64(refreshState.epoch), preparation,
            if (presentSettlement.hasPending()) { 1 } else { 0 }, if (refreshState.requested) { 1 } else { 0 }]
    }

    func testSelectionBoundMenuPending(): Bool {
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            return candidate.selectionTransfer.isSome() && candidate.packet.operationNonce() != 0u64 &&
                candidate.packet.operationKind() == 7u32 &&
                candidate.packet.commandBindingEpoch == candidate.bindingEpoch + 1u64
        }
        return false
    }

    // Probe-only snapshot of timings captured inside one actual
    // `syncProjection` execution. It cannot trigger a refresh or expose a
    // native handle, and it intentionally stays outside the public consumer
    // projection contract.
    func testRefreshTiming(): CjguiComposableUiRefreshTiming {
        return diagnostics.testTiming()
    }

    func testNativeMeasurementCallCount(): Int64 {
        return passMetrics.lastNativeMeasurementCalls()
    }

    func testStaticLayoutPreparing(): Bool {
        return layoutPreparation.staticLayout().isSome()
    }

    func testStaticLayoutWorkerStartCount(): Int64 {
        return layoutPreparation.workerStartCount()
    }

    func testHoldNextComposablePresent(): Bool {
        return nativeLifetime.isOpen &&
            internalRendererTestHoldNextComposablePresent(nativeLifetime.sessionToken) == CJGUI_INTERNAL_RENDERER_OK
    }

    func testResolvePendingComposablePresent(): Bool {
        return presentSettlement.hasPending() &&
            internalRendererTestResolvePendingComposablePresent(nativeLifetime.sessionToken) == CJGUI_INTERNAL_RENDERER_OK
    }
}

/// Exercises pointer capture and binding checks on the same input actors as the native pump.
struct CjguiWindowPointerProbe {
    private let pointerInput: CjguiWindowPointerInput
    private let pointerAccess: CjguiWindowPointerContext
    private let pointerCapture: CjguiWindowPointerCapture
    private let capturedRangeInput: CjguiWindowCapturedRangeInput
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let scrollState: CjguiWindowScrollState
    private let scenes: CjguiWindowScenePublication
    private let nativeLifetime: CjguiWindowNativeLifetime

    init(pointerInput: CjguiWindowPointerInput, pointerAccess: CjguiWindowPointerContext,
        pointerCapture: CjguiWindowPointerCapture, capturedRangeInput: CjguiWindowCapturedRangeInput,
        acceptedSemanticBindings: CjguiWindowSemanticBindings, scrollState: CjguiWindowScrollState,
        scenes: CjguiWindowScenePublication, nativeLifetime: CjguiWindowNativeLifetime) {
        this.pointerInput = pointerInput
        this.pointerAccess = pointerAccess
        this.pointerCapture = pointerCapture
        this.capturedRangeInput = capturedRangeInput
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.scrollState = scrollState
        this.scenes = scenes
        this.nativeLifetime = nativeLifetime
    }

    // Package-local production-path probe: tests feed a frozen native POD
    // through the same capture/controller dispatch used by pumpEvent.
    func dispatchPointerEventForTest(event: InternalRendererPumpResult): CjguiComposableUiDispatchResult {
        return pointerInput.dispatchPointerEvent(pointerAccess, event)
    }

    func dispatchPointerEventWithCoordinateForTest(event: InternalRendererPumpResult,
        generation: UInt64, coordinate: UInt64): CjguiComposableUiDispatchResult {
        return pointerInput.dispatchTestCoordinate(pointerAccess, event, generation, coordinate)
    }

    func dispatchSliderPointerWithProvenanceForTest(event: InternalRendererPumpResult,
        generation: UInt64, coordinate: UInt64, first: UInt64, last: UInt64,
        previous: UInt64): CjguiComposableUiDispatchResult {
        return pointerInput.dispatchTestSlider(pointerAccess, event, generation, coordinate, first: first, last: last, previous: previous)
    }

    func acceptedBindingEpochForTest(nodeId: Int64): UInt64 {
        return acceptedSemanticBindings.currentEpoch(scenes.input.nodeForId(nodeId))
    }

    func acceptedWheelBindingBirthForTest(nodeId: Int64): Int64 {
        return scrollState.bindingBirth(nodeId)
    }

    func acceptedWheelSceneVersionForTest(): Int64 { return scenes.input.version }

    func testCompletedPointerDispatch(): UInt64 {
        return pointerInput.completedDispatch()
    }

    func pointerCaptureActiveForTest(): Bool { return pointerCapture.isActive() }

    func macTextCaptureSerialForTest(): UInt64 {
        return match (pointerInput.activeTextCapture()) { case Some(value) => value.serial; case None => 0u64 }
    }

    func pointerCaptureSplitStartVersionForTest(): Int64 { return pointerCapture.splitStartVersion() }

    func pointerCaptureSplitContinuousVersionForTest(): Int64 { return pointerCapture.splitContinuousVersion() }

    func testRouteCapturedSidebandWithoutWindow(event: InternalRendererPumpResult): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        return capturedRangeInput.routeCapturedInstalledRange(event)
    }

    func testReadPointerStateAfterOwnerCallback(node: CjguiComposableUiLayoutNode): (Int64, Int64, Int64) {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return (-1, -1, -1) }
        let pointer = pointerAccess
        let version = pointer.ownerVersion(node)
        let bound = match (pointer.textSession()) { case Some(value) => value.boundNode(); case None => -1 }
        return (version, pointer.scene().version, bound)
    }

    func macTextCoordinateLifetimeForTest(): (UInt64, UInt64) {
        return internalRendererCoordinateLifetime(nativeLifetime.sessionToken)
    }
}

/// Reads focus requests and exercises pending and accepted focus on the live session.
struct CjguiWindowFocusProbe {
    private let projectedFocus: CjguiWindowFocusState
    private let pageFocus: CjguiWindowPageFocus
    private let focusPublication: CjguiWindowFocusPublication
    private let scenes: CjguiWindowScenePublication
    private let focusRequests: CjguiWindowFocusRequests
    private let initialTextFocus: CjguiWindowInitialTextFocus
    private let selectionRestore: CjguiWindowSelectionRestoreState

    init(projectedFocus: CjguiWindowFocusState, pageFocus: CjguiWindowPageFocus,
        focusPublication: CjguiWindowFocusPublication, scenes: CjguiWindowScenePublication,
        focusRequests: CjguiWindowFocusRequests, initialTextFocus: CjguiWindowInitialTextFocus,
        selectionRestore: CjguiWindowSelectionRestoreState) {
        this.projectedFocus = projectedFocus
        this.pageFocus = pageFocus
        this.focusPublication = focusPublication
        this.scenes = scenes
        this.focusRequests = focusRequests
        this.initialTextFocus = initialTextFocus
        this.selectionRestore = selectionRestore
    }

    /// Package-only trace of the bounded per-page focus bookmarks. It exposes
    /// view positions (identity + selection) only, never a business value, and no
    /// native handle or controller object reaches a probe.
    func testPageFocusBookmarkTrace(): String {
        var text = "focused=${projectedFocus.nodeId} sel=${projectedFocus.selectionStart}-${projectedFocus.selectionEnd}"
        for (index in 0..pageFocus.bookmarkCount()) {
            let bookmark = pageFocus.bookmarkAt(index)
            text += "|group=${bookmark.groupIdentity} page=${bookmark.pageKey} node=${bookmark.nodeId} kind=${bookmark.nodeKind} sel=${bookmark.selectionStart}-${bookmark.selectionEnd}"
        }
        return text
    }

    /// Package-only probe for the SELECTION half of the page bookmark. It runs the
    /// SAME bookkeeping the production SELECTION_CHANGED event (kind 33) takes, so a
    /// test can pin "a person's place in a page survives being hidden" without a
    /// native event. It is not a second input route and does not write the accepted
    /// scene; it reports whether a focused node existed to receive the position.
    func testRememberFocusedSelection(start: Int64, end: Int64): Bool {
        let node = scenes.input.nodeForId(projectedFocus.nodeId)
        if (node.nodeId != projectedFocus.nodeId) {
            return false
        }
        focusPublication.rememberInteraction(node, 33, start, end)
        return true
    }

    func setFocusNativeStatusesForTest(statuses: ArrayList<Int32>): Unit {
        focusRequests.setNativeTestStatuses(statuses)
    }

    func focusNativeCallsForTest(): Int64 {
        return focusRequests.nativeTestCalls()
    }

    func hasPendingSemanticFocusForTest(): Bool {
        return focusRequests.hasPendingSemanticFocus()
    }

    func focusedNodeIdForTest(): Int64 {
        return projectedFocus.nodeId
    }

    func testSetInitialTextFocusWindowState(key: Bool, isMainWindow: Bool, appActive: Bool,
        visible: Bool, minimized: Bool): Unit {
        initialTextFocus.setFixtureWindowState((key, isMainWindow, appActive, visible, minimized))
    }

    func testInitialTextFocusIntentPending(): Bool {
        return initialTextFocus.hasIntent()
    }

    func testSelectionRestoreAttemptCount(): Int64 {
        return selectionRestore.attemptCount()
    }
}

/// Exercises declared commands and menu sources on the accepted scene.
struct CjguiWindowCommandProbe {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let controller: CjguiComposableUiController
    private let commandState: CjguiWindowCommandState
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let focusPublication: CjguiWindowFocusPublication
    private let caretInput: CjguiWindowCaretInput
    private let textBinding: CjguiWindowTextBinding
    private let contextMenu: CjguiWindowContextMenu

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        controller: CjguiComposableUiController, commandState: CjguiWindowCommandState,
        candidateCancellation: CjguiWindowCandidateCancellation, focusPublication: CjguiWindowFocusPublication,
        caretInput: CjguiWindowCaretInput, textBinding: CjguiWindowTextBinding,
        contextMenu: CjguiWindowContextMenu) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.controller = controller
        this.commandState = commandState
        this.candidateCancellation = candidateCancellation
        this.focusPublication = focusPublication
        this.caretInput = caretInput
        this.textBinding = textBinding
        this.contextMenu = contextMenu
    }

    // Package-only fixture for a source captured before a scene replacement.
    // The native scheduler normally prioritizes pending input on its old scene.
    // Exercise the late-source guard without opening a window or changing that order.
    func testAcceptCommandOriginScene(scene: CjguiComposableUiScene, command: CjguiComposableUiCommand): UInt64 {
        if (nativeLifetime.isOpen) { return 0u64 }
        let identity = commandState.commandOriginIdentityFor(command, scene, false,
            cjguiCurrentBusinessOwnerRevision(controller), textBinding.nativeEpoch).getOrThrow()
        let token = commandState.reusableCommandOriginToken(identity)
        scenes.setFixtureInput(scene)
        commandState.addStagedBinding(CjguiComposableUiWindowCommandBinding(command,
            originToken: token, identity: Some(identity)))
        commandState.replaceCommandBindings(ArrayList<CjguiComposableUiCommand>([command]))
        return token
    }

    func testDispatchAcceptedCommandWithoutWindow(command: String, matchesId: Bool): ?CjguiComposableUiDispatchResult {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return None }
        return commandState.applyAcceptedCommand(command, matchesId, candidateCancellation, focusPublication)
    }

    func testDispatchPumpCommandWithoutWindow(scene: CjguiComposableUiScene, command: String,
        event: InternalRendererPumpResult): CjguiPumpCommandOutcome {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ||
            event.eventKind != 34u32 && event.eventKind != 41u32) {
            return CjguiPumpCommandOutcome(None, false, false)
        }
        scenes.setFixtureInput(scene)
        return commandState.dispatchPumpCommand(command, event, false, contextMenu, focusPublication, caretInput)
    }

    func testApplyConsumedCommandSource(shortcut: String, source: CjguiInternalRendererCommandSource): Bool {
        if (nativeLifetime.isOpen) { return false }
        let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, 34u32,
            0u32, 0u32, 0u32, source.targetNodeId, source.capturedScene, source.targetResourceId, source.targetNodeKind,
            0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0, 0u64, source.bindingEpoch,
            0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64, inputSessionGeneration: source.sessionGeneration)
        if (let Some(dispatch) <- commandState.resolveNativeCommandSource(shortcut, false, event, source, false)) {
            return focusPublication.applyBoundCommand(dispatch.target, Int64(event.projectionVersion), commandId: shortcut,
                commandProof: Some(dispatch.proof)).didApply
        }
        return false
    }

    // Exercise the ordinary event route with a managed scene and no renderer session.
    func testRouteContextMenuWithoutWindow(scene: CjguiComposableUiScene, event: InternalRendererPumpResult): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        scenes.setFixtureInput(scene)
        return contextMenu.routeContextMenuRequest(event)
    }

    func testContextMenuAcceptedForCurrentScene(): Bool {
        return contextMenu.acceptedVersion() >= 0 && contextMenu.acceptedVersion() == scenes.input.version
    }

    // Probe-only package seam. It is intentionally not public: ordinary
    // consumers receive no native session handle, while the direct runtime
    // probe can enqueue the same native FIFO events that production input
    // consumes and verify controller routing end-to-end.
    // Read only: the real generic dispatch has already performed full native admission.
    func testAdmittedTextCommandSerial(): UInt64 { commandState.admittedTextCommandSerial }
}

/// Runs a command-free node event through the same wheel, press, and binding owners as a real drain.
struct CjguiWindowNodeInputProbe {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let layerFocus: CjguiWindowLayerFocus
    private let nodeInput: CjguiWindowNodeInput
    private let scrollState: CjguiWindowScrollState

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        acceptedSemanticBindings: CjguiWindowSemanticBindings, layerFocus: CjguiWindowLayerFocus,
        nodeInput: CjguiWindowNodeInput, scrollState: CjguiWindowScrollState) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.layerFocus = layerFocus
        this.nodeInput = nodeInput
        this.scrollState = scrollState
    }

    func testAdmitNodeInputWithoutWindow(scene: CjguiComposableUiScene,
        event: InternalRendererPumpResult, continuation: CjguiComposableUiLayoutNode,
        eventText: String): CjguiNodeInputGate {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CjguiNodeInputGate(CjguiComposableUiLayoutNode.missing(), false, false, false)
        }
        scenes.setFixtureInput(scene)
        acceptedSemanticBindings.publishAccepted(scene)
        let wheel = CjguiWindowWheelPayload(event, eventText)
        return nodeInput.admit(event, Int64(event.nodeId), continuation, wheel, layerFocus)
    }

    func testDispatchNodeInputWithoutWindow(scene: CjguiComposableUiScene,
        event: InternalRendererPumpResult, continuation: CjguiComposableUiLayoutNode,
        eventText: String): CjguiNodeEventDispatchOutcome {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CjguiNodeEventDispatchOutcome(false, false, false, false, true)
        }
        scenes.setFixtureInput(scene)
        acceptedSemanticBindings.publishAccepted(scene)
        let wheel = CjguiWindowWheelPayload(event, eventText)
        let nodeId = Int64(event.nodeId)
        let gate = nodeInput.admit(event, nodeId, continuation, wheel, layerFocus)
        let wheelBatch = scrollState.beginWheelBatch()
        let wheelDispatch = scrollState.beginWheelDispatch(event, scenes.input, scenes.root,
            gate.target, wheel, gate.gestureBindingReady, gate.wantsWheelDelta, wheelBatch)
        return nodeInput.dispatchAdmitted(event, nodeId, gate.target, eventText, wheel,
            wheelDispatch, wheelBatch, gate.gestureBindingReady, gate.isPressActivation,
            gate.wantsWheelDelta, 0, 0u64, false)
    }
}

/// Supplies a late native composition phase to this window’s existing delivery state.
struct CjguiWindowCompositionProbe {
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding
    private let composition: CjguiWindowComposition
    private let compositionDelivery: CjguiWindowCompositionDelivery

    init(scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding,
        composition: CjguiWindowComposition, compositionDelivery: CjguiWindowCompositionDelivery) {
        this.scenes = scenes
        this.textBinding = textBinding
        this.composition = composition
        this.compositionDelivery = compositionDelivery
    }

    /// kind 52 组字相位（update/commit/cancel）的路由。只有**声明过的**节点会产生
    /// 这类事件；代次或身份不符的事件在这里具名消费，绝不落到 owner dispatcher。
    /// 返回 true 表示这一笔相位产生了正文写入（commit 被接受），供刷新门使用。
    /// Package-local regression seam: a terminal from an already-ended A can
    /// arrive after B owns this accepted binding. It enters the same route and
    /// recovery scheduler as a pumped native phase; no owner write is faked.
    func testRouteLateOwnedCompositionPhase(phase: UInt32, compositionId: Int64): Bool {
        if (this.textBinding.surface.nodeId < 0 || this.textBinding.surface.nodeKind < 0 ||
            compositionId < 0) { return false }
        let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
            52u32, 0u32, 0u32, 0u32, UInt64(this.textBinding.surface.nodeId), 0u64,
            this.textBinding.surface.resourceId, UInt32(this.textBinding.surface.nodeKind),
            0, 0, 0.0, 0.0, 0.0, 0.0, false, 0,
            phase, -1, 0, -1, 0, UInt64(compositionId), this.textBinding.nativeEpoch,
            0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
        return compositionDelivery.dispatch(event)
    }

    /// Package-local counterpart for the presentation TEXT route. The probe
    /// supplies B's active visual identity while its real text session owns B's
    /// marked draft; A's delayed phase must be rejected before scene lookup or
    /// recovery can touch that draft. Restore the test-only visual shadow after
    /// dispatch so the source surface remains the probe's normal consumer.
    func testRouteLatePresentationCompositionPhase(phase: UInt32, compositionId: Int64,
        activeCompositionId: Int64): Bool {
        if (this.textBinding.surface.nodeId < 0 || compositionId < 0 || activeCompositionId < 0) {
            return false
        }
        let savedSurface = textBinding.presentation
        textBinding.recordPresentationSurface(CjguiPresentationTextSurface(
            textBinding.surface.nodeId, textBinding.surface.resourceId, scenes.input.version))
        let savedCompositionId = composition.swapPresentationIdentityForTest(activeCompositionId)
        let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
            52u32, 0u32, 0u32, 0u32, UInt64(textBinding.presentation.nodeId), 0u64,
            textBinding.presentation.resourceId, UInt32(CJGUI_COMPOSABLE_UI_TEXT),
            0, 0, 0.0, 0.0, 0.0, 0.0, false, 0,
            phase, -1, 0, -1, 0, UInt64(compositionId), this.textBinding.nativeEpoch,
            0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
        let routed = compositionDelivery.dispatch(event)
        textBinding.recordPresentationSurface(savedSurface)
        let _ = composition.swapPresentationIdentityForTest(savedCompositionId)
        return routed
    }
}

/// Exercises declaration, rejection and semantic publication before any native window exists.
struct CjguiWindowClosedProjectionProbe {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let projectionDeclaration: CjguiWindowProjectionDeclaration
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let interactionPaint: CjguiWindowInteractionPaint
    private let projectionFailure: CjguiWindowProjectionFailure
    private let platformAppearance: CjguiWindowPlatformAppearance
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let semanticPublication: CjguiWindowSemanticPublication

    init(
        nativeLifetime: CjguiWindowNativeLifetime,
        projectionDeclaration: CjguiWindowProjectionDeclaration,
        layoutPreparation: CjguiWindowLayoutPreparation,
        interactionPaint: CjguiWindowInteractionPaint,
        projectionFailure: CjguiWindowProjectionFailure,
        platformAppearance: CjguiWindowPlatformAppearance,
        projectionRevisions: CjguiWindowProjectionRevisions,
        identityRegistry: CjguiComposableUiIdentityRegistry,
        semanticPublication: CjguiWindowSemanticPublication) {
        this.nativeLifetime = nativeLifetime
        this.projectionDeclaration = projectionDeclaration
        this.layoutPreparation = layoutPreparation
        this.interactionPaint = interactionPaint
        this.projectionFailure = projectionFailure
        this.platformAppearance = platformAppearance
        this.projectionRevisions = projectionRevisions
        this.identityRegistry = identityRegistry
        this.semanticPublication = semanticPublication
    }

    func testProjectionLayoutBasisClosedWithoutWindow(root: CjguiComposableUiNode,
        participant: CjguiComposableUiSceneRefreshParticipant): ?(String, UInt32, Int64, ?(Int64, Int64)) {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return None }
        return projectionDeclaration.prepareLayoutBasis(root, Some(participant), layoutPreparation, interactionPaint,
            projectionFailure, platformAppearance, projectionRevisions)
    }

    func testSemanticPublicationClosedWithoutWindow(root: CjguiComposableUiNode, scene: CjguiComposableUiScene,
        participant: CjguiComposableUiSceneRefreshParticipant, commands: ArrayList<CjguiComposableUiCommand>): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        if (!identityRegistry.beginCandidate()) { return false }
        if (identityRegistry.resolveCandidate(root).size > 0 || !identityRegistry.prepareCandidate()) { return false }
        semanticPublication.publish(root, scene, scene.version, Some(participant), commands, None,
            ArrayList<CjguiComposableUiDataTransferBinding>())
        return true
    }

    func testRejectEffectWithoutWindow(rejection: CjguiComposableUiEffectRejection,
        participant: CjguiComposableUiSceneRefreshParticipant): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return false }
        return projectionFailure.noteEffectCandidateFailure(rejection, Some(participant))
    }
}

/// Exercises the managed lifecycle and native control-event decisions without opening a window.
struct CjguiWindowNativeControlProbe {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let sessionRetirement: CjguiWindowSessionRetirement
    private let nativeEvents: CjguiWindowNativeEventDispatch

    init(
        nativeLifetime: CjguiWindowNativeLifetime,
        sessionRetirement: CjguiWindowSessionRetirement,
        nativeEvents: CjguiWindowNativeEventDispatch) {
        this.nativeLifetime = nativeLifetime
        this.sessionRetirement = sessionRetirement
        this.nativeEvents = nativeEvents
    }

    // Call only managed retirement after simulating a committed window identity.
    func testRetireCommittedWindowWithoutNativeWindow(): Bool {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || !nativeLifetime.canStart()) {
            return false
        }
        nativeLifetime.publishCreated(1u64)
        nativeLifetime.publishWindowIdentity("fixture-closing-generation")
        return nativeLifetime.markApplicationExit(1u64) && sessionRetirement.finishCommittedApplicationExit(1u64)
    }

    func testConsumedControlSignalWithoutWindow(event: InternalRendererPumpResult): ?CjguiWindowNativeEventEffect {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) { return None }
        if (event.eventKind != 11u32 && event.eventKind != 24u32 && event.eventKind != 32u32 &&
            event.eventKind != 42u32) { return None }
        return Some(nativeEvents.dispatch(event, 0u64, false, false))
    }
}

/// Drives the real selection event against a fixture scene without opening a window.
struct CjguiWindowSelectionInputProbe {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let selectionInput: CjguiWindowSelectionInput
    private let selectionGeometry: CjguiWindowSelectionGeometryState
    private let textBinding: CjguiWindowTextBinding
    private let instanceToken: Int64

    init(
        nativeLifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication,
        selectionInput: CjguiWindowSelectionInput,
        selectionGeometry: CjguiWindowSelectionGeometryState,
        textBinding: CjguiWindowTextBinding,
        instanceToken: Int64) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.selectionInput = selectionInput
        this.selectionGeometry = selectionGeometry
        this.textBinding = textBinding
        this.instanceToken = instanceToken
    }

    func testRouteSelectionInputWithoutWindow(scene: CjguiComposableUiScene,
        event: InternalRendererPumpResult): CjguiSelectionInputOutcome {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CjguiSelectionInputOutcome(false, true, false)
        }
        scenes.setFixtureInput(scene)
        let result = selectionInput.route(event)
        if (!result.shouldClose) {
            this.finishWindowsSelectionGestureDecision(event, result.acceptedOriginalSourceChoice)
        }
        return result
    }

    @When[os == "Windows"]
    private func finishWindowsSelectionGestureDecision(event: InternalRendererPumpResult,
        acceptedSourceChoice: Bool): Unit {
        selectionGeometry.finishWindowsSelectionGestureDecision(textBinding, nativeLifetime, instanceToken,
            event, acceptedSourceChoice)
    }
    @When[os != "Windows"]
    private func finishWindowsSelectionGestureDecision(event: InternalRendererPumpResult,
        acceptedSourceChoice: Bool): Unit {}
}
