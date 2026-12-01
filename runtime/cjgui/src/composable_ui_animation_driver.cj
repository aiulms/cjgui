package cjgui

import std.collection.*

/// 一个窗口实例的动效驱动。它只保存动画目标与当前视觉值；窗口的 accepted
/// 场景仍持有样式目标，业务 owner 仍持有业务目标。驱动从不写回 accepted
/// scene，也从不调用控制器。
public class CjguiComposableUiAnimationDriver {
    /// 有界绑定数：动画只可能绑定在已存在的 accepted 节点上，上限与场景容量
    /// 同阶，避免任何无界增长。
    public static let MAXIMUM_BINDING_COUNT: Int64 = 1024

    private let windowInstanceTokenValue: Int64
    private var entries: ArrayList<CjguiComposableUiNodePaintAnimation>
    /// A separate opacity channel for accepted isolated effect groups. Entries
    /// share the scalar clock and binding type with node paint opacity, while
    /// remaining independently retargetable and cancelable.
    private var effectGroupEntries: ArrayList<CjguiComposableUiNodePaintAnimation>
    /// paint 颜色过渡条目（background/border/textColor）。与 alpha 条目共享绑定
    /// 上限与推进/收敛/清理流程，但运动学彼此独立：颜色改变 RGB（native 需重建
    /// 文字纹理），alpha 只改绘制乘子（零重建）。
    private var colorEntries: ArrayList<CjguiComposableUiNodePaintColorAnimation>
    /// Local X/Y channels share this driver's clock and accepted binding
    /// budget, but retain a separate successful-scene checkpoint.
    private var positionEntries: ArrayList<CjguiComposableUiNodePositionAnimation>
    private var positionMutationRevisionValue: Int64
    private var positionCommittedRevisionValue: Int64
    private var nextPositionChannelGeneration: Int64
    private var reduceMotionValue: Bool
    private var pausedValue: Bool
    private var projectionEpochValue: Int64
    private var rejectedBindingCountValue: Int64
    /// 时间通道是否仍在推进，与「当前视觉投影是否尚未成功提交」是两件事：
    /// reduce-motion 收敛、零时长补间、或最后一帧提交失败后，通道已 inactive
    /// 但终值尚未落到画面。这个独立的脏标记保证终值一定被提交一次（失败可重试）。
    private var presentationMutationRevisionValue: Int64
    private var presentationCommittedRevisionValue: Int64
    /// 最近一次显式推进的时间戳（毫秒）。交互状态变化由投影触发 retarget，而
    /// 投影没有时间参数：它使用本值作为 retarget 时间起点，因此整条交互过渡
    /// 只由显式的 `advance` 序列驱动，确定性可复现。
    private var currentTimeMsValue: Float64

    public init(windowInstanceToken: Int64) {
        this.windowInstanceTokenValue = windowInstanceToken
        this.entries = ArrayList<CjguiComposableUiNodePaintAnimation>()
        this.effectGroupEntries = ArrayList<CjguiComposableUiNodePaintAnimation>()
        this.colorEntries = ArrayList<CjguiComposableUiNodePaintColorAnimation>()
        this.positionEntries = ArrayList<CjguiComposableUiNodePositionAnimation>()
        this.positionMutationRevisionValue = 0
        this.positionCommittedRevisionValue = 0
        this.nextPositionChannelGeneration = 0
        this.reduceMotionValue = false
        this.pausedValue = false
        this.projectionEpochValue = 0
        this.rejectedBindingCountValue = 0
        this.presentationMutationRevisionValue = 0
        this.presentationCommittedRevisionValue = 0
        this.currentTimeMsValue = 0.0
    }

    public func windowInstanceToken(): Int64 {
        return windowInstanceTokenValue
    }

    /// 设置系统“减少动态效果”偏好。返回真表示状态发生了变化；从关闭切到
    /// 开启时，所有活动通道立即收敛到各自目标，已有动画有确定收敛路径。
    public func setReduceMotion(enabled: Bool): Bool {
        if (reduceMotionValue == enabled) {
            return false
        }
        reduceMotionValue = enabled
        if (enabled) {
            convergeAll()
            // 收敛改变了当前视觉值：即使通道随即 inactive，也必须再提交一次终值，
            // 否则画面可能停在中间值。
            if (hasAnyBinding()) {
                presentationMutationRevisionValue += 1
            }
        }
        return true
    }

    public func reduceMotion(): Bool {
        return reduceMotionValue
    }

    /// 暂停时不推进任何通道，也不产生新帧需求；恢复后用显式时间继续，长暂停
    /// 跨度按有界收敛处理，不会跳变拼接。
    public func setPaused(paused: Bool): Unit {
        pausedValue = paused
    }

    public func isPaused(): Bool {
        return pausedValue
    }

