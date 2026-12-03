package cjgui

import cjgui_shared_operation_core.*
import std.collection.*

// B4: 窗口动效与位移请求协调。这些方法原先内联在 CjguiComposableUiWindow 上，行为
// 逐字搬出；协调器自身无状态，窗口状态（isWindowOpen / 场景 / 绑定 / 驱动 / 交互
// paint / 会话身份 / 帧序号）全部作为参数传入。原先直接提交视觉投影的位置改为
// 用 needsPresent 标记返回，由窗口按原来的时机执行，保持提交与读取的先后顺序。
// 不构造闭包，不额外分配。

struct CjguiWindowMotionOutcome {
    let applied: Bool
    let count: Int64
    let needsPresent: Bool

    init(applied: Bool, count: Int64, needsPresent: Bool) {
        this.applied = applied
        this.count = count
        this.needsPresent = needsPresent
    }
}

struct CjguiWindowPositionMotionOutcome {
    let decision: CjguiSharedOperationPositionMotionDecision
    let needsPresent: Bool

    init(decision: CjguiSharedOperationPositionMotionDecision, needsPresent: Bool) {
        this.decision = decision
        this.needsPresent = needsPresent
    }
}

class CjguiWindowMotionCoordinator {
    func animateNodeOpacity(isWindowOpen: Bool, identityKey: String, targetOpacity: Float64,
        spec: CjguiComposableUiAnimationSpec, nowMs: Float64,
        acceptedToken: ?CjguiComposableUiAnimationBinding, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (!isWindowOpen || identityKey.size == 0) {
            return CjguiWindowMotionOutcome(false, 0, false)
        }
        if (let Some(binding) <- interactionPaint.acceptedBinding(identityKey)) {
            if (let Some(expected) <- acceptedToken) {
                if (!expected.matches(binding)) {
                    return CjguiWindowMotionOutcome(false, 0, false)
                }
            }
            let started = animationDriver.animateOpacity(identityKey, binding.nodeId, targetOpacity, spec: spec,
                nowMs: nowMs, resourceId: binding.resourceId, nodeKind: binding.nodeKind,
                actionName: binding.actionName, operationActionName: binding.operationActionName,
                operationResourceId: binding.operationResourceId, fieldId: binding.fieldId, token: acceptedToken,
                acceptedBindingEpoch: binding.acceptedBindingEpoch)
            if (!started) {
                return CjguiWindowMotionOutcome(false, 0, false)
            }
            // 零时长补间 / 减少动态效果：通道创建即完成（inactive），普通模式的
            // 下一帧不会再报 changed，所以必须在这里立即提交终值。提交失败时脏
            // 标记保留，后续任一帧靠 hasPendingPresentation 可靠重试。
            let needsPresent = animationDriver.hasPendingPresentation() &&
                (animationDriver.reduceMotion() || !animationDriver.isActiveFor(identityKey))
            return CjguiWindowMotionOutcome(true, 0, needsPresent)
        }
        return CjguiWindowMotionOutcome(false, 0, false)
    }

    func animateEffectGroupOpacity(isWindowOpen: Bool, identityKey: String, targetOpacity: Float64,
        spec: CjguiComposableUiAnimationSpec, nowMs: Float64,
        acceptedToken: ?CjguiComposableUiAnimationBinding, nativeInputScene: CjguiComposableUiScene,
        interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (!isWindowOpen || identityKey.size == 0) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (let Some(binding) <- interactionPaint.acceptedEffectBinding(identityKey)) {
            if (let Some(expected) <- acceptedToken) {
                if (!expected.matches(binding)) { return CjguiWindowMotionOutcome(false, 0, false) }
            }
            let acceptedNode = nativeInputScene.nodeForId(binding.nodeId)
            if (acceptedNode.nodeId != binding.nodeId) { return CjguiWindowMotionOutcome(false, 0, false) }
            let baseOpacity = match (acceptedNode.declaredStyle.effectGroup) {
                case Some(group) => group.opacity
                case None => return CjguiWindowMotionOutcome(false, 0, false)
            }
            let started = animationDriver.animateEffectGroupOpacity(identityKey, binding.nodeId, baseOpacity,
                targetOpacity, spec: spec, nowMs: nowMs, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, token: acceptedToken, acceptedBindingEpoch: binding.acceptedBindingEpoch)
            if (!started) { return CjguiWindowMotionOutcome(false, 0, false) }
            let needsPresent = animationDriver.reduceMotion() || !animationDriver.isEffectGroupActiveFor(identityKey)
            return CjguiWindowMotionOutcome(true, 0, needsPresent)
        }
        return CjguiWindowMotionOutcome(false, 0, false)
    }

