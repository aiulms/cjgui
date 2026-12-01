package cjgui

import std.collection.*
import std.env.*
import std.convert.*
import std.time.*

func cjguiWindowNativeSemanticBindingKey(node: CjguiComposableUiLayoutNode): String {
    // Length-prefix each caller-controlled part. Equal numeric node ids
    // cannot make an old AX object follow a different field or operation.
    // A scroll animation belongs to the same viewport identity as wheel
    // admission. Rebinding the node retires its old native AX proxy now,
    // without treating each accepted scene version as a new binding.
    let viewportBinding = match (node.scrollViewport) {
        case Some(viewport) => ":viewport:${viewport.viewStateIdentity()}"
        case None => ""
    }
    return "${node.identityKey.size}:${node.identityKey}" +
        "${node.semanticId.size}:${node.semanticId}" +
        "${node.semanticKey.size}:${node.semanticKey}" +
        "${node.actionName.size}:${node.actionName}" +
        "${node.fieldId.size}:${node.fieldId}" +
        "${node.operationActionName.size}:${node.operationActionName}" +
        "${node.pointerControlRole.size}:${node.pointerControlRole}" +
        "${node.resourceId}:${node.operationResourceId}:${node.nodeKind}:${node.semanticIncarnation}" +
        ":${node.tabsState.isSome()}:${CjguiComposableUiProjectionComparison.tabsBindingOwner(node.tabsState)}:${node.tabsPageKey.size}:${node.tabsPageKey}" +
        viewportBinding
}

func cjguiWindowViewportAncestorsInScene(scene: CjguiComposableUiScene,
    target: CjguiComposableUiLayoutNode): ArrayList<CjguiComposableUiLayoutNode> {
    let matches = ArrayList<CjguiComposableUiLayoutNode>()
    let constraints = target.clipConstraints()
    var index = constraints.size - 1
    while (index >= 0) {
        let owner = constraints[index].ownerIdentity
        if (owner.size > 0) {
            if (let Some(container) <- cjguiWindowViewportNodeForIdentity(scene, owner)) {
                matches.add(container)
            }
        }
        index -= 1
    }
    return matches
}

/// The accepted scroll area whose stable identity is `identity`, when it binds
/// a public viewport. Identity is unique inside one accepted scene, so two
/// exactly overlapping siblings can never be confused.
func cjguiWindowViewportNodeForIdentity(scene: CjguiComposableUiScene,
    identity: String): ?CjguiComposableUiLayoutNode {
    for (candidate in scene.nodes()) {
        if (candidate.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
            continue
        }
        if (candidate.scrollViewport.isNone()) {
            continue
        }
        if (candidate.identityKey == identity) {
            return Some(candidate)
        }
    }
    return None
}

func cjguiWindowDeclaredNodeForId(root: CjguiComposableUiNode, nodeId: Int64): ?CjguiComposableUiNode {
    if (root.nodeId == nodeId) { return Some(root) }
    for (child in root.children()) {
        if (let Some(found) <- cjguiWindowDeclaredNodeForId(child, nodeId)) { return Some(found) }
    }
    return None
}

/// Observations from one native FIFO drain. The batch keeps requests in their
/// original order so candidate preparation can verify the exact generation chain.
class CjguiWindowWheelBatch <: Iterable<CjguiWheelViewportRequest> {
    private let requests = ArrayList<CjguiWheelViewportRequest>()
    private let endGate: (Int64, Int64, UInt64, Int64)
    private var onlyOrdinaryWheel = true
    private var wheelCount: Int64 = 0
    private var terminalCount: Int64 = 0
    private var reachedBoundary = false

    init(endGate: (Int64, Int64, UInt64, Int64)) {
        this.endGate = endGate
    }

    func recordInput(event: InternalRendererPumpResult): Unit {
        if (event.eventKind == 30u32 && event.gestureEpoch == 0u64) {
            wheelCount += 1
        } else {
            includeOtherWork()
        }
    }

    func includeOtherWork(): Unit { onlyOrdinaryWheel = false }
    func reachedInputBoundary(): Unit { reachedBoundary = true }

    func recordRequest(request: CjguiWheelViewportRequest): Unit { requests.add(request) }

    func recordLifecycle(viewport: CjguiComposableUiScrollViewport,
        event: InternalRendererPumpResult, wheel: CjguiComposableUiWheelDelta): Bool {
        recordRequest(CjguiWheelViewportRequest(viewport,
            viewport.requestGeneration(), viewport.offset(), viewport.requestGeneration(), viewport.offset()))
        // A finger end packaged with a momentum start belongs to the next phase.
        if (endGate[0] < 0 || event.bindingEpoch != 0u64 || wheel.hasDelta() ||
            (wheel.phase | wheel.momentumPhase) != 8) { return false }
        terminalCount += 1
        return true
    }

    func usesViewportRefresh(interactionPaint: Bool): Bool {
        return onlyOrdinaryWheel && wheelCount > 0 && requests.size == wheelCount && !interactionPaint
    }

    func mayResumeWheelEnd(projection: Bool, interactionPaint: Bool): Bool {
        return reachedBoundary && terminalCount > 0 && terminalCount == wheelCount && !projection &&
            usesViewportRefresh(interactionPaint)
    }

    func matchesEndGate(turn: Int64, epoch: Int64, session: UInt64, acceptedScene: Int64): Bool {
        return endGate == (turn, epoch, session, acceptedScene)
    }

