package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.math.*

/// Tracks paint bindings and transform samples for the scene being staged.
/// The window alone decides when native presentation accepts or rejects them.
class CjguiWindowInteractionPaint {
    private var acceptedAnimationBindingTable: HashMap<String, CjguiComposableUiAnimationBinding> =
        HashMap<String, CjguiComposableUiAnimationBinding>()
    private var stagedAnimationBindingTable: HashMap<String, CjguiComposableUiAnimationBinding> =
        HashMap<String, CjguiComposableUiAnimationBinding>()
    private var acceptedEffectGroupBindingTable: HashMap<String, CjguiComposableUiAnimationBinding> =
        HashMap<String, CjguiComposableUiAnimationBinding>()
    private var stagedEffectGroupBindingTable: HashMap<String, CjguiComposableUiAnimationBinding> =
        HashMap<String, CjguiComposableUiAnimationBinding>()
    private var stagedInteractionColorTargets: HashMap<String, CjguiComposableUiPaintColorSet> =
        HashMap<String, CjguiComposableUiPaintColorSet>()
    private var stagedPositionSamples: HashMap<String, CjguiComposableUiPositionSample> =
        HashMap<String, CjguiComposableUiPositionSample>()
    private var stagedPositionRevision: Int64 = 0
    private var stagedPositionOriginRebases: HashMap<String, CjguiComposableUiPositionOriginRebase> =
        HashMap<String, CjguiComposableUiPositionOriginRebase>()
    private var originRebaseCandidateOpen: Bool = false
    private var originRebaseCandidateResizeVersion: Int64 = -1
    private var originRebaseCandidateFailure: String = "none"
    private var stagedPaintRevision: Int64 = 0
    private var exposedPositionMotionKeys: ArrayList<String> = ArrayList<String>()
    private var exposedPositionMotionBindings: HashMap<String, CjguiComposableUiAnimationBinding> =
        HashMap<String, CjguiComposableUiAnimationBinding>()
    private var positionRequestCounter: Int64 = 0
    private var positionRequestRevisions: HashMap<String, Int64> = HashMap<String, Int64>()
    private var positionRequestModes: HashMap<String, String> = HashMap<String, String>()
    private var stagedPositionRequestRevisions: HashMap<String, Int64> = HashMap<String, Int64>()
    private var acceptedPositionRequestRevisions: HashMap<String, Int64> = HashMap<String, Int64>()
    private var positionLastFailure: HashMap<String, String> = HashMap<String, String>()

    func acceptedBinding(identityKey: String): ?CjguiComposableUiAnimationBinding {
        return acceptedAnimationBindingTable.get(identityKey)
    }
    func acceptedEffectBinding(identityKey: String): ?CjguiComposableUiAnimationBinding {
        return acceptedEffectGroupBindingTable.get(identityKey)
    }
    func reconcileDriverBindings(animationDriver: CjguiComposableUiAnimationDriver): Unit {
        animationDriver.reconcileAccepted(acceptedAnimationBindingTable)
    }
    func rebaseFor(identityKey: String): ?CjguiComposableUiPositionOriginRebase {
        return stagedPositionOriginRebases.get(identityKey)
    }
    func rebaseCount(): Int64 { return stagedPositionOriginRebases.size }
    func requestRevision(identityKey: String): Int64 { return positionRequestRevisions.get(identityKey) ?? 0 }
    func closeRebaseCandidate(): Unit { originRebaseCandidateOpen = false }
    func hasStagedPositions(): Bool { return stagedPositionSamples.size > 0 }

    func positionTargetsGeometryAllowedInScene(scene: CjguiComposableUiScene,
        animationDriver: CjguiComposableUiAnimationDriver,
        replacements: HashMap<String, CjguiComposableUiPositionValue>,
        originRebased!: Bool = false, clearing!: ?HashSet<String> = None): Bool {
        let bindings = if (originRebased) { stagedAnimationBindingTable } else { acceptedAnimationBindingTable }
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        for (node in scene.nodes()) {
            var target = CjguiComposableUiPositionValue(node.declaredStyle.translateX,
                node.declaredStyle.translateY)
            let restoring = match (clearing) {
                case Some(keys) => keys.contains(node.identityKey)
                case None => false
            }
            if (let Some(replacement) <- replacements.get(node.identityKey)) {
                if (let Some(binding) <- bindings.get(node.identityKey)) {
                    if (originRebased) {
                        if (let Some(accepted) <- acceptedAnimationBindingTable.get(node.identityKey)) {
                            if (!accepted.matches(binding)) { return false }
                        } else {
                            return false
                        }
                    }
                    target = replacement
                } else {
                    return false
                }
            } else if (!restoring) {
                if (let Some(binding) <- bindings.get(node.identityKey)) {
                    if (animationDriver.positionSampleFor(node.identityKey, binding).isSome()) {
                        target = animationDriver.positionTargetFor(node.identityKey) ?? target
                    }
                }
            }
            if (originRebased) {
                if (let Some(rebase) <- stagedPositionOriginRebases.get(node.identityKey)) {
                    if (let Some(binding) <- bindings.get(node.identityKey)) {
                        if (rebase.ticket.binding.matches(binding)) {
                            target = CjguiComposableUiPositionValue(target.x + rebase.compensation.x,
                                target.y + rebase.compensation.y)
                        }
                    }
                }
            }
            nodes.add(node.withResolvedPaintStyle(cjguiComposableUiStyleWithTranslation(node.declaredStyle,
                target.x, target.y)))
        }
        return CjguiComposableUiScene(scene.version, scene.viewport, nodes).isValid()
    }