    func animateNodeTranslation(isWindowOpen: Bool, identityKey: String, targetX: Float64, targetY: Float64,
        spec: CjguiComposableUiAnimationSpec, nowMs: Float64,
        acceptedToken: ?CjguiComposableUiAnimationBinding, nativeInputScene: CjguiComposableUiScene,
        pendingPaintScene: ?CjguiComposableUiScene, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (!isWindowOpen || identityKey.size == 0) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (let Some(binding) <- interactionPaint.acceptedBinding(identityKey)) {
            if (let Some(expected) <- acceptedToken) {
                if (!expected.matches(binding)) { return CjguiWindowMotionOutcome(false, 0, false) }
            }
            let node = nativeInputScene.nodeForId(binding.nodeId)
            if (node.nodeId != binding.nodeId || node.identityKey != identityKey) { return CjguiWindowMotionOutcome(false, 0, false) }
            if (!positionTargetGeometryAllowed(nativeInputScene, pendingPaintScene, interactionPaint,
                animationDriver, identityKey, targetX, targetY)) { return CjguiWindowMotionOutcome(false, 0, false) }
            let started = animationDriver.animatePosition(identityKey, binding,
                CjguiComposableUiPositionValue(node.style.translateX, node.style.translateY),
                CjguiComposableUiPositionValue(targetX, targetY), spec, nowMs)
            if (!started) { return CjguiWindowMotionOutcome(false, 0, false) }
            interactionPaint.notePositionMotionRequest(identityKey, "set")
            let needsPresent = animationDriver.reduceMotion() || !animationDriver.isPositionActiveFor(identityKey)
            return CjguiWindowMotionOutcome(true, 0, needsPresent)
        }
        return CjguiWindowMotionOutcome(false, 0, false)
    }

    func animateNodeTranslations(isWindowOpen: Bool, requests: Array<CjguiComposableUiTranslationRequest>,
        spec: CjguiComposableUiAnimationSpec, nowMs: Float64, nativeInputScene: CjguiComposableUiScene,
        pendingPaintScene: ?CjguiComposableUiScene, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (!isWindowOpen || requests.size == 0) { return CjguiWindowMotionOutcome(false, 0, false) }
        let replacements = HashMap<String, CjguiComposableUiPositionValue>()
        for (request in requests) {
            if (request.identityKey.size == 0 || !cjguiAnimationIsFiniteScalar(request.x) ||
                !cjguiAnimationIsFiniteScalar(request.y) || request.x < -1024.0 || request.x > 1024.0 ||
                request.y < -1024.0 || request.y > 1024.0) { return CjguiWindowMotionOutcome(false, 0, false) }
            if (replacements.get(request.identityKey).isSome()) { return CjguiWindowMotionOutcome(false, 0, false) }
            if (let Some(binding) <- interactionPaint.acceptedBinding(request.identityKey)) {
                let node = nativeInputScene.nodeForId(binding.nodeId)
                if (node.nodeId != binding.nodeId || node.identityKey != request.identityKey) { return CjguiWindowMotionOutcome(false, 0, false) }
            } else {
                return CjguiWindowMotionOutcome(false, 0, false)
            }
            replacements.add(request.identityKey, CjguiComposableUiPositionValue(request.x, request.y))
        }
        if (!positionTargetsGeometryAllowed(nativeInputScene, pendingPaintScene, interactionPaint,
            animationDriver, replacements)) { return CjguiWindowMotionOutcome(false, 0, false) }
        var applied: Int64 = 0
        var active = false
        for (request in requests) {
            if (let Some(binding) <- interactionPaint.acceptedBinding(request.identityKey)) {
                let node = nativeInputScene.nodeForId(binding.nodeId)
                let started = animationDriver.animatePosition(request.identityKey, binding,
                    CjguiComposableUiPositionValue(node.style.translateX, node.style.translateY),
                    CjguiComposableUiPositionValue(request.x, request.y), spec, nowMs)
                if (started) {
                    applied += 1
                    interactionPaint.notePositionMotionRequest(request.identityKey, "set")
                    if (animationDriver.isPositionActiveFor(request.identityKey)) { active = true }
                }
            }
        }
        let needsPresent = applied > 0 && (animationDriver.reduceMotion() || !active)
        return CjguiWindowMotionOutcome(applied > 0, applied, needsPresent)
    }

