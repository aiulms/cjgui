package cjgui

import std.math.*
import std.time.*
import std.overflow.*

/// Cangjie-owned vertical viewport for ORDINARY content. It deliberately does
/// not reuse the virtual-list state: it carries no selection, row or
/// materialization semantics, so a handwritten, generated or composite author
/// shares ONE viewport without inheriting list behavior.
///
/// Requested and accepted facts are kept apart: a wheel gesture only raises a
/// request, and the layout reports the extents and clamped offset it really
/// solved. A caller can therefore never read a pending request as accepted, and
/// content that shrank never leaves an out-of-range offset behind.
///
/// Stability: experimental. This is the minimal public seam for shared view
/// state while the generated scroll/split layout package evolves; the shape may
/// change, and applications should keep owning their business values.
// H2（r10/Astra）：滚动物理策略是**每窗口的不可变声明**，不是一个可变的
// 全局开关。全局变量会让两个窗口互相串扰（关闭一个窗口会改变另一个窗口的
// 行为），也无法在窗口之间分别验收。声明值经 `configureScrollPhysics` 写入
// 窗口，`scrollPhysicsInfo()` 公布声明值/实际生效值/支持状态与规范。
public enum CjguiComposableUiScrollPhysicsPolicy {
    /// 默认：共同核心不合成任何额外惯性。系统自身的滚动/惯性保持单次消费。
    | PlatformDefault
    /// 实验策略：固定指数衰减的有界惯性（参数见规范字符串）。
    | ExperimentalExponential
}

/// 一次滚动活动推进的结果。**必须区分**“这一次有没有改变 requested 位置”
/// 与“之后还需不需要继续推进”：
///  - 只有 `changed` 才请求刷新；否则亚像素累计帧会白刷一帧。
///  - 只要 `active` 就必须安排下一次有界唤醒，否则长睡宿主会漏掉后续位移。
///  - 停止但仍有位置变化（含部分移动后触边）必须交付末帧：`changed=true`、
///    `active=false`。
public struct CjguiComposableUiActivityStep {
    public let changed: Bool
    public let active: Bool
    public init(changed: Bool, active: Bool) {
        this.changed = changed
        this.active = active
    }
}

/// Experimental identity for one source coordinate origin. A map identity may
/// stay the same while its local byte zero changes, so all four fields take
/// part in the binding comparison.
public class CjguiComposableUiScrollOriginBinding {
    public let ownerIdentity: String
    public let ownerVersion: Int64
    public let mapIdentity: String
    public let layoutOrigin: String
    public init(ownerIdentity: String, ownerVersion: Int64, mapIdentity: String, layoutOrigin: String) {
        this.ownerIdentity = ownerIdentity
        this.ownerVersion = ownerVersion
        this.mapIdentity = mapIdentity
        this.layoutOrigin = layoutOrigin
    }
    public func matches(other: CjguiComposableUiScrollOriginBinding): Bool {
        return ownerIdentity == other.ownerIdentity && ownerVersion == other.ownerVersion &&
            mapIdentity == other.mapIdentity && layoutOrigin == other.layoutOrigin
    }
}

/// Frozen proof for a passive layout-origin handoff. The package-private
/// constructor keeps ordinary product code from inventing accepted geometry;
/// the window creates tickets from its accepted scene and the real text map.
public class CjguiComposableUiScrollOriginAnchor {
    public let viewportIdentity: Int64
    public let windowToken: Int64
    public let acceptedSolve: Int64
    public let requestGeneration: Int64
    public let acceptedBinding: CjguiComposableUiScrollOriginBinding
    public let sourceAnchor: String
    public let localByte: Int64
    public let nodeId: Int64
    public let body: String
    public let oldStyle: String
    public let oldWidth: Int64
    public let oldNodeRelativeViewportY: Int64
    public let acceptedOffset: Int64
    public let requestedOffset: Int64
    public let pixelRemainder: Float64
    public let glyphRelativeY: Float64
    let acceptedNode: CjguiComposableUiLayoutNode
    init(viewportIdentity: Int64, windowToken: Int64, acceptedSolve: Int64, requestGeneration: Int64,
        acceptedBinding: CjguiComposableUiScrollOriginBinding, sourceAnchor: String, localByte: Int64,
        nodeId: Int64, body: String, oldStyle: String, oldWidth: Int64, oldNodeRelativeViewportY: Int64,
        pixelRemainder: Float64, glyphRelativeY: Float64, acceptedNode: CjguiComposableUiLayoutNode,
        acceptedOffset!: Int64 = 0, requestedOffset!: Int64 = 0) {
        this.viewportIdentity = viewportIdentity
        this.windowToken = windowToken
        this.acceptedSolve = acceptedSolve
        this.requestGeneration = requestGeneration
        this.acceptedBinding = acceptedBinding
        this.sourceAnchor = sourceAnchor
        this.localByte = localByte
        this.nodeId = nodeId
        this.body = body
        this.oldStyle = oldStyle
        this.oldWidth = oldWidth
        this.oldNodeRelativeViewportY = oldNodeRelativeViewportY
        this.acceptedOffset = acceptedOffset
        this.requestedOffset = requestedOffset
        this.pixelRemainder = pixelRemainder
        this.glyphRelativeY = glyphRelativeY
        this.acceptedNode = acceptedNode
    }
}