    /// Evaluate the entire effective target picture, using declarations as the
    /// base. The accepted picture's current intermediate samples are not target
    /// values and cannot establish the validity of another request.
    func positionTargetGeometryAllowedInScene(scene: CjguiComposableUiScene,
        animationDriver: CjguiComposableUiAnimationDriver, identityKey: String,
        replacement: ?CjguiComposableUiPositionValue, removing: Bool, originRebased!: Bool = false): Bool {
        let bindings = if (originRebased) { stagedAnimationBindingTable } else { acceptedAnimationBindingTable }
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        for (node in scene.nodes()) {
            var target = CjguiComposableUiPositionValue(node.declaredStyle.translateX,
                node.declaredStyle.translateY)
            if (let Some(binding) <- bindings.get(node.identityKey)) {
                if (node.identityKey == identityKey) {
                    // A staged scene may reuse a key for a new semantic
                    // incarnation. Keep this request on its accepted binding.
                    if (!removing) {
                        if (let Some(accepted) <- acceptedAnimationBindingTable.get(identityKey)) {
                            if (accepted.matches(binding)) { target = replacement ?? target }
                        }
                    }
                } else if (animationDriver.positionSampleFor(node.identityKey, binding).isSome()) {
                    target = animationDriver.positionTargetFor(node.identityKey) ?? target
                }
                if (originRebased) {
                    if (let Some(rebase) <- stagedPositionOriginRebases.get(node.identityKey)) {
                        if (rebase.ticket.binding.matches(binding)) {
                            target = CjguiComposableUiPositionValue(target.x + rebase.compensation.x,
                                target.y + rebase.compensation.y)
                        }
                    }
                }
            }
            nodes.add(node.withResolvedPaintStyle(cjguiComposableUiStyleWithTranslation(node.declaredStyle,
                target.x, target.y)))
        }
        return CjguiComposableUiScene(scene.version, scene.viewport, nodes).isValid()
    }

    func stageOriginRebase(ticket: CjguiComposableUiPositionOriginTicket, compensationX: Float64, compensationY: Float64,
        isWindowOpen: Bool, hasPendingPresent: Bool, windowSessionIdentity: String, acceptedVersion: Int64,
        animationDriver: CjguiComposableUiAnimationDriver): String {
        if (!isWindowOpen || !originRebaseCandidateOpen || hasPendingPresent) {
            return "candidate_required"
        }
        if (ticket.sessionIdentity != windowSessionIdentity || ticket.acceptedSceneVersion != acceptedVersion) {
            return "accepted_scene_stale"
        }
        if (ticket.geometryRevision != originRebaseCandidateResizeVersion) { return "geometry_stale" }
        let binding = match (acceptedAnimationBindingTable.get(ticket.identityKey)) {
            case Some(value) => value
            case None => return "binding_missing"
        }
        if (!ticket.binding.matches(binding)) { return "binding_stale" }
        if (ticket.requestRevision != (positionRequestRevisions.get(ticket.identityKey) ?? 0)) {
            return "request_stale"
        }
        let state = match (animationDriver.positionOriginStateFor(ticket.identityKey, binding)) {
            case Some(value) => value
            case None => return "channel_missing"
        }
        if (state.channelGeneration != ticket.channelGeneration || state.originRevision != ticket.originRevision) {
            return "origin_stale"
        }
        if (!cjguiAnimationIsFiniteScalar(compensationX) || !cjguiAnimationIsFiniteScalar(compensationY)) {
            return "compensation_invalid"
        }
        if (!animationDriver.canRebasePositionOrigin(ticket.identityKey, binding,
            CjguiComposableUiPositionValue(compensationX, compensationY))) { return "compensation_out_of_bounds" }
        let presented = animationDriver.positionAcceptedFor(ticket.identityKey) ?? CjguiComposableUiPositionValue(0.0, 0.0)
        let target = animationDriver.positionTargetFor(ticket.identityKey) ?? presented
        if (abs(presented.x + compensationX) > 1024.0 || abs(presented.y + compensationY) > 1024.0 ||
            abs(target.x + compensationX) > 1024.0 || abs(target.y + compensationY) > 1024.0) {
            return "compensation_out_of_bounds"
        }
        let rebase = CjguiComposableUiPositionOriginRebase(ticket,
            CjguiComposableUiPositionValue(compensationX, compensationY))
        if (let Some(previous) <- stagedPositionOriginRebases.get(ticket.identityKey)) {
            return if (previous.matches(rebase)) { "staged" } else { "candidate_conflict" }
        }
        let _ = stagedPositionOriginRebases.add(ticket.identityKey, rebase)
        return "staged"
    }