    private func positionTargetsGeometryAllowed(nativeInputScene: CjguiComposableUiScene,
        pendingPaintScene: ?CjguiComposableUiScene, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver,
        replacements: HashMap<String, CjguiComposableUiPositionValue>, clearing!: ?HashSet<String> = None): Bool {
        if (!interactionPaint.positionTargetsGeometryAllowedInScene(nativeInputScene, animationDriver,
            replacements, clearing: clearing)) { return false }
        if (let Some(pending) <- pendingPaintScene) {
            if (!interactionPaint.positionTargetsGeometryAllowedInScene(pending, animationDriver,
                replacements, originRebased: true, clearing: clearing)) { return false }
        }
        return true
    }

    private func positionTargetGeometryAllowed(nativeInputScene: CjguiComposableUiScene,
        pendingPaintScene: ?CjguiComposableUiScene, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver, identityKey: String, targetX: Float64,
        targetY: Float64, removing!: Bool = false): Bool {
        if (!cjguiAnimationIsFiniteScalar(targetX) || !cjguiAnimationIsFiniteScalar(targetY) ||
            targetX < -1024.0 || targetX > 1024.0 || targetY < -1024.0 || targetY > 1024.0) { return false }
        let replacement: ?CjguiComposableUiPositionValue = if (removing) { None } else {
            Some(CjguiComposableUiPositionValue(targetX, targetY))
        }
        if (!interactionPaint.positionTargetGeometryAllowedInScene(nativeInputScene, animationDriver,
            identityKey, replacement, removing)) { return false }
        if (let Some(pending) <- pendingPaintScene) {
            if (!interactionPaint.positionTargetGeometryAllowedInScene(pending, animationDriver,
                identityKey, replacement, removing, originRebased: true)) { return false }
        }
        return true
    }

    func stopNodeTranslation(isWindowOpen: Bool, identityKey: String, nowMs: Float64,
        nativeInputScene: CjguiComposableUiScene, pendingPaintScene: ?CjguiComposableUiScene,
        hasPendingPresent: Bool, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (hasPendingPresent && interactionPaint.rebaseFor(identityKey).isSome()) { return CjguiWindowMotionOutcome(false, 0, false) }
        let accepted = match (animationDriver.positionAcceptedFor(identityKey)) {
            case Some(value) => value
            case None => return CjguiWindowMotionOutcome(false, 0, false)
        }
        if (!positionTargetGeometryAllowed(nativeInputScene, pendingPaintScene, interactionPaint,
            animationDriver, identityKey, accepted.x, accepted.y)) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (!isWindowOpen || !animationDriver.stopPositionAtAccepted(identityKey, nowMs)) {
            return CjguiWindowMotionOutcome(false, 0, false)
        }
        interactionPaint.notePositionMotionRequest(identityKey, "stop")
        return CjguiWindowMotionOutcome(true, 0, true)
    }

