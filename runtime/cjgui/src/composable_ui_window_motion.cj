package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.time.*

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

struct CjguiWindowAnimationSample {
    let changed: Bool
    let hadActive: Bool
    let needsPresent: Bool

    init(changed: Bool, hadActive: Bool, needsPresent: Bool) {
        this.changed = changed
        this.hadActive = hadActive
        this.needsPresent = needsPresent
    }
}

enum CjguiWindowAnimationAdvance {
    | Stopped(Bool)
    | Advanced(CjguiWindowAnimationSample)
}

enum CjguiWindowPositionMutation {
    | Refused(CjguiSharedOperationPositionMotionDecision)
    | Set(CjguiWindowMotionOutcome, ?CjguiSharedOperationPositionMotionFact)
    | Clear(CjguiWindowMotionOutcome, ?CjguiSharedOperationPositionMotionFact)
}

/// Steps and reports animation time across the synchronous paint boundary.
class CjguiWindowAnimationClock {
    private let animationEpoch: MonoTime
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let interactionPaint: CjguiWindowInteractionPaint

    init(animationEpoch: MonoTime, nativeLifetime: CjguiWindowNativeLifetime,
        animationDriver: CjguiComposableUiAnimationDriver, interactionPaint: CjguiWindowInteractionPaint) {
        this.animationEpoch = animationEpoch
        this.nativeLifetime = nativeLifetime
        this.animationDriver = animationDriver
        this.interactionPaint = interactionPaint
    }

    private var motionTickHandler: ?(Float64) -> Unit = None
    private var dispatchingMotionTick = false
    prop dispatching: Bool { get() { return dispatchingMotionTick } }

    func animationNowMs(now: MonoTime): Float64 {
        let elapsed = now - animationEpoch
        return Float64(elapsed.toMicroseconds()) / 1000.0
    }

    func setMotionTickHandler(handler: ?(Float64) -> Unit): Unit {
        this.motionTickHandler = handler
    }

    func advance(nowMs: Float64): CjguiWindowAnimationAdvance {
        if (!nativeLifetime.isOpen || nativeLifetime.closeStopsNewOwnerWork()) {
            return CjguiWindowAnimationAdvance.Stopped(false)
        }
        if (animationDriver.isPaused()) {
            return CjguiWindowAnimationAdvance.Stopped(false)
        }
        if (dispatchingMotionTick) { return CjguiWindowAnimationAdvance.Stopped(animationDriver.needsTick()) }
        let hadActive = animationDriver.hasActive()
        let changed = animationDriver.advance(nowMs)

        // 仅在活动期间或刚静止的那一帧校验绑定存活：静止后不再每帧重建身份
        // 表，也不产生无关分配。只有 accepted 场景能判定绑定是否仍存活，被拒
        // 候选不改变 scenes.input，因此不会取消或污染当前动画。
        if (animationDriver.boundCount() > 0 && (changed || hadActive)) {
            interactionPaint.reconcileDriverBindings(animationDriver)
        }
        // 提交条件不止“本帧数值变了”：reduce-motion 收敛、零时长补间，以及上一
        // 帧提交失败的终值都靠 pending 标记驱动，保证终值一定落到画面（失败则
        // 保留脏标记并在后续帧重试，旧画面保持有效）。
        return CjguiWindowAnimationAdvance.Advanced(CjguiWindowAnimationSample(changed, hadActive,
            changed || animationDriver.hasPendingPresentation()))
    }

    func finishTick(nowMs: Float64, sample: CjguiWindowAnimationSample): Bool {
        if (!animationDriver.reduceMotion() && (sample.changed || sample.hadActive)) {
            if (let Some(handler) <- motionTickHandler) {
                dispatchingMotionTick = true
                try {
                    handler(nowMs)
                } finally {
                    dispatchingMotionTick = false
                }
            }
        }
        return animationDriver.needsTick()
    }
}

