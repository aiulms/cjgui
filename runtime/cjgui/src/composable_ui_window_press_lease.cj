package cjgui

import std.collection.*

/// Press-lease and pointer-intent decisions shared by the real event loop, the
/// accepted-projection reconciler and deterministic probes. Every helper here
/// only reads values its caller already owns; the window remains the single
/// writer of hover, press, focus, lease and deferred-paint state.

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
    nativeInputScene: CjguiComposableUiScene, pressLease: ?CjguiComposableUiPressLease,
    acceptedSemanticBindings: HashMap<Int64, (String, UInt64)>, traceCount: Int64): Int64 {
    var count = traceCount
    for (node in scene.nodes()) {
        if (count >= 256) { return count }
        if (node.isTabTitle()) {
            let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
            let input = nativeInputScene.nodeForId(node.nodeId)
            let inputOwner = if (let Some(state) <- input.tabsState) { state.viewStateIdentity() } else { 0 }
            let leaseEpoch = if (let Some(lease) <- pressLease) { lease.bindingEpoch } else { 0u64 }
            let leaseValid = if (let Some(lease) <- pressLease) { lease.valid } else { false }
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
    nativeInputScene: CjguiComposableUiScene, pressLease: ?CjguiComposableUiPressLease,
    acceptedSemanticBindings: HashMap<Int64, (String, UInt64)>, traceCount: Int64): Int64 {
    if (traceCount >= 256) { return traceCount }
    let node = nativeInputScene.nodeForId(Int64(event.nodeId))
    if (!node.isTabTitle()) { return traceCount }
    let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
    let leaseEpoch = if (let Some(lease) <- pressLease) { lease.bindingEpoch } else { 0u64 }
    let leaseValid = if (let Some(lease) <- pressLease) { lease.valid } else { false }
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

/// Read-only, opt-in facts at the actual press decision. No input is fetched,
/// replayed or authorized by this observation.
func cjguiTracePressLease(phase: String, lease: CjguiComposableUiPressLease,
    nativeInputScene: CjguiComposableUiScene, modalLayerId: String, currentBindingEpoch: UInt64,
    pressLeaseTraceEnabled: Bool): Unit {
    if (!pressLeaseTraceEnabled) { return }
    let current = nativeInputScene.nodeForId(lease.node.nodeId)
    let geometry = nativeInputScene.visualGeometryForId(current.nodeId)
    println("CJGUI_PRESS_LEASE phase=${phase} node=${lease.node.nodeId} sequence=${lease.sequence} " +
        "valid=${lease.valid} ended=${lease.ended} continuous=${cjguiPressLeaseIsContinuousInScene(lease, nativeInputScene, modalLayerId, currentBindingEpoch)} " +
        "identity=${cjguiSamePressActivationIdentity(current, lease.node)} enabled=${current.isEnabled} " +
        "readonly=${current.isReadOnly} input=${current.canReceiveInput()} " +
        "epoch=${lease.bindingEpoch}:${currentBindingEpoch} " +
        "modal=${modalLayerId == lease.modalLayerId} viewport=${CjguiComposableUiProjectionComparison.sameRect(nativeInputScene.viewport, lease.viewport)} " +
        "bounds=${CjguiComposableUiProjectionComparison.sameRect(current.bounds, lease.node.bounds)} clip=${CjguiComposableUiProjectionComparison.sameRect(current.clip, lease.node.clip)} " +
        "clips=${lease.node.clipConstraints().size}:${current.clipConstraints().size} geometry=${geometry.isSome()} " +
        "down_hit=${cjguiSamePressActivationIdentity(nativeInputScene.hitTestVisual(lease.downX, lease.downY), lease.node)} " +
        "down=${lease.downX}:${lease.downY} end=${lease.endX}:${lease.endY}")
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

/// The bounded decision at one terminal pointer event for the admitted lease.
/// The window applies it to the lease and the visual press slot; keeping it a
/// value distinguishes "not this lease" from a rejected action.
struct CjguiPressTerminalPlan {
    let matched: Bool
    let valid: Bool
    let clearsVisualPress: Bool

    init(matched: Bool, valid: Bool, clearsVisualPress: Bool) {
        this.matched = matched
        this.valid = valid
        this.clearsVisualPress = clearsVisualPress
    }
}

func cjguiPlanPressTerminal(lease: CjguiComposableUiPressLease, eventKind: UInt32, pressSequence: UInt64,
    nodeId: Int64, resourceId: Int64, nodeKind: UInt32, continuous: Bool, downHitIdentity: Bool,
    pressedInteractionNode: CjguiComposableUiLayoutNode): CjguiPressTerminalPlan {
    if (lease.sequence != pressSequence || lease.ended || lease.node.nodeId != nodeId ||
        lease.node.resourceId != resourceId || lease.node.nodeKind != Int64(nodeKind)) {
        return CjguiPressTerminalPlan(false, false, false)
    }
    let valid = lease.valid && eventKind == 46u32 && continuous && downHitIdentity
    return CjguiPressTerminalPlan(true, valid, cjguiSameInteractionSlot(pressedInteractionNode, lease.node))
}

/// The exact geometry and published epoch one admitted press-down must carry,
/// or None when the same event cannot bind at all.
struct CjguiPressDownBinding {
    let geometry: CjguiComposableUiVisualGeometry
    let epoch: UInt64

    init(geometry: CjguiComposableUiVisualGeometry, epoch: UInt64) {
        this.geometry = geometry
        this.epoch = epoch
    }
}

func cjguiPlanPressDownBinding(scene: CjguiComposableUiScene, resolved: CjguiComposableUiLayoutNode,
    nodeId: Int64, pointX: Float64, pointY: Float64, epoch: UInt64): ?CjguiPressDownBinding {
    if (let Some(geometry) <- scene.visualGeometryForId(nodeId)) {
        if (!cjguiSamePressActivationIdentity(scene.hitTestVisual(pointX, pointY), resolved)) { return None }
        if (epoch == 0u64) { return None }
        return CjguiPressDownBinding(geometry, epoch)
    }
    return None
}

/// The predicate that authorizes one paired activation from an ended lease.
/// Every fact it needs is explicit so a probe can evaluate the same decision
/// without owning a window, a native scene or a lease cache.
func cjguiEvaluatePressActivation(lease: CjguiComposableUiPressLease, continuous: Bool,
    nativeInputScene: CjguiComposableUiScene, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    eventKind: Int64, text: String, pointX: Float64, pointY: Float64): Bool {
    let pairedKind = if (lease.node.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) { 29 } else { 27 }
    let expectedBoolean = if (lease.node.value == "true") { "false" } else { "true" }
    return lease.valid && lease.ended && lease.node.nodeId == nodeId &&
        lease.node.resourceId == resourceId && lease.node.nodeKind == nodeKind && eventKind == pairedKind &&
        lease.endX == pointX && lease.endY == pointY && continuous &&
        cjguiSamePressActivationIdentity(nativeInputScene.hitTestVisual(pointX, pointY), lease.node) &&
        (eventKind != 29 || text == expectedBoolean)
}

/// One node's interaction bits. Hover/press/focus are compared against the
/// snapshot identities the window still projects; this helper never mutates
/// them, so a paint-only scene can be resolved repeatedly.
func cjguiInteractionStateFor(node: CjguiComposableUiLayoutNode, pressedAllowed: Bool,
    hoveredInteractionNode: CjguiComposableUiLayoutNode, pressedInteractionNode: CjguiComposableUiLayoutNode,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Int64 {
    var state = node.ownerInteractionState
    if (node.semanticSelected) { state = state | CjguiComposableUiInteractionState.SELECTED }
    if (!node.isEnabled) {
        state = state | CjguiComposableUiInteractionState.DISABLED
    } else {
        if (cjguiSameInteractionSlot(node, hoveredInteractionNode)) {
            state = state | CjguiComposableUiInteractionState.HOVER
        }
        if (pressedAllowed && cjguiSamePressActivationIdentity(node, pressedInteractionNode)) {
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