    func cancelNodeTranslation(isWindowOpen: Bool, identityKey: String,
        nativeInputScene: CjguiComposableUiScene, pendingPaintScene: ?CjguiComposableUiScene,
        hasPendingPresent: Bool, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (!isWindowOpen || animationDriver.positionTargetFor(identityKey).isNone()) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (hasPendingPresent && interactionPaint.rebaseFor(identityKey).isSome()) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (!positionTargetGeometryAllowed(nativeInputScene, pendingPaintScene, interactionPaint,
            animationDriver, identityKey, 0.0, 0.0, removing: true)) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (!animationDriver.cancelPosition(identityKey)) { return CjguiWindowMotionOutcome(false, 0, false) }
        interactionPaint.notePositionMotionRequest(identityKey, "clear")
        return CjguiWindowMotionOutcome(true, 0, true)
    }

    func cancelNodeMotion(isWindowOpen: Bool, identities: Array<String>,
        nativeInputScene: CjguiComposableUiScene, pendingPaintScene: ?CjguiComposableUiScene,
        hasPendingPresent: Bool, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowMotionOutcome {
        if (!isWindowOpen || identities.size == 0) { return CjguiWindowMotionOutcome(false, 0, false) }
        let unique = HashSet<String>(identities)
        let positions = HashSet<String>()
        for (key in unique) {
            if (animationDriver.positionTargetFor(key).isNone()) { continue }
            if (hasPendingPresent && interactionPaint.rebaseFor(key).isSome()) { return CjguiWindowMotionOutcome(false, 0, false) }
            positions.add(key)
        }
        if (positions.size > 0 &&
            !positionTargetsGeometryAllowed(nativeInputScene, pendingPaintScene, interactionPaint,
                animationDriver, HashMap<String, CjguiComposableUiPositionValue>(),
                clearing: Some(positions))) {
            return CjguiWindowMotionOutcome(false, 0, false)
        }
        var cleared: Int64 = 0
        for (key in unique) {
            let opacity = animationDriver.cancel(key)
            let translation = animationDriver.cancelPosition(key)
            if (translation) { interactionPaint.notePositionMotionRequest(key, "clear") }
            if (opacity || translation) { cleared += 1 }
        }
        return CjguiWindowMotionOutcome(cleared > 0, cleared, cleared > 0)
    }

    func animatedNodeTranslation(identityKey: String, windowSessionIdentity: String,
        nativeInputScene: CjguiComposableUiScene, submittedFrameIndex: Int64,
        lastViewportResizeVersion: UInt64, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): ?CjguiComposableUiPositionStatus {
        if (let Some(binding) <- interactionPaint.acceptedBinding(identityKey)) {
            if (let Some(target) <- animationDriver.positionTargetFor(identityKey)) {
                if (let Some(presented) <- animationDriver.positionAcceptedFor(identityKey)) {
                    return Some(CjguiComposableUiPositionStatus(target, presented, binding, windowSessionIdentity,
                        nativeInputScene.version, submittedFrameIndex,
                        animationDriver.isPositionActiveFor(identityKey),
                        originTicket: positionOriginTicketFor(identityKey, binding, windowSessionIdentity,
                            nativeInputScene, lastViewportResizeVersion, interactionPaint, animationDriver)))
                }
            }
        }
        return None
    }

    private func positionOriginTicketFor(identityKey: String, binding: CjguiComposableUiAnimationBinding,
        windowSessionIdentity: String, nativeInputScene: CjguiComposableUiScene,
        lastViewportResizeVersion: UInt64, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): ?CjguiComposableUiPositionOriginTicket {
        if (let Some(state) <- animationDriver.positionOriginStateFor(identityKey, binding)) {
            return Some(CjguiComposableUiPositionOriginTicket(identityKey, binding, windowSessionIdentity,
                nativeInputScene.version, Int64(lastViewportResizeVersion), state.channelGeneration,
                state.originRevision, interactionPaint.requestRevision(identityKey)))
        }
        return None
    }

    func positionMotionSet(nodeId: Int64, casToken: String, x: Float64, y: Float64, motionReference: String,
        isWindowOpen: Bool, nowMs: Float64, windowSessionIdentity: String,
        nativeInputScene: CjguiComposableUiScene, pendingPaintScene: ?CjguiComposableUiScene,
        submittedFrameIndex: Int64, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowPositionMotionOutcome {
        let current = interactionPaint.positionMotionRead(nodeId, isWindowOpen, nativeInputScene, windowSessionIdentity,
            submittedFrameIndex, animationDriver)
        let fact = match (current) {
            case Some(value) => value
            case None => return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                if (isWindowOpen) { "target_unavailable" } else { "window_closed" }, None), false)
        }
        if (casToken != fact.casToken) {
            return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                "version_conflict", current), false)
        }
        let spec = match (CjguiGeneratedMotionRegistry.specFor(motionReference)) {
            case Some(value) => value
            case None => return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                "unknown_motion_reference", current), false)
        }
        if (!cjguiAnimationIsFiniteScalar(x) || !cjguiAnimationIsFiniteScalar(y) ||
            x < -1024.0 || x > 1024.0 || y < -1024.0 || y > 1024.0) {
            return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                "invalid_target_geometry", current), false)
        }
        let acceptedToken = interactionPaint.acceptedBinding(nativeInputScene.nodeForId(nodeId).identityKey)
        let outcome = animateNodeTranslation(isWindowOpen, nativeInputScene.nodeForId(nodeId).identityKey, x, y,
            spec, nowMs, acceptedToken, nativeInputScene, pendingPaintScene, interactionPaint, animationDriver)
        if (!outcome.applied) {
            return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                "invalid_target_geometry", current), false)
        }
        return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(true, "none",
            interactionPaint.positionMotionRead(nodeId, isWindowOpen, nativeInputScene, windowSessionIdentity,
                submittedFrameIndex, animationDriver)), outcome.needsPresent)
    }

    func positionMotionClear(nodeId: Int64, casToken: String, isWindowOpen: Bool,
        hasPendingPresent: Bool, windowSessionIdentity: String,
        nativeInputScene: CjguiComposableUiScene, pendingPaintScene: ?CjguiComposableUiScene,
        submittedFrameIndex: Int64, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver): CjguiWindowPositionMotionOutcome {
        let current = interactionPaint.positionMotionRead(nodeId, isWindowOpen, nativeInputScene, windowSessionIdentity,
            submittedFrameIndex, animationDriver)
        let fact = match (current) {
            case Some(value) => value
            case None => return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                if (isWindowOpen) { "target_unavailable" } else { "window_closed" }, None), false)
        }
        if (casToken != fact.casToken) {
            return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                "version_conflict", current), false)
        }
        let cleared = cancelNodeTranslation(isWindowOpen, nativeInputScene.nodeForId(nodeId).identityKey,
            nativeInputScene, pendingPaintScene, hasPendingPresent, interactionPaint, animationDriver)
        if (!cleared.applied) {
            let key = nativeInputScene.nodeForId(nodeId).identityKey
            return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(false,
                if (animationDriver.positionTargetFor(key).isSome()) { "invalid_target_geometry" } else { "motion_absent" }, current), false)
        }
        return CjguiWindowPositionMotionOutcome(CjguiSharedOperationPositionMotionDecision(true, "none",
            interactionPaint.positionMotionRead(nodeId, isWindowOpen, nativeInputScene, windowSessionIdentity,
                submittedFrameIndex, animationDriver)), cleared.needsPresent)
    }
}