    func notePositionMotionRequest(identityKey: String, mode: String): Unit {
        positionRequestCounter += 1
        positionRequestRevisions.add(identityKey, positionRequestCounter)
        positionRequestModes.add(identityKey, mode)
    }

    func exposeTarget(identityKey: String, isWindowOpen: Bool): Bool {
        if (!isWindowOpen || identityKey.size == 0 || identityKey.size > 128) { return false }
        let binding = match (acceptedBinding(identityKey)) {
            case Some(value) => value
            case None => return false
        }
        for (key in exposedPositionMotionKeys) {
            if (key == identityKey) {
                exposedPositionMotionBindings.add(identityKey, binding)
                return true
            }
        }
        if (exposedPositionMotionKeys.size >= 32) { return false }
        exposedPositionMotionKeys.add(identityKey)
        exposedPositionMotionBindings.add(identityKey, binding)
        return true
    }

    private func positionMotionKeyIsExposed(identityKey: String): Bool {
        if (let Some(exposed) <- exposedPositionMotionBindings.get(identityKey)) {
            if (let Some(current) <- acceptedBinding(identityKey)) {
                return exposed.matches(current)
            }
        }
        return false
    }

    func positionMotionTargets(isWindowOpen: Bool, nativeInputScene: CjguiComposableUiScene): ArrayList<Int64> {
        let targets = ArrayList<Int64>()
        if (!isWindowOpen) { return targets }
        for (node in nativeInputScene.nodes()) {
            if (positionMotionKeyIsExposed(node.identityKey)) { targets.add(node.nodeId) }
        }
        return targets
    }

