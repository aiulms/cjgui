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

/// Identity, enabled state, epoch, modal scope, viewport, layout bounds and
/// the exact clip chain. These checks are shared by the ordinary continuity
/// rule and by the bounded press-motion handoff; translation and down-hit are
/// handled separately because only they may follow a docked owner.
private func cjguiPressLeaseIdentityAndClipsMatch(lease: CjguiComposableUiPressLease,
    current: CjguiComposableUiLayoutNode, scene: CjguiComposableUiScene, modalLayerId: String,
    bindingEpoch: UInt64): Bool {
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
    var index: Int64 = 0
    while (index < beforeClips.size) {
        if (!CjguiComposableUiProjectionComparison.sameRect(beforeClips[index].rect, afterClips[index].rect) ||
            beforeClips[index].cornerRadius != afterClips[index].cornerRadius ||
            beforeClips[index].ownerIdentity != afterClips[index].ownerIdentity) { return false }
        index += 1
    }
    return true
}

/// Pure candidate inspection never revokes an accepted lease or publishes
/// epochs/focus. Rejected pictures leave the original press authorized.
func cjguiPressLeaseIsContinuousInScene(lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
    modalLayerId: String, bindingEpoch: UInt64): Bool {
    let current = scene.nodeForId(lease.node.nodeId)
    if (!cjguiPressLeaseIdentityAndClipsMatch(lease, current, scene, modalLayerId, bindingEpoch)) {
        return false
    }
    let beforeClips = lease.node.clipConstraints()
    if (let Some(geometry) <- scene.visualGeometryForId(current.nodeId)) {
        if (geometry.translateX != lease.geometry.translateX || geometry.translateY != lease.geometry.translateY ||
            geometry.clipCount() != lease.geometry.clipCount() || geometry.clipCount() != beforeClips.size) {
            return false
        }
        var index: Int64 = 0
        while (index < beforeClips.size) {
            if (geometry.clipTranslateX(index) != lease.geometry.clipTranslateX(index) ||
                geometry.clipTranslateY(index) != lease.geometry.clipTranslateY(index)) { return false }
            index += 1
        }
    } else { return false }
    return cjguiSamePressActivationIdentity(scene.hitTestVisual(lease.downX, lease.downY), lease.node)
}