    func requestCount(): Int64 { return requests.size }
    func inputCount(): Int64 { return wheelCount }
    func isWheelOnly(): Bool { return onlyOrdinaryWheel }
    func requestAt(index: Int64): CjguiWheelViewportRequest { return requests[index] }
    public func iterator(): Iterator<CjguiWheelViewportRequest> { return requests.iterator() }
}

/// Decodes the private carrier before either framework or controller dispatch.
/// The controller still receives its legacy text alongside the precise delta.
struct CjguiWindowWheelPayload {
    let isWheel: Bool
    let ordinary: Bool
    let delta: ?CjguiComposableUiWheelDelta
    let text: String
    private let rawText: String

    init(event: InternalRendererPumpResult, rawText: String) {
        let isWheel = event.eventKind == 30u32
        let delta: ?CjguiComposableUiWheelDelta = if (isWheel) { cjguiParseWheelDelta(rawText) } else { None }
        this.isWheel = isWheel
        this.ordinary = isWheel && event.gestureEpoch == 0u64
        this.delta = delta
        this.text = if (let Some(wheel) <- delta) { wheel.legacyText() } else { rawText }
        this.rawText = rawText
    }

    func malformed(): Bool { return isWheel && rawText.startsWith("cjgui-wheel-v1|") && delta.isNone() }
}

struct CjguiWindowWheelPosition {
    let requested: Int64
    let generation: Int64
    let accepted: Int64

    init(viewport: ?CjguiComposableUiScrollViewport) {
        let (requested, generation, accepted) = if (let Some(value) <- viewport) {
            (value.offset(), value.requestGeneration(), value.acceptedOffset())
        } else { (0, 0, 0) }
        this.requested = requested
        this.generation = generation
        this.accepted = accepted
    }
}

struct CjguiWindowWheelDispatch {
    let viewport: ?CjguiComposableUiScrollViewport
    let before: CjguiWindowWheelPosition
    let after: CjguiWindowWheelPosition
    let applied: Bool
    let dragEdgeFractionConsumed: Bool
    private let virtualState: ?CjguiComposableUiVirtualListState
    private let virtualOffsetBefore: Int64

    init(viewport: ?CjguiComposableUiScrollViewport, before: CjguiWindowWheelPosition,
        after: CjguiWindowWheelPosition, applied: Bool, dragEdgeFractionConsumed: Bool,
        virtualState: ?CjguiComposableUiVirtualListState, virtualOffsetBefore: Int64) {
        this.viewport = viewport
        this.before = before
        this.after = after
        this.applied = applied
        this.dragEdgeFractionConsumed = dragEdgeFractionConsumed
        this.virtualState = virtualState
        this.virtualOffsetBefore = virtualOffsetBefore
    }

    func virtualWheelUnconsumed(): Bool {
        return if (let Some(state) <- virtualState) { state.boundedWheelOffset() == virtualOffsetBefore } else { false }
    }

    func recordRequest(batch: CjguiWindowWheelBatch): Unit {
        if (let Some(value) <- viewport) {
            batch.recordRequest(CjguiWheelViewportRequest(value, before.generation, before.requested,
                after.generation, after.requested))
        }
    }
}

/// Routes accepted wheel intents and owns the precise remainder and activity
/// registration for each accepted binding. Scene versions are supplied by the
/// window at the point of each admission or publication.
class CjguiWindowScrollState {
    private var acceptedWheelBindings = HashMap<Int64, CjguiAcceptedWheelBinding>()
    private var wheelBindingTraceCount: Int64 = 0
    private var wheelObservationSerial: Int64 = 0
    // H2：窗口拥有的滚动活动。注册表只是「当前 **accepted 布局**里真实的
    // scroll 绑定」——所有权遍历会递归声明树（隐藏 Tab 页的子树仍在），
    // 直接遍历所有权会让隐藏页的视口继续推进，所以活动登记依据 accepted
    // 场景的 scroll binding，隐藏即停止并保留视图状态。
    // 活动本身仍留在 viewport（窗口实例 + 稳定身份），窗口是**唯一的推进者**：
    // 宿主只调窗口，不在样例里逐个 step。
    private var acceptedScrollBindings: ArrayList<CjguiComposableUiScrollBindingRecord> =
        ArrayList<CjguiComposableUiScrollBindingRecord>()
    // 每窗口的滚动物理策略声明（None = 平台默认，不合成额外惯性）。
    private var scrollPhysicsDeclaration: ?CjguiComposableUiScrollPhysicsPolicy = None
    private var effectiveScrollPhysics: CjguiComposableUiScrollPhysicsPolicy =
        CjguiComposableUiScrollPhysicsPolicy.PlatformDefault

    private var wheelEndRefreshBasis: ?(Int64, Int64, Int64, UInt64, CjguiStaticLayoutViewportBasis) = None
    private var wheelEndInputGate: (Int64, Int64, UInt64, Int64) = (-1, -1, 0u64, -1)
    private let wheelEndRefreshTrace = getVariable("CJGUI_WHEEL_TAIL_TRACE") == Some("1")
    private let wheelEndRefreshEnabled = getVariable("CJGUI_WHEEL_TAIL_CONTINUATION") != Some("0")
    func wheelEndContinuationEnabled(): Bool { return wheelEndRefreshEnabled }

    func beginWheelBatch(): CjguiWindowWheelBatch {
        let previous = wheelEndInputGate
        wheelEndInputGate = (-1, -1, 0u64, -1)
        return CjguiWindowWheelBatch(previous)
    }

    func recordDispatch(payload: CjguiWindowWheelPayload): Unit {
        if (payload.isWheel) { wheelObservationSerial += 1 }
    }

