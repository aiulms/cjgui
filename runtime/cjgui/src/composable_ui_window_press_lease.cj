package cjgui

import std.collection.*
import std.env.*

/// Scene equality controls reuse and replacement of accepted native paint.
func cjguiSameRenderedScene(renderedScene: CjguiComposableUiScene,
    candidate: CjguiComposableUiScene): Bool {
    if (renderedScene.version <= 0) {
        return false
    }
    if (!CjguiComposableUiProjectionComparison.sameRect(renderedScene.viewport, candidate.viewport)) {
        return false
    }
    let before = renderedScene.nodes()
    let after = candidate.nodes()
    if (before.size != after.size) {
        return false
    }
    var index: Int64 = 0
    while (index < before.size) {
        if (!CjguiComposableUiProjectionComparison.sameLayoutNode(before[index], after[index])) {
            return false
        }
        index += 1
    }
    return true
}

func cjguiSameInteractionSlot(left: CjguiComposableUiLayoutNode, right: CjguiComposableUiLayoutNode): Bool {
    return left.nodeId >= 0 && left.nodeId == right.nodeId && left.resourceId == right.resourceId &&
        left.nodeKind == right.nodeKind
}

/// A press is bound to the declarative action and focus context seen at
/// press-down, not merely to a recyclable renderer slot. Hover may retain
/// its visual slot across a caption/action refresh, but a later release
/// must never turn an old press into the replacement action.
func cjguiSamePressActivationIdentity(left: CjguiComposableUiLayoutNode,
    right: CjguiComposableUiLayoutNode): Bool {
    return cjguiSameInteractionSlot(left, right) && left.semanticId == right.semanticId && left.actionName == right
        .actionName && left.fieldId == right.fieldId && left.operationActionName == right.operationActionName &&
        left.operationResourceId == right.operationResourceId && left.inputScopeId == right.inputScopeId &&
        left.identityKey == right.identityKey && left.semanticKey == right.semanticKey &&
        left.semanticIncarnation == right.semanticIncarnation && left.layerId == right.layerId &&
        left.layerKind == right.layerKind && left.semanticRole == right.semanticRole &&
        left.semanticParentKey == right.semanticParentKey &&
        CjguiComposableUiProjectionComparison.sameTabsBinding(left.tabsState, left.tabsPageKey, right.tabsState,
            right.tabsPageKey)
}

/// Read-only accepted-binding lookup. It mirrors the window's published table
/// so the opt-in tabs trace reports the same accepted/candidate epochs without
/// reading or promoting any window state.
func cjguiAcceptedBindingEpochIn(bindings: HashMap<Int64, (String, UInt64)>, nodeId: Int64,
    key: String): UInt64 {
    if (let Some((acceptedKey, epoch)) <- bindings.get(nodeId)) {
        if (acceptedKey == key) { return epoch }
    }
    return 0u64
}

func cjguiCandidateBindingEpochIn(bindings: HashMap<Int64, (String, UInt64)>, node: CjguiComposableUiLayoutNode,
    version: Int64): UInt64 {
    let prior = cjguiAcceptedBindingEpochIn(bindings, node.nodeId, cjguiWindowNativeSemanticBindingKey(node))
    return if (prior == 0u64) { UInt64(version) } else { prior }
}

/// Bounded (exactly 256 rows) tabs binding trace over one candidate tree. The
/// updated count is returned instead of stored so the walk stays closure-free
/// and allocates nothing but the printed line.
func cjguiTraceTabsCandidateTree(node: CjguiComposableUiNode, traceCount: Int64): Int64 {
    if (traceCount >= 256) { return traceCount }
    var count = traceCount
    if (let Some(state) <- node.tabsState) {
        count += 1
        println("CJGUI_TABS_BINDING phase=clone node=${node.nodeId} owner=${state.viewStateIdentity()} " +
            "page=${node.tabsPageKey} active=${state.activeKey()}")
    }
    for (child in node.children()) { count = cjguiTraceTabsCandidateTree(child, count) }
    return count
}