    func positionMotionRead(nodeId: Int64, isWindowOpen: Bool, nativeInputScene: CjguiComposableUiScene,
        windowSessionIdentity: String, submittedFrameIndex: Int64, animationDriver: CjguiComposableUiAnimationDriver):
        ?CjguiSharedOperationPositionMotionFact {
        if (!isWindowOpen || nodeId < 0) { return None }
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || !positionMotionKeyIsExposed(node.identityKey)) { return None }
        let binding = match (acceptedBinding(node.identityKey)) {
            case Some(value) => value
            case None => return None
        }
        let revision = positionRequestRevisions.get(node.identityKey) ?? 0
        let acceptedRevision = acceptedPositionRequestRevisions.get(node.identityKey) ?? 0
        let mode = positionRequestModes.get(node.identityKey) ?? "declaration"
        let target = animationDriver.positionTargetFor(node.identityKey) ??
            CjguiComposableUiPositionValue(node.declaredStyle.translateX, node.declaredStyle.translateY)
        let token = "${windowSessionIdentity}|${nativeInputScene.version}|" +
            "${binding.acceptedBindingEpoch}|${revision}|${node.nodeId}"
        return Some(CjguiSharedOperationPositionMotionFact(node.nodeId, node.resourceId, node.semanticId,
            windowSessionIdentity, token, revision, acceptedRevision, mode, target.x, target.y,
            node.style.translateX, node.style.translateY, node.declaredStyle.translateX,
            node.declaredStyle.translateY, nativeInputScene.version, submittedFrameIndex,
            animationDriver.isPositionActiveFor(node.identityKey),
            revision > acceptedRevision || animationDriver.isPositionActiveFor(node.identityKey) ||
                target.x != node.style.translateX || target.y != node.style.translateY,
            positionLastFailure.get(node.identityKey) ?? "none"))
    }

    private static func animationBindingFor(node: CjguiComposableUiLayoutNode,
        windowInstanceToken!: Int64 = 0, acceptedBindingEpoch!: Int64 = 0): CjguiComposableUiAnimationBinding {
        return CjguiComposableUiAnimationBinding(node.nodeId, resourceId: node.resourceId, nodeKind: node.nodeKind,
            actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, fieldId: node.fieldId,
            windowInstanceToken: windowInstanceToken, acceptedBindingEpoch: acceptedBindingEpoch)
    }

    private func stageAnimationBindings(scene: CjguiComposableUiScene, animationDriver: CjguiComposableUiAnimationDriver,
        candidateBindingEpoch: (CjguiComposableUiLayoutNode, Int64) -> UInt64): Unit {
        stagedPaintRevision = animationDriver.presentationRevision()
        let candidate = HashMap<String, CjguiComposableUiAnimationBinding>()
        let effectGroups = HashMap<String, CjguiComposableUiAnimationBinding>()
        for (node in scene.nodes()) {
            // The native AX binding and animation token use one semantic epoch.
            // In particular, incarnation-only changes retire the old animation.
            let epoch = Int64(candidateBindingEpoch(node, scene.version))
            let binding = CjguiWindowInteractionPaint.animationBindingFor(node,
                windowInstanceToken: animationDriver.windowInstanceToken(), acceptedBindingEpoch: epoch)
            candidate.add(node.identityKey, binding)
            if (node.style.effectGroup.isSome()) {
                effectGroups.add(node.identityKey, binding)
            }
        }
        stagedAnimationBindingTable = candidate
        stagedEffectGroupBindingTable = effectGroups
        for ((identityKey, rebase) in stagedPositionOriginRebases) {
            let matches = if (let Some(binding) <- candidate.get(identityKey)) {
                binding.matches(rebase.ticket.binding)
            } else { false }
            if (!matches) { originRebaseCandidateFailure = "origin_binding_stale" }
        }
        stagedInteractionColorTargets = HashMap<String, CjguiComposableUiPaintColorSet>()
        stagedPositionSamples = HashMap<String, CjguiComposableUiPositionSample>()
        stagedPositionRevision = animationDriver.positionRevision()
        stagedPositionRequestRevisions = HashMap<String, Int64>()
        for ((identityKey, revision) in positionRequestRevisions) {
            if (let Some(nextBinding) <- candidate.get(identityKey)) {
                if (let Some(previousBinding) <- acceptedAnimationBindingTable.get(identityKey)) {
                    if (nextBinding.matches(previousBinding)) {
                        stagedPositionRequestRevisions.add(identityKey, revision)
                    }
                }
            }
        }
    }

    /// Pixel equality alone cannot make a color-target change semantic-only:
    /// the current animation value can equal the former submitted pixels while
    /// the new declaration has a different normal target. That declaration
    /// must replace nativeInputScene before a later paint-only frame reads it.
    func stagedInteractionTargetsMatchAccepted(animationDriver: CjguiComposableUiAnimationDriver): Bool {
        for ((identityKey, target) in stagedInteractionColorTargets) {
            let binding = match (stagedAnimationBindingTable.get(identityKey)) {
                case Some(value) => value
                case None => return false
            }
            let acceptedTarget = match (animationDriver.paintColorTargetFor(identityKey, binding.nodeId,
                resourceId: binding.resourceId, nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)) {
                case Some(value) => value
                case None => return false
            }
            if (!CjguiComposableUiColorChannelAnimation.sameColor(target.background, acceptedTarget.background) ||
                !CjguiComposableUiColorChannelAnimation.sameColor(target.border, acceptedTarget.border) ||
                !CjguiComposableUiColorChannelAnimation.sameColor(target.textColor, acceptedTarget.textColor)) {
                return false
            }
        }
        return true
    }

    func stagedPositionRequestAlreadyVisible(nativeInputScene: CjguiComposableUiScene,
        animationDriver: CjguiComposableUiAnimationDriver): Bool {
        for ((identityKey, _) in stagedPositionRequestRevisions) {
            var found = false
            for (node in nativeInputScene.nodes()) {
                if (node.identityKey == identityKey) {
                    found = true
                    let target = animationDriver.positionTargetFor(identityKey) ??
                        CjguiComposableUiPositionValue(node.declaredStyle.translateX, node.declaredStyle.translateY)
                    if (node.style.translateX != target.x || node.style.translateY != target.y ||
                        animationDriver.isPositionActiveFor(identityKey)) { return false }
                }
            }
            if (!found) { return false }
        }
        return true
    }

    func commitStagedAnimationPaint(animationDriver: CjguiComposableUiAnimationDriver,
        positionPresented!: Bool = true): Unit {
        // The accepted picture contains the current presented value. New
        // targets can schedule from their active channels after this commit.
        let previousBindings = acceptedAnimationBindingTable
        acceptedAnimationBindingTable = stagedAnimationBindingTable
        acceptedEffectGroupBindingTable = stagedEffectGroupBindingTable
        retireAcceptedPositionMotionMetadata(previousBindings)
        if (animationDriver.boundCount() > 0) {
            animationDriver.reconcileAccepted(acceptedAnimationBindingTable)
            animationDriver.reconcileEffectGroupAccepted(acceptedEffectGroupBindingTable)
        }
        animationDriver.markPositionSamplesAccepted(stagedPositionSamples, stagedPositionRevision,
            originRebases: stagedPositionOriginRebases)
        animationDriver.markPresentationCommitted(revision: stagedPaintRevision)
        if (positionPresented) {
            for ((identityKey, revision) in stagedPositionRequestRevisions) {
                if (let Some(current) <- positionRequestRevisions.get(identityKey)) {
                    if (revision <= current) {
                        acceptedPositionRequestRevisions.add(identityKey, revision)
                        if (revision == current) { positionLastFailure.add(identityKey, "none") }
                    }
                }
            }
        }
        for ((identityKey, target) in stagedInteractionColorTargets) {
            if (let Some(binding) <- acceptedAnimationBindingTable.get(identityKey)) {
                let _ = animationDriver.syncInteractionPaint(identityKey, binding.nodeId, target,
                    spec: CjguiGeneratedMotionRegistry.interactionSpec(), resourceId: binding.resourceId,
                    nodeKind: binding.nodeKind, actionName: binding.actionName,
                    operationActionName: binding.operationActionName,
                    operationResourceId: binding.operationResourceId, fieldId: binding.fieldId,
                    acceptedBindingEpoch: binding.acceptedBindingEpoch)
            }
        }
        // A freshly settled baseline was already painted by this acceptance;
        // it must not request a redundant frame. Active retargets still tick.
        discardStagedAnimationPaint()
    }

    /// Metadata follows the accepted semantic binding, not a reusable string
    /// key. A rejected candidate never reaches this hook.
    private func retireAcceptedPositionMotionMetadata(
        previous: HashMap<String, CjguiComposableUiAnimationBinding>): Unit {
        let keptExposures = ArrayList<String>()
        let keptExposureBindings = HashMap<String, CjguiComposableUiAnimationBinding>()
        for (key in exposedPositionMotionKeys) {
            if (let Some(exposed) <- exposedPositionMotionBindings.get(key)) {
                if (let Some(current) <- acceptedAnimationBindingTable.get(key)) {
                    if (exposed.matches(current)) {
                        keptExposures.add(key)
                        keptExposureBindings.add(key, exposed)
                    }
                }
            }
        }
        exposedPositionMotionKeys = keptExposures
        exposedPositionMotionBindings = keptExposureBindings
        let keptRequests = HashMap<String, Int64>()
        let keptAccepted = HashMap<String, Int64>()
        let keptModes = HashMap<String, String>()
        let keptFailures = HashMap<String, String>()
        for ((key, revision) in positionRequestRevisions) {
            if (let Some(oldBinding) <- previous.get(key)) {
                if (let Some(current) <- acceptedAnimationBindingTable.get(key)) {
                    if (oldBinding.matches(current)) {
                        keptRequests.add(key, revision)
                        if (let Some(value) <- acceptedPositionRequestRevisions.get(key)) {
                            keptAccepted.add(key, value)
                        }
                        if (let Some(value) <- positionRequestModes.get(key)) { keptModes.add(key, value) }
                        if (let Some(value) <- positionLastFailure.get(key)) { keptFailures.add(key, value) }
                    }
                }
            }
        }
        positionRequestRevisions = keptRequests
        acceptedPositionRequestRevisions = keptAccepted
        positionRequestModes = keptModes
        positionLastFailure = keptFailures
    }

    func discardStagedAnimationPaint(): Unit {
        stagedAnimationBindingTable = HashMap<String, CjguiComposableUiAnimationBinding>()
        stagedEffectGroupBindingTable = HashMap<String, CjguiComposableUiAnimationBinding>()
        stagedInteractionColorTargets = HashMap<String, CjguiComposableUiPaintColorSet>()
        stagedPositionSamples = HashMap<String, CjguiComposableUiPositionSample>()
        stagedPositionOriginRebases = HashMap<String, CjguiComposableUiPositionOriginRebase>()
        originRebaseCandidateFailure = "none"
        stagedPositionRevision = 0
        stagedPaintRevision = 0
        stagedPositionRequestRevisions = HashMap<String, Int64>()
    }

    private func stagePositionSampleForPaint(node: CjguiComposableUiLayoutNode,
        binding: CjguiComposableUiAnimationBinding, animationDriver: CjguiComposableUiAnimationDriver): ?CjguiComposableUiPositionSample {
        if (let Some(position) <- animationDriver.positionSampleFor(node.identityKey, binding)) {
            var sample = position
            if (let Some(rebase) <- stagedPositionOriginRebases.get(node.identityKey)) {
                if (let Some(rebased) <- animationDriver.rebasePositionSample(position, rebase)) {
                    sample = rebased
                } else { originRebaseCandidateFailure = "origin_sample_stale" }
            }
            stagedPositionSamples.add(node.identityKey, sample)
            return Some(sample)
        }
        return None
    }

    /// 只按乘子缩放节点 paint 的 alpha（背景/边框/文字色，以及本节点 paint 的
    /// 全部相关 alpha：外阴影颜色与每个渐变 stop 的颜色），保留几何、排版、
    /// 内容与效果声明不变。乘子已在动效侧夹到 [0,1]，结果再夹一次，确保任何
    /// 弹簧过冲都不会把 alpha 推进非法域，也不会扩大命中区域。
    private static func applyPaintAlphaMultiplier(style: CjguiComposableUiStyle, multiplier: Float64,
        effectGroupOpacity: Float64): CjguiComposableUiStyle {
        if (multiplier >= 1.0) {
            let groupUnchanged = match (style.effectGroup) {
                case Some(group) => group.opacity == CjguiComposableUiAnimationDriver.clampUnit(effectGroupOpacity)
                case None => true
            }
            if (groupUnchanged) { return style }
        }
        let factor = CjguiComposableUiAnimationDriver.clampUnit(multiplier)
        let groupEffect: ?CjguiComposableUiEffectGroup = if (let Some(group) <- style.effectGroup) {
            Some(CjguiComposableUiEffectGroup(opacity: CjguiComposableUiAnimationDriver.clampUnit(effectGroupOpacity),
                blendMode: group.blendMode,
                mask: group.mask, backdropBlurRadiusPoints: group.backdropBlurRadiusPoints,
                backdropBlurFallback: group.backdropBlurFallback))
        } else {
            None
        }
        // The ONE paint-preserving copy entry (B, 2026-09-28): the opacity
        // multiplier scales paint only; displacement, wheel eligibility and
        // content alignment survive a fade exactly as declared.
        return cjguiComposableUiStyleWithPaint(style,
            CjguiWindowInteractionPaint.scalePaintAlpha(style.background, factor),
            CjguiWindowInteractionPaint.scalePaintAlpha(style.border, factor),
            CjguiWindowInteractionPaint.scalePaintAlpha(style.textColor, factor), style.borderWidth,
            if (let Some(value) <- style.shadow) {
                Some(CjguiWindowInteractionPaint.scaleShadowAlpha(value, factor))
            } else {
                None
            }, if (let Some(value) <- style.gradient) {
                Some(CjguiWindowInteractionPaint.scaleGradientAlpha(value, factor))
            } else {
                None
            }, groupEffect)
    }

    private static func scalePaintAlpha(color: CjguiComposableUiColor, factor: Float64): CjguiComposableUiColor {
        return CjguiComposableUiColor(color.red, color.green, color.blue,
            CjguiComposableUiAnimationDriver.clampUnit(color.alpha * factor))
    }

    /// 外阴影的颜色 alpha 属于本节点 paint：动态 opacity 必须同时缩放它，否则
    /// 节点本体变淡时阴影仍留在满强度（opacity=0 也不消失）。几何量不变。
    private static func scaleShadowAlpha(shadow: CjguiComposableUiShadowStyle, factor: Float64): CjguiComposableUiShadowStyle {
        return CjguiComposableUiShadowStyle(color: CjguiWindowInteractionPaint.scalePaintAlpha(shadow.color, factor),
            offsetX: shadow.offsetX, offsetY: shadow.offsetY, blurRadius: shadow.blurRadius, spread: shadow.spread)
    }

    /// 线性渐变的每个 stop 颜色 alpha 同样属于本节点 paint：逐 stop 缩放，几何、
    /// 坐标与位置不变。全透明 stop 仍是合法声明（绘制结果即底色）。
    private static func scaleGradientAlpha(gradient: CjguiComposableUiLinearGradient, factor: Float64): CjguiComposableUiLinearGradient {
        let stops = ArrayList<CjguiComposableUiGradientStop>()
        for (stop in gradient.stops) {
            stops.add(
                CjguiComposableUiGradientStop(position: stop.position,
                    color: CjguiWindowInteractionPaint.scalePaintAlpha(stop.color, factor)))
        }
        return CjguiComposableUiLinearGradient(startX: gradient.startX, startY: gradient.startY, endX: gradient.endX,
            endY: gradient.endY, stops: stops.toArray())
    }

    /// Read an accepted channel only when its window/epoch/content token still
    /// matches this candidate. New bindings and reduce-motion paint the target.
    private static func resolveInteractionPaintTransition(driver: CjguiComposableUiAnimationDriver,
        node: CjguiComposableUiLayoutNode, binding: CjguiComposableUiAnimationBinding,
        baseStyle: CjguiComposableUiStyle): CjguiComposableUiStyle {
        if (!CjguiWindowInteractionPaint.interactionStyleDeclaresPaint(node.interactionStyle)) {
            return baseStyle
        }
        if (driver.reduceMotion() || CjguiGeneratedMotionRegistry.interactionSpec().durationMs == 0) {
            return baseStyle
        }
        let presented = match (driver.paintColorFor(node.identityKey, node.nodeId, resourceId: node.resourceId,
            nodeKind: node.nodeKind, actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, fieldId: node.fieldId,
            acceptedBindingEpoch: binding.acceptedBindingEpoch)) {
            case Some(value) => value
            case None => return baseStyle
        }
        return CjguiWindowInteractionPaint.withResolvedPaintColors(baseStyle, presented)
    }

    /// 一个组件是否声明了任何 paint-only 交互状态颜色。没有声明的节点不需要颜色
    /// 过渡通道（其交互解析色恒等于样式本色），因此不为它建立绑定。
    static func interactionStyleDeclaresPaint(style: CjguiComposableUiInteractionStyle): Bool {
        return CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.normal) ||
            CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.hover) ||
            CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.pressed) ||
            CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.focused) ||
            CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.disabled) ||
            CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.selected) ||
            CjguiWindowInteractionPaint.paintStyleDeclaresColor(style.checked)
    }

    private static func paintStyleDeclaresColor(paint: CjguiComposableUiPaintStyle): Bool {
        return paint.background.isSome() || paint.border.isSome() || paint.textColor.isSome()
    }

    /// 用过渡后的三条 paint 颜色覆盖已解析样式，其余几何/排版/效果字段原样保留
    /// （同一 paint-preserving 入口，位移/滚轮资格/对齐不会在颜色过渡中丢失）。
    private static func withResolvedPaintColors(style: CjguiComposableUiStyle, colors: CjguiComposableUiPaintColorSet): CjguiComposableUiStyle {
        return cjguiComposableUiStyleWithPaint(style, colors.background, colors.border, colors.textColor,
            style.borderWidth, style.shadow, style.gradient, style.effectGroup)
    }

    func resolveScene(source: CjguiComposableUiScene, version: Int64,
        animationDriver: CjguiComposableUiAnimationDriver, deliveredPlatformAccentToken: String,
        reuseUnchangedScrollPaint: Bool, pressLease: ?CjguiComposableUiPressLease,
        candidateBindingEpoch: (CjguiComposableUiLayoutNode, Int64) -> UInt64,
        pressLeaseIsContinuous: (CjguiComposableUiPressLease, CjguiComposableUiScene) -> Bool,
        interactionStateFor: (CjguiComposableUiLayoutNode, Bool) -> Int64): CjguiComposableUiScene {
        stageAnimationBindings(source, animationDriver, candidateBindingEpoch)
        let effectiveVersion = if (version > 0) { version } else { source.version }
        var pressPaintAllowed = true
        var positionsPrepared = false
        if (let Some(lease) <- pressLease) {
            pressPaintAllowed = false
            if (lease.valid && !lease.ended) {
                // Resolve each position/rebase exactly once before inspecting
                // the candidate's final cumulative geometry and clip owners.
                // Ordinary paints with no live press keep the single-pass path.
                let geometryNodes = ArrayList<CjguiComposableUiLayoutNode>()
                for (node in source.nodes()) {
                    let binding = match (stagedAnimationBindingTable.get(node.identityKey)) {
                        case Some(value) => value
                        case None => CjguiWindowInteractionPaint.animationBindingFor(node)
                    }
                    let style = if (let Some(sample) <- stagePositionSampleForPaint(node, binding, animationDriver)) {
                        cjguiComposableUiStyleWithTranslation(node.declaredStyle, sample.value.x, sample.value.y)
                    } else { node.declaredStyle }
                    geometryNodes.add(node.withResolvedPaintStyle(style))
                }
                positionsPrepared = true
                let geometryScene = CjguiComposableUiScene(effectiveVersion, source.viewport, geometryNodes,
                    valid: source.isValid() && originRebaseCandidateFailure == "none")
                pressPaintAllowed = pressLeaseIsContinuous(lease, geometryScene)
            }
        }
        let resolved = ArrayList<CjguiComposableUiLayoutNode>()
        var changed = false
        let alphaBound = animationDriver.boundCount() > 0
        for (node in source.nodes()) {
            let interactionState = interactionStateFor(node, pressPaintAllowed)
            var baseStyle = node.interactionStyle.resolve(node.declaredStyle, interactionState)
            // The common control role guarantees a visible keyboard focus
            // even when an author supplied no focused paint. An explicit
            // focused border wins; geometry and owner identity stay intact.
            // Only leaf controls get the automatic keyboard-focus border.
            // Scroll/tree containers can own focus for navigation, but a ring
            // around their full viewport paints as a giant partial blue frame
            // once opaque content covers its upper portion.
            let defaultFocusBorder = node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_TAB ||
                node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_TREE_ROW ||
                node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_BUTTON ||
                node.semanticRole == CJGUI_COMPOSABLE_UI_SEMANTIC_CHECKBOX
            if ((interactionState & CjguiComposableUiInteractionState.FOCUSED) != 0 &&
                defaultFocusBorder &&
                node.interactionStyle.focused.border.isNone() &&
                node.interactionStyle.focused.borderWidth.isNone()) {
                let ring = match (cjguiComposableUiParseColorToken(deliveredPlatformAccentToken)) {
                    case Some(value) => value
                    case None => CjguiComposableUiColor(0.18, 0.45, 0.88, 1.0)
                }
                baseStyle = CjguiComposableUiInteractionStyle(focused: CjguiComposableUiPaintStyle(
                    border: Some(ring), borderWidth: Some(2))).resolve(baseStyle,
                    CjguiComposableUiInteractionState.FOCUSED)
            }
            let binding = match (stagedAnimationBindingTable.get(node.identityKey)) {
                case Some(value) => value
                case None => CjguiWindowInteractionPaint.animationBindingFor(node)
            }
            // Resolve without mutating a live channel. A new binding paints its
            // accepted baseline; an existing binding paints its current value.
            // Targets are published only after native accepted this scene.
            if (CjguiWindowInteractionPaint.interactionStyleDeclaresPaint(node.interactionStyle)) {
                stagedInteractionColorTargets.add(node.identityKey,
                    CjguiComposableUiPaintColorSet(baseStyle.background, baseStyle.border, baseStyle.textColor))
            }
            let transitionedStyle = CjguiWindowInteractionPaint.resolveInteractionPaintTransition(animationDriver, node,
                binding, baseStyle)
            // P2：把本窗的 paint alpha 乘子叠到已解析的交互样式上。乘子只来自
            // 动画通道；身份/代际不匹配时返回 1.0，因此旧绑定不会污染新节点，
            // 被拒候选也只会得到 1.0 而不启动或改写当前动画。
            let paintStyle = if (alphaBound) {
                CjguiWindowInteractionPaint.applyPaintAlphaMultiplier(transitionedStyle,
                    animationDriver.alphaMultiplierFor(node.identityKey, node.nodeId, resourceId: node.resourceId,
                        nodeKind: node.nodeKind, actionName: node.actionName,
                        operationActionName: node.operationActionName, operationResourceId: node.operationResourceId,
                        fieldId: node.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch),
                    animationDriver.effectGroupOpacityFor(node.identityKey, node.nodeId,
                        resourceId: node.resourceId, nodeKind: node.nodeKind, actionName: node.actionName,
                        operationActionName: node.operationActionName, operationResourceId: node.operationResourceId,
                        fieldId: node.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch,
                        fallback: if (let Some(group) <- transitionedStyle.effectGroup) { group.opacity } else { 1.0 }))
            } else {
                transitionedStyle
            }
            let sample = if (positionsPrepared) { stagedPositionSamples.get(node.identityKey) } else {
                stagePositionSampleForPaint(node, binding, animationDriver)
            }
            let style = if (let Some(position) <- sample) {
                cjguiComposableUiStyleWithTranslation(paintStyle, position.value.x, position.value.y)
            } else { paintStyle }
            if (CjguiComposableUiProjectionComparison.sameStyle(node.style, style)) {
                resolved.add(node)
            } else {
                resolved.add(node.withResolvedPaintStyle(style))
                changed = true
            }
        }
        if (reuseUnchangedScrollPaint && !changed && effectiveVersion == source.version &&
            originRebaseCandidateFailure == "none") { return source }
        return CjguiComposableUiScene(if (version > 0) {
            version
        } else {
            source.version
        }, source.viewport, resolved, valid: source.isValid() && originRebaseCandidateFailure == "none",
            layoutError: if (originRebaseCandidateFailure == "none") { source.layoutError() } else { originRebaseCandidateFailure })
    }

    func recordRejectedPosition(nativeInputScene: CjguiComposableUiScene, reason: String): Unit {
        for ((identityKey, revision) in stagedPositionRequestRevisions) {
            var attemptedNewPosition = false
            if (let Some(sample) <- stagedPositionSamples.get(identityKey)) {
                let acceptedNode = nativeInputScene.nodeForId(sample.binding.nodeId)
                attemptedNewPosition = acceptedNode.nodeId == sample.binding.nodeId &&
                    acceptedNode.identityKey == identityKey &&
                    (acceptedNode.style.translateX != sample.value.x ||
                        acceptedNode.style.translateY != sample.value.y)
            }
            if (revision > (acceptedPositionRequestRevisions.get(identityKey) ?? 0) || attemptedNewPosition) {
                positionLastFailure.add(identityKey, reason)
            }
        }
    }

    func openRebaseCandidate(resizeVersion: UInt64): Unit {
        stagedPositionOriginRebases = HashMap<String, CjguiComposableUiPositionOriginRebase>()
        originRebaseCandidateFailure = "none"
        originRebaseCandidateResizeVersion = Int64(resizeVersion)
        originRebaseCandidateOpen = true
    }

    func retireSession(): Unit {
        acceptedAnimationBindingTable.clear()
        stagedAnimationBindingTable.clear()
        acceptedEffectGroupBindingTable.clear()
        stagedEffectGroupBindingTable.clear()
        stagedInteractionColorTargets.clear()
        stagedPositionSamples.clear()
        exposedPositionMotionKeys.clear()
        exposedPositionMotionBindings.clear()
        positionRequestRevisions.clear()
        positionRequestModes.clear()
        stagedPositionRequestRevisions.clear()
        acceptedPositionRequestRevisions.clear()
        positionLastFailure.clear()
    }
}