    func observationSerial(payload: CjguiWindowWheelPayload): Int64 {
        return if (payload.isWheel) { wheelObservationSerial } else { 0 }
    }

    func rememberWheelEndRefreshBasis(requests: CjguiWindowWheelBatch, refreshRequestEpoch: Int64,
        declarationVersion: () -> Int64, businessRevision: () -> Int64, textSessionBindingEpoch: UInt64): Unit {
        let viewportId = requests.requestAt(0).after.viewport.viewStateIdentity()
        var changed = false
        for (request in requests) {
            if (request.after.viewport.viewStateIdentity() != viewportId) { return }
            changed = changed || request.before.offset != request.after.offset
        }
        if (changed) {
            wheelEndRefreshBasis = Some((refreshRequestEpoch, declarationVersion(),
                businessRevision(), textSessionBindingEpoch, requests.requestAt(requests.requestCount() - 1).after))
        }
    }

    func rememberWheelEndInputGate(status: UInt32, refreshRequestEpoch: Int64,
        sessionToken: UInt64, acceptedScene: Int64, ownerTurnBudget: ?CjguiOwnerTurnBudget,
        traceInputLink: (String, String) -> Unit): Unit {
        if (let Some((epoch, _, _, _, _)) <- wheelEndRefreshBasis) {
            if (epoch != refreshRequestEpoch) { return }
            if (let Some(budget) <- ownerTurnBudget) {
                if (!budget.isActive()) { return }
                wheelEndInputGate = (budget.turnIdentity(), epoch, sessionToken, acceptedScene)
                if (wheelEndRefreshTrace) { traceInputLink("wheel_end_refresh_gate", "gate=${status} epoch=${epoch}") }
            }
        }
    }

    func resumeWheelEndRefresh(requests: CjguiWindowWheelBatch,
        refreshRequestEpoch: Int64, declarationVersion: () -> Int64, businessRevision: () -> Int64,
        textSessionBindingEpoch: UInt64, instanceToken: Int64, sessionToken: UInt64, acceptedScene: Int64,
        ownerTurnBudget: ?CjguiOwnerTurnBudget, traceInputLink: (String, String) -> Unit): Unit {
        let (epoch, declarationRevision, ownerRevision, binding, basis) = match (wheelEndRefreshBasis) {
            case Some(value) => value
            case None => return
        }
        if (epoch != refreshRequestEpoch || declarationVersion() != declarationRevision ||
            businessRevision() != ownerRevision || textSessionBindingEpoch != binding) { return }
        let viewport = basis.viewport
        if (viewport.ownerWindowToken() != instanceToken || viewport.requestGeneration() != basis.generation ||
            viewport.offset() != basis.offset || viewport.acceptedOffset() == basis.offset) { return }
        for (request in requests) {
            if (request.after.viewport.viewStateIdentity() != viewport.viewStateIdentity() ||
                request.after.generation != basis.generation || request.after.offset != basis.offset) { return }
        }
        if (let Some(budget) <- ownerTurnBudget) {
            if (!budget.isActive() || !requests.matchesEndGate(budget.turnIdentity(), epoch, sessionToken, acceptedScene)) { return }
            wheelEndRefreshBasis = None
            // An empty completion can wake the demand once. Any real input
            // retains its normal FIFO turn and precedes the pending refresh.
            let gate = internalRendererOwnerPumpClaimRefreshDemand(sessionToken, true)
            if (gate == 0u32 || gate == 3u32) { budget.needsReadyContinuation() }
            if (wheelEndRefreshTrace) {
                traceInputLink("wheel_end_refresh_resume", "gate=${gate} epoch=${epoch} " +
                    "viewport=${viewport.viewStateIdentity()} request=${basis.generation}")
            }
        }
    }