/// Bounded tabs binding trace over one projected scene. The candidate epoch is
/// derived from the same accepted-binding table and candidate version the
/// window publishes, never by promoting the candidate first.
func cjguiTraceTabsCandidateScene(phase: String, scene: CjguiComposableUiScene,
    nativeInputScene: CjguiComposableUiScene, pressState: CjguiWindowPressState,
    acceptedSemanticBindings: HashMap<Int64, (String, UInt64)>, traceCount: Int64): Int64 {
    var count = traceCount
    for (node in scene.nodes()) {
        if (count >= 256) { return count }
        if (node.isTabTitle()) {
            let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
            let input = nativeInputScene.nodeForId(node.nodeId)
            let inputOwner = if (let Some(state) <- input.tabsState) { state.viewStateIdentity() } else { 0 }
            let (leaseEpoch, leaseValid) = pressState.leaseObservation()
            count += 1
            println("CJGUI_TABS_BINDING phase=${phase} node=${node.nodeId} owner=${owner} page=${node.tabsPageKey} " +
                "input_owner=${inputOwner} current_epoch=${cjguiAcceptedBindingEpochIn(acceptedSemanticBindings, input.nodeId, cjguiWindowNativeSemanticBindingKey(input))} " +
                "candidate_epoch=${cjguiCandidateBindingEpochIn(acceptedSemanticBindings, node, scene.version)} lease_epoch=${leaseEpoch} " +
                "lease_valid=${leaseValid} scene=${scene.version} input_scene=${nativeInputScene.version}")
        }
    }
    return count
}

/// Bounded tabs binding trace for one real pointer event. It observes the
/// accepted scene only; no input is fetched, replayed or authorized.
func cjguiTraceTabsPointerEvent(event: InternalRendererPumpResult,
    nativeInputScene: CjguiComposableUiScene, pressState: CjguiWindowPressState,
    acceptedSemanticBindings: HashMap<Int64, (String, UInt64)>, traceCount: Int64): Int64 {
    if (traceCount >= 256) { return traceCount }
    let node = nativeInputScene.nodeForId(Int64(event.nodeId))
    if (!node.isTabTitle()) { return traceCount }
    let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
    let (leaseEpoch, leaseValid) = pressState.leaseObservation()
    println("CJGUI_TABS_POINTER kind=${event.eventKind} node=${node.nodeId} owner=${owner} " +
        "press_seq=${event.bindingEpoch} event_accepted_epoch=${event.acceptedBindingEpoch} " +
        "current_epoch=${cjguiAcceptedBindingEpochIn(acceptedSemanticBindings, node.nodeId, cjguiWindowNativeSemanticBindingKey(node))} lease_epoch=${leaseEpoch} lease_valid=${leaseValid}")
    return traceCount + 1
}

/// Pure candidate inspection never revokes an accepted lease or publishes
/// epochs/focus. Rejected pictures leave the original press authorized.
func cjguiPressLeaseIsContinuousInScene(lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
    modalLayerId: String, bindingEpoch: UInt64): Bool {
    let current = scene.nodeForId(lease.node.nodeId)
    if (!cjguiSamePressActivationIdentity(current, lease.node) || !current.isEnabled || current.isReadOnly ||
        !current.canReceiveInput() || bindingEpoch != lease.bindingEpoch ||
        modalLayerId != lease.modalLayerId ||
        !CjguiComposableUiProjectionComparison.sameRect(scene.viewport, lease.viewport) ||
        !CjguiComposableUiProjectionComparison.sameRect(current.bounds, lease.node.bounds) ||
        !CjguiComposableUiProjectionComparison.sameRect(current.clip, lease.node.clip) ||
        (current.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT && current.value != lease.node.value)) {
        return false
    }
    let beforeClips = lease.node.clipConstraints()
    let afterClips = current.clipConstraints()
    if (beforeClips.size != afterClips.size) { return false }
    if (let Some(geometry) <- scene.visualGeometryForId(current.nodeId)) {
        if (geometry.translateX != lease.geometry.translateX || geometry.translateY != lease.geometry.translateY ||
            geometry.clipCount() != lease.geometry.clipCount() || geometry.clipCount() != beforeClips.size) {
            return false
        }
        var index: Int64 = 0
        while (index < beforeClips.size) {
            if (!CjguiComposableUiProjectionComparison.sameRect(beforeClips[index].rect, afterClips[index].rect) ||
                beforeClips[index].cornerRadius != afterClips[index].cornerRadius ||
                beforeClips[index].ownerIdentity != afterClips[index].ownerIdentity ||
                geometry.clipTranslateX(index) != lease.geometry.clipTranslateX(index) ||
                geometry.clipTranslateY(index) != lease.geometry.clipTranslateY(index)) { return false }
            index += 1
        }
    } else { return false }
    return cjguiSamePressActivationIdentity(scene.hitTestVisual(lease.downX, lease.downY), lease.node)
}