/// Validates motion commands against accepted and pending geometry.
class CjguiWindowMotionCoordinator {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let presentSettlement: CjguiWindowPresentSettlement
    private let displayEffects: CjguiWindowDisplayProgressState
    private let interactionPaint: CjguiWindowInteractionPaint
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let eventSchedule: CjguiWindowEventSchedule
    private let clock: CjguiWindowAnimationClock

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        identityRegistry: CjguiComposableUiIdentityRegistry,
        projectionRevisions: CjguiWindowProjectionRevisions, presentSettlement: CjguiWindowPresentSettlement,
        displayEffects: CjguiWindowDisplayProgressState, interactionPaint: CjguiWindowInteractionPaint,
        animationDriver: CjguiComposableUiAnimationDriver, eventSchedule: CjguiWindowEventSchedule,
        clock: CjguiWindowAnimationClock) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.identityRegistry = identityRegistry
        this.projectionRevisions = projectionRevisions
        this.presentSettlement = presentSettlement
        this.displayEffects = displayEffects
        this.interactionPaint = interactionPaint
        this.animationDriver = animationDriver
        this.eventSchedule = eventSchedule
        this.clock = clock
    }

    private func pendingMotionPaintScene(): ?CjguiComposableUiScene {
        return match (presentSettlement.pending()) {
            case Some(p) => Some(p.paintScene)
            case None => None
        }
    }

    func animateNodeOpacity(reference: CjguiComposableUiNodeReference, targetOpacity: Float64,
        spec: CjguiComposableUiAnimationSpec, atTime: MonoTime): CjguiWindowMotionOutcome {
        if (!nativeLifetime.isOpen || !reference.isValid()) {
            return CjguiWindowMotionOutcome(false, 0, false)
        }
        let nodeId = identityRegistry.acceptedNodeIdForReference(reference)
        if (nodeId < 0) {
            return CjguiWindowMotionOutcome(false, 0, false)
        }
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return CjguiWindowMotionOutcome(false, 0, false)
        }
        return this.animateNodeOpacity(node.identityKey, targetOpacity, spec, atTime, None)
    }

    func animateNodeTranslation(reference: CjguiComposableUiNodeReference, targetX: Float64,
        targetY: Float64, spec: CjguiComposableUiAnimationSpec,
        atTime: MonoTime): CjguiWindowMotionOutcome {
        if (!nativeLifetime.isOpen || !reference.isValid()) { return CjguiWindowMotionOutcome(false, 0, false) }
        let nodeId = identityRegistry.acceptedNodeIdForReference(reference)
        if (nodeId < 0) { return CjguiWindowMotionOutcome(false, 0, false) }
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId) { return CjguiWindowMotionOutcome(false, 0, false) }
        return this.animateNodeTranslation(node.identityKey, targetX, targetY, spec, atTime, None)
    }

    func positionMotionRead(nodeId: Int64): ?CjguiSharedOperationPositionMotionFact {
        return interactionPaint.positionMotionRead(nodeId, nativeLifetime.isOpen, scenes.input, nativeLifetime.windowIdentity,
            displayEffects.submittedFrameIndex, animationDriver)
    }

    func positionMotionTargets(): ArrayList<Int64> {
        return interactionPaint.positionMotionTargets(nativeLifetime.isOpen, scenes.input)
    }

    func stageNodeTranslationOriginRebase(ticket: CjguiComposableUiPositionOriginTicket,
        compensationX: Float64, compensationY: Float64): String {
        return interactionPaint.stageOriginRebase(ticket, compensationX, compensationY, nativeLifetime.isOpen,
            presentSettlement.hasPending(), nativeLifetime.windowIdentity, scenes.input.version, animationDriver)
    }

    func exposeAcceptedPositionMotionTarget(identityKey: String): Bool {
        return interactionPaint.exposeTarget(identityKey, nativeLifetime.isOpen)
    }

    func interactionPaintPresented(identityKey: String): ?CjguiComposableUiPaintColorSet {
        if (let Some(binding) <- interactionPaint.acceptedBinding(identityKey)) {
            return animationDriver.paintColorFor(identityKey, binding.nodeId, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)
        }
        return None
    }

    func interactionPaintTarget(identityKey: String): ?CjguiComposableUiPaintColorSet {
        if (let Some(binding) <- interactionPaint.acceptedBinding(identityKey)) {
            return animationDriver.paintColorTargetFor(identityKey, binding.nodeId, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)
        }
        return None
    }

    func interactionPaintActive(identityKey: String): Bool {
        if (let Some(binding) <- interactionPaint.acceptedBinding(identityKey)) {
            return animationDriver.isColorActiveFor(identityKey, binding.nodeId, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)
        }
        return false
    }

    func preparePositionSet(nodeId: Int64, casToken: String, x: Float64, y: Float64,
        motionReference: String): CjguiWindowPositionMutation {
        let current = positionMotionRead(nodeId)
        let fact = match (current) {
            case Some(value) => value
            case None => return CjguiWindowPositionMutation.Refused(CjguiSharedOperationPositionMotionDecision(false,
                if (nativeLifetime.isOpen) { "target_unavailable" } else { "window_closed" }, None))
        }
        if (casToken != fact.casToken) {
            return CjguiWindowPositionMutation.Refused(CjguiSharedOperationPositionMotionDecision(false, "version_conflict", current))
        }
        let spec = match (CjguiGeneratedMotionRegistry.specFor(motionReference)) {
            case Some(value) => value
            case None => return CjguiWindowPositionMutation.Refused(CjguiSharedOperationPositionMotionDecision(false, "unknown_motion_reference", current))
        }
        if (!cjguiAnimationIsFiniteScalar(x) || !cjguiAnimationIsFiniteScalar(y) ||
            x < -1024.0 || x > 1024.0 || y < -1024.0 || y > 1024.0) {
            return CjguiWindowPositionMutation.Refused(CjguiSharedOperationPositionMotionDecision(false, "invalid_target_geometry", current))
        }
        let acceptedToken = interactionPaint.acceptedBinding(scenes.input.nodeForId(nodeId).identityKey)
        return CjguiWindowPositionMutation.Set(this.animateNodeTranslation(scenes.input.nodeForId(nodeId).identityKey,
            x, y, spec, MonoTime.now(), acceptedToken), current)
    }

    func preparePositionClear(nodeId: Int64, casToken: String): CjguiWindowPositionMutation {
        let current = positionMotionRead(nodeId)
        let fact = match (current) {
            case Some(value) => value
            case None => return CjguiWindowPositionMutation.Refused(CjguiSharedOperationPositionMotionDecision(false,
                if (nativeLifetime.isOpen) { "target_unavailable" } else { "window_closed" }, None))
        }
        if (casToken != fact.casToken) {
            return CjguiWindowPositionMutation.Refused(CjguiSharedOperationPositionMotionDecision(false, "version_conflict", current))
        }
        return CjguiWindowPositionMutation.Clear(this.cancelNodeTranslation(scenes.input.nodeForId(nodeId).identityKey), current)
    }

    func clearedPosition(nodeId: Int64, outcome: CjguiWindowMotionOutcome, previous: ?CjguiSharedOperationPositionMotionFact):
        CjguiSharedOperationPositionMotionDecision {
        if (!outcome.applied) {
            let key = scenes.input.nodeForId(nodeId).identityKey
            return CjguiSharedOperationPositionMotionDecision(false,
                if (animationDriver.positionTargetFor(key).isSome()) { "invalid_target_geometry" } else { "motion_absent" }, previous)
        }
        return CjguiSharedOperationPositionMotionDecision(true, "none", positionMotionRead(nodeId))
    }

    func canPresent(): Bool {
        if (!nativeLifetime.isOpen || scenes.input.version <= 0 || clock.dispatching) {
            return false
        }
        if (eventSchedule.isDraining) {
            eventSchedule.deferPaint()
            return false
        }
        // A mutation can be queued while the old native ticket is unresolved.
        // Do not settle it as a side effect of the new request; the next pump
        // settles the original picture, then presents the current intent.
        if (presentSettlement.hasPending()) { return false }
        return true
    }

    func animateNodeOpacity(identityKey: String, targetOpacity: Float64,
        spec: CjguiComposableUiAnimationSpec, atTime: MonoTime,
        acceptedToken: ?CjguiComposableUiAnimationBinding): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nowMs = clock.animationNowMs(atTime)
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

    func animateEffectGroupOpacity(identityKey: String, targetOpacity: Float64,
        spec: CjguiComposableUiAnimationSpec, atTime: MonoTime,
        acceptedToken: ?CjguiComposableUiAnimationBinding): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nowMs = clock.animationNowMs(atTime)
        let nativeInputScene = scenes.input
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

    func animateNodeTranslation(identityKey: String, targetX: Float64, targetY: Float64,
        spec: CjguiComposableUiAnimationSpec, atTime: MonoTime,
        acceptedToken: ?CjguiComposableUiAnimationBinding): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nowMs = clock.animationNowMs(atTime)
        let nativeInputScene = scenes.input
        let pendingPaintScene = pendingMotionPaintScene()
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

    func animateNodeTranslations(requests: Array<CjguiComposableUiTranslationRequest>,
        spec: CjguiComposableUiAnimationSpec, atTime: MonoTime): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nowMs = clock.animationNowMs(atTime)
        let nativeInputScene = scenes.input
        let pendingPaintScene = pendingMotionPaintScene()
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

    func stopNodeTranslation(identityKey: String, atTime: MonoTime): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nowMs = clock.animationNowMs(atTime)
        let nativeInputScene = scenes.input
        let pendingPaintScene = pendingMotionPaintScene()
        let hasPendingPresent = presentSettlement.hasPending()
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

    func cancelNodeTranslation(identityKey: String): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nativeInputScene = scenes.input
        let pendingPaintScene = pendingMotionPaintScene()
        let hasPendingPresent = presentSettlement.hasPending()
        if (!isWindowOpen || animationDriver.positionTargetFor(identityKey).isNone()) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (hasPendingPresent && interactionPaint.rebaseFor(identityKey).isSome()) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (!positionTargetGeometryAllowed(nativeInputScene, pendingPaintScene, interactionPaint,
            animationDriver, identityKey, 0.0, 0.0, removing: true)) { return CjguiWindowMotionOutcome(false, 0, false) }
        if (!animationDriver.cancelPosition(identityKey)) { return CjguiWindowMotionOutcome(false, 0, false) }
        interactionPaint.notePositionMotionRequest(identityKey, "clear")
        return CjguiWindowMotionOutcome(true, 0, true)
    }

    func cancelNodeMotion(identities: Array<String>): CjguiWindowMotionOutcome {
        let isWindowOpen = nativeLifetime.isOpen
        let nativeInputScene = scenes.input
        let pendingPaintScene = pendingMotionPaintScene()
        let hasPendingPresent = presentSettlement.hasPending()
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

    func animatedNodeTranslation(identityKey: String): ?CjguiComposableUiPositionStatus {
        let windowSessionIdentity = nativeLifetime.windowIdentity
        let nativeInputScene = scenes.input
        let submittedFrameIndex = displayEffects.submittedFrameIndex
        let lastViewportResizeVersion = projectionRevisions.acceptedResizeVersion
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
}