    func continueViewportDemand(previousBases: ArrayList<CjguiStaticLayoutViewportBasis>,
        requests: Iterable<CjguiWheelViewportRequest>, instanceToken: Int64): ?ArrayList<CjguiStaticLayoutViewportBasis> {
        let nextBases = ArrayList<CjguiStaticLayoutViewportBasis>(previousBases)
        var valid = true
        for (request in requests) {
            var matched = false
            var index: Int64 = 0
            while (index < nextBases.size) {
                let previous = nextBases[index]
                if (previous.viewport.viewStateIdentity() == request.before.viewport.viewStateIdentity()) {
                    if (previous.generation != request.before.generation || previous.offset != request.before.offset) {
                        valid = false
                    }
                    nextBases[index] = request.after
                    matched = true
                    break
                }
                index += 1
            }
            if (!matched) { valid = false }
        }
        for (basis in nextBases) {
            if (basis.viewport.requestGeneration() != basis.generation || basis.viewport.offset() != basis.offset ||
                !basis.viewport.hasStagedExtents() || basis.viewport.ownerWindowToken() != instanceToken) {
                valid = false
            }
            if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                println("CJGUI_VIEWPORT_HANDOFF phase=chain viewport=${basis.viewport.viewStateIdentity()} " +
                    "generation=${basis.generation}:${basis.viewport.requestGeneration()} " +
                    "offset=${basis.offset}:${basis.viewport.offset()} " +
                    "staged=${basis.viewport.hasStagedExtents()} " +
                    "owner=${basis.viewport.ownerWindowToken()}:${instanceToken} valid=${valid}")
            }
        }
        return if (valid) { Some(nextBases) } else { None }
    }

    func shouldReplacePreparedWheel(request: CjguiWheelViewportRequest, keepsTransaction: () -> Bool): Bool {
        let viewport = request.after.viewport
        let requested = request.after.offset
        if (requested == request.before.offset || request.after.generation != viewport.requestGeneration() ||
            keepsTransaction() ||
            viewport.originStagePending() || viewport.stagedOriginNavigation() || viewport.pendingOriginAnchor().isSome()) {
            return false
        }
        let accepted = viewport.acceptedOffset()
        let projected = viewport.projectedOffset()
        if (requested < request.before.offset) {
            return projected > accepted && projected > requested
        }
        return projected < accepted && projected < requested
    }

    func clearWheelBindings(): Unit { acceptedWheelBindings.clear() }
    func resetWheelTrace(): Unit { wheelBindingTraceCount = 0 }
    func hasWheelBinding(nodeId: Int64): Bool { return acceptedWheelBindings.contains(nodeId) }

    func clearPreciseRemainder(nodeId: Int64): Unit {
        if (let Some(binding) <- acceptedWheelBindings.get(nodeId)) {
            binding.clearPreciseRemainder()
        }
    }

    func bindingBirth(nodeId: Int64): Int64 {
        return match (acceptedWheelBindings.get(nodeId)) {
            case Some(value) => value.bornProjectionVersion
            case None => 0
        }
    }

    func acceptedBindingAt(index: Int64): CjguiComposableUiScrollBindingRecord {
        return acceptedScrollBindings[index]
    }

    func clearAcceptedActivities(): Unit {
        acceptedScrollBindings = ArrayList<CjguiComposableUiScrollBindingRecord>()
    }

    func stopActivityForNode(node: CjguiComposableUiLayoutNode): Unit {
        for (record in acceptedScrollBindings) {
            if (record.nodeId == node.nodeId && record.resourceId == node.resourceId &&
                record.nodeKind == node.nodeKind) {
                record.viewport.stopInertialScroll()
            }
        }
    }

    private func wheelEligible(node: CjguiComposableUiLayoutNode): Bool {
        return node.isEnabled && (node.style.wheelScrollable || node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA)
    }

    private func wheelBindingIdentity(node: CjguiComposableUiLayoutNode): String {
        let viewportIdentity = match (node.scrollViewport) {
            case Some(viewport) => viewport.viewStateIdentity()
            case None => 0
        }
        return "${node.nodeId}:" + cjguiWindowNativeSemanticBindingKey(node) +
            ":${node.inputScopeId.size}:${node.inputScopeId}" +
            ":${node.layerId.size}:${node.layerId}:${node.layerKind.size}:${node.layerKind}" +
            ":${node.semanticRole}:${node.semanticParentKey.size}:${node.semanticParentKey}" +
            ":${node.scrollViewport.isSome()}:${viewportIdentity}"
    }

    func candidateWheelBindingsMatchAccepted(scene: CjguiComposableUiScene): Bool {
        var count: Int64 = 0
        for (node in scene.nodes()) {
            if (!wheelEligible(node)) { continue }
            count += 1
            let binding = match (acceptedWheelBindings.get(node.nodeId)) {
                case Some(value) => value
                case None => return false
            }
            if (binding.identity != wheelBindingIdentity(node)) { return false }
        }
        return count == acceptedWheelBindings.size
    }

    func publishAcceptedWheelBindings(scene: CjguiComposableUiScene): Unit {
        let bindings = HashMap<Int64, CjguiAcceptedWheelBinding>()
        for (node in scene.nodes()) {
            if (!wheelEligible(node)) { continue }
            let identity = wheelBindingIdentity(node)
            let binding = match (acceptedWheelBindings.get(node.nodeId)) {
                case Some(prior) => if (prior.identity == identity) {
                    prior
                } else { CjguiAcceptedWheelBinding(identity, scene.version) }
                case None => CjguiAcceptedWheelBinding(identity, scene.version)
            }
            bindings.add(node.nodeId, binding)
        }
        acceptedWheelBindings = bindings
    }

    func resolveAcceptedWheelTarget(event: InternalRendererPumpResult,
        payloadValid: Bool, nativeInputScene: CjguiComposableUiScene, sceneWriteTraceEnabled: Bool): CjguiComposableUiLayoutNode {
        let node = nativeInputScene.nodeForId(Int64(event.nodeId))
        // A wheel over ordinary content (a row, label, or button) still belongs
        // to the scroll area that clips it. Validate that enclosing viewport's
        // accepted binding, but keep the EVENT node as the routing target so the
        // pointer keeps addressing what it really hit.
        var bindingOwner = node
        var binding = acceptedWheelBindings.get(node.nodeId)
        if (!wheelEligible(node)) {
            for (ancestor in cjguiWindowViewportAncestorsInScene(nativeInputScene, node)) {
                if (!wheelEligible(ancestor)) { continue }
                if (let Some(value) <- acceptedWheelBindings.get(ancestor.nodeId)) {
                    bindingOwner = ancestor
                    binding = Some(value)
                    break
                }
            }
        }
        let birth = match (binding) {
            case Some(value) => value.bornProjectionVersion
            case None => 0
        }
        let projection = Int64(event.projectionVersion)
        let reason = if (!payloadValid) { "invalid_payload" } else if (!nativeInputScene.isValid()) {
            "invalid_scene"
        } else if (event.nodeId == 0u64 || node.nodeId != Int64(event.nodeId) ||
            node.resourceId != event.resourceId || node.nodeKind != Int64(event.nodeKind)) {
            "target_mismatch"
        } else if (!wheelEligible(bindingOwner) || binding.isNone()) { "ineligible" } else if (
            match (binding) { case Some(value) => value.identity != wheelBindingIdentity(bindingOwner); case None => true }) {
            "identity_mismatch"
        } else if (birth <= 0 || projection < birth || projection > nativeInputScene.version) {
            "outside_continuous_binding"
        } else { "accepted" }
        if (sceneWriteTraceEnabled && wheelBindingTraceCount < 64) {
            wheelBindingTraceCount += 1
            println("CJGUI_WHEEL_ADMISSION node=${event.nodeId} P=${event.projectionVersion} " +
                "A=${nativeInputScene.version} birth=${birth} parsed=${payloadValid} " +
                "eligible=${wheelEligible(node)} resource=${event.resourceId}/${node.resourceId} " +
                "kind=${event.nodeKind}/${node.nodeKind} reason=${reason}")
        }
        return if (reason == "accepted") { node } else { CjguiComposableUiLayoutNode.missing() }
    }

    func consumeWheelLifecycle(event: InternalRendererPumpResult, target: CjguiComposableUiLayoutNode,
        payload: CjguiWindowWheelPayload, wantsWheelDelta: Bool, requests: CjguiWindowWheelBatch,
        refreshRequestEpoch: Int64, traceInputLink: (String, String) -> Unit): Bool {
        // Zero-y lifecycle packets are observable only by an opted-in
        // consumer. They cannot activate the legacy next/previous step.
        if (!payload.isWheel || target.nodeId != Int64(event.nodeId) || payload.text.size != 0 || wantsWheelDelta) {
            return false
        }
        let wheel = match (payload.delta) { case Some(value) => value; case None => return false }
        if (wheel.beginsGesture() || wheel.isTerminal()) { clearPreciseRemainder(target.nodeId) }
        if (payload.ordinary) {
            if (let Some(viewport) <- target.scrollViewport) {
                if (requests.recordLifecycle(viewport, event, wheel) && wheelEndRefreshTrace) {
                    traceInputLink("wheel_end", "raw=${event.traceRawId} " +
                        "epoch=${refreshRequestEpoch} viewport=${viewport.viewStateIdentity()} " +
                        "phase=${wheel.phase} momentum=${wheel.momentumPhase}")
                }
            }
        }
        return true
    }

    func beginWheelDispatch(event: InternalRendererPumpResult, scene: CjguiComposableUiScene,
        root: CjguiComposableUiNode, target: CjguiComposableUiLayoutNode, payload: CjguiWindowWheelPayload,
        gestureBindingReady: Bool, wantsWheelDelta: Bool, requests: CjguiWindowWheelBatch): CjguiWindowWheelDispatch {
        let viewport: ?CjguiComposableUiScrollViewport = if (payload.isWheel) { target.scrollViewport } else { None }
        let before = CjguiWindowWheelPosition(viewport)
        let canScroll = gestureBindingReady && payload.isWheel && !wantsWheelDelta && target.nodeId == Int64(event.nodeId)
        // A virtual list owns its wheel until its callback has a chance to
        // consume it. Sending it to an ancestor first moves both containers.
        let virtualState: ?CjguiComposableUiVirtualListState = if (canScroll && viewport.isNone()) {
            if (let Some(declaration) <- cjguiWindowDeclaredNodeForId(root, target.nodeId)) {
                declaration.virtualListState()
            } else { None }
        } else { None }
        let virtualOffsetBefore = if (let Some(state) <- virtualState) { state.boundedWheelOffset() } else { 0 }
        let applied = canScroll && virtualState.isNone() &&
            applyViewportScrollStep(scene, target, payload.text, payload.delta, requests)
        let after = CjguiWindowWheelPosition(viewport)
        let consumedDragFraction = if (let Some(value) <- viewport) {
            if (event.bindingEpoch != 0u64 && canScroll && hasWheelBinding(target.nodeId)) {
                if (let Some(delta) <- payload.delta) {
                    delta.isPrecise && before.requested == after.requested && before.generation == after.generation &&
                        after.requested == after.accepted &&
                        ((delta.deltaY < 0.0 && after.requested < value.maximumOffset()) ||
                         (delta.deltaY > 0.0 && after.requested > value.minimumOffset()))
                } else { false }
            } else { false }
        } else { false }
        return CjguiWindowWheelDispatch(viewport, before, after, applied, consumedDragFraction,
            virtualState, virtualOffsetBefore)
    }

    func finishWheelDispatch(scene: CjguiComposableUiScene, target: CjguiComposableUiLayoutNode,
        payload: CjguiWindowWheelPayload, dispatch: CjguiWindowWheelDispatch, requests: CjguiWindowWheelBatch): Bool {
        if (dispatch.virtualWheelUnconsumed()) {
            return applyViewportScrollStep(scene, target, payload.text, payload.delta, requests)
        }
        return dispatch.applied
    }

    func applyScrollbarKeyboardStep(viewport: CjguiComposableUiScrollViewport, key: String): Bool {
        let page = if (viewport.viewportExtent() > 0) { viewport.viewportExtent() } else { 40 }
        if (key == "up" || key == "left") { return viewport.scrollBy(-40) }
        if (key == "down" || key == "right") { return viewport.scrollBy(40) }
        if (key == "pageUp") { return viewport.scrollBy(-page) }
        if (key == "pageDown") { return viewport.scrollBy(page) }
        return false
    }

    /// One real wheel displacement, or one continuous touch displacement,
    /// against the shared viewport. Precise wheel deltas retain logical pixels;
    /// coarse/legacy wheel intents retain their half-viewport step. "by:<delta>" carries a
    /// logical-pixel displacement from the platform touch chain; anything else is
    /// the classic next/previous half-viewport step. Both go through the SAME
    /// viewport state: no second offset, no layout-coordinate writes.
    /// One wheel displacement against the innermost viewport, then against its
    /// enclosing scroll viewports with only the displacement the inner one could
    /// NOT use. A pointer over a nested list must still reach document content
    /// once that list is at its edge, without the same delta being applied
    /// twice. The ancestor order comes from the accepted clip chain that reveal
    /// already uses, so this adds no parallel tree.
    private func applyViewportScrollStep(nativeInputScene: CjguiComposableUiScene, node: CjguiComposableUiLayoutNode,
        direction: String, wheel: ?CjguiComposableUiWheelDelta, fallbackRequests: CjguiWindowWheelBatch): Bool {
        if (let Some(viewport) <- node.scrollViewport) {
            let preciseState: ?CjguiPreciseWheelState = match (acceptedWheelBindings.get(node.nodeId)) {
                case Some(binding) => Some(binding.preciseState())
                case None => None
            }
            let step = cjguiApplyWheelToViewport(viewport, direction, wheel, preciseState)
            // Hand off first: an inner viewport that moved partway to its edge
            // must not short-circuit the remainder owed to its ancestors.
            return cjguiRouteWheelStep(step,
                { coarseDirection, remainingPrecise, remainingPixels =>
                    applyWheelRemainderToAncestors(nativeInputScene, node, coarseDirection, remainingPrecise,
                        remainingPixels, fallbackRequests)
                })
        }
        // The pointer hit ordinary content (a row, label, or button) that a
        // scroll area clips. Nothing at that node owns a viewport, so the whole
        // displacement starts at its enclosing viewports instead of being
        // discarded.
        var coarseDirection = ""
        var remainingPrecise: Float64 = 0.0
        var remainingPixels: Int64 = 0
        if (let Some(delta) <- wheel) {
            if (delta.isPrecise) {
                remainingPrecise = delta.deltaY
            } else {
                coarseDirection = direction
            }
        } else if (direction.startsWith("by:")) {
            var requested: Int64 = 0
            try {
                requested = Int64.parse(direction[3..])
            } catch (_: IllegalArgumentException) {
                return false
            }
            remainingPixels = requested
        } else {
            return false
        }
        if (coarseDirection.size == 0 && cjguiWheelPreciseExhausted(remainingPrecise) &&
            remainingPixels == 0) {
            return false
        }
        return applyWheelRemainderToAncestors(nativeInputScene, node, coarseDirection, remainingPrecise,
            remainingPixels, fallbackRequests)
    }

    /// Spends a wheel/touch displacement that no inner viewport consumed across
    /// the enclosing scroll viewports, innermost first. Each ancestor sees only
    /// what the previous one did not use, so one gesture can never be applied
    /// twice.
    private func applyWheelRemainderToAncestors(nativeInputScene: CjguiComposableUiScene, node: CjguiComposableUiLayoutNode,
        coarseDirection: String, remainingPrecise: Float64, remainingPixels: Int64,
        fallbackRequests: CjguiWindowWheelBatch): Bool {
        let ancestors = ArrayList<CjguiComposableUiScrollViewport>()
        let ancestorIds = ArrayList<Int64>()
        let offsetsBefore = ArrayList<Int64>()
        let generationsBefore = ArrayList<Int64>()
        for (ancestor in cjguiWindowViewportAncestorsInScene(nativeInputScene, node)) {
            if (!ancestor.isEnabled) { continue }
            let ancestorViewport = match (ancestor.scrollViewport) {
                case Some(value) => value
                case None => continue
            }
            ancestorViewport.stopInertialScroll()
            ancestors.add(ancestorViewport)
            ancestorIds.add(ancestor.nodeId)
            offsetsBefore.add(ancestorViewport.offset())
            generationsBefore.add(ancestorViewport.requestGeneration())
        }
        let (ancestorMoved, _, _) = cjguiApplyWheelRemainder(ancestors, coarseDirection,
            remainingPrecise, remainingPixels,
            { index, viewport, forwarded =>
                let state: ?CjguiPreciseWheelState = match (acceptedWheelBindings.get(ancestorIds[index])) {
                    case Some(binding) => Some(binding.preciseState())
                    case None => None
                }
                cjguiPreciseWheelAncestorStep(viewport, forwarded, state)
            })
        var ancestorIndex = 0
        while (ancestorIndex < ancestors.size) {
            let ancestorViewport = ancestors[ancestorIndex]
            if (ancestorViewport.requestGeneration() != generationsBefore[ancestorIndex]) {
                fallbackRequests.recordRequest(CjguiWheelViewportRequest(ancestorViewport,
                    generationsBefore[ancestorIndex], offsetsBefore[ancestorIndex],
                    ancestorViewport.requestGeneration(), ancestorViewport.offset()))
            }
            ancestorIndex += 1
        }
        return ancestorMoved
    }

    func configureScrollPhysics(policy: ?CjguiComposableUiScrollPhysicsPolicy): String {
        let declared = match (policy) {
            case Some(value) => value
            case None => CjguiComposableUiScrollPhysicsPolicy.PlatformDefault
        }
        if (!this.scrollPhysicsSupported(declared)) {
            return "scroll_physics_unsupported_${scrollPhysicsToken(declared)}"
        }
        scrollPhysicsDeclaration = policy
        effectiveScrollPhysics = declared
        for (record in acceptedScrollBindings) {
            record.viewport.setScrollPhysicsPolicy(declared)
        }
        match (declared) {
            case CjguiComposableUiScrollPhysicsPolicy.PlatformDefault => this.stopWindowActivities()
            case CjguiComposableUiScrollPhysicsPolicy.ExperimentalExponential => ()
        }
        return ""
    }

    func scrollPhysicsInfo(): CjguiComposableUiScrollPhysicsInfo {
        let declared = scrollPhysicsDeclaration
        let declaredText = match (declared) {
            case Some(value) => scrollPhysicsToken(value)
            case None => "unset"
        }
        let specification = "units: logical px (viewport), px/ms (velocity), ms (time); " +
            "model: fixed exponential decay v(t)=v0*e^(-t/tau); tau=${CjguiComposableUiScrollViewport.inertialDecayTauMs}ms; " +
            "stop_threshold=${CjguiComposableUiScrollViewport.inertialStopVelocityPxPerMs}px/ms; " +
            "cutoff: T=min(${CjguiComposableUiScrollViewport.inertialMaxDurationMs}ms, tau*ln(|v0|/threshold)); " +
            "stability: experimental"
        let support = match (effectiveScrollPhysics) {
            case CjguiComposableUiScrollPhysicsPolicy.PlatformDefault => "platform_default"
            case CjguiComposableUiScrollPhysicsPolicy.ExperimentalExponential => "supported"
        }
        return CjguiComposableUiScrollPhysicsInfo(declaredText, scrollPhysicsToken(effectiveScrollPhysics),
            support, specification)
    }

    func acceptedScrollBindingCount(): Int64 {
        return Int64(acceptedScrollBindings.size)
    }

    func hasActiveWindowActivities(): Bool {
        for (record in acceptedScrollBindings) {
            if (record.viewport.isInertialScrollActive()) {
                return true
            }
        }
        return false
    }

    func stepWindowActivities(now: MonoTime): CjguiComposableUiActivityStep {
        var changed = false
        var active = false
        for (record in acceptedScrollBindings) {
            let step = record.viewport.stepInertialScroll(now)
            changed = changed || step.changed
            active = active || step.active
        }
        return CjguiComposableUiActivityStep(changed, active)
    }

    func stopWindowActivities(): Unit {
        for (record in acceptedScrollBindings) {
            record.viewport.stopInertialScroll()
        }
    }

    func takeOverScrollActivity(viewport: CjguiComposableUiScrollViewport): Unit {
        viewport.stopInertialScroll()
    }

    /// 接受一次 accepted 场景后重建滚动绑定注册表：
    ///  - 绑定消失（隐藏页/移除）或改变（换绑/ABA/换节点）→ 终结该活动；
    ///  - 绑定不变 → 活动继续（自身滚动接受新帧不会杀掉活动）；
    ///  - 同一 viewport 被两个独立 scrollArea 使用时拒绝歧义绑定。
    func reconcileScrollActivitiesAfterAcceptance(nativeInputScene: CjguiComposableUiScene, instanceToken: Int64,
        bindingEpoch: (CjguiComposableUiLayoutNode) -> UInt64, reportRejection: (String) -> Unit): Unit {
        let previous = acceptedScrollBindings
        let next = ArrayList<CjguiComposableUiScrollBindingRecord>()
        var ambiguous = false
        for (node in nativeInputScene.nodes()) {
            let viewport = match (node.scrollViewport) {
                case Some(value) => value
                case None => continue
            }
            if (viewport.ownerWindowToken() != instanceToken) {
                continue
            }
            let identity = viewport.viewStateIdentity()
            var duplicate = false
            for (record in next) {
                if (record.viewportIdentity == identity) {
                    duplicate = true
                }
            }
            if (duplicate) {
                // 同一 mutable viewport 被两个独立 scrollArea 绑定：拒绝歧义，
                // 不能靠重复 step 解决（重复 step 会把同一活动推进两次）。
                ambiguous = true
                continue
            }
            next.add(CjguiComposableUiScrollBindingRecord(viewport, identity, node.nodeId,
                node.resourceId, node.nodeKind, bindingEpoch(node)))
        }
        if (ambiguous) {
            reportRejection("scroll_activity_ambiguous_viewport")
        }
        for (record in previous) {
            var kept = false
            for (candidate in next) {
                if (candidate.sameBinding(record)) {
                    kept = true
                }
            }
            if (!kept) {
                record.viewport.stopInertialScroll()
            }
        }
        for (record in next) {
            record.viewport.setScrollPhysicsPolicy(effectiveScrollPhysics)
        }
        acceptedScrollBindings = next
    }

    private func scrollPhysicsSupported(policy: CjguiComposableUiScrollPhysicsPolicy): Bool {
        // 共同核心在两种声明下都可用（默认不合成，实验走有界指数衰减）。
        // 平台后端是否真的执行是另一层事实，由 scrollPhysicsInfo().support 公布。
        return match (policy) {
            case CjguiComposableUiScrollPhysicsPolicy.PlatformDefault => true
            case CjguiComposableUiScrollPhysicsPolicy.ExperimentalExponential => true
        }
    }

    private func scrollPhysicsToken(policy: CjguiComposableUiScrollPhysicsPolicy): String {
        return match (policy) {
            case CjguiComposableUiScrollPhysicsPolicy.PlatformDefault => "platform_default"
            case CjguiComposableUiScrollPhysicsPolicy.ExperimentalExponential => "experimental_exponential"
        }
    }

    func revealAcceptedNodeIfNeeded(scene: CjguiComposableUiScene, nodeId: Int64): Bool {
        let target = scene.nodeForId(nodeId)
        if (target.nodeId != nodeId || target.bounds.height <= 0) {
            return false
        }
        let geometry = match (scene.visualGeometryForId(nodeId)) {
            case Some(value) => value
            case None => return false
        }
        // The target is deliberately UNCLIPPED: a fully hidden field still
        // carries the information needed to reveal it. Each clip below is
        // mapped with its creator's accepted translation, not the target's.
        let visualTarget = geometry.visualBounds(target.bounds)
        let constraints = target.clipConstraints()
        if (geometry.clipCount() != constraints.size) { return false }
        let ancestors = cjguiWindowViewportAncestorsInScene(scene, target)
        let clipIndices = ArrayList<Int64>()
        let acceptedOffsets = ArrayList<Int64>()
        let requestedOffsets = ArrayList<Int64>()
        let maximumOffsets = ArrayList<Int64>()
        for (container in ancestors) {
            if (let Some(viewport) <- container.scrollViewport) {
                var clipIndex: Int64 = 0
                while (clipIndex < constraints.size &&
                    constraints[clipIndex].ownerIdentity != container.identityKey) {
                    clipIndex += 1
                }
                if (clipIndex >= constraints.size) { return false }
                clipIndices.add(clipIndex)
                acceptedOffsets.add(viewport.acceptedOffset())
                requestedOffsets.add(viewport.offset())
                maximumOffsets.add(viewport.maximumOffset())
            }
        }
        let clips = ArrayList<CjguiComposableUiRevealClip>()
        var clipIndex: Int64 = 0
        while (clipIndex < constraints.size) {
            var movingScrolls: Int64 = 0
            for (viewportClipIndex in clipIndices) {
                if (viewportClipIndex >= clipIndex) { movingScrolls += 1 }
            }
            clips.add(CjguiComposableUiRevealClip(geometry.visualClipAt(constraints, clipIndex),
                movingScrolls - 1))
            clipIndex += 1
        }
        let plan = CjguiComposableUiRevealPlanner.plan(visualTarget, clips, acceptedOffsets,
            maximumOffsets, preferredOffsets: Some(requestedOffsets))
        if (!plan.isReachable()) { return false }
        var revealed = false
        var index: Int64 = 0
        while (index < ancestors.size) {
            let container = ancestors[index]
            if (let Some(viewport) <- container.scrollViewport) {
                // A feasible plan can return the accepted offset to cancel an
                // incompatible request that has not committed yet.
                if (plan.offsets[index] != viewport.offset()) {
                    // H2：显式 reveal 接管该视口的惯性活动——reveal 的目标是
                    // 从 accepted 事实算出来的，不会被尚未接受的惯性目标带跑。
                    viewport.stopInertialScroll()
                    let _ = viewport.requestOffset(plan.offsets[index])
                }
                if (viewport.offset() != viewport.acceptedOffset()) { revealed = true }
            }
            index += 1
        }
        return revealed
    }


    func freezeFocusedScrollOffsets(previous: CjguiComposableUiScene,
        next: CjguiComposableUiScene, focusedNodeId: Int64, instanceToken: Int64): ?ArrayList<(CjguiComposableUiScrollViewport, Int64)> {
        if (focusedNodeId < 0) { return None }
        let prior = previous.nodeForId(focusedNodeId)
        let current = next.nodeForId(focusedNodeId)
        if (prior.nodeId != focusedNodeId || current.nodeId != prior.nodeId ||
            current.resourceId != prior.resourceId || current.nodeKind != prior.nodeKind) { return None }
        let before = cjguiWindowViewportAncestorsInScene(previous, prior)
        let after = cjguiWindowViewportAncestorsInScene(next, current)
        if (before.size == 0 || before.size != after.size) { return None }
        let offsets = ArrayList<(CjguiComposableUiScrollViewport, Int64)>()
        var index: Int64 = 0
        while (index < before.size) {
            let old = before[index]
            let value = after[index]
            let oldViewport = old.scrollViewport.getOrThrow()
            let viewport = value.scrollViewport.getOrThrow()
            if (old.identityKey != value.identityKey || old.resourceId != value.resourceId ||
                oldViewport.viewStateIdentity() != viewport.viewStateIdentity() ||
                viewport.ownerWindowToken() != instanceToken || viewport.acceptedOffset() < 0) { return None }
            offsets.add((viewport, viewport.acceptedOffset()))
            index += 1
        }
        return Some(offsets)
    }


    func focusMovedOnlyByAcceptedScroll(prior: CjguiComposableUiLayoutNode,
        current: CjguiComposableUiLayoutNode,
        offsets: ?ArrayList<(CjguiComposableUiScrollViewport, Int64)>): Bool {
        let frozen = match (offsets) { case Some(value) => value; case None => return false }
        if (prior.bounds.x != current.bounds.x || prior.bounds.width != current.bounds.width ||
            prior.bounds.height != current.bounds.height) { return false }
        var delta: Int64 = 0
        for ((viewport, before) in frozen) {
            let after = viewport.acceptedOffset()
            if (after < 0) { return false }
            let step = after - before
            if ((step > 0 && delta > Int64.Max - step) ||
                (step < 0 && delta < Int64.Min - step)) { return false }
            delta += step
        }
        if (delta == 0 || (delta > 0 && current.bounds.y > Int64.Max - delta) ||
            (delta < 0 && current.bounds.y < Int64.Min - delta)) { return false }
        return prior.bounds.y == current.bounds.y + delta
    }

}