/// The one accepted target of an interaction intent, or `missing()` when the
/// event scene is stale, the identity no longer resolves, or the node accepts
/// neither input nor focus.
func cjguiResolveInteractionTarget(scene: CjguiComposableUiScene, nodeIdValue: UInt64, resourceId: Int64,
    nodeKind: UInt32, projectionVersion: UInt64): CjguiComposableUiLayoutNode {
    if (nodeIdValue == 0u64 || Int64(projectionVersion) != scene.version) {
        return CjguiComposableUiLayoutNode.missing()
    }
    let nodeId = Int64(nodeIdValue)
    let candidate = scene.nodeForId(nodeId)
    if (candidate.nodeId == nodeId && candidate.resourceId == resourceId &&
        candidate.nodeKind == Int64(nodeKind) && candidate.isEnabled &&
        (candidate.canReceiveInput() || candidate.canReceiveFocus())) {
        return candidate
    }
    return CjguiComposableUiLayoutNode.missing()
}

/// One node's interaction bits. Hover/press/focus are compared against the
/// snapshot identities the window still projects; this helper never mutates
/// them, so a paint-only scene can be resolved repeatedly.
func cjguiInteractionStateFor(node: CjguiComposableUiLayoutNode, pressedAllowed: Bool,
    hoveredInteractionNode: CjguiComposableUiLayoutNode, pressState: CjguiWindowPressState,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Int64 {
    var state = node.ownerInteractionState
    if (node.semanticSelected) { state = state | CjguiComposableUiInteractionState.SELECTED }
    if (!node.isEnabled) {
        state = state | CjguiComposableUiInteractionState.DISABLED
    } else {
        if (cjguiSameInteractionSlot(node, hoveredInteractionNode)) {
            state = state | CjguiComposableUiInteractionState.HOVER
        }
        if (pressedAllowed && pressState.isPressed(node)) {
            state = state | CjguiComposableUiInteractionState.PRESSED
        }
        if (node.nodeId == focusedNodeId && node.resourceId == focusedResourceId && node.nodeKind == focusedNodeKind) {
            state = state | CjguiComposableUiInteractionState.FOCUSED
        }
    }
    // 只读输入保留可读文字但不可编辑：不参与焦点/按下高亮，文字弱化（见 resolve）。
    if (node.isReadOnly) {
        state = state | CjguiComposableUiInteractionState.READ_ONLY
    }
    return state
}


/// Owns the physical press from admission through a terminal event and its
/// paired activation. It inspects the scene supplied at each boundary.
class CjguiWindowPressState {
    private var pressedNode = CjguiComposableUiLayoutNode.missing()
    private var pressLease: ?CjguiComposableUiPressLease = None
    private var lastAdmittedPressSequence: UInt64 = 0u64
    private var leaseValid = false
    private var leaseEnded = false
    private var leaseEndX = 0.0
    private var leaseEndY = 0.0
    // Keep the routing slot for an unsequenced release on a replaced action.
    private var suppressedActivationNode = CjguiComposableUiLayoutNode.missing()
    private var terminalIdentityChanged = false
    private var activationSuppressed = false

    func beginPress(node: CjguiComposableUiLayoutNode, sequence!: UInt64, pointX!: Float64, pointY!: Float64,
        scene!: CjguiComposableUiScene, layerFocus!: CjguiWindowLayerFocus,
        bindings!: HashMap<Int64, (String, UInt64)>): Bool {
        if (sequence != 0u64) {
            if (sequence <= lastAdmittedPressSequence || node.isReadOnly) { return false }
            let geometry = scene.visualGeometryForId(node.nodeId)
            if (let Some(value) <- geometry) {
                if (!cjguiSamePressActivationIdentity(scene.hitTestVisual(pointX, pointY), node)) { return false }
                let epoch = cjguiAcceptedBindingEpochIn(bindings, node.nodeId, cjguiWindowNativeSemanticBindingKey(node))
                if (epoch == 0u64) { return false }
                let lease = CjguiComposableUiPressLease(sequence, node, epoch, value, scene.viewport,
                    layerFocus.modalLayerId(), pointX, pointY)
                pressLease = Some(lease)
                leaseValid = true
                leaseEnded = false
                leaseEndX = 0.0
                leaseEndY = 0.0
                traceLease("begin", lease, scene, layerFocus, bindings)
                lastAdmittedPressSequence = sequence
            } else { return false }
        }
        pressedNode = node
        suppressedActivationNode = CjguiComposableUiLayoutNode.missing()
        terminalIdentityChanged = false
        activationSuppressed = false
        return true
    }

    func finishLease(eventKind!: UInt32, sequence!: UInt64, target!: (Int64, Int64, Int64), point!: (Float64, Float64),
        scene!: CjguiComposableUiScene, layerFocus!: CjguiWindowLayerFocus,
        bindings!: HashMap<Int64, (String, UInt64)>): Bool {
        if (let Some(lease) <- pressLease) {
            let (nodeId, resourceId, nodeKind) = target
            if (lease.sequence != sequence || leaseEnded || lease.node.nodeId != nodeId ||
                lease.node.resourceId != resourceId || lease.node.nodeKind != nodeKind) { return false }
            let (pointX, pointY) = point
            leaseValid = leaseValid && eventKind == 46u32 && isContinuous(lease, scene, layerFocus, bindings) &&
                cjguiSamePressActivationIdentity(scene.hitTestVisual(pointX, pointY), lease.node)
            leaseEnded = true
            leaseEndX = pointX
            leaseEndY = pointY
            traceLease("terminal", lease, scene, layerFocus, bindings)
            terminalIdentityChanged = !leaseValid
            clearPressedSlot(lease.node)
            return true
        }
        return false
    }

    func releaseUnsequencedPress(node: CjguiComposableUiLayoutNode, cancelled!: Bool): Unit {
        if (!cjguiSameInteractionSlot(pressedNode, node)) { return }
        if (!cancelled) {
            let identityChanged = !cjguiSamePressActivationIdentity(pressedNode, node)
            terminalIdentityChanged = identityChanged
            if (identityChanged) { suppressedActivationNode = node }
        }
        pressedNode = CjguiComposableUiLayoutNode.missing()
    }

    func consumeActivation(sequence: UInt64, target!: (Int64, Int64, Int64), eventKind!: Int64, text!: String,
        point!: (Float64, Float64), scene!: CjguiComposableUiScene, layerFocus!: CjguiWindowLayerFocus,
        bindings!: HashMap<Int64, (String, UInt64)>): CjguiComposableUiLayoutNode {
        if (let Some(lease) <- pressLease) {
            traceLease("activation", lease, scene, layerFocus, bindings)
            if (lease.sequence != sequence) { return CjguiComposableUiLayoutNode.missing() }
            pressLease = None
            let pairedKind = if (lease.node.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) { 29 } else { 27 }
            let expectedBoolean = if (lease.node.value == "true") { "false" } else { "true" }
            let (nodeId, resourceId, nodeKind) = target
            let (pointX, pointY) = point
            let allowed = leaseValid && leaseEnded && lease.node.nodeId == nodeId &&
                lease.node.resourceId == resourceId && lease.node.nodeKind == nodeKind && eventKind == pairedKind &&
                leaseEndX == pointX && leaseEndY == pointY && isContinuous(lease, scene, layerFocus, bindings) &&
                cjguiSamePressActivationIdentity(scene.hitTestVisual(pointX, pointY), lease.node) &&
                (eventKind != 29 || text == expectedBoolean)
            activationSuppressed = !allowed
            if (allowed) { return lease.node }
        }
        return CjguiComposableUiLayoutNode.missing()
    }

    func consumeSuppressedActivation(target: CjguiComposableUiLayoutNode): Bool {
        if (!cjguiSameInteractionSlot(suppressedActivationNode, target)) { return false }
        suppressedActivationNode = CjguiComposableUiLayoutNode.missing()
        activationSuppressed = true
        return true
    }

    func reconcileAcceptedScene(scene: CjguiComposableUiScene, layerFocus: CjguiWindowLayerFocus,
        bindings: HashMap<Int64, (String, UInt64)>): Bool {
        if (let Some(lease) <- pressLease) {
            if (leaseValid && !isContinuous(lease, scene, layerFocus, bindings)) {
                traceLease("revoke", lease, scene, layerFocus, bindings)
                // Later projections cannot revive a revoked press.
                leaseValid = false
                return clearPressedSlot(lease.node)
            }
        }
        return false
    }

    func hasContinuousLease(scene: CjguiComposableUiScene, layerFocus: CjguiWindowLayerFocus,
        bindings: HashMap<Int64, (String, UInt64)>): Bool {
        if (let Some(lease) <- pressLease) {
            return leaseValid && isContinuous(lease, scene, layerFocus, bindings)
        }
        return false
    }

    func discardRefusedPress(): Bool {
        if (pressLease.isNone()) { return false }
        pressLease = None
        pressedNode = CjguiComposableUiLayoutNode.missing()
        return true
    }

    func isPressed(node: CjguiComposableUiLayoutNode): Bool {
        return cjguiSamePressActivationIdentity(node, pressedNode)
    }

    func hasLease(): Bool { return pressLease.isSome() }
    func pressedActionName(): String { return pressedNode.actionName }
    func lastTerminalIdentityChanged(): Bool { return terminalIdentityChanged }
    func lastActivationSuppressed(): Bool { return activationSuppressed }

    func paintLease(): (Bool, ?CjguiComposableUiPressLease) {
        if (pressLease.isNone()) { return (false, None) }
        return (true, if (leaseValid && !leaseEnded) { pressLease } else { None })
    }

    func leaseObservation(): (UInt64, Bool) {
        if (let Some(lease) <- pressLease) { return (lease.bindingEpoch, leaseValid) }
        return (0u64, false)
    }

    func resetForOpen(): Unit {
        retire()
        terminalIdentityChanged = false
        activationSuppressed = false
    }

    func retire(): Unit {
        pressedNode = CjguiComposableUiLayoutNode.missing()
        suppressedActivationNode = CjguiComposableUiLayoutNode.missing()
        pressLease = None
        lastAdmittedPressSequence = 0u64
    }

    private func clearPressedSlot(node: CjguiComposableUiLayoutNode): Bool {
        if (!cjguiSameInteractionSlot(pressedNode, node)) { return false }
        pressedNode = CjguiComposableUiLayoutNode.missing()
        return true
    }

    private func isContinuous(lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
        layerFocus: CjguiWindowLayerFocus, bindings: HashMap<Int64, (String, UInt64)>): Bool {
        let current = scene.nodeForId(lease.node.nodeId)
        return cjguiPressLeaseIsContinuousInScene(lease, scene, layerFocus.modalLayerId(),
            cjguiAcceptedBindingEpochIn(bindings, current.nodeId, cjguiWindowNativeSemanticBindingKey(current)))
    }

    /// Opt-in facts at the decision boundary. This trace never authorizes input.
    private func traceLease(phase: String, lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
        layerFocus: CjguiWindowLayerFocus, bindings: HashMap<Int64, (String, UInt64)>): Unit {
        if (getVariable("CJGUI_PRESS_LEASE_TRACE").isNone()) { return }
        let current = scene.nodeForId(lease.node.nodeId)
        let modalLayerId = layerFocus.modalLayerId()
        let currentBindingEpoch = cjguiAcceptedBindingEpochIn(bindings, current.nodeId,
            cjguiWindowNativeSemanticBindingKey(current))
        let geometry = scene.visualGeometryForId(current.nodeId)
        println("CJGUI_PRESS_LEASE phase=${phase} node=${lease.node.nodeId} sequence=${lease.sequence} " +
            "valid=${leaseValid} ended=${leaseEnded} continuous=${cjguiPressLeaseIsContinuousInScene(lease, scene, modalLayerId, currentBindingEpoch)} " +
            "identity=${cjguiSamePressActivationIdentity(current, lease.node)} enabled=${current.isEnabled} " +
            "readonly=${current.isReadOnly} input=${current.canReceiveInput()} " +
            "epoch=${lease.bindingEpoch}:${currentBindingEpoch} " +
            "modal=${modalLayerId == lease.modalLayerId} viewport=${CjguiComposableUiProjectionComparison.sameRect(scene.viewport, lease.viewport)} " +
            "bounds=${CjguiComposableUiProjectionComparison.sameRect(current.bounds, lease.node.bounds)} clip=${CjguiComposableUiProjectionComparison.sameRect(current.clip, lease.node.clip)} " +
            "clips=${lease.node.clipConstraints().size}:${current.clipConstraints().size} geometry=${geometry.isSome()} " +
            "down_hit=${cjguiSamePressActivationIdentity(scene.hitTestVisual(lease.downX, lease.downY), lease.node)} " +
            "down=${lease.downX}:${lease.downY} end=${leaseEndX}:${leaseEndY}")
    }
}