/// Continuity under one explicit press-motion handoff. The participating
/// translation owner is the ONLY node whose local translation may move, and
/// only while its animation target is still the frozen dock offset. Everything
/// else - identity, enabled/read-only input state, binding epoch, modal scope,
/// viewport, bounds, clip rectangles/owners, the row's own local translation,
/// collection/path incarnation and the adjusted down-hit - remains exact.
func cjguiPressLeaseIsContinuousWithMotion(lease: CjguiComposableUiPressLease,
    handoff: CjguiComposableUiPressMotionHandoff, scene: CjguiComposableUiScene, modalLayerId: String,
    bindingEpoch: UInt64): Bool {
    let current = scene.nodeForId(lease.node.nodeId)
    if (!cjguiPressLeaseIdentityAndClipsMatch(lease, current, scene, modalLayerId, bindingEpoch)) {
        return false
    }
    if (handoff.sequence != lease.sequence || handoff.targetNodeId != lease.node.nodeId) { return false }
    let container = scene.nodeForId(handoff.containerNodeId)
    if (!cjguiPressMotionContainerMatches(handoff, container)) { return false }
    if (!cjguiPressMotionSameScalar(current.style.translateX, handoff.targetLocalTranslateX) ||
        !cjguiPressMotionSameScalar(current.style.translateY, handoff.targetLocalTranslateY)) {
        return false
    }
    let delta = match (cjguiPressMotionContainerDelta(scene, handoff)) {
        case Some(value) => value
        case None => return false
    }
    let (deltaX, deltaY) = delta
    let geometry = match (scene.visualGeometryForId(current.nodeId)) {
        case Some(value) => value
        case None => return false
    }
    let beforeClips = lease.node.clipConstraints()
    if (geometry.clipCount() != lease.geometry.clipCount() || geometry.clipCount() != beforeClips.size) {
        return false
    }
    if (!cjguiPressMotionSameScalar(geometry.translateX, lease.geometry.translateX + deltaX) ||
        !cjguiPressMotionSameScalar(geometry.translateY, lease.geometry.translateY + deltaY)) {
        return false
    }
    var index: Int64 = 0
    while (index < beforeClips.size) {
        let expectedX = if (beforeClips[index].ownerIdentity == handoff.containerIdentityKey) {
            lease.geometry.clipTranslateX(index) + deltaX
        } else {
            lease.geometry.clipTranslateX(index)
        }
        let expectedY = if (beforeClips[index].ownerIdentity == handoff.containerIdentityKey) {
            lease.geometry.clipTranslateY(index) + deltaY
        } else {
            lease.geometry.clipTranslateY(index)
        }
        if (!cjguiPressMotionSameScalar(geometry.clipTranslateX(index), expectedX) ||
            !cjguiPressMotionSameScalar(geometry.clipTranslateY(index), expectedY)) { return false }
        index += 1
    }
    if (!cjguiPressMotionNodeInside(scene, handoff.containerNodeId, lease.node.nodeId)) { return false }
    if (!handoff.isDocked(deltaX, deltaY)) { return false }
    return cjguiPressMotionSceneHits(lease, scene, handoff.downX + deltaX, handoff.downY + deltaY)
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
    // One bounded motion handoff may accompany one live lease. It is never a
    // second authorization: without a continuous lease it authorizes nothing.
    private var motionHandoff: ?CjguiComposableUiPressMotionHandoff = None
    private var pressMotion: ?CjguiWindowPressMotionState = None
    private var motionCancellation: ?(CjguiComposableUiLayoutNode) -> Unit = None

    func bindPressMotion(state: CjguiWindowPressMotionState): Unit {
        pressMotion = Some(state)
    }

    func bindMotionCancellation(notify: (CjguiComposableUiLayoutNode) -> Unit): Unit {
        motionCancellation = Some(notify)
    }

    func beginPress(node: CjguiComposableUiLayoutNode, sequence!: UInt64, pointX!: Float64, pointY!: Float64,
        scene!: CjguiComposableUiScene, layerFocus!: CjguiWindowLayerFocus,
        bindings!: CjguiWindowSemanticBindings): Bool {
        if (sequence != 0u64) {
            if (sequence <= lastAdmittedPressSequence || node.isReadOnly) { return false }
            let geometry = scene.visualGeometryForId(node.nodeId)
            if (let Some(value) <- geometry) {
                if (!cjguiSamePressActivationIdentity(scene.hitTestVisual(pointX, pointY), node)) { return false }
                let epoch = bindings.currentEpoch(node)
                if (epoch == 0u64) { return false }
                let lease = CjguiComposableUiPressLease(sequence, node, epoch, value, scene.viewport,
                    layerFocus.modalLayerId(), pointX, pointY)
                pressLease = Some(lease)
                motionHandoff = None
                leaseValid = true
                leaseEnded = false
                leaseEndX = 0.0
                leaseEndY = 0.0
                traceLease("begin", lease, scene, layerFocus, bindings)
                lastAdmittedPressSequence = sequence
            } else { return false }
        }
        pressedNode = node
        if (sequence == 0u64) { motionHandoff = None }
        suppressedActivationNode = CjguiComposableUiLayoutNode.missing()
        terminalIdentityChanged = false
        activationSuppressed = false
        return true
    }

    /// Bind the docked-motion facts to the exact live lease. The sequence and
    /// the pressed node must still match; a late or reused sequence cannot
    /// inherit another press's handoff.
    func attachMotionHandoff(sequence: UInt64, handoff: CjguiComposableUiPressMotionHandoff): Bool {
        if (let Some(lease) <- pressLease) {
            if (lease.sequence != sequence || !leaseValid || leaseEnded || motionHandoff.isSome()) { return false }
            if (handoff.sequence != sequence || handoff.targetNodeId != lease.node.nodeId) { return false }
            motionHandoff = Some(handoff)
            return true
        }
        return false
    }

    func clearMotionHandoff(sequence: UInt64): Unit {
        if (let Some(handoff) <- motionHandoff) {
            if (handoff.sequence == sequence) { motionHandoff = None }
        }
    }

    func motionHandoffForLease(sequence: UInt64): ?CjguiComposableUiPressMotionHandoff {
        return activeMotionHandoff(sequence)
    }

    func finishLease(eventKind!: UInt32, sequence!: UInt64, target!: (Int64, Int64, Int64), point!: (Float64, Float64),
        scene!: CjguiComposableUiScene, layerFocus!: CjguiWindowLayerFocus,
        bindings!: CjguiWindowSemanticBindings): Bool {
        if (let Some(lease) <- pressLease) {
            let (nodeId, resourceId, nodeKind) = target
            if (lease.sequence != sequence || leaseEnded || lease.node.nodeId != nodeId ||
                lease.node.resourceId != resourceId || lease.node.nodeKind != nodeKind) { return false }
            let (pointX, pointY) = point
            let handoff = activeMotionHandoff(lease.sequence)
            leaseValid = leaseValid && eventKind == 46u32 && isContinuous(lease, scene, layerFocus, bindings) &&
                cjguiPressMotionStationary(handoff, pointX, pointY) &&
                cjguiPressMotionPointHits(lease, handoff, scene, pointX, pointY)
            leaseEnded = true
            leaseEndX = pointX
            leaseEndY = pointY
            if (!leaseValid) { motionHandoff = None }
            traceLease("terminal", lease, scene, layerFocus, bindings)
            terminalIdentityChanged = !leaseValid
            clearPressedSlot(lease.node)
            if (!leaseValid && handoff.isSome()) { notifyMotionCancellation(lease.node) }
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
        bindings!: CjguiWindowSemanticBindings): CjguiComposableUiLayoutNode {
        if (let Some(lease) <- pressLease) {
            traceLease("activation", lease, scene, layerFocus, bindings)
            if (lease.sequence != sequence) { return CjguiComposableUiLayoutNode.missing() }
            pressLease = None
            let pairedKind = if (lease.node.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) { 29 } else { 27 }
            let expectedBoolean = if (lease.node.value == "true") { "false" } else { "true" }
            let (nodeId, resourceId, nodeKind) = target
            let (pointX, pointY) = point
            let handoff = activeMotionHandoff(lease.sequence)
            let allowed = leaseValid && leaseEnded && lease.node.nodeId == nodeId &&
                lease.node.resourceId == resourceId && lease.node.nodeKind == nodeKind && eventKind == pairedKind &&
                leaseEndX == pointX && leaseEndY == pointY && isContinuous(lease, scene, layerFocus, bindings) &&
                cjguiPressMotionStationary(handoff, pointX, pointY) &&
                cjguiPressMotionPointHits(lease, handoff, scene, pointX, pointY) &&
                (eventKind != 29 || text == expectedBoolean)
            activationSuppressed = !allowed
            motionHandoff = None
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
        bindings: CjguiWindowSemanticBindings): Bool {
        if (let Some(lease) <- pressLease) {
            if (leaseValid && !isContinuous(lease, scene, layerFocus, bindings)) {
                traceLease("revoke", lease, scene, layerFocus, bindings)
                let hadHandoff = activeMotionHandoff(lease.sequence).isSome()
                // Later projections cannot revive a revoked press.
                leaseValid = false
                motionHandoff = None
                let needsPaint = clearPressedSlot(lease.node)
                if (hadHandoff) { notifyMotionCancellation(lease.node) }
                return needsPaint
            }
        }
        return false
    }

    func hasContinuousLease(scene: CjguiComposableUiScene, layerFocus: CjguiWindowLayerFocus,
        bindings: CjguiWindowSemanticBindings): Bool {
        if (let Some(lease) <- pressLease) {
            return leaseValid && isContinuous(lease, scene, layerFocus, bindings)
        }
        return false
    }

    func discardRefusedPress(): Bool {
        if (let Some(lease) <- pressLease) {
            let hadHandoff = activeMotionHandoff(lease.sequence).isSome()
            pressLease = None
            motionHandoff = None
            pressedNode = CjguiComposableUiLayoutNode.missing()
            if (hadHandoff) { notifyMotionCancellation(lease.node) }
            return true
        }
        return false
    }

    // Notify the original docked owner after clearing the lease's visual state
    // and handoff so a reentrant terminal cannot deliver the cancellation twice.
    private func notifyMotionCancellation(node: CjguiComposableUiLayoutNode): Unit {
        if (let Some(notify) <- motionCancellation) { notify(node) }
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
        retirePressState()
        terminalIdentityChanged = false
        activationSuppressed = false
        if (let Some(value) <- pressMotion) { value.resetForOpen() }
    }

    func retire(): Unit {
        retirePressState()
        if (let Some(value) <- pressMotion) { value.retire() }
    }

    private func retirePressState(): Unit {
        pressedNode = CjguiComposableUiLayoutNode.missing()
        suppressedActivationNode = CjguiComposableUiLayoutNode.missing()
        pressLease = None
        motionHandoff = None
        lastAdmittedPressSequence = 0u64
    }

    private func clearPressedSlot(node: CjguiComposableUiLayoutNode): Bool {
        if (!cjguiSameInteractionSlot(pressedNode, node)) { return false }
        pressedNode = CjguiComposableUiLayoutNode.missing()
        return true
    }

    private func activeMotionHandoff(sequence: UInt64): ?CjguiComposableUiPressMotionHandoff {
        if (let Some(handoff) <- motionHandoff) {
            if (handoff.sequence == sequence) { return Some(handoff) }
        }
        return None
    }

    private func isContinuous(lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
        layerFocus: CjguiWindowLayerFocus, bindings: CjguiWindowSemanticBindings): Bool {
        let current = scene.nodeForId(lease.node.nodeId)
        let modalLayerId = layerFocus.modalLayerId()
        let epoch = bindings.currentEpoch(current)
        if (let Some(handoff) <- activeMotionHandoff(lease.sequence)) {
            return cjguiPressLeaseIsContinuousWithMotion(lease, handoff, scene, modalLayerId, epoch)
        }
        return cjguiPressLeaseIsContinuousInScene(lease, scene, modalLayerId, epoch)
    }

    /// Opt-in facts at the decision boundary. This trace never authorizes input.
    private func traceLease(phase: String, lease: CjguiComposableUiPressLease, scene: CjguiComposableUiScene,
        layerFocus: CjguiWindowLayerFocus, bindings: CjguiWindowSemanticBindings): Unit {
        if (getVariable("CJGUI_PRESS_LEASE_TRACE").isNone()) { return }
        let current = scene.nodeForId(lease.node.nodeId)
        let modalLayerId = layerFocus.modalLayerId()
        let currentBindingEpoch = bindings.currentEpoch(current)
        let geometry = scene.visualGeometryForId(current.nodeId)
        let handoff = activeMotionHandoff(lease.sequence)
        let continuous = if (let Some(value) <- handoff) {
            cjguiPressLeaseIsContinuousWithMotion(lease, value, scene, modalLayerId, currentBindingEpoch)
        } else {
            cjguiPressLeaseIsContinuousInScene(lease, scene, modalLayerId, currentBindingEpoch)
        }
        let motionDocked = match (handoff) {
            case Some(value) =>
                let delta = match (cjguiPressMotionContainerDelta(scene, value)) {
                    case Some(data) => data
                    case None => (0.0, 0.0)
                }
                let (deltaX, deltaY) = delta
                value.isDocked(deltaX, deltaY)
            case None => false
        }
        println("CJGUI_PRESS_LEASE phase=${phase} node=${lease.node.nodeId} sequence=${lease.sequence} " +
            "valid=${leaseValid} ended=${leaseEnded} continuous=${continuous} " +
            "motion=${handoff.isSome()} docked=${motionDocked} " +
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