    /// 为 accepted 节点的 paint 透明度设置目标。首次绑定从当前呈现值 1.0
    /// 起步；同一槽位身份（identityKey 与全部代际判据一致）再次调用是改目标，
    /// 保留当前值与速度。返回真表示建立了绑定或完成了改目标。
    ///
    /// 拒绝语义（返回假且**不改变任何既有绑定**）：
    ///   * identityKey 为空或 nodeId < 0；
    ///   * target 为 NaN/±Infinity（**先验证再夹取**，绝不把 NaN 静默改成 1.0、
    ///     把 ±Inf 静默改成端点）；
    ///   * nowMs 为 NaN/±Infinity，或早于该绑定上一次有效时间（时间倒退）；
    ///   * spec 由非有限输入构造（`spec.isRejected()`）；
    ///   * `token` 非空且与本次槽位身份不一致（异步旧调用落到新实例时必须失效）。
    ///
    /// 同 key 下任一槽位判据变化都是“直接同槽换绑”：旧通道被立即丢弃，新绑定
    /// 从 1.0 重新起步，旧完成不会落到新实例。
    public func animateOpacity(identityKey: String, nodeId: Int64, target: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), nowMs!: Float64 = 0.0,
        resourceId!: Int64 = -1, nodeKind!: Int64 = -1, actionName!: String = "", operationActionName!: String = "",
        operationResourceId!: Int64 = -1, fieldId!: String = "", token!: ?CjguiComposableUiAnimationBinding = None,
        acceptedBindingEpoch!: Int64 = 0): Bool {
        if (identityKey.size == 0 || nodeId < 0) {
            return false
        }
        // 1) 先验证外部输入，再做任何状态变更或夹取。
        if (!cjguiAnimationIsFiniteScalar(target) || !cjguiAnimationIsFiniteScalar(nowMs) || spec.isRejected()) {
            return false
        }
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        // 2) 期望 token：异步旧调用必须与本次槽位身份一致才允许生效。
        if (let Some(expected) <- token) {
            if (!expected.matches(binding)) {
                return false
            }
        }
        // 3) 已存在的同槽绑定：拒绝时间倒退；换规格/改目标任一被拒都保持旧状态。
        let existingIndex = indexOf(identityKey)
        var reboundIndex: Int64 = -1
        if (existingIndex >= 0) {
            let existing = entries[existingIndex]
            if (existing.binding.matches(binding)) {
                if (nowMs < existing.lastTime()) {
                    return false
                }
                let presentedBefore = existing.presented()
                if (!existing.matchesSpec(spec)) {
                    if (!existing.respecify(spec, nowMs)) {
                        return false
                    }
                }
                if (!existing.retarget(clampUnit(target), nowMs)) {
                    return false
                }
                if (reduceMotionValue) {
                    existing.converge()
                }
                existing.markSeen(projectionEpochValue)
                if (existing.presented() != presentedBefore) {
                    presentationMutationRevisionValue += 1
                }
                return true
            }
            // 换绑：同 key 已指向新的槽位身份（新代际或同槽换 resource/action/
            // 节点种类/业务操作目标/字段）。旧通道的完成与数值一律丢弃；真正的
            // 移除延迟到新绑定构造成功之后，保证被拒输入不产生副作用。
            reboundIndex = existingIndex
        }
        let capacityExceeded = reboundIndex < 0 &&
            entries.size + effectGroupEntries.size + colorEntries.size + positionEntries.size >= CjguiComposableUiAnimationDriver
                .MAXIMUM_BINDING_COUNT
        if (capacityExceeded) {
            rejectedBindingCountValue += 1
            return false
        }
        let boundedTarget = clampUnit(target)
        let built = if (spec.kind == CjguiComposableUiAnimationKind.SPRING) {
            CjguiComposableUiScalarAnimation.sprung(1.0, boundedTarget, nowMs, spec: spec)
        } else {
            CjguiComposableUiScalarAnimation.tweened(1.0, boundedTarget, nowMs, spec: spec)
        }
        if (let Some(scalar) <- built) {
            if (reboundIndex >= 0) {
                let _ = entries.remove(at: reboundIndex)
            }
            let entry = CjguiComposableUiNodePaintAnimation(windowInstanceTokenValue, identityKey, binding, scalar,
                projectionEpochValue)
            if (reduceMotionValue) {
                entry.converge()
            }
            entries.add(entry)
            // 新绑定的初始视觉值（可能已 settled）同样需要一次投影提交。
            presentationMutationRevisionValue += 1
            return true
        }
        return false
    }

    /// Animate the opacity of one accepted isolated effect group. Its scalar
    /// state is separate from `animateOpacity`, but uses the same monotonic
    /// clock, accepted binding token, redirect rules and reduced-motion path.
    public func animateEffectGroupOpacity(identityKey: String, nodeId: Int64, initial: Float64, target: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), nowMs!: Float64 = 0.0,
        resourceId!: Int64 = -1, nodeKind!: Int64 = -1, actionName!: String = "", operationActionName!: String = "",
        operationResourceId!: Int64 = -1, fieldId!: String = "", token!: ?CjguiComposableUiAnimationBinding = None,
        acceptedBindingEpoch!: Int64 = 0): Bool {
        if (identityKey.size == 0 || nodeId < 0) {
            return false
        }
        if (!cjguiAnimationIsFiniteScalar(initial) || !cjguiAnimationIsFiniteScalar(target) ||
            !cjguiAnimationIsFiniteScalar(nowMs) || spec.isRejected()) {
            return false
        }
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        if (let Some(expected) <- token) {
            if (!expected.matches(binding)) {
                return false
            }
        }
        let existingIndex = effectGroupIndexOf(identityKey)
        var reboundIndex: Int64 = -1
        if (existingIndex >= 0) {
            let existing = effectGroupEntries[existingIndex]
            if (existing.binding.matches(binding)) {
                if (nowMs < existing.lastTime()) {
                    return false
                }
                if (!existing.matchesSpec(spec)) {
                    if (!existing.respecify(spec, nowMs)) {
                        return false
                    }
                }
                if (!existing.retarget(clampUnit(target), nowMs)) {
                    return false
                }
                if (reduceMotionValue) {
                    existing.converge()
                }
                existing.markSeen(projectionEpochValue)
                presentationMutationRevisionValue += 1
                return true
            }
            reboundIndex = existingIndex
        }
        let capacityExceeded = reboundIndex < 0 &&
            entries.size + effectGroupEntries.size + colorEntries.size + positionEntries.size >= CjguiComposableUiAnimationDriver.MAXIMUM_BINDING_COUNT
        if (capacityExceeded) {
            rejectedBindingCountValue += 1
            return false
        }
        let boundedInitial = clampUnit(initial)
        let boundedTarget = clampUnit(target)
        let built = if (spec.kind == CjguiComposableUiAnimationKind.SPRING) {
            CjguiComposableUiScalarAnimation.sprung(boundedInitial, boundedTarget, nowMs, spec: spec)
        } else {
            CjguiComposableUiScalarAnimation.tweened(boundedInitial, boundedTarget, nowMs, spec: spec)
        }
        if (let Some(scalar) <- built) {
            if (reboundIndex >= 0) {
                let _ = effectGroupEntries.remove(at: reboundIndex)
            }
            let entry = CjguiComposableUiNodePaintAnimation(windowInstanceTokenValue, identityKey, binding, scalar,
                projectionEpochValue)
            if (reduceMotionValue) {
                entry.converge()
            }
            effectGroupEntries.add(entry)
            presentationMutationRevisionValue += 1
            return true
        }
        return false
    }

    /// 推进所有通道。返回本轮是否有任何当前视觉值发生变化（窗口据此决定是否
    /// 走一次 paint-only 提交）。暂停时不推进。
    public func advance(nowMs: Float64): Bool {
        if (pausedValue) {
            return false
        }
        var changed = false
        for (entry in entries) {
            let before = entry.presented()
            let after = entry.advanceTo(nowMs)
            if (after != before) {
                changed = true
            }
        }
        for (entry in effectGroupEntries) {
            let before = entry.presented()
            let after = entry.advanceTo(nowMs)
            if (after != before) {
                changed = true
            }
        }
        for (entry in colorEntries) {
            let before = entry.presentedColorSet()
            let after = entry.advanceTo(nowMs)
            if (!CjguiComposableUiAnimationDriver.sameColorSet(before, after)) {
                changed = true
            }
        }
        for (entry in positionEntries) {
            if (entry.advanceTo(nowMs)) {
                changed = true
                positionMutationRevisionValue += 1
            }
        }
        if (changed) {
            // 视觉值发生了变化，终值尚未（或尚未确认）落到画面。
            presentationMutationRevisionValue += 1
        }
        // 只有严格向前的合法时间才推进"交互 retarget 的当前时间"，时间倒退/非法
        // 输入不改变它（与标量通道的拒绝语义一致）。
        if (cjguiAnimationIsFiniteScalar(nowMs) && nowMs > currentTimeMsValue) {
            currentTimeMsValue = nowMs
        }
        return changed
    }

    /// 是否必须为本窗再提交一次视觉投影：有未提交的终值。与「时间通道是否活动」
    /// 分开保存，所以 reduce-motion 收敛、零时长补间和提交失败重试都能收敛。
    public func hasPendingPresentation(): Bool {
        return presentationMutationRevisionValue > presentationCommittedRevisionValue ||
            positionMutationRevisionValue > positionCommittedRevisionValue
    }

    /// 一次投影确认成功（native 已受理或已提交）后由窗口调用，清除脏标记。
    public func presentationRevision(): Int64 { return presentationMutationRevisionValue }

    /// A receipt acknowledges only visual work that existed when its picture was
    /// projected. A later request remains dirty even if an older ticket accepts.
    public func markPresentationCommitted(revision!: Int64 = -1): Unit {
        let acknowledged = if (revision < 0) { presentationMutationRevisionValue } else { revision }
        if (acknowledged > presentationCommittedRevisionValue && acknowledged <= presentationMutationRevisionValue) {
            presentationCommittedRevisionValue = acknowledged
        }
    }

    /// 调度是否仍需要下一次机会：有活动通道，或有未提交的终值。暂停时返回假：
    /// 暂停既不推进，也不应让宿主继续按动画帧预算唤醒。
    public func needsTick(): Bool {
        if (pausedValue) {
            return false
        }
        return hasActive() || hasPendingPresentation()
    }

    /// 是否仍有活动通道。停止后为假：宿主不再为本窗申请下一帧，帧请求收敛。
    public func hasActive(): Bool {
        for (entry in entries) {
            if (entry.isActive()) {
                return true
            }
        }
        for (entry in effectGroupEntries) {
            if (entry.isActive()) {
                return true
            }
        }
        for (entry in colorEntries) {
            if (entry.isActive()) {
                return true
            }
        }
        for (entry in positionEntries) {
            if (entry.isActive()) { return true }
        }
        return false
    }

    public func activeCount(): Int64 {
        var count: Int64 = 0
        for (entry in entries) {
            if (entry.isActive()) {
                count += 1
            }
        }
        for (entry in effectGroupEntries) {
            if (entry.isActive()) {
                count += 1
            }
        }
        for (entry in colorEntries) {
            if (entry.isActive()) {
                count += 1
            }
        }
        for (entry in positionEntries) {
            if (entry.isActive()) { count += 1 }
        }
        return count
    }

    public func boundCount(): Int64 {
        return entries.size + effectGroupEntries.size + colorEntries.size + positionEntries.size
    }

    /// 是否已有任一类绑定（alpha 或颜色过渡）。
    func hasAnyBinding(): Bool {
        return entries.size > 0 || effectGroupEntries.size > 0 || colorEntries.size > 0 || positionEntries.size > 0
    }

    /// 是否已有该身份的颜色过渡绑定（窗口据此决定是否读取呈现色）。
    public func hasColorBinding(identityKey: String): Bool {
        return colorIndexOf(identityKey) >= 0
    }

    public func colorBoundCount(): Int64 {
        return colorEntries.size
    }

    public func rejectedBindingCount(): Int64 {
        return rejectedBindingCountValue
    }

    /// 当前投影用的 paint alpha 乘子，始终夹在 [0,1]。只有槽位身份完全匹配
    /// （identityKey + nodeId/resourceId/actionName/nodeKind）才返回动画值；同槽
    /// 换绑后旧绑定不再是“同一绑定”，对新节点返回 1.0，不会把旧动画画到新实例。
    /// 弹簧即使选择欠阻尼而过冲，也不会把节点 paint 推进非法 alpha 域。
    public func alphaMultiplierFor(identityKey: String, nodeId: Int64, resourceId!: Int64 = -1, nodeKind!: Int64 = -1,
        actionName!: String = "", operationActionName!: String = "", operationResourceId!: Int64 = -1,
        fieldId!: String = "", acceptedBindingEpoch!: Int64 = 0): Float64 {
        let index = indexOf(identityKey)
        if (index < 0) {
            return 1.0
        }
        let entry = entries[index]
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        if (!entry.binding.matches(binding)) {
            return 1.0
        }
        return clampUnit(entry.presented())
    }

    /// Current absolute opacity for an accepted effect group. Missing or
    /// generation-mismatched channels leave the accepted group declaration intact.
    public func effectGroupOpacityFor(identityKey: String, nodeId: Int64, resourceId!: Int64 = -1,
        nodeKind!: Int64 = -1, actionName!: String = "", operationActionName!: String = "",
        operationResourceId!: Int64 = -1, fieldId!: String = "", acceptedBindingEpoch!: Int64 = 0,
        fallback!: Float64 = 1.0): Float64 {
        let index = effectGroupIndexOf(identityKey)
        if (index < 0) {
            return fallback
        }
        let entry = effectGroupEntries[index]
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        if (!entry.binding.matches(binding)) {
            return fallback
        }
        return clampUnit(entry.presented())
    }

    public func isEffectGroupActiveFor(identityKey: String): Bool {
        let index = effectGroupIndexOf(identityKey)
        return index >= 0 && effectGroupEntries[index].isActive()
    }

    public func effectGroupOpacityPresented(identityKey: String): ?Float64 {
        let index = effectGroupIndexOf(identityKey)
        if (index < 0) { return None }
        return Some(effectGroupEntries[index].presented())
    }

    public func effectGroupOpacityTarget(identityKey: String): ?Float64 {
        let index = effectGroupIndexOf(identityKey)
        if (index < 0) { return None }
        return Some(effectGroupEntries[index].target())
    }

    /// 同步一个节点的 paint 颜色过渡目标（background/border/textColor）。窗口在
    /// 交互状态变化后的投影里调用：首次为目标值建立已静止通道（画面即目标色），
    /// 之后目标变化从当前呈现值/速度续接，因此中途反向连续。
    ///
    /// 拒绝语义（返回假且不改变任何既有颜色绑定）：identity 空、nodeId<0、
    /// 目标色含非有限分量、规格被拒、或达到绑定上限。
    public func syncInteractionPaint(identityKey: String, nodeId: Int64, target: CjguiComposableUiPaintColorSet,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.tween(), resourceId!: Int64 = -1,
        nodeKind!: Int64 = -1, actionName!: String = "", operationActionName!: String = "",
        operationResourceId!: Int64 = -1, fieldId!: String = "", acceptedBindingEpoch!: Int64 = 0): Bool {
        if (identityKey.size == 0 || nodeId < 0) {
            return false
        }
        if (spec.isRejected() || !target.isFinite()) {
            return false
        }
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        let existingIndex = colorIndexOf(identityKey)
        if (existingIndex >= 0) {
            let existing = colorEntries[existingIndex]
            if (existing.binding.matches(binding)) {
                // A normal refresh must not restart an in-flight tween when its
                // accepted target and rule are unchanged.
                if (CjguiComposableUiAnimationDriver.sameColorSet(existing.targetColorSet(), target) &&
                    existing.matchesSpec(spec)) {
                    return true
                }
                if (!existing.matchesSpec(spec)) {
                    if (!existing.respecify(spec, currentTimeMsValue)) {
                        return false
                    }
                }
                if (existing.retarget(target, currentTimeMsValue)) {
                    // reduce-motion 下状态过渡必须立即到达目标，而不是停在起点等
                    // 下一帧；与 alpha 动画使用同一条收敛语义。
                    if (reduceMotionValue) {
                        existing.converge()
                    }
                    presentationMutationRevisionValue += 1
                }
                return true
            }
            // 换绑：旧颜色过渡失效，丢弃后按新槽位身份重建。
            let _ = colorEntries.remove(at: existingIndex)
        }
        if (entries.size + effectGroupEntries.size + colorEntries.size + positionEntries.size >=
            CjguiComposableUiAnimationDriver.MAXIMUM_BINDING_COUNT) {
            rejectedBindingCountValue += 1
            return false
        }
        let built = match (CjguiComposableUiNodePaintColorAnimation.settled(identityKey, binding, target, spec,
            currentTimeMsValue)) {
            case Some(value) => value
            case None => return false
        }
        if (reduceMotionValue) {
            built.converge()
        }
        colorEntries.add(built)
        presentationMutationRevisionValue += 1
        return true
    }

    /// 该身份当前的颜色呈现值；无匹配槽位绑定时返回 None（窗口据此回退到
    /// 已解析的交互样式）。
    public func paintColorFor(identityKey: String, nodeId: Int64, resourceId!: Int64 = -1, nodeKind!: Int64 = -1,
        actionName!: String = "", operationActionName!: String = "", operationResourceId!: Int64 = -1,
        fieldId!: String = "", acceptedBindingEpoch!: Int64 = 0): ?CjguiComposableUiPaintColorSet {
        let index = colorIndexOf(identityKey)
        if (index < 0) {
            return None
        }
        let entry = colorEntries[index]
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        if (!entry.binding.matches(binding)) {
            return None
        }
        return Some(entry.presentedColorSet())
    }

    /// 该身份当前的颜色动画目标值；无匹配槽位绑定时返回 None。用于诊断与验收，
    /// 不参与投影合成。
    public func paintColorTargetFor(identityKey: String, nodeId: Int64, resourceId!: Int64 = -1, nodeKind!: Int64 = -1,
        actionName!: String = "", operationActionName!: String = "", operationResourceId!: Int64 = -1,
        fieldId!: String = "", acceptedBindingEpoch!: Int64 = 0): ?CjguiComposableUiPaintColorSet {
        let index = colorIndexOf(identityKey)
        if (index < 0) {
            return None
        }
        let entry = colorEntries[index]
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        if (!entry.binding.matches(binding)) {
            return None
        }
        return Some(entry.targetColorSet())
    }

    public func isColorActiveFor(identityKey: String, nodeId: Int64, resourceId!: Int64 = -1,
        nodeKind!: Int64 = -1, actionName!: String = "", operationActionName!: String = "",
        operationResourceId!: Int64 = -1, fieldId!: String = "", acceptedBindingEpoch!: Int64 = 0): Bool {
        let index = colorIndexOf(identityKey)
        if (index < 0) { return false }
        let binding = CjguiComposableUiAnimationBinding(nodeId, resourceId: resourceId, nodeKind: nodeKind,
            actionName: actionName, operationActionName: operationActionName, operationResourceId: operationResourceId,
            fieldId: fieldId, windowInstanceToken: if (acceptedBindingEpoch > 0) { windowInstanceTokenValue } else { 0 },
            acceptedBindingEpoch: acceptedBindingEpoch)
        return colorEntries[index].binding.matches(binding) && colorEntries[index].isActive()
    }

    /// Set a node's local post-layout translation in logical points. A new
    /// channel begins at the accepted local value; retargets begin at the last
    /// accepted sample, never at a speculative or rejected scalar advance.
    public func animatePosition(identityKey: String, binding: CjguiComposableUiAnimationBinding,
        initial: CjguiComposableUiPositionValue, target: CjguiComposableUiPositionValue,
        spec: CjguiComposableUiAnimationSpec, nowMs: Float64): Bool {
        if (identityKey.size == 0 || binding.nodeId < 0 || spec.isRejected() ||
            !cjguiAnimationIsFiniteScalar(nowMs) || !CjguiComposableUiAnimationDriver.validPosition(initial) ||
            !CjguiComposableUiAnimationDriver.validPosition(target)) { return false }
        let index = positionIndexOf(identityKey)
        var replacing = false
        if (index >= 0) {
            let existing = positionEntries[index]
            if (existing.binding.matches(binding)) {
                if (nowMs < existing.lastTime()) { return false }
                let oldTarget = existing.target()
                if (oldTarget.x == target.x && oldTarget.y == target.y && existing.matchesSpec(spec)) { return true }
                if (!existing.retarget(target, spec, nowMs)) { return false }
                if (reduceMotionValue) { let _ = existing.converge() }
                positionMutationRevisionValue += 1
                return true
            }
            replacing = true
        }
        if (!replacing && boundCount() >= CjguiComposableUiAnimationDriver.MAXIMUM_BINDING_COUNT) {
            rejectedBindingCountValue += 1
            return false
        }
        let builtX = CjguiComposableUiScalarAnimation.retuned(initial.x, target.x, 0.0, nowMs, spec)
        let builtY = CjguiComposableUiScalarAnimation.retuned(initial.y, target.y, 0.0, nowMs, spec)
        if (let Some(x) <- builtX) {
            if (let Some(y) <- builtY) {
                if (replacing) { let _ = positionEntries.remove(at: index) }
                nextPositionChannelGeneration += 1
                let entry = CjguiComposableUiNodePositionAnimation(identityKey, binding, x, y, initial,
                    channelGeneration: nextPositionChannelGeneration)
                if (reduceMotionValue) { let _ = entry.converge() }
                positionEntries.add(entry)
                positionMutationRevisionValue += 1
                return true
            }
        }
        return false
    }

    func positionSampleFor(identityKey: String,
        binding: CjguiComposableUiAnimationBinding): ?CjguiComposableUiPositionSample {
        let index = positionIndexOf(identityKey)
        if (index < 0 || !positionEntries[index].binding.matches(binding)) { return None }
        return Some(positionEntries[index].sample())
    }

    func positionOriginStateFor(identityKey: String, binding: CjguiComposableUiAnimationBinding): ?CjguiComposableUiPositionOriginState {
        let index = positionIndexOf(identityKey)
        if (index < 0 || !positionEntries[index].binding.matches(binding)) {
            return None
        }
        return Some(positionEntries[index].originState())
    }

    func canRebasePositionOrigin(identityKey: String, binding: CjguiComposableUiAnimationBinding,
        compensation: CjguiComposableUiPositionValue): Bool {
        let index = positionIndexOf(identityKey)
        return index >= 0 && positionEntries[index].binding.matches(binding) &&
            positionEntries[index].canRebaseOrigin(compensation)
    }

    /// Transform one immutable candidate sample into the ticket's next local
    /// origin. The operation does not mutate the live animation channel.
    func rebasePositionSample(sample: CjguiComposableUiPositionSample, rebase: CjguiComposableUiPositionOriginRebase): ?CjguiComposableUiPositionSample {
        let ticket = rebase.ticket
        let currentState = match (positionOriginStateFor(ticket.identityKey, ticket.binding)) {
            case Some(value) => value
            case None => return None
        }
        if (sample.identityKey != ticket.identityKey || !sample.binding.matches(ticket.binding) ||
            sample.channelGeneration != ticket.channelGeneration || sample.originRevision != ticket.originRevision ||
            currentState.channelGeneration != ticket.channelGeneration || currentState.originRevision != ticket
            .originRevision || ticket.originRevision < 0 || ticket.originRevision == Int64.Max ||
            !CjguiComposableUiAnimationDriver.validPosition(sample.value) ||
            !canRebasePositionOrigin(ticket.identityKey, ticket.binding, rebase.compensation)) {
            return None
        }
        let shifted = CjguiComposableUiPositionValue(sample.value.x + rebase.compensation.x,
            sample.value.y + rebase.compensation.y)
        if (!CjguiComposableUiAnimationDriver.validPosition(shifted)) {
            return None
        }
        return Some(
            CjguiComposableUiPositionSample(sample.identityKey, sample.binding, shifted, sample.velocity,
                sample.revision, channelGeneration: sample.channelGeneration, originRevision: ticket.originRevision + 1))
    }

    public func positionRevision(): Int64 { return positionMutationRevisionValue }

    /// Publish only the samples of the scene that native accepted. A later
    /// retarget keeps its pending revision, including across an in-flight
    /// ticket that accepts an older candidate.
    func markPositionSamplesAccepted(samples: HashMap<String, CjguiComposableUiPositionSample>,
        stagedRevision: Int64,
        originRebases!: HashMap<String, CjguiComposableUiPositionOriginRebase> = HashMap()): Unit {
        for ((identityKey, sample) in samples) {
            let index = positionIndexOf(identityKey)
            if (index < 0) {
                continue
            }
            let entry = positionEntries[index]
            if (let Some(rebase) <- originRebases.get(identityKey)) {
                let ticket = rebase.ticket
                let state = entry.originState()
                let ticketRevisionCanAdvance = ticket.originRevision >= 0 && ticket.originRevision < Int64.Max
                let candidateIsRebased = ticketRevisionCanAdvance && sample.identityKey == identityKey &&
                    sample.binding.matches(ticket.binding) && sample.channelGeneration == ticket.channelGeneration &&
                    sample.originRevision == ticket.originRevision + 1
                let ticketIsCurrent = ticket.identityKey == identityKey && entry.binding.matches(ticket.binding) &&
                    state.channelGeneration == ticket.channelGeneration && state.originRevision == ticket
                    .originRevision && ticket.originRevision >= 0 && ticketRevisionCanAdvance &&
                    cjguiAnimationIsFiniteScalar(rebase.compensation.x) && cjguiAnimationIsFiniteScalar(
                    rebase.compensation.y)
                if (candidateIsRebased && ticketIsCurrent && entry.canRebaseOrigin(rebase.compensation)) {
                    if (entry.rebaseOrigin(rebase.compensation, ticket.originRevision + 1)) {
                        entry.accept(sample, currentTimeMsValue) }
                    continue
                }
                // Once a candidate carries an origin operation, a stale or
                // malformed sample for that identity cannot fall through to
                // ordinary acceptance in the previous coordinate system.
                continue
            }
            let state = entry.originState()
            let sameChannel = sample.channelGeneration == state.channelGeneration
            // An ordinary receipt can outlive cancellation/recreation after a
            // prior rebase. Its pixels still use the same accepted layout:
            // acknowledge them on the recreated, origin-zero channel while
            // preserving its latest target. A rebased live channel cannot be
            // overwritten by an older channel's coordinate system.
            if ((sameChannel && sample.originRevision != state.originRevision) ||
                (!sameChannel && state.originRevision != 0)) {
                continue
            }
            entry.accept(sample, currentTimeMsValue)
        }
        if (stagedRevision > positionCommittedRevisionValue && stagedRevision <= positionMutationRevisionValue) {
            positionCommittedRevisionValue = stagedRevision
        }
    }

    public func positionTargetFor(identityKey: String): ?CjguiComposableUiPositionValue {
        let index = positionIndexOf(identityKey)
        if (index < 0) { return None }
        return Some(positionEntries[index].target())
    }

    public func positionAcceptedFor(identityKey: String): ?CjguiComposableUiPositionValue {
        let index = positionIndexOf(identityKey)
        if (index < 0) { return None }
        return Some(positionEntries[index].accepted())
    }

    public func isPositionActiveFor(identityKey: String): Bool {
        let index = positionIndexOf(identityKey)
        return index >= 0 && positionEntries[index].isActive()
    }

    public func stopPositionAtAccepted(identityKey: String, nowMs: Float64): Bool {
        let index = positionIndexOf(identityKey)
        if (index < 0 || !cjguiAnimationIsFiniteScalar(nowMs) || nowMs < positionEntries[index].lastTime()) {
            return false
        }
        positionEntries[index].stopAtAccepted(nowMs)
        positionMutationRevisionValue += 1
        return true
    }

    public func cancelPosition(identityKey: String): Bool {
        let index = positionIndexOf(identityKey)
        if (index < 0) { return false }
        let _ = positionEntries.remove(at: index)
        positionMutationRevisionValue += 1
        return true
    }

    func convergePositions(): Unit {
        for (entry in positionEntries) {
            if (entry.converge()) { positionMutationRevisionValue += 1 }
        }
    }

    private static func validPosition(value: CjguiComposableUiPositionValue): Bool {
        return cjguiAnimationIsFiniteScalar(value.x) && cjguiAnimationIsFiniteScalar(value.y) &&
            value.x >= -1024.0 && value.x <= 1024.0 && value.y >= -1024.0 && value.y <= 1024.0
    }

    public func targetFor(identityKey: String): ?Float64 {
        let index = indexOf(identityKey)
        if (index < 0) {
            return None
        }
        return Some(entries[index].target())
    }

    public func presentedFor(identityKey: String): ?Float64 {
        let index = indexOf(identityKey)
        if (index < 0) {
            return None
        }
        return Some(entries[index].presented())
    }

    public func isActiveFor(identityKey: String): Bool {
        let index = indexOf(identityKey)
        if (index < 0) {
            return false
        }
        return entries[index].isActive()
    }

    /// 取消一个身份上的绑定。返回真表示确有绑定被移除。
    public func cancel(identityKey: String): Bool {
        let index = indexOf(identityKey)
        if (index < 0) {
            return false
        }
        let _ = entries.remove(at: index)
        // 取消恢复了该节点的 accepted 样式，画面需要一次重新投影。
        presentationMutationRevisionValue += 1
        return true
    }

    public func cancelEffectGroupOpacity(identityKey: String): Bool {
        let index = effectGroupIndexOf(identityKey)
        if (index < 0) { return false }
        let _ = effectGroupEntries.remove(at: index)
        presentationMutationRevisionValue += 1
        return true
    }

    public func cancelAll(): Unit {
        if (hasAnyBinding()) {
            presentationMutationRevisionValue += 1
        }
        entries.clear()
        effectGroupEntries.clear()
        colorEntries.clear()
        if (positionEntries.size > 0) { positionMutationRevisionValue += 1 }
        positionEntries.clear()
    }

    /// 把所有活动通道立即收敛到目标（减少动态效果切换、窗口关闭前的确定收尾）。
    public func convergeAll(): Unit {
        for (entry in entries) {
            entry.converge()
        }
        for (entry in effectGroupEntries) {
            entry.converge()
        }
        for (entry in colorEntries) {
            entry.converge()
        }
        for (entry in positionEntries) {
            if (entry.converge()) { positionMutationRevisionValue += 1 }
        }
        if (hasAnyBinding()) {
            presentationMutationRevisionValue += 1
        }
    }

    /// 按“本轮实际存在的 accepted 节点槽位”清理绑定。`liveBindings` 只包含窗口
    /// accepted 场景里真实投影的节点，值是它们的完整槽位身份。被移除、换代或
    /// 同槽换 resource/action/节点种类的身份在这里释放——包括已经收敛（inactive）
    /// 的残留绑定，旧完成不会落在新实例上。
    public func reconcileAccepted(liveBindings: HashMap<String, CjguiComposableUiAnimationBinding>): Unit {
        if (entries.size == 0 && effectGroupEntries.size == 0 && colorEntries.size == 0 && positionEntries.size == 0) {
            return
        }
        if (entries.size > 0) {
            let remaining = ArrayList<CjguiComposableUiNodePaintAnimation>()
            for (entry in entries) {
                if (CjguiComposableUiAnimationDriver.isLive(entry, liveBindings)) {
                    remaining.add(entry)
                }
            }
            if (remaining.size != entries.size) {
                entries = remaining
            }
        }
        if (colorEntries.size > 0) {
            let remainingColors = ArrayList<CjguiComposableUiNodePaintColorAnimation>()
            for (entry in colorEntries) {
                if (CjguiComposableUiAnimationDriver.isLiveColor(entry, liveBindings)) {
                    remainingColors.add(entry)
                }
            }
            if (remainingColors.size != colorEntries.size) {
                colorEntries = remainingColors
            }
        }
        if (positionEntries.size > 0) {
            let remainingPositions = ArrayList<CjguiComposableUiNodePositionAnimation>()
            for (entry in positionEntries) {
                if (let Some(binding) <- liveBindings.get(entry.identityKey)) {
                    if (binding.matches(entry.binding)) { remainingPositions.add(entry) }
                }
            }
            if (remainingPositions.size != positionEntries.size) {
                positionEntries = remainingPositions
            }
        }
        reconcileEffectGroupAccepted(liveBindings)
    }

    public func reconcileEffectGroupAccepted(liveBindings: HashMap<String, CjguiComposableUiAnimationBinding>): Unit {
        if (effectGroupEntries.size == 0) { return }
        let remaining = ArrayList<CjguiComposableUiNodePaintAnimation>()
        for (entry in effectGroupEntries) {
            if (CjguiComposableUiAnimationDriver.isLive(entry, liveBindings)) {
                remaining.add(entry)
            }
        }
        if (remaining.size != effectGroupEntries.size) {
            effectGroupEntries = remaining
        }
    }

    private static func isLive(entry: CjguiComposableUiNodePaintAnimation,
        liveBindings: HashMap<String, CjguiComposableUiAnimationBinding>): Bool {
        if (let Some(binding) <- liveBindings.get(entry.identityKey)) {
            return binding.matches(entry.binding)
        }
        return false
    }

    private static func isLiveColor(entry: CjguiComposableUiNodePaintColorAnimation,
        liveBindings: HashMap<String, CjguiComposableUiAnimationBinding>): Bool {
        if (let Some(binding) <- liveBindings.get(entry.identityKey)) {
            return binding.matches(entry.binding)
        }
        return false
    }

    private static func sameColorSet(left: CjguiComposableUiPaintColorSet, right: CjguiComposableUiPaintColorSet): Bool {
        return CjguiComposableUiColorChannelAnimation.sameColor(left.background, right.background) &&
            CjguiComposableUiColorChannelAnimation.sameColor(left.border, right.border) &&
            CjguiComposableUiColorChannelAnimation.sameColor(left.textColor, right.textColor)
    }

    private func indexOf(identityKey: String): Int64 {
        var index: Int64 = 0
        while (index < entries.size) {
            if (entries[index].identityKey == identityKey) {
                return index
            }
            index += 1
        }
        return -1
    }

    private func colorIndexOf(identityKey: String): Int64 {
        var index: Int64 = 0
        while (index < colorEntries.size) {
            if (colorEntries[index].identityKey == identityKey) {
                return index
            }
            index += 1
        }
        return -1
    }

    private func positionIndexOf(identityKey: String): Int64 {
        var index: Int64 = 0
        while (index < positionEntries.size) {
            if (positionEntries[index].identityKey == identityKey) { return index }
            index += 1
        }
        return -1
    }

    private func effectGroupIndexOf(identityKey: String): Int64 {
        var index: Int64 = 0
        while (index < effectGroupEntries.size) {
            if (effectGroupEntries[index].identityKey == identityKey) { return index }
            index += 1
        }
        return -1
    }

    static func clampUnit(value: Float64): Float64 {
        if (value.isNaN()) {
            return 1.0
        }
        if (value <= 0.0) {
            return 0.0
        }
        if (value >= 1.0) {
            return 1.0
        }
        return value
    }
}