public class CjguiComposableUiScrollViewport {
    // The window INSTANCE that accepted a scene containing this viewport. A
    // viewport is per-window view state: sharing ONE mutable object between two
    // windows would let either window's wheel/edit silently move the other's
    // accepted geometry, so a second window's candidate is refused instead.
    private var ownerWindowTokenValue: Int64 = 0
    // Lifetime identity / accepted-structure stamp; see
    // CjguiComposableUiSplitState.
    private let viewStateIdentityValue: Int64 = CjguiComposableUiViewStateAllocator.allocate()
    private var liveStampValue: Int64 = 0
    private var requestedOffsetValue: Int64 = 0
    private var acceptedOffsetValue: Int64 = 0
    private var contentExtentValue: Int64 = 0
    private var viewportExtentValue: Int64 = 0
    // Logical offsets remain in the source map's original coordinate domain.
    // The origin only converts that absolute request into the local layout
    // offset used by the current bounded window.
    private var acceptedOriginOffsetValue: Int64 = 0
    private var stagedOriginOffsetValue: Int64 = 0
    private var acceptedOriginBindingValue: ?CjguiComposableUiScrollOriginBinding = None
    private var stagedOriginBindingValue: ?CjguiComposableUiScrollOriginBinding = None
    private var stagedOriginAnchorValue: ?CjguiComposableUiScrollOriginAnchor = None
    private var acceptedOriginSourceContextValue: ?CjguiScrollOriginSourceContext = None
    private var stagedOriginOwnerRebaseValue: ?CjguiComposableUiScrollOriginOwnerRebase = None
    private var solvedOriginOwnerRebaseValue: ?CjguiComposableUiScrollOriginOwnerRebase = None
    // Preserve the proof for a completed passive-origin candidate separately
    // from the mutable pending ticket that a later request may retire.
    private var solvedOriginAnchorValue: ?CjguiComposableUiScrollOriginAnchor = None
    private var solvedOriginBindingValue: ?CjguiComposableUiScrollOriginBinding = None
    private var stagedOriginTargetNodeIdValue: Int64 = -1
    private var stagedOriginTargetLocalByteValue: Int64 = -1
    private var stagedOriginNavigationValue: Bool = false
    // A source destination may not exist while an intermediate loading scene
    // is accepted. Only an explicit binding staged for this navigation can
    // consume its intent; the layout also freezes that request generation.
    private var stagedOriginNavigationBoundValue: Bool = false
    private var solvedOriginNavigationGenerationValue: Int64 = -1
    private var originStagePendingValue: Bool = false
    private var originStageRefusalValue: String = ""
    private var stagedOriginTicketRequestGenerationValue: Int64 = -1
    private var acceptedSolveCountValue: Int64 = 0
    // H2：请求代次。每一次**有效**的请求变化（显式请求 / 初始化定位 / 夹紧 /
    // 惯性写入）都推进它。候选把「布局实际读到的代次」与 extents 一起冻结；
    // 提交时只有代次仍然相同才把 requested 收敛为 accepted，否则说明在读到
    // 与提交之间又来了更新的请求（B），必须按新合法范围夹紧后保留 B 的身份。
    private var requestGenerationValue: Int64 = 0
    private var stagedRequestGenerationValue: Int64 = 0
    private var acceptedRequestGenerationValue: Int64 = 0
    // The layout's CANDIDATE facts for the solve currently in flight. They are
    // promoted only when the window accepts the scene that contains this
    // viewport, so a rejected/early-returned candidate can never leak into the
    // accepted facts the previous scene is still using.
    private var stagedContentExtentValue: Int64 = 0
    private var stagedViewportExtentValue: Int64 = 0
    private var stagedOffsetValue: Int64 = 0
    private var stagedSolvedValue: Bool = false

