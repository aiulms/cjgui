package cjgui

import std.collection.*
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

/// Routes accepted wheel intents and owns the precise remainder and activity
/// registration for each accepted binding. Scene versions are supplied by the
/// window at the point of each admission or publication.
class CjguiWindowScrollState {
    private var acceptedWheelBindings = HashMap<Int64, CjguiAcceptedWheelBinding>()
    private var wheelBindingTraceCount: Int64 = 0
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
    func applyViewportScrollStep(nativeInputScene: CjguiComposableUiScene, node: CjguiComposableUiLayoutNode, direction: String,
        wheel: ?CjguiComposableUiWheelDelta, fallbackRequests: ArrayList<CjguiWheelViewportRequest>): Bool {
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
        fallbackRequests: ArrayList<CjguiWheelViewportRequest>): Bool {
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
                fallbackRequests.add(CjguiWheelViewportRequest(ancestorViewport,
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
}