    /// The offset the next build should use.
    public func offset(): Int64 {
        return requestedOffsetValue
    }
    /// The offset the current accepted scene was laid out with.
    public func acceptedOffset(): Int64 {
        return acceptedOffsetValue
    }
    public func contentExtent(): Int64 {
        return contentExtentValue
    }
    /// Candidate facts frozen by the layout solve in flight. They become the
    /// accepted facts when this scene commits; a rejected candidate is never
    /// observable through the installed scene, so the accessibility projection
    /// can carry them without becoming a second state owner.
    func projectedOffset(): Int64 {
        return if (stagedSolvedValue) { stagedOffsetValue } else { acceptedOffsetValue }
    }
    func projectedContentExtent(): Int64 {
        return if (stagedSolvedValue) { stagedContentExtentValue } else { contentExtentValue }
    }
    func projectedViewportExtent(): Int64 {
        return if (stagedSolvedValue) { stagedViewportExtentValue } else { viewportExtentValue }
    }
    func projectedMinimumOffset(): Int64 {
        return if (originStagePendingValue) { stagedOriginOffsetValue } else { acceptedOriginOffsetValue }
    }
    /// Smallest absolute request represented by the currently accepted local
    /// coordinate window.
    public func minimumOffset(): Int64 {
        return acceptedOriginOffsetValue
    }
    public func acceptedOriginOffset(): Int64 {
        return acceptedOriginOffsetValue
    }
    /// Candidate origin, when one is waiting for its scene to be accepted.
    public func pendingOriginOffset(): Int64 {
        return if (originStagePendingValue) { stagedOriginOffsetValue } else { acceptedOriginOffsetValue }
    }
    public func acceptedOriginBinding(): ?CjguiComposableUiScrollOriginBinding {
        return acceptedOriginBindingValue
    }
    public func acceptedCoordinateOrigin(): ?CjguiComposableUiScrollOriginBinding {
        return acceptedOriginBindingValue
    }
    public func stagedOriginAnchor(): ?CjguiComposableUiScrollOriginAnchor {
        return stagedOriginAnchorValue
    }
    public func pendingOriginAnchor(): ?CjguiComposableUiScrollOriginAnchor {
        return stagedOriginAnchorValue
    }
    func acceptedOriginSourceContext(): ?CjguiScrollOriginSourceContext { return acceptedOriginSourceContextValue }
    func recordAcceptedOriginSource(session: CjguiTextSession, bindingEpoch: UInt64): Unit {
        let selected = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return }
        let binding = match (acceptedOriginBindingValue) { case Some(value) => value; case None => return }
        if (session.isBound() && selected.documentId.size > 0 && selected.sessionEpoch > 0 &&
            selected.version == binding.ownerVersion) {
            acceptedOriginSourceContextValue = Some(CjguiScrollOriginSourceContext(selected,
                session.contextEpochValue(), bindingEpoch))
        }
    }
    func pendingOriginOwnerRebase(): ?CjguiComposableUiScrollOriginOwnerRebase { return stagedOriginOwnerRebaseValue }
    private func retireOriginOwnerRebase(): Unit {
        if (let Some(value) <- stagedOriginOwnerRebaseValue) { value.retire() }
        if (let Some(value) <- solvedOriginOwnerRebaseValue) { value.retire() }
        stagedOriginOwnerRebaseValue = None; solvedOriginOwnerRebaseValue = None
    }
    public func stagedOriginTargetNodeId(): Int64 {
        return stagedOriginTargetNodeIdValue
    }
    public func stagedOriginTargetLocalByte(): Int64 {
        return stagedOriginTargetLocalByteValue
    }
    public func stagedOriginNavigation(): Bool {
        return stagedOriginNavigationValue
    }
    public func originStagePending(): Bool {
        return originStagePendingValue
    }
    func originStageRefusal(): String {
        return originStageRefusalValue
    }
    func layoutCoordinateOriginBinding(): ?CjguiComposableUiScrollOriginBinding {
        return if (let Some(binding) <- stagedOriginBindingValue) { Some(binding) } else { acceptedOriginBindingValue }
    }
    /// Claims this viewport for one window instance. Returns false when a
    /// DIFFERENT window already accepted a scene containing it: the caller must
    /// refuse its own candidate rather than let two windows share one mutable
    /// view object.
    public func claimOwner(windowToken: Int64): Bool {
        if (windowToken <= 0) {
            return false
        }
        if (ownerWindowTokenValue == 0) {
            ownerWindowTokenValue = windowToken
            return true
        }
        return ownerWindowTokenValue == windowToken
    }
    /// The window instance that owns this viewport, or 0 while unclaimed.
    public func ownerWindowToken(): Int64 {
        return ownerWindowTokenValue
    }
    /// Releases this viewport for the window that owned it. Only the owning
    /// window token may release, so a rejected or foreign window can never drop
    /// another window's rights.
    public func releaseOwner(windowToken: Int64): Bool {
        if (windowToken <= 0 || ownerWindowTokenValue != windowToken) {
            return false
        }
        ownerWindowTokenValue = 0
        return true
    }
    /// Lifetime identity; see `viewStateIdentityValue`.
    public func viewStateIdentity(): Int64 {
        return viewStateIdentityValue
    }
    /// Framework bookkeeping for one accepted-structure walk.
    func markLive(stamp: Int64): Unit {
        liveStampValue = stamp
    }
    func liveStamp(): Int64 {
        return liveStampValue
    }
    public func viewportExtent(): Int64 {
        return viewportExtentValue
    }
    public func acceptedSolveCount(): Int64 {
        return acceptedSolveCountValue
    }
    public func maximumOffset(): Int64 {
        let span = contentExtentValue - viewportExtentValue
        return if (span > acceptedOriginOffsetValue) { span } else { acceptedOriginOffsetValue }
    }
    public func hasPendingRequest(): Bool {
        return requestedOffsetValue != acceptedOffsetValue || originStagePendingValue
    }
    /// Requests an offset for the NEXT build. It is clamped to the extents the
    /// layout last accepted and is never reported as accepted by itself.
    public func requestOffset(offset: Int64): Bool {
        let clamped = if (stagedOriginNavigationValue) {
            let localMaximum = if (contentExtentValue > acceptedOriginOffsetValue + viewportExtentValue) {
                contentExtentValue - acceptedOriginOffsetValue - viewportExtentValue
            } else { 0 }
            if (offset < 0) { 0 } else if (offset > localMaximum) { localMaximum } else { offset }
        } else {
            clamp(offset)
        }
        if (clamped == requestedOffsetValue) {
            return false
        }
        requestedOffsetValue = clamped
        requestGenerationValue += 1
        // A request after ticket issuance retires the ticket even when the
        // accepted scene has not moved yet.
        this.retireOriginOwnerRebase()
        stagedOriginAnchorValue = None
        stagedOriginTicketRequestGenerationValue = -1
        if (!stagedOriginNavigationValue && originStagePendingValue) {
            stagedOriginBindingValue = acceptedOriginBindingValue
            originStagePendingValue = false
        }
        return true
    }
    /// Stage a binding change for the next canonical solve. Passive changes need
    /// a ticket frozen from the current accepted scene; first binding and an
    /// explicit navigation may start at the local origin without one.
    public func stageCoordinateOrigin(binding: CjguiComposableUiScrollOriginBinding,
        anchor!: ?CjguiComposableUiScrollOriginAnchor = None, targetNodeId!: Int64 = -1,
        targetLocalByte!: Int64 = -1,
        ownerRebase!: ?CjguiComposableUiScrollOriginOwnerRebase = None): String {
        if (binding.ownerIdentity.size == 0 || binding.mapIdentity.size == 0 || binding.layoutOrigin.size == 0) {
            originStageRefusalValue = "scroll_origin_binding_invalid"
            return "scroll_origin_binding_invalid"
        }
        if (stagedOriginNavigationValue) {
            stagedOriginNavigationBoundValue = true
            stagedOriginBindingValue = Some(binding)
            stagedOriginAnchorValue = None
            stagedOriginTargetNodeIdValue = -1
            stagedOriginTargetLocalByteValue = -1
            stagedOriginTicketRequestGenerationValue = -1
            originStagePendingValue = true
            originStageRefusalValue = ""
            return "scroll_origin_navigation"
        }
        if (let Some(accepted) <- acceptedOriginBindingValue) {
            if (accepted.matches(binding)) {
                stagedOriginBindingValue = Some(binding)
                stagedOriginAnchorValue = None
                stagedOriginTargetNodeIdValue = -1
                stagedOriginTargetLocalByteValue = -1
                stagedOriginTicketRequestGenerationValue = -1
                stagedOriginNavigationValue = false
                originStagePendingValue = false
                originStageRefusalValue = ""
                return "scroll_origin_unchanged"
            }
            // A new owner version or source-map identity may describe ordinary
            // content edits in the same coordinate system. Rebind it with the
            // next canonical scene, without reusing an old geometry ticket.
            // A changed owner or layout origin still requires a passive anchor.
            if (accepted.ownerIdentity == binding.ownerIdentity &&
                accepted.layoutOrigin == binding.layoutOrigin) {
                stagedOriginBindingValue = Some(binding)
                stagedOriginAnchorValue = None
                stagedOriginTargetNodeIdValue = -1
                stagedOriginTargetLocalByteValue = -1
                stagedOriginTicketRequestGenerationValue = -1
                stagedOriginNavigationValue = false
                originStagePendingValue = true
                originStageRefusalValue = ""
                return "scroll_origin_rebound"
            }
        } else if (acceptedSolveCountValue == 0) {
            // A discarded first preparation is still only a candidate. No
            // accepted origin exists for a handoff ticket to certify yet.
            stagedOriginBindingValue = Some(binding)
            stagedOriginAnchorValue = None
            stagedOriginTargetNodeIdValue = -1
            stagedOriginTargetLocalByteValue = -1
            stagedOriginTicketRequestGenerationValue = -1
            stagedOriginNavigationValue = false
            originStagePendingValue = true
            originStageRefusalValue = ""
            return "scroll_origin_initial"
        }
        if (let Some(ticket) <- anchor) {
            let acceptedMatches = if (let Some(accepted) <- acceptedOriginBindingValue) {
                accepted.matches(ticket.acceptedBinding)
            } else {
                false
            }
            let rebasedVersionMatches = match (ownerRebase) {
                case Some(value) => value.matches(ticket, binding, targetNodeId, targetLocalByte)
                case None => false
            }
            if (ticket.viewportIdentity != viewStateIdentityValue || ticket.windowToken <= 0 ||
                ticket.windowToken != ownerWindowTokenValue || ticket.acceptedSolve != acceptedSolveCountValue ||
                ticket.requestGeneration != requestGenerationValue || !acceptedMatches ||
                ticket.localByte != targetLocalByte ||
                ticket.oldWidth <= 0 ||
                ticket.acceptedBinding.ownerIdentity != binding.ownerIdentity ||
                (ticket.acceptedBinding.ownerVersion != binding.ownerVersion && !rebasedVersionMatches)) {
                originStageRefusalValue = "scroll_origin_anchor_stale"
                return "scroll_origin_anchor_stale"
            }
            stagedOriginBindingValue = Some(binding)
            stagedOriginAnchorValue = Some(ticket)
            stagedOriginOwnerRebaseValue = if (rebasedVersionMatches) { ownerRebase } else { None }
            stagedOriginTargetNodeIdValue = targetNodeId
            stagedOriginTargetLocalByteValue = targetLocalByte
            stagedOriginTicketRequestGenerationValue = ticket.requestGeneration
            originStagePendingValue = true
            originStageRefusalValue = ""
            return "scroll_origin_anchor_staged"
        }
        originStageRefusalValue = "scroll_origin_handoff_required"
        return "scroll_origin_handoff_required"
    }
    /// Active navigation intentionally resets the local layout origin to zero.
    /// It has its own request generation and supersedes any passive ticket.
    public func requestOriginNavigation(): Unit {
        stagedOriginNavigationValue = true
        stagedOriginNavigationBoundValue = false
        stagedOriginBindingValue = acceptedOriginBindingValue
        this.retireOriginOwnerRebase()
        stagedOriginAnchorValue = None
        stagedOriginTargetNodeIdValue = -1
        stagedOriginTargetLocalByteValue = -1
        stagedOriginTicketRequestGenerationValue = -1
        originStagePendingValue = true
        requestedOffsetValue = 0
        requestGenerationValue += 1
        originStageRefusalValue = ""
    }
    /// Candidate layout origin, without publishing it as accepted state.
    func layoutOriginOffset(): Int64 {
        return if (originStagePendingValue && stagedOriginNavigationValue) { 0 } else { acceptedOriginOffsetValue }
    }
    func stageResolvedOrigin(offset: Int64): Unit {
        stagedOriginOffsetValue = if (allowsSignedOriginCoordinates() || offset >= 0) { offset } else { 0 }
        if (stagedOriginNavigationValue) {
            stagedOriginOffsetValue = 0
        }
        originStagePendingValue = stagedOriginBindingValue.isSome() &&
            (if (let Some(accepted) <- acceptedOriginBindingValue) {
                if (let Some(staged) <- stagedOriginBindingValue) { !accepted.matches(staged) } else { false }
            } else { true }) || stagedOriginNavigationValue
    }
    func beginCoordinateOriginSolve(): Unit {
        solvedOriginAnchorValue = None
        solvedOriginBindingValue = None
        solvedOriginNavigationGenerationValue = -1
    }
    func freezeSolvedCoordinateOrigin(ticket: CjguiComposableUiScrollOriginAnchor): Bool {
        if (!stagedOriginTicketIsCurrent(ticket)) { return false }
        solvedOriginAnchorValue = Some(ticket)
        solvedOriginBindingValue = stagedOriginBindingValue
        solvedOriginOwnerRebaseValue = stagedOriginOwnerRebaseValue
        return true
    }
    func stagedOriginTicketIsCurrent(ticket: CjguiComposableUiScrollOriginAnchor): Bool {
        if (let Some(proof) <- stagedOriginOwnerRebaseValue) {
            let target = match (stagedOriginBindingValue) { case Some(value) => value; case None => return false }
            if (!proof.matches(ticket, target, stagedOriginTargetNodeIdValue, stagedOriginTargetLocalByteValue)) { return false }
        }
        if (requestGenerationValue != ticket.requestGeneration ||
            acceptedSolveCountValue != ticket.acceptedSolve || ownerWindowTokenValue != ticket.windowToken ||
            ticket.viewportIdentity != viewStateIdentityValue || stagedOriginTicketRequestGenerationValue !=
            ticket.requestGeneration) {
            return false
        }
        if (let Some(current) <- stagedOriginAnchorValue) {
            return current.requestGeneration == ticket.requestGeneration && current.acceptedSolve == ticket.acceptedSolve &&
                current.windowToken == ticket.windowToken && current.sourceAnchor == ticket.sourceAnchor &&
                current.nodeId == ticket.nodeId && current.localByte == ticket.localByte
        }
        return false
    }
    /// Window admission guard for the short interval between layout and scene
    /// acceptance. A normal newer scroll may follow the existing A-then-B
    /// commit rule; a passive coordinate handoff cannot publish after its proof
    /// ticket has been retired.
    func canCommitCoordinateOrigin(): Bool {
        if (solvedOriginNavigationGenerationValue >= 0 &&
            (!stagedOriginNavigationValue || !stagedOriginNavigationBoundValue ||
                solvedOriginNavigationGenerationValue != requestGenerationValue)) { return false }
        if (stagedSolvedValue) {
            let bindingMatches = match (solvedOriginBindingValue) {
                case Some(solved) => if (let Some(current) <- layoutCoordinateOriginBinding()) {
                    solved.matches(current)
                } else { false }
                case None => layoutCoordinateOriginBinding().isNone()
            }
            if (!bindingMatches) { return false }
        }
        if (let Some(ticket) <- solvedOriginAnchorValue) {
            let acceptedMatches = if (let Some(accepted) <- acceptedOriginBindingValue) {
                accepted.matches(ticket.acceptedBinding)
            } else { false }
            let candidateBindingMatches = if (let Some(binding) <- solvedOriginBindingValue) {
                binding.ownerIdentity == ticket.acceptedBinding.ownerIdentity &&
                    (binding.ownerVersion == ticket.acceptedBinding.ownerVersion ||
                        if (let Some(proof) <- solvedOriginOwnerRebaseValue) {
                            proof.matches(ticket, binding, stagedOriginTargetNodeIdValue, stagedOriginTargetLocalByteValue)
                        } else { false })
            } else { false }
            let stagedBindingMatches = if (let Some(solved) <- solvedOriginBindingValue) {
                if (let Some(current) <- stagedOriginBindingValue) { solved.matches(current) } else { false }
            } else { false }
            return ticket.viewportIdentity == viewStateIdentityValue &&
                ticket.windowToken == ownerWindowTokenValue && ticket.acceptedSolve == acceptedSolveCountValue &&
                ticket.requestGeneration == requestGenerationValue &&
                ticket.requestedOffset == requestedOffsetValue && ticket.acceptedOffset == acceptedOffsetValue &&
                acceptedMatches && candidateBindingMatches && stagedBindingMatches &&
                originStageRefusalValue.size == 0
        }
        return originStageRefusalValue.size == 0
    }
    /// The declaration's INITIAL value for a brand-new instance. Unlike
    /// `requestOffset` it does not clamp against extents that are not known yet:
    /// the first accepted solve clamps it like any other request, so a later
    /// refresh that re-submits the same structure cannot reset the view state of
    /// an instance that already exists.
    public func requestInitialOffset(offset: Int64): Unit {
        let next = if (offset > 0) {
            offset
        } else {
            0
        }
        if (next != requestedOffsetValue) {
            requestedOffsetValue = next
        }
        this.retireOriginOwnerRebase()
        stagedOriginAnchorValue = None
        stagedOriginTicketRequestGenerationValue = -1
        if (!stagedOriginNavigationValue && originStagePendingValue) {
            stagedOriginBindingValue = acceptedOriginBindingValue
            originStagePendingValue = false
        }
        // 初始化定位也是一次请求：它必须使先前在途候选的确认失效，否则首帧
        // 之后、接受之前的定位会被旧候选的提交吞掉。
        requestGenerationValue += 1
    }

    /// 请求代次（诊断/测试只读）：它与 requested 值同源，任何有效写入都推进。
    public func requestGeneration(): Int64 {
        return requestGenerationValue
    }

    /// Experimental: request identity carried by the currently accepted solve.
    /// Offset refinement can change its geometry without changing this identity;
    /// a rejected candidate or a later pending request cannot publish it.
    public func acceptedRequestGeneration(): Int64 {
        return acceptedRequestGenerationValue
    }

    public func scrollBy(delta: Int64): Bool {
        return requestOffset(requestedOffsetValue.saturatingAdd(delta))
    }

    // H2（r10/Astra）：松手减速滚动活动。**截止积分**的解析衰减模型，使用显式
    // 单调时间；活动属于本 viewport（窗口实例 + 稳定身份）。速度阈值交点
    // T = min(Tmax, τ·ln(|v_s|/ε)) 在启动时算定，积分终点一律截到 min(真实年龄,
    // T)：长暂停、掉帧、首步 2600ms 都交付同一个约定终值，不丢掉整段。
    // 实验性声明：稳定性等级 experimental，由窗口策略开启（手写与生成 scrollArea
    // 同源）；不在样例分别调 native 常量。
    private var inertialVelocityPxPerMs: Float64 = 0.0   // 全程初始速度 v_s
    private var inertialStart: MonoTime = MonoTime.now()
    private var inertialLastObserved: MonoTime = MonoTime.now()
    /// 已积分时间（截到截止点）。这是“积分年龄”，不是真实观察年龄——
    /// 真实年龄由 start/lastObserved 表达，两者不可混用同一字段。
    private var inertialIntegratedNs: Int64 = 0
    /// 截止时刻（相对 start，ns）。速度阈值交点与 Tmax 的较小者。
    private var inertialStopNs: Int64 = 0
    private var inertialSubPixelRemainder: Float64 = 0.0
    private var inertialGeneration: Int64 = 0
    /// 本 viewport 生效的滚动物理策略。窗口接受候选时写入；默认平台默认值
    /// （不合成额外惯性）。
    private var scrollPhysicsPolicyValue: CjguiComposableUiScrollPhysicsPolicy =
        CjguiComposableUiScrollPhysicsPolicy.PlatformDefault

    /// 滚动物理策略（experimental）：速度低于该值（px/ms）即停止。
    public static let inertialStopVelocityPxPerMs: Float64 = 0.01
    /// 指数衰减时间常数（ms）：每经过 τ，速度乘 1/e（解析衰减，帧率无关）。
    public static let inertialDecayTauMs: Float64 = 325.0
    /// 单次惯性总时长上界（ms），防止极端输入长跑。
    public static let inertialMaxDurationMs: Int64 = 2500

    /// 速度阈值交点（ms）：T = min(Tmax, τ·ln(|v_s|/ε))。
    /// |v_s| <= ε 时为 0——等于阈值即不启动，最小契约。
    public static func inertialCutoffMs(initialSpeed: Float64): Float64 {
        let epsilon = CjguiComposableUiScrollViewport.inertialStopVelocityPxPerMs
        if (initialSpeed <= epsilon) {
            return 0.0
        }
        let tau = CjguiComposableUiScrollViewport.inertialDecayTauMs
        let logT = tau * log(initialSpeed / epsilon)
        let limit = Float64(CjguiComposableUiScrollViewport.inertialMaxDurationMs)
        return if (logT < limit) {
            logT
        } else {
            limit
        }
    }

    /// 区间解析积分位移：v_s·τ·(e^(-t0/τ) − e^(-t1/τ))，单位为逻辑 px。
    /// 每段都用**全程初始速度**乘这个式子——绝不能用当前速度去乘
    /// (1 − e^(-Δ/τ))，两者相差一个已经衰减掉的因子。
    public static func inertialDisplacementPx(initialSpeed: Float64, fromMs: Float64, toMs: Float64): Float64 {
        if (toMs <= fromMs) {
            return 0.0
        }
        let tau = CjguiComposableUiScrollViewport.inertialDecayTauMs
        return initialSpeed * tau * (exp(-fromMs / tau) - exp(-toMs / tau))
    }

    /// 写入本 viewport 的策略（窗口在候选接受时写入；非法值不改变现状）。
    public func setScrollPhysicsPolicy(policy: CjguiComposableUiScrollPhysicsPolicy): Unit {
        scrollPhysicsPolicyValue = policy
    }

    public func scrollPhysicsPolicy(): CjguiComposableUiScrollPhysicsPolicy {
        return scrollPhysicsPolicyValue
    }

    /// 记录一次松手速度（由速度估计器在 END 后写入；正方向 = 内容向上滚动）。
    /// 返回 true 表示启动了惯性活动。有限性、阈值与截止时间在这里一次判清：
    /// NaN/Inf、极端有限数与「速度不超过阈值」都不启动。
    public func beginInertialScroll(velocityPxPerMs: Float64, now: MonoTime): Bool {
        if (!this.inertialScrollEnabled()) {
            return false
        }
        // NaN/Inf 准入拒绝（复核反例：不制造速度）。
        if (velocityPxPerMs != velocityPxPerMs || abs(velocityPxPerMs) > 1.0e300) {
            return false
        }
        let cutoffMs = CjguiComposableUiScrollViewport.inertialCutoffMs(abs(velocityPxPerMs))
        if (cutoffMs <= 0.0) {
            return false
        }
        inertialVelocityPxPerMs = velocityPxPerMs
        inertialStart = now
        inertialLastObserved = now
        inertialIntegratedNs = 0
        inertialStopNs = Int64(cutoffMs * 1_000_000.0)
        inertialSubPixelRemainder = 0.0
        inertialGeneration += 1
        return true
    }

    /// 一次惯性推进（由窗口 pump 周期调用）：截止积分 + 集中量化。
    /// 返回 `(changed, active)`，两者语义见 `CjguiComposableUiActivityStep`。
    public func stepInertialScroll(now: MonoTime): CjguiComposableUiActivityStep {
        if (inertialVelocityPxPerMs == 0.0) {
            return CjguiComposableUiActivityStep(false, false)
        }
        // NaN/Inf 准入：不制造速度（复核反例）。
        if (inertialVelocityPxPerMs != inertialVelocityPxPerMs || abs(inertialVelocityPxPerMs) > 1.0e300) {
            this.endInertialScroll()
            return CjguiComposableUiActivityStep(false, false)
        }
        let ageNs = (now - inertialStart).toNanoseconds()
        let observedNs = (now - inertialLastObserved).toNanoseconds()
        if (observedNs < 0) {
            // 时钟倒退：终结活动（不制造位移），也不回滚已经产生的请求。
            this.endInertialScroll()
            return CjguiComposableUiActivityStep(false, false)
        }
        if (observedNs == 0) {
            // 重复时刻：活动仍然有效，但不制造位移、也不白刷一帧。
            return CjguiComposableUiActivityStep(false, true)
        }
        let clampedAge = if (ageNs < inertialStopNs) {
            ageNs
        } else {
            inertialStopNs
        }
        if (clampedAge <= inertialIntegratedNs) {
            // 已到截止点：不再积分。自然结束保留末次请求，由普通接受事务提交。
            this.endInertialScroll()
            return CjguiComposableUiActivityStep(false, false)
        }
        let fromMs = Float64(inertialIntegratedNs) / 1_000_000.0
        let toMs = Float64(clampedAge) / 1_000_000.0
        var displacement = CjguiComposableUiScrollViewport.inertialDisplacementPx(inertialVelocityPxPerMs,
            fromMs, toMs)
        inertialIntegratedNs = clampedAge
        inertialLastObserved = now
        // 有限速度也可能超出 Int64：在浮点转整数之前按**剩余合法距离**截断，
        // 不靠 abs(v) <= 1e300 兜底。
        let remaining = if (inertialVelocityPxPerMs > 0.0) {
            maximumOffset() - requestedOffsetValue
        } else {
            requestedOffsetValue - minimumOffset()
        }
        let bound = if (remaining > 0) {
            Float64(remaining)
        } else {
            0.0
        }
        if (displacement > bound) {
            displacement = bound
        }
        if (displacement < -bound) {
            displacement = -bound
        }
        // 集中量化：量化的是**累计位移**（不是绝对位置），跨帧保留亚像素余量。
        inertialSubPixelRemainder += displacement
        let wholeF = if (inertialSubPixelRemainder >= 0.0) {
            floor(inertialSubPixelRemainder)
        } else {
            ceil(inertialSubPixelRemainder)
        }
        var changed = false
        if (wholeF != 0.0) {
            let whole = Int64(wholeF)
            inertialSubPixelRemainder -= Float64(whole)
            changed = scrollBy(whole)
            if (!changed) {
                // 到达运动方向的边界：即使本次已经移动过一部分，也在本帧收敛，
                // 不等下一次“移动失败”才停。
                this.endInertialScroll()
                return CjguiComposableUiActivityStep(true, false)
            }
        }
        var active = inertialIntegratedNs < inertialStopNs
        if (active) {
            // 运动方向上已无可移动范围：立即收敛（不再等待整段积分跑完）。
            let atEdge = if (inertialVelocityPxPerMs > 0.0) {
                requestedOffsetValue >= maximumOffset()
            } else {
                requestedOffsetValue <= minimumOffset()
            }
            if (atEdge) {
                active = false
            }
        }
        if (!active) {
            this.endInertialScroll()
        }
        return CjguiComposableUiActivityStep(changed, active)
    }

    /// 新触摸/程序化定位立即停止惯性（外部不重复调用）。代次推进使旧票据失效。
    public func stopInertialScroll(): Unit {
        this.endInertialScroll()
    }

    /// 活动代次：换绑/停止/重开都推进；旧推进票据据此具名拒绝。
    public func inertialActivityGeneration(): Int64 {
        return inertialGeneration
    }

    private func endInertialScroll(): Unit {
        inertialVelocityPxPerMs = 0.0
        inertialSubPixelRemainder = 0.0
        inertialIntegratedNs = 0
        inertialStopNs = 0
        inertialGeneration += 1
    }

    public func isInertialScrollActive(): Bool {
        return inertialVelocityPxPerMs != 0.0
    }

    private func inertialScrollEnabled(): Bool {
        // 每窗口的不可变策略声明：只有显式声明实验策略的窗口才合成惯性。
        return match (scrollPhysicsPolicyValue) {
            case CjguiComposableUiScrollPhysicsPolicy.ExperimentalExponential => true
            case CjguiComposableUiScrollPhysicsPolicy.PlatformDefault => false
        }
    }

    /// One wheel step: `next` moves toward the end of the content, `previous`
    /// toward the start. An unknown direction is not a scroll.
    public func step(direction: String, step: Int64): Bool {
        let unit = if (step > 0) {
            step
        } else {
            1
        }
        if (direction == "next") {
            return scrollBy(unit)
        }
        if (direction == "previous") {
            return scrollBy(0 - unit)
        }
        return false
    }
    /// Reveals [start, end) of the content. Returns true when the request moved,
    /// so "already visible" and "a new scene is needed" stay distinguishable.
    public func reveal(start: Int64, end: Int64, margin!: Int64 = 0): Bool {
        let minimum = if (allowsSignedOriginCoordinates()) { minimumOffset() } else { 0 }
        let top = if (start - margin > minimum) {
            start - margin
        } else {
            minimum
        }
        let bottom = end + margin
        if (top < acceptedOffsetValue) {
            return requestOffset(top)
        }
        let visibleEnd = acceptedOffsetValue + viewportExtentValue
        if (bottom > visibleEnd) {
            return requestOffset(bottom - viewportExtentValue)
        }
        return false
    }
    /// Called by the layout with what THIS solve measured. These are candidate
    /// facts: they do not become accepted until the window accepts the scene that
    /// contains this viewport (`commitStagedExtents`). An empty scroll area stages
    /// zero content and a zero offset while keeping the viewport's real geometry.
    public func stageExtents(content: Int64, viewport: Int64, offset: Int64): Unit {
        stagedContentExtentValue = if (allowsSignedOriginCoordinates()) {
            content
        } else if (content > 0) { content } else { 0 }
        stagedViewportExtentValue = if (viewport > 0) {
            viewport
        } else {
            0
        }
        stagedOffsetValue = offset
        let stagedMinimum = if (originStagePendingValue) { stagedOriginOffsetValue } else { acceptedOriginOffsetValue }
        let stagedMaximum = if (stagedContentExtentValue - stagedViewportExtentValue > stagedMinimum) {
            stagedContentExtentValue - stagedViewportExtentValue
        } else { stagedMinimum }
        if (stagedOffsetValue < stagedMinimum) { stagedOffsetValue = stagedMinimum }
        if (stagedOffsetValue > stagedMaximum) { stagedOffsetValue = stagedMaximum }
        // 与 extents 一起冻结「布局实际读到的请求代次」。提交时只有代次仍然
        // 相同才说明布局读到的就是当前请求；否则必须保留后到请求的身份。
        stagedRequestGenerationValue = requestGenerationValue
        solvedOriginBindingValue = layoutCoordinateOriginBinding()
        solvedOriginNavigationGenerationValue = if (stagedOriginNavigationValue &&
            stagedOriginNavigationBoundValue) { requestGenerationValue } else { -1 }
        stagedSolvedValue = true
    }

    /// Refines geometry after the canonical child solve while retaining the
    /// request generation frozen by the earlier stageExtents call.
    func refineStagedExtents(content: Int64, viewport: Int64, offset: Int64): Unit {
        stagedContentExtentValue = if (allowsSignedOriginCoordinates()) {
            content
        } else if (content > 0) { content } else { 0 }
        stagedViewportExtentValue = if (viewport > 0) { viewport } else { 0 }
        stagedOffsetValue = offset
        let stagedMinimum = if (originStagePendingValue) { stagedOriginOffsetValue } else { acceptedOriginOffsetValue }
        let stagedMaximum = if (stagedContentExtentValue - stagedViewportExtentValue > stagedMinimum) {
            stagedContentExtentValue - stagedViewportExtentValue
        } else { stagedMinimum }
        if (stagedOffsetValue < stagedMinimum) { stagedOffsetValue = stagedMinimum }
        if (stagedOffsetValue > stagedMaximum) { stagedOffsetValue = stagedMaximum }
        stagedSolvedValue = true
    }

    /// Whether a solve staged facts that are not yet accepted.
    public func hasStagedExtents(): Bool {
        return stagedSolvedValue
    }

    /// Promotes the staged solve to the accepted facts. The pending request
    /// converges to the clamped offset the accepted scene really used **only when
    /// no newer request arrived between the layout read and this commit**;
    /// otherwise the newer request keeps its identity and is only re-clamped
    /// against the newly accepted extents.
    public func commitStagedExtents(): Unit {
        if (!stagedSolvedValue) {
            return
        }
        let acceptedOrigin = if (originStagePendingValue) { stagedOriginOffsetValue } else { acceptedOriginOffsetValue }
        let span = stagedContentExtentValue - stagedViewportExtentValue
        let maximum = if (span > acceptedOrigin) { span } else { acceptedOrigin }
        let clamped = if (stagedOffsetValue > maximum) {
            maximum
        } else if (stagedOffsetValue < acceptedOrigin) {
            acceptedOrigin
        } else {
            stagedOffsetValue
        }
        contentExtentValue = stagedContentExtentValue
        viewportExtentValue = stagedViewportExtentValue
        acceptedOriginOffsetValue = acceptedOrigin
        acceptedOffsetValue = clamped
        if (originStagePendingValue) {
            acceptedOriginBindingValue = stagedOriginBindingValue
            originStagePendingValue = false
            if (!stagedOriginNavigationValue || (stagedOriginNavigationBoundValue &&
                solvedOriginNavigationGenerationValue == requestGenerationValue)) {
                stagedOriginNavigationValue = false
                stagedOriginNavigationBoundValue = false
            }
            stagedOriginAnchorValue = None
            stagedOriginTargetNodeIdValue = -1
            stagedOriginTargetLocalByteValue = -1
        }
        if (requestGenerationValue == stagedRequestGenerationValue) {
            // 布局读到的就是这个请求：它已被呈现，不再待决。
            requestedOffsetValue = acceptedOffsetValue
        } else {
            // 提交前又来了更新的请求（B）。只按**新的**合法范围夹紧后保留它的
            // 身份：A 的接受只能确认 A，不能覆盖 B；也不把它记成 B 已确认。
            // 夹紧后恰好等于 accepted 时无需重复提交同一位置，代次已经区分了两者。
            let rebased = clamp(requestedOffsetValue)
            requestedOffsetValue = rebased
        }
        this.retireOriginOwnerRebase()
        acceptedRequestGenerationValue = stagedRequestGenerationValue
        acceptedSolveCountValue += 1
        stagedSolvedValue = false
        solvedOriginAnchorValue = None
        solvedOriginBindingValue = None
        solvedOriginNavigationGenerationValue = -1
    }

    /// Drops the staged solve of a candidate the window did NOT accept. The
    /// accepted facts stay exactly as the previous scene left them and the
    /// pending request is preserved, so the next legal refresh can present it
    /// instead of silently forgetting or mislabelling it.
    public func discardStagedExtents(): Unit {
        if (stagedOriginOwnerRebaseValue.isSome() || solvedOriginOwnerRebaseValue.isSome()) {
            this.retireOriginOwnerRebase()
            stagedOriginAnchorValue = None
            stagedOriginTicketRequestGenerationValue = -1
            stagedOriginBindingValue = acceptedOriginBindingValue
            originStagePendingValue = false
        }
        stagedSolvedValue = false
        solvedOriginAnchorValue = None
        solvedOriginBindingValue = None
        solvedOriginNavigationGenerationValue = -1
    }
    /// Content can shrink or disappear: the requested offset never keeps an
    /// out-of-range value that would show blank space. If this actually changes
    /// the request it ALSO advances the request generation — a clamp is a real
    /// write to the request and must not become a generation-free entry point.
    public func clampToAccepted(): Unit {
        let clamped = clamp(requestedOffsetValue)
        if (clamped == requestedOffsetValue) {
            return
        }
        requestedOffsetValue = clamped
        requestGenerationValue += 1
    }
    private func clamp(offset: Int64): Int64 {
        if (!allowsSignedOriginCoordinates() && offset < 0) {
            return 0
        }
        if (offset < acceptedOriginOffsetValue) {
            return acceptedOriginOffsetValue
        }
        let maximum = maximumOffset()
        return if (offset > maximum) {
            maximum
        } else {
            offset
        }
    }
    private func allowsSignedOriginCoordinates(): Bool {
        return acceptedOriginBindingValue.isSome() || stagedOriginBindingValue.isSome()
    }
}
