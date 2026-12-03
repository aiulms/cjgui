package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.overflow.*
import std.random.*
import std.sync.*
import std.time.*

private func cjguiOwnerTraceTargetNumber(name: String): UInt64 {
    if (let Some(value) <- getVariable(name)) { return UInt64.tryParse(value) ?? 0u64 }
    return 0u64
}

// This identifier is deliberately separate from the renderer's session token:
// clients may compare it in a window projection, but it grants no native
// operation.  The process nonce prevents a restarted/rebound endpoint from
// reusing a prior window name, while the locked counter makes concurrent
// windows and reopened instances distinct in one process.
private class CjguiComposableUiWindowSessionIdentityAllocator {
    private static let allocationLock = Mutex()
    private static let processNonce = Random().nextUInt64()
    private static var nextWindowGeneration: Int64 = 1

    public static func allocate(): String {
        return synchronized(CjguiComposableUiWindowSessionIdentityAllocator.allocationLock) {
            let generation = CjguiComposableUiWindowSessionIdentityAllocator.nextWindowGeneration
            CjguiComposableUiWindowSessionIdentityAllocator.nextWindowGeneration += 1
            return "cjgui_window_${CjguiComposableUiWindowSessionIdentityAllocator.processNonce}_${generation}"
        }
    }
}

/// Allocates the per-PROCESS identity of one window INSTANCE. Shared mutable view
/// state (scroll viewport, split size, active tab page) belongs to exactly one
/// window, so the framework needs a cheap way to name that window without
/// building a second global registry.
private class CjguiComposableUiWindowInstanceAllocator {
    private static let allocationLock = Mutex()
    private static var nextInstanceToken: Int64 = 1

    public static func allocate(): Int64 {
        return synchronized(CjguiComposableUiWindowInstanceAllocator.allocationLock) {
            let token = CjguiComposableUiWindowInstanceAllocator.nextInstanceToken
            CjguiComposableUiWindowInstanceAllocator.nextInstanceToken += 1
            return token
        }
    }
}

public class CjguiComposableUiWindow <: CjguiSharedOperationWindowProjectionProvider &
    CjguiSharedOperationWindowProgressProvider & CjguiSharedOperationTransferReceiptProvider &
    CjguiSharedOperationPositionMotionProvider & CjguiSharedOperationUiStructureProvider {
    private let controller: CjguiComposableUiController
    /// The per-process identity of THIS window instance, used to detect a
    /// declaration that tries to share one mutable view object between windows.
    private let instanceToken: Int64 = CjguiComposableUiWindowInstanceAllocator.allocate()
    // Presentation selection changes the native declaration before the source
    // proxy is focused. Keep a separate future source basis armed across that
    // gap; it is not active until an actual TextKit install receipt is read back.
    private let configuration: CjguiMacosApplicationWindowConfiguration
    private var sessionToken: UInt64
    private var isWindowOpen: Bool
    private let fileChoice = CjguiComposableUiFileChoice()
    /// The title the framework currently holds for this window: the startup
    /// configuration title, following any successful runtime update. It is
    /// presentation metadata, never an authorization or addressing identity.
    private var currentWindowTitle: String
    /// True when this window asked the native renderer to deliver explicit
    /// edit deltas for text nodes (see `rangeTextEditDeltaDeliveryEnabled`).
    private var textRangeEditDeltaDeliveryEnabled: Bool
    /// A range edit the application refused. The hidden proxy still holds the
    /// refused local text, so the next drain must roll it back to the value the
    /// owner actually accepted before any further delta is judged.
    private let proxyRecovery = CjguiWindowProxyRecovery()
    /// 1b(方案 R)：窗口拥有的正文会话。绑定之后，该节点的范围意图只经会话判决，
    /// 消费方不再有第二条写入路径；拒绝后的代理回滚也由窗口把**会话签发**的恢复
    /// 回执交回会话，消费方不必在 `buildUi` 里轮询自签自认。
    private var ownedTextSession: Option<CjguiTextSession> = None
    // Logical range-source lifetime; presentation TEXT surface epochs may change
    // within it, including the legitimate installation of the candidate owner.
    private var ownedRangeSourceEpoch: UInt64 = 0u64
    private let activationPrefixGate = CjguiMacActivationPrefixGate()
    private let activationOrderTraceEnabled = getVariable("CJGUI_ORIGINAL_ACTIVATION_ORDER_TRACE") == Some("1")
    private var deferredPairRevealNode: Int64 = -1
    private func activationPrefixPending(): Bool { activationPrefixGate.pending() }
    private func traceActivationPrefixMarker(phase: UInt32, prefix: InternalRendererActivationPrefix): Unit {
        if (prefix.nonce == 0u64) { return }
        let span = cjguiOwnerTraceRecord(3u32, sessionToken, ownerTraceTurnIdentity(), prefix.nonce,
            0u64, prefix.sessionGeneration, phase, 0u64)
        let _ = cjguiOwnerTraceRecord(4u32, sessionToken, ownerTraceTurnIdentity(), prefix.nonce,
            0u64, prefix.sessionGeneration, phase, span)
    }
    private var ownedTextSessionNodeId: Int64 = -1
    private var ownedTextSessionResourceId: Int64 = -1
    private var ownedTextSessionNodeKind: Int64 = -1
    private var detachedSourceReading: ?CjguiDetachedSourceReadingPane = None
    private var detachedSourceReadingSequence: UInt64 = 0u64
    // One currently focused presentation TEXT surface may use the same source
    // session. It is declared only after the accepted scene and native proxy
    // selection have been read back as the application's visible selection.
    private var presentationTextSessionNodeId: Int64 = -1
    private var presentationTextSessionResourceId: Int64 = -1
    private var presentationTextSessionSceneVersion: Int64 = -1
    private let composition = CjguiWindowComposition()
    private var staleOwnedSelectionEvents: Int64 = 0
    private var ownerTurnBudget: ?CjguiOwnerTurnBudget = None
    private var ownerTurnBudgetExplicit: Bool = false
    private var servicingSharedWaitTail: Bool = false
    private let preparation = CjguiWindowPreparationState()
    // Diagnostic-only bounded history. The first rejection freezes this ring
    // before the ordinary owner trace can overwrite the causal transition.
    private let candidateFailureTraceEnabled: Bool = getVariable("CJGUI_CANDIDATE_FIRST_FAILURE").isSome()
    private let sourceStaleTraceEnabled: Bool = getVariable("CJGUI_SOURCE_SCENE_STALE_TRACE").isSome()
    private var tracedSourceStaleRequest: Int64 = -1
    private let candidateFailureTrace: Array<String> = Array<String>(96, { _ => "" })
    private var candidateFailureTraceCursor: Int64 = 0
    private var candidateFailureTraceCount: Int64 = 0
    private var candidateFailureTraceLatched: Bool = false
    private var candidateFailureTraceOwnerHandoff: UInt64 = 0u64
    private var candidateFailureTraceOperation: String = "operation=startup"
    private let layoutSliceTraceEnabled = getVariable("CJGUI_LAYOUT_SLICE_TRACE") == Some("1")
    private var layoutSliceTraceCount: Int64 = 0
    private var layoutSliceTraceWall: UInt64 = 0u64
    private var layoutSliceTraceCpu: UInt64 = UInt64.Max
    private var layoutSliceTraceThread: UInt64 = UInt64.Max
    private let preparationCorrelationEnabled: Bool = getVariable("CJGUI_PREPARATION_CORRELATION").isSome()
    private let preparationCorrelationEndSemantic: String =
        getVariable("CJGUI_PREPARATION_CORRELATION_END_SEMANTIC_PREFIX") ?? ""
    private let preparationCorrelationSelection: Bool =
        getVariable("CJGUI_PREPARATION_CORRELATION_FIRST_DRAG_SELECTION") == Some("1")
    private var preparationCorrelationArmed: Bool = false
    private var preparationCorrelationTransfer: UInt64 = 0u64
    private var preparationCorrelationTarget: Int64 = -1
    private let preparationCorrelationRows: Array<?CjguiPreparationCorrelationRow> =
        Array<?CjguiPreparationCorrelationRow>(1024, { _ => None })
    private var preparationCorrelationCount: Int64 = 0
    private var preparationCorrelationOverflow: Bool = false
    private var preparationCorrelationEnded: Bool = false

    @When[os == "macOS"]
    private func preparationCorrelationThread(): UInt64 {
        return unsafe { cjgui_internal_renderer_owner_thread_id() }
    }
    @When[os != "macOS"]
    private func preparationCorrelationThread(): UInt64 { return UInt64.Max }

    private func recordPreparationCorrelation(key: String, facts: String): Unit {
        if (!preparationCorrelationEnabled || preparationCorrelationEnded ||
            (preparationCorrelationSelection && !preparationCorrelationArmed)) { return }
        let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
        let beforeThread = preparationCorrelationThread()
        let cpu = unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
        let afterThread = preparationCorrelationThread()
        let thread = if (beforeThread == afterThread) { beforeThread } else { UInt64.Max }
        let trace = this.beginOwnerTracePhase(399u32)
        this.endOwnerTracePhase(399u32, trace)
        if (preparationCorrelationCount > 0) {
            let previous = preparationCorrelationRows[preparationCorrelationCount - 1].getOrThrow()
            if (previous.key == key && previous.lastThread == thread) {
                previous.repeats += 1; previous.lastNs = now; previous.lastCpuNs = cpu
                previous.lastThread = thread; previous.traceEnd = trace; return
            }
        }
        if (preparationCorrelationCount == 1024) { preparationCorrelationOverflow = true; return }
        let deadline = match (ownerTurnBudget) { case Some(value) => value.deadlineNs(); case None => 0u64 }
        preparationCorrelationRows[preparationCorrelationCount] = Some(CjguiPreparationCorrelationRow(key,
            "${facts} deadline_ns=${deadline}", now, cpu, trace, thread))
        preparationCorrelationCount += 1
    }

    private func finishPreparationCorrelation(scene: CjguiComposableUiScene, frame: Int64): Unit {
        if (!preparationCorrelationEnabled || preparationCorrelationEnded ||
            (preparationCorrelationSelection && !preparationCorrelationArmed) ||
            (!preparationCorrelationSelection && preparationCorrelationEndSemantic.size == 0)) { return }
        var body = false
        for (node in scene.nodes()) {
            if ((if (preparationCorrelationSelection) { node.nodeId == preparationCorrelationTarget }
                else { node.semanticId.startsWith(preparationCorrelationEndSemantic) }) && node.value.size > 0) {
                body = true; break
            }
        }
        if (!body) { return }
        let currentTransfer = match (textSelectionTransfer.active()) {
            case Some(value) => if (value.active) { value.candidate.transferId } else { 0u64 }
            case None => 0u64
        }
        recordPreparationCorrelation("promote:${scene.version}",
            "phase=promote reason=first_body_accepted scene=${scene.version} frame=${frame} request=${refreshRequestEpoch} " +
                "original_transfer=${preparationCorrelationTransfer} current_active_transfer=${currentTransfer} " +
                "same_transfer=${currentTransfer == preparationCorrelationTransfer}")
        preparationCorrelationEnded = true
        println("CJGUI_PREPARATION_CORRELATION_BEGIN session=${sessionToken} scene=${scene.version} frame=${frame} " +
            "records=${preparationCorrelationCount} capacity=1024 overflow=${preparationCorrelationOverflow} " +
            "cpu_basis=native_trace_same_thread_only")
        var index: Int64 = 0
        while (index < preparationCorrelationCount) {
            let row = preparationCorrelationRows[index].getOrThrow()
            println("CJGUI_PREPARATION_CORRELATION session=${sessionToken} row=${index} " +
                "first_ns=${row.firstNs} last_ns=${row.lastNs} first_cpu_ns=${row.firstCpuNs} last_cpu_ns=${row.lastCpuNs} " +
                "first_tid=${row.firstThread} last_tid=${row.lastThread} " +
                "trace_begin=${row.traceBegin} trace_end=${row.traceEnd} repeats=${row.repeats} ${row.facts}")
            index += 1
        }
        println("CJGUI_PREPARATION_CORRELATION_END session=${sessionToken} overflow=${preparationCorrelationOverflow}")
        getStdOut().flush()
    }

    private func armOwnerCandidateFailureTrace(handoff: CjguiOwnerSelectionHandoff,
        selected: CjguiSourceSelectionSnapshot): Unit {
        if (!candidateFailureTraceEnabled || candidateFailureTraceOwnerHandoff == handoff.identity) { return }
        candidateFailureTraceOwnerHandoff = handoff.identity
        candidateFailureTraceCursor = 0
        candidateFailureTraceCount = 0
        candidateFailureTraceLatched = false
        candidateFailureTraceOperation = "operation=owner_after handoff=${handoff.identity} " +
            "before=${handoff.before.version} after=${selected.version} choice_revision=${selected.revision} " +
            "source=${selected.anchorByte}:${selected.focusByte} operation_start_ns=${this.ownerPhaseStarted()}"
        println("CJGUI_CANDIDATE_OPERATION_BEGIN session=${sessionToken} ${candidateFailureTraceOperation}")
        this.recordCandidateLifecycle("owner_after_sealed", "original_result_choice")
    }

    private func recordCandidateLifecycle(phase: String, reason: String,
        failure!: Bool = false): Unit {
        if ((!candidateFailureTraceEnabled || candidateFailureTraceLatched) &&
            (!preparationCorrelationEnabled || preparationCorrelationEnded)) { return }
        var basis = "candidate=none"
        var progress = "candidate=none"
        if (let Some(value) <- preparation.nativeCandidate()) {
            basis = "candidate=${value.preparationId} scene=${value.paintScene.version} " +
                "previous=${value.previousScene.version}:${nativeInputScene.version} " +
                "declared=${value.declaredVersion}:${controller.uiSceneVersion()} dependency=${value.preparationDependency}:${this.currentPreparationDependency()} " +
                "owner=${value.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                "request=${value.requestEpoch}:${value.viewportDemandEpoch}:${refreshRequestEpoch} " +
                "binding=${value.bindingEpoch}:${textSessionBindingEpoch} " +
                "focus=${value.focus[0]},${value.focus[1]},${value.focus[2]}:" +
                "${focusedNodeId},${focusedResourceId},${focusedNodeKind} " +
                "cursor=${value.packet.nextLocalNode()}:${value.packet.nextNativeNode()} " +
                "native=${value.packet.nativeBegun} ready=${value.packet.ready}"
            progress = basis
        } else if (let Some(value) <- layoutPreparation.staticLayout()) {
            basis = "layout=${value.attemptId} scene=${value.candidateVersion} " +
                "previous=${value.previousNativeSceneVersion}:${nativeInputScene.version} " +
                "declared=${value.declaredVersion}:${controller.uiSceneVersion()} dependency=${value.preparationDependency}:${this.currentPreparationDependency()} " +
                "owner=${value.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                "request=${value.requestEpoch}:${refreshRequestEpoch} " +
                "binding=${value.bindingEpoch}:${textSessionBindingEpoch} " +
                "focus=${value.focus[0]},${value.focus[1]},${value.focus[2]}:" +
                "${focusedNodeId},${focusedResourceId},${focusedNodeKind} " +
                value.diagnosticProgress(true)
            progress = "layout=${value.attemptId} scene=${value.candidateVersion} " +
                "declared=${value.declaredVersion}:${controller.uiSceneVersion()} dependency=${value.preparationDependency}:${this.currentPreparationDependency()} " +
                "owner=${value.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                "request=${value.requestEpoch}:${refreshRequestEpoch} binding=${value.bindingEpoch}:${textSessionBindingEpoch} " +
                value.diagnosticProgress(false)
        }
        var gesture = 0u64
        if (let Some(value) <- pointerInput.activeTextCapture()) { gesture = value.gestureEpoch }
        var scroll = ""
        for (bindingIndex in 0..scrollState.acceptedScrollBindingCount()) {
            let record = scrollState.acceptedBindingAt(bindingIndex)
            if (scroll.size >= 512) { break }
            let value = record.viewport
            scroll += " viewport=${value.viewStateIdentity()}:${value.requestGeneration()}:" +
                "${value.acceptedRequestGeneration()}:${value.offset()}:${value.acceptedOffset()}"
        }
        let remaining = if (let Some(value) <- ownerTurnBudget) { value.remainingMicroseconds() } else { -1 }
        let record = "CJGUI_CANDIDATE_LIFECYCLE session=${sessionToken} ${candidateFailureTraceOperation} turn=${ownerTraceTurnIdentity()} " +
            "gesture=${gesture} phase=${phase} reason=${reason} native_status=${lastNativeStatus} startup=${startupPhase} " +
            "refresh=${refreshRequested} budget_us=${remaining} ${basis}${scroll}"
        recordPreparationCorrelation("${phase}:${reason}:${progress}",
            "turn=${ownerTraceTurnIdentity()} phase=${phase} reason=${reason} startup=${startupPhase} " +
                "gesture=${gesture} refresh=${refreshRequested} budget_us=${remaining} ${basis}${scroll}")
        if (!candidateFailureTraceEnabled || candidateFailureTraceLatched) { return }
        candidateFailureTrace[candidateFailureTraceCursor] = record
        candidateFailureTraceCursor = (candidateFailureTraceCursor + 1) % 96
        if (candidateFailureTraceCount < 96) { candidateFailureTraceCount += 1 }
        if (!failure) { return }
        candidateFailureTraceLatched = true
        println("CJGUI_CANDIDATE_FIRST_FAILURE session=${sessionToken} ${candidateFailureTraceOperation} phase=${phase} reason=${reason} " +
            "records=${candidateFailureTraceCount} capacity=96")
        var index: Int64 = 0
        while (index < candidateFailureTraceCount) {
            println(candidateFailureTrace[(candidateFailureTraceCursor + 96 - candidateFailureTraceCount + index) % 96])
            index += 1
        }
        getStdOut().flush()
    }

    /// Share one allowance across the consumer's complete serialized loop.
    /// Attaching does not begin/reset it, including inside callbacks.
    public func useOwnerTurnBudget(budget: CjguiOwnerTurnBudget): Unit {
        cancelPreparedCandidate("owner_budget_changed")
        ownerTurnBudget = Some(budget)
        ownerTurnBudgetExplicit = true
    }

    func attachedOwnerTurnBudget(): ?CjguiOwnerTurnBudget { return ownerTurnBudget }
    func hasExplicitOwnerTurnBudget(): Bool { return ownerTurnBudgetExplicit }

    // Ordinary hosts share one stable budget object. Explicit attachments
    // remain caller-owned; adopting a different shared default cancels only
    // that obsolete preparation, through the established change seam.
    func installDefaultOwnerTurnBudget(budget: CjguiOwnerTurnBudget): Unit {
        if (ownerTurnBudgetExplicit) { return }
        if (let Some(previous) <- ownerTurnBudget) {
            if (refEq(previous,budget)) { return }
            cancelPreparedCandidate("owner_budget_changed")
        }
        ownerTurnBudget = Some(budget)
    }

    // Attached consumers finish one shared wait only after all sibling hosts
    // and document jobs. This pump still services its accepted FIFO once.
    @When[os == "macOS"]
    func hasActiveOwnerSchedulingRound(): Bool {
        return match (ownerTurnBudget) { case Some(budget) => budget.isActive(); case None => false }
    }

    @When[os != "macOS"]
    func hasActiveOwnerSchedulingRound(): Bool { return false }

    // Only unresolved work or an actual animation/activity needs a short
    // continuation. Quiet windows wait for a native/resource/external signal.
    func ownerIdleWaitAllowance(requestedMs: UInt32, frameworkOwnsTurn!: Bool = false): UInt32 {
        if (!isWindowOpen || (!frameworkOwnsTurn && hasActiveOwnerSchedulingRound())) { return 0u32 }
        if (frameworkOwnsTurn) {
            if (let Some(budget) <- ownerTurnBudget) {
                if (budget.hasReadyContinuation()) { return 0u32 }
            }
            // A held candidate awaiting a worker/native completion already
            // has a wake source. Its mere existence is not a polling deadline.
            if (hasRetainedSceneContinuation() && !animationDriver.needsTick() &&
                !hasActiveWindowActivities() && !deferredEventWork && !closeIntentPending) {
                return requestedMs
            }
        }
        if (animationDriver.needsTick() || hasActiveWindowActivities() || refreshRequested ||
            presentSettlement.hasPending() || preparation.nativeCandidate().isSome() || deferredEventWork ||
            closeIntentPending || discardRetryReason.size > 0 || focusRequests.hasPendingSemanticFocus()) {
            return min(requestedMs, 16u32)
        }
        return requestedMs
    }

    private func ownerBudgetAdmits(reserveUs: Int64, phase: String): Bool {
        if (let Some(budget) <- ownerTurnBudget) {
            let admitted = if (phase == "refresh" || phase == "layout_advance" || phase == "layout_finish" ||
                phase == "prepared_advance" || phase == "prepared_submit") {
                budget.admitsRefresh(sessionToken, reserveUs)
            } else { budget.admits(reserveUs) }
            if (!admitted) {
                budget.needsReadyContinuation()
                recordPreparationCorrelation("budget:${phase}:${reserveUs}",
                    "turn=${ownerTraceTurnIdentity()} phase=budget_yield reserve_us=${reserveUs} " +
                        "budget_us=${budget.remainingMicroseconds()} original_phase=${phase}")
                this.traceOwnerPhase("budget_defer_${phase}", this.ownerPhaseStarted())
                return false
            }
        }
        return true
    }
    /// 换绑/销毁代次：native 在组合开始时快照声明里的这个值，旧队列事件带着它回来。
    /// 窗口拒绝代次不符的事件（具名，不落回 owner dispatcher），即使 node/resource
    /// 原地复用也一样。
    private var textSessionBindingEpoch: UInt64 = 0
    private var textSessionRangeDecisions: Int64 = 0
    /// 成功的零写入选区意图（移动/扩选）：有判决、无正文事务的第三类结果。
    private var textSessionZeroWriteSelections: Int64 = 0
    /// 释放前终局快照：close/discard 清零活计数后，消费方在窗口退出循环外读到的
    /// 仍是这份带绑定身份的不可变事实（指导复核：原 real-input 关闭前
    /// decisions=15、关闭后读 0）。
    private var textSessionTerminal: ?CjguiTextSessionTerminalCounters = None
    private var textSessionAcceptedEdits: Int64 = 0
    private var textSessionRefusedEdits: Int64 = 0
    private var lastTextSessionDecision: Option<CjguiTextSessionEdit> = None
    private var textSessionRestores: Int64 = 0
    private var textSessionRestoreFailures: Int64 = 0
    /// kind 52 组字相位的判决计数与最近原因（更新/提交/取消各计一次）。
    /// 组合重锚实验开关（0=关闭，-1=安装后重装 marked，-2=安装后保持未标记）。
    private var lastNativeStatus: Int32
    // Standard AppKit Quit is admitted as one process-level native intent.
    // It never becomes a controller action: the enclosing
    // `CjguiMacosApplication` consumes it and asks its established exit
    // decision provider during the ordinary application turn.
    private var applicationExitRequested: Bool
    private var renderedRoot: CjguiComposableUiNode
    private var renderedScene: CjguiComposableUiScene
    // External context can advance without a Metal submission when only
    // containment changes. Native FIFO intents must instead resolve against
    // the last scene that native actually displayed.
    private var nativeInputScene: CjguiComposableUiScene
    // The accepted projection native displayed immediately before
    // `nativeInputScene`. A pointer BEGIN carries the scene native was showing
    // when the OS delivered it, so an owner advance between delivery and drain
    // legitimately leaves it one boundary behind; retaining that boundary is
    // what lets the BEGIN path recognise the case instead of dropping the
    // gesture. Established capture already migrates across the same boundary in
    // `reconcilePointerCaptureAfterProjection`, so BEGIN was the only half
    // without a continuation.
    private var previousNativeInputScene: CjguiComposableUiScene
    private var acceptedSemanticBindings: HashMap<Int64, (String, UInt64)>
    private var acceptedWindowBackgroundToken: String = CjguiWindowBackgroundPolicy.OPAQUE
    // The native material appearance belongs to the accepted scene, rather
    // than the latest host offer while a present ticket is unresolved.
    private var acceptedWindowBackgroundColorScheme: UInt32 = 2u32
    private var observedWindowBackgroundEnvironmentRevision: UInt64 = 0u64
    private var windowBackgroundRecoveryRequested: Bool = false
    private var nextProjectionVersion: Int64
    // `refreshIfNeeded` consults this Cangjie-owned UI revision plus the
    // native resize revision before it asks the controller to build/layout.
    // It never substitutes a domain/content-only version for that contract.
    private var lastControllerSceneVersion: Int64
    // Promoted only with an accepted owner projection, never with a rejected
    // or still-pending candidate. -1 means no reliable owner revision exists.
    private var lastAcceptedBusinessOwnerRevision: Int64
    private var lastViewportResizeVersion: UInt64
    private var lastResourceCompletionVersion: UInt64
    // Failed candidates must retain the last successful conditions above for
    // truth, while separately remembering the condition already attempted.
    // Otherwise the same v2/resize delta repeatedly looks new after failure.
    private var lastAttemptedControllerSceneVersion: Int64
    private var lastAttemptedViewportResizeVersion: UInt64
    private var lastAttemptedResourceCompletionVersion: UInt64
    private var refreshRequested: Bool
    private var deferredInteractionPaint: Bool
    // A1 票据事务（Astra pending-transaction/answer.md 第 1/2 点）。native 拥有
    // 提交任务与原生资源；这里保存“结算这一次提交”所需的原事实快照，使
    // “提交新候选”和“查询原提交”拆开之后仍能只用原事实完成收尾，不读最新 owner。
    // 每窗口最多一个在途事务；attemptId 是它的护栏。
    private let presentSettlement = CjguiWindowPresentSettlement()
    // A1：close 在票据未决时的持久意图；结算完成后由刷新门自动完成关闭。
    private var closeIntentPending: Bool
    // A1：首帧以 PENDING 受理后的启动状态。native 已收下首帧票据（终态未定），
    // 会话与原事务保留，宿主继续泵送至 Ready/失败；真实 Ready 时清零。
    private var startingPending: Bool
    // A1：最近一次核心收尾未完整的命名原因（终止收敛路径的可观察出口）。
    private var lastSettlementFault: String
    // A1：destroy 被拒绝（未确认票据在结算槽）时保留会话，待结算后重试 discard。
    private var discardRetryReason: String
    // A1：刷新请求代际。等待期间新的 requestRefresh() 推进它；结算后只消费原事务
    // 记录的那个 epoch，更新的 epoch 必须触发下一轮刷新。这样「不可沿用原成功段
    // 无条件清 refreshRequested」不会把等待期间的新修改吞掉。
    private var refreshRequestEpoch: Int64
    private var deferredEventWork: Bool
    private var pendingRefreshReason: String
    private var lastNativeFailure: String
    // A rejected candidate names its reason in the progress fact; this mirror
    // exists so the SAME named reason is also visible in the process log
    // without a consumer polling windowProgress. Deduped per reason and reset
    // on every accepted scene, so a recovered window can report a fresh
    // refusal instead of being silent forever (home duplicate-id incident).
    private var lastReportedSceneRejection: String
    // The initial scene may fail before a progress snapshot exists. Keep the
    // first rejecting stage through teardown; a later destroy status must not
    // replace the cause that made start() return false.
    private var startupPhase: String
    private var firstStartupFailure: String
    private var windowSessionIdentity: String
    private var acceptedSceneVersion: Int64
    private var submittedSceneVersion: Int64
    /// 最近一次因手写非法效果被拒的声明路径；与 lastNativeFailure 的具名 reason
    /// 一起构成完整的拒绝证据。空串 = 无。
    private var lastRefusedEffectPathValue: String
    /// R6: additive location detail of the last rejected candidate layout
    /// (offending node / depth / limit / clip chain). Empty when the last
    /// candidate was accepted or has no structured layout detail. The machine
    /// reason (`layoutError`) is unchanged.
    private var lastCandidateLayoutDiagnosticValue: String = ""
    private var submittedFrameIndex: Int64
    private var lastGeometry: CjguiSharedOperationWindowGeometry = CjguiSharedOperationWindowGeometry.unavailable()
    private var observedMetalCompletionFrameIndex: Int64
    private var observedMetalFailureFrameIndex: Int64
    private var observedMetalGpuDurationMicros: Int64
    private var overlayDrawnSceneVersion: Int64
    private var effectSubmittedSceneVersion: Int64
    private var effectSubmittedFrameIndex: Int64
    private var effectSubmittedRadiusPoints: Int64
    private var effectModeCode: UInt32
    private var effectFallbackReasonCode: UInt32
    private var effectCompletionCode: UInt32
    private let diagnostics = CjguiWindowDiagnostics()
    private var buildPassCount: Int64
    private var layoutPassCount: Int64
    private var nativeSubmissionCount: Int64
    // Test-only: the FIRST reason this window stopped being open, so a bounded
    // scheduler probe can report why an instance retired instead of only that it
    // did. It records no business state and changes no close path.
    private var testCloseReason: String
    private var testCloseEventKind: Int64
    private var testCloseNativeStatus: Int32
    /// Opt-in, bounded write trace: one line per node the staging predicate
    /// REPLACED, with the first field that disagreed. It exists so a probe can
    /// tell a necessary write (the value that actually changed) from a repeated
    /// rewrite of untouched nodes; disabled it costs one boolean test per node
    /// and prints nothing.
    private var sceneWriteTraceEnabled: Bool
    private var tabsBindingTraceCount: Int64 = 0
    /// The most recent successful native submission, on the monotonic clock.
    private var lastNativeSubmissionSnapshotValue: ?CjguiComposableUiNativeSubmissionSnapshot
    /// Most-recent projection timings are diagnostics of the real normal
    /// window path. They do not describe domain latency or pixel visibility.
    private var lastBuildElapsedMs: Int64
    private var lastLayoutElapsedMs: Int64
    private var lastNativeMeasurementElapsedMs: Int64
    private var lastNativeStageAndSubmitElapsedMs: Int64
    private var lastNativeMeasurementCallCount: Int64
    private var lastLayoutReuseHitCount: Int64
    private var lastLayoutReuseMissCount: Int64
    private var lastLayoutReuseRevalidationNodeCount: Int64
    private var lastLayoutReuseReplayedNodeCount: Int64
    private var lastLayoutReuseEntryCount: Int64
    private var focusedNodeId: Int64
    private var focusedResourceId: Int64
    private var focusedNodeKind: Int64
    private var focusedSelectionStart: Int64
    private var focusedSelectionEnd: Int64
    private let readingLayoutFocus = CjguiWindowReadingLayoutFocus()
    // A local edit that the domain owner accepted can retain the already-live
    // NSTextStorage for one projection. This hint is cleared only after that
    // projection commits, so an external replacement cannot be masked.
    // One immediately preceding text generation can arrive while its
    // successor scene is being assembled.  Retain only the owner-accepted
    // value/identity needed to distinguish that local continuation from an
    // external replacement of the same field.
    // The continuation is an owner-approved handoff, not merely a matching
    // native scene.  A separately arriving external write can preserve the
    // same node/value while advancing the controller's durable revision, so
    // retain that revision as part of the one-event capability.
    // Pointer capture is deliberately limited to one stable node identity in
    // this window session.  It carries no application value: the controller
    // remains the owner of pane size/slider value and decides each phase.
    private let pointerCapture = CjguiWindowPointerCapture()
    private let pointerInput = CjguiWindowPointerInput()
    private let focusRequests = CjguiWindowFocusRequests()
    private let pageFocus = CjguiWindowPageFocus()
    // mac TEXT owns one original target certificate. It never changes the
    // native event's scene, binding epoch, or coordinates.
    // Explicit package-test injection. Production only reads the consumed
    // ticket sideband copied from the actual native FIFO item.

    // The framework owns these ephemeral visual identities. They are always
    // checked against the accepted native input scene before use; an owner
    // never writes hover/pressed/focus directly.
    private var hoveredInteractionNode: CjguiComposableUiLayoutNode
    // Set when a hover/leave over a node with accessibility help was handled
    // by the controller (for example by presenting a tooltip layer).
    private var hoverHelpDispatchApplied: Bool = false
    private var pressedInteractionNode: CjguiComposableUiLayoutNode
    private var pressLease: ?CjguiComposableUiPressLease = None
    private var lastAdmittedPressSequence: UInt64 = 0
    // A physical press may outlive a replacement projection.  Keep only the
    // terminal routing slot that must reject the paired activation when the
    // current action/scope is no longer the declaration seen at press-down.
    // This is framework-local input provenance, never an owner write or a
    // native business callback.
    private var suppressedPressActivationNode: CjguiComposableUiLayoutNode
    // Package-only trace values for the physical press terminal boundary.
    // They let probes prove whether a rebind was compared and its paired
    // activation consumed without exposing native routing to consumers.
    private var lastTerminalPressIdentityChanged: Bool
    private var lastPressActivationSuppressed: Bool
    private var interactionVersion: Int64
    private let layerFocus = CjguiWindowLayerFocus()
    private let modalReturns = CjguiWindowModalReturn()
    private var lastTextFocusBookmark: ?CjguiComposableUiPageFocusBookmark = None
    // Observe the existing restore transaction; this is not another restore queue.
    // One logical return owns its original bookmark across unsubmitted carrier
    // rebuilds. This is the latest carrier, not another restore queue/budget.
    private let inputLinkTraceEnabled: Bool = getVariable("CJGUI_INPUT_LINK_TRACE").isSome()
    private let ownerTraceTargetRaw: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_RAW")
    private let ownerTraceTargetSession: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_SESSION")
    private let ownerTraceTargetGeneration: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_GENERATION")
    private let ownerTraceTargetUserdata: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_EVENT_USERDATA")
    private let ownerTraceTargetSourcePid: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_EVENT_SOURCE_PID")
    private var ownerTraceChosenRaw: UInt64 = 0u64
    private var inputLinkTraceRows: UInt64 = 0u64
    private var inputLinkEventOrdinal: UInt64 = 0u64
    private let focusScrollTraceEnabled: Bool = getVariable("CJGUI_FOCUS_SCROLL_TRACE") == Some("1")
    private let viewportCommitTraceId = getVariable("CJGUI_VIEWPORT_COMMIT_TRACE") ?? ""
    private let viewportCommitTraceTarget: Int64 = Int64.tryParse(getVariable("CJGUI_VIEWPORT_COMMIT_TARGET") ?? "") ?? -1
    private let viewportCommitTraceAcceptedOnly = getVariable("CJGUI_VIEWPORT_COMMIT_ACCEPTED_ONLY") == Some("1")
    private var viewportCommitTraceRows: Int64 = 0
    // Refresh epoch, declaration revision, owner revision, text binding, viewport request.
    // Owner turn, refresh epoch, session, accepted input scene.
    private var focusScrollTraceRows: Int64 = 0
    private var focusScrollTraceRaw: UInt64 = 0u64
    private var focusScrollTraceOrdinal: UInt64 = 0u64
    private var focusScrollTraceNode: Int64 = -1
    // One context request owns a frozen target/selection while its declarative
    // layer is being installed and while a command is dispatched.
    private let contextMenu = CjguiWindowContextMenu()
    private let commandState = CjguiWindowCommandState()
    private let transferLedger = CjguiComposableUiTransferLedger()
    private let dataTransferState = CjguiWindowDataTransferState()
    // One renderer-bound measurer per open native session. Recreating this on
    // every refresh turns external read-only observation into repeated AppKit
    // shaping work and defeats the cache's safety bound.
    private var textMeasurer: CjguiInternalRendererTextMeasurer

    /// Experimental geometry query. A captured point outside a viewport uses
    /// the nearest visible intersection in this accepted scene. The consumer
    /// supplies its semantic candidate IDs; this grants no selection authority.
    private func acceptedVisibleTextPoint(node: CjguiComposableUiLayoutNode,
        x: Float64, y: Float64): ?(Float64, Float64) {
        let geometry = match (nativeInputScene.visualGeometryForId(node.nodeId)) {
            case Some(value) => value; case None => return None
        }
        return cjguiVisibleTextPoint(node, geometry, x, y)
    }

    public func nearestVisibleTextNodeAtAcceptedPoint(candidates: Array<Int64>,
        x: Float64, y: Float64): ?Int64 {
        return pointerInput.nearestTextNode(nativeInputScene, candidates, x, y)
    }

    /// The renderer's latest confirmed scene, frame and presentation time.
    /// This only reads a display receipt and does not accept a new scene.
    public func currentConfirmedPresentation(): ?(Int64, Int64, UInt64) {
        return if (isWindowOpen) { cjguiCurrentConfirmedPresentation(sessionToken) } else { None }
    }

    /// The accepted rect of a scene node as (x, y, width, height).
    public func nodeRect(nodeId: Int64): ?(Int64, Int64, Int64, Int64) {
        var x: Int64 = 0
        var y: Int64 = 0
        var w: Int64 = 0
        var h: Int64 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_node_rect(this.sessionToken, UInt64(nodeId), inout x, inout y, inout w,
                inout h)
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return None
        }
        return (x, y, w, h)
    }

    /// (isKey, isMain, isAppActive) for this window.
    public func windowActivationState(): ?(Bool, Bool, Bool) {
        var key: Int32 = 0
        var mainWindow: Int32 = 0
        var active: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_window_activation_state(this.sessionToken, inout key, inout mainWindow,
                inout active)
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return None
        }
        return (key != 0, mainWindow != 0, active != 0)
    }

    /// Bring this window to the front and make it key.
    public func activateWindow(): Bool {
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_activate_window(this.sessionToken)
        }
        return status == CJGUI_INTERNAL_RENDERER_OK
    }

    /// Current drawable content allocation in logical points, excluding native
    /// window chrome. Useful only when a public consumer needs a width before
    /// building content (for example a width-aware editor surface). Ordinary
    /// layouts should use grow/constraints. A read never accepts a scene or
    /// requests a frame; None means closed or the viewport is unavailable.
    /// Experimental (additive_only). Run the system directory chooser on the
    /// owner thread. Returns the selected absolute path or an empty string.
    public func chooseDirectory(): String {
        return match (chooseDirectoryResult()) {
            case CjguiDirectoryChoice.Selected(path) => path
            case _ => ""
        }
    }

    /// Experimental (additive_only). Keep a cancelled choice distinct from a
    /// platform failure so the caller can offer another way to enter a path.
    public func chooseDirectoryResult(): CjguiDirectoryChoice {
        return internalRendererChooseDirectory(sessionToken)
    }

    /// Experimental (additive_only), macOS. Admit one sheet for an existing
    /// file. Call on the window owner. Pending holds this request until one
    /// completion is delivered during a normal owner pump, or the window
    /// retires. File contents and access policy remain the consumer's work.
    public func beginFileChoice(onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        return beginFilePanel(None, "", onCompleted)
    }

    /// Experimental (additive_only), macOS. Select a path for a new file.
    /// Shares the window's Open request slot and completion lifecycle. The
    /// owner must perform the write and enforce its new-target policy.
    public func beginSaveFileChoice(suggestedName: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        return beginFilePanel(Some(suggestedName), "", onCompleted)
    }

    /// An absolute initial directory sets the starting location only.
    public func beginSaveFileChoice(suggestedName: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit, initialDirectory!: String): CjguiFileChoiceStart {
        return beginFilePanel(Some(suggestedName), initialDirectory, onCompleted)
    }

    private func beginFilePanel(suggestedSaveName: ?String, initialDirectory: String,
        onCompleted: (CjguiFileChoiceResult) -> Unit): CjguiFileChoiceStart {
        if (!isWindowOpen || closeIntentPending || deferredSafeClose || hostCloseDecisionRequested) {
            return CjguiFileChoiceStart.Failed("window_not_ready")
        }
        return fileChoice.begin(sessionToken, suggestedSaveName, initialDirectory, onCompleted)
    }

    private func finishFileChoice(): Bool {
        if (!isWindowOpen || closeIntentPending || deferredSafeClose || hostCloseDecisionRequested) { return false }
        return fileChoice.deliver(sessionToken)
    }

    /// Experimental (additive_only): write one UTF-8 string to the system
    /// pasteboard (clear-then-set, never reads). Convenience for handing a
    /// generated document path to another application.
    public func copyToPasteboard(text: String): Bool {
        return internalRendererCopyToPasteboard(text)
    }

    public func contentBounds(): ?CjguiComposableUiRect {
        if (!isWindowOpen) { return None }
        let viewport = internalRendererComposableViewport(sessionToken)
        if (viewport.status != CJGUI_INTERNAL_RENDERER_OK || viewport.width == 0u32 || viewport.height == 0u32) {
            return None
        }
        return Some(CjguiComposableUiRect(0, 0, Int64(viewport.width), Int64(viewport.height)))
    }

    /// The window's on-screen frame as (x, y, width, height) with a top-left
    /// origin, so a caller can place a synthetic pointer at a scene point.
    public func windowScreenFrame(): ?(Int64, Int64, Int64, Int64) {
        var x: Int64 = 0
        var y: Int64 = 0
        var w: Int64 = 0
        var h: Int64 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_window_frame(this.sessionToken, inout x, inout y, inout w, inout h)
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return None
        }
        return (x, y, w, h)
    }

    /// Read-only hit test: a scene point becomes a UTF-8 display byte offset plus
    /// a caret affinity. Geometry comes from the same attributed text the raster
    /// path draws, so a hit and a painted glyph cannot disagree.
    /// The raw status of a hit-test attempt, so a caller can distinguish "the
    /// node is not in the accepted scene yet" from a programming error.
    public func hitTestComposableTextStatus(nodeId: Int64, x: Float64, y: Float64): Int64 {
        var offset: UInt32 = 0
        var affinity: UInt32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_hit_test_composable_text(this.sessionToken, UInt64(nodeId), x, y,
                UInt64(nativeInputScene.version), inout offset, inout affinity)
        }
        return Int64(status)
    }

    public func hitTestComposableText(nodeId: Int64, x: Float64, y: Float64): ?(Int64, Int64) {
        var offset: UInt32 = 0
        var affinity: UInt32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_hit_test_composable_text(this.sessionToken, UInt64(nodeId), x, y,
                UInt64(nativeInputScene.version), inout offset, inout affinity)
        }
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return None
        }
        return (Int64(offset), Int64(affinity))
    }

    /// 一次 native 调用同时返回 (status, displayByte, affinity)：垂直导航核心用它
    /// 在同一张 scene 票据下区分「命中成功 / 场景过期 / 节点缺失 / 无持留排版」，
    /// 不再把失败折叠成 None（M1，2026-09-30）。`sceneTicket` 为 0 时取当前场景。
    /// Experimental captured-point option clamps to this same accepted node/clip.
    /// Default positioning keeps its existing off-viewport navigation semantics.
    public func hitTestComposableTextDetailed(nodeId: Int64, x: Float64, y: Float64,
        sceneTicket!: UInt64 = 0, clampToVisible!: Bool = false): (Int32, Int64, Int64) {
        let scene = if (sceneTicket != 0) { sceneTicket } else { UInt64(nativeInputScene.version) }
        var queryX = x; var queryY = y
        let presented: ?CjguiWindowPresentedTextEvent = if (sceneTicket == 0) {
            pointerInput.presentedTextAt(x, y, nativeInputScene.version)
        } else { None }
        if (let Some(value) <- presented) {
            let (mappedX, mappedY) = match (pointerInput.mapPresentedTextPoint(pointerContext(), value, nodeId, clampToVisible)) {
                case Some(point) => point
                case None =>
                    this.traceInputLink("pointer_presented_hit", "available=false node=${nodeId} event_ns=${value.eventTime} " +
                        "shown_scene=${value.scene} shown_frame=${value.frame} accepted_scene=${nativeInputScene.version}")
                    return (CJGUI_INTERNAL_RENDERER_SCENE_STALE, -1, 2)
            }
            queryX = mappedX; queryY = mappedY
            this.traceInputLink("pointer_presented_hit", "available=true node=${nodeId} event_ns=${value.eventTime} " +
                "shown_scene=${value.scene} shown_frame=${value.frame} accepted_scene=${nativeInputScene.version}")
        } else if (clampToVisible) {
            if (scene != UInt64(nativeInputScene.version) ||
                !CjguiComposableUiEffectValidation.isFinite(x) || !CjguiComposableUiEffectValidation.isFinite(y)) {
                return (CJGUI_INTERNAL_RENDERER_SCENE_STALE, -1, 2)
            }
            let node = nativeInputScene.nodeForId(nodeId)
            if (node.nodeId != nodeId || !node.isEnabled ||
                (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && !node.style.pointerInteractive) ||
                (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT &&
                 node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                 node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT)) {
                return (CJGUI_INTERNAL_RENDERER_SCENE_STALE, -1, 2)
            }
            let point = match (this.acceptedVisibleTextPoint(node, x, y)) {
                case Some(value) => value
                case None => return (CJGUI_INTERNAL_RENDERER_SCENE_STALE, -1, 2)
            }
            queryX = point[0]; queryY = point[1]
        }
        let hit = cjguiQueryAcceptedPosition(sessionToken, nodeId, scene, 1u32, 0, 2u32,
            0u64, 0u64, false, queryX, queryY)
        if (hit.status == CJGUI_INTERNAL_RENDERER_OK) { this.recordPositionCandidate(hit) }
        return (hit.status, hit.displayByte, Int64(hit.affinity))
    }

    /// True during dispatch when this text point can be mapped from an older
    /// physically presented frame to the current binding.
    public func hasEarlierPresentedTextHit(nodeId: Int64, x: Float64, y: Float64): Bool {
        if (let Some(presentation) <- pointerInput.presentedTextAt(x, y, nativeInputScene.version)) {
            return pointerInput.mapPresentedTextPoint(pointerContext(), presentation, nodeId, true).isSome()
        }
        return false
    }

    /// Scalar text measurement from the SAME session-backed measurer the layout
    /// uses. A presentation baseline needs the production metrics; the public
    /// fallback measurer is a non-AppKit estimate and must not stand in for it.
    public func measureComposableText(value: String, style: CjguiComposableUiStyle, maximumWidth: Int64): CjguiComposableUiTextMeasurement {
        return this.textMeasurer.measure(value, style, maximumWidth)
    }

    /// The font-environment key behind the numbers above, so a caller can bind a
    /// cached measurement set to the environment that produced it.
    public func textMeasurementEnvironmentKey(): String {
        return this.textMeasurer.layoutMeasurementEnvironmentKey()
    }
    private let layoutPreparation = CjguiWindowLayoutPreparation()
    private let viewState: CjguiWindowViewState
    private let scrollState = CjguiWindowScrollState()
    // Scoped component IDs belong to this window's candidate transaction.
    // They are neither application data nor native handles, and are cleared
    // whenever this window session ends.
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    // P2 动效：本窗口实例的活动颜色/透明度过渡。它只保存动画目标与当前视觉
    // 值；accepted 样式目标仍在 nativeInputScene，业务目标仍属于业务 owner。
    // 绑定随窗口实例创建/销毁，天然隔离不同窗口。
    private let animationDriver: CjguiComposableUiAnimationDriver
    // 应用层持续动效（粒子/辉光等）：窗口仍有活动动画通道时逐帧回调一次，
    // 应用在其中回收/重启补间或更新已声明视觉属性。关闭、暂停或
    // reduce-motion 收敛时不再回调，不建立脱离窗口生命周期的计时器。
    private var motionTickHandler: ?(Float64) -> Unit = None
    private var dispatchingMotionTick: Bool = false
    private let interactionPaint = CjguiWindowInteractionPaint()
    private var drainingInputEvents: Bool = false
    private var deferredSafeClose: Bool = false
    private var hostDeferredCloseDecisionEnabled = false
    private var hostCloseDecisionRequested = false
    private var deferredSafeCloseDecision: ?(Int64, Int64) = None
    // The native batch has closed this exact session, but its Cangjie-owned
    // resources still need the ordinary post-destroy retirement.
    private var committedExitRetirementToken: UInt64 = 0u64
    private var applicationExitCommitted = false
    private var windowCloseLifecycleFailure = ""
    private let closeLifecycleTraceEnabled = getVariable("CJGUI_CLOSE_LIFECYCLE_TRACE") == Some("1")
    private var closeLifecycleTraceLast = ""
    private var closeLifecycleTraceRows: Int64 = 0
    // Default-off, bounded state-change observations; never an admission gate.
    private let projectionGateTraceSignatures = HashMap<String, String>()
    private var projectionGateTraceCount: Int64 = 0
    // Package-only test seam for the post-stage/pre-present rollback path.
    private var testPositionPresentFailuresRemaining: Int64 = 0
    private var pendingPlatformColorScheme: ?CjguiComposableUiColorScheme = None
    private var deliveredPlatformColorSchemeToken: String = ""
    private let platformAccentTracker = CjguiComposableUiPlatformAccentTracker()
    private var accentPreference = CjguiComposableUiAccentPreference.systemFollow()
    private var pendingPlatformAccentColor: ?CjguiComposableUiColor = None
    private var pendingPlatformAccentSource: String = ""
    private var deliveredPlatformAccentToken: String = ""
    private var deliveredPlatformAccentSource: String = ""
    private var adoptedPlatformAccentToken: String = ""
    private var adoptedPlatformAccentSource: String = "unconsumed"
    private var adoptedPlatformAccentSceneVersion: Int64 = 0
    private var platformAccentDeliveryFailure: String = ""
    // 显式动效时间的零点。公共 API 接收 MonoTime，窗口把差值转成毫秒标量，
    // 让推进既可用真实单调时钟，也可在测试中被确定的显式序列替代。
    private let animationEpoch: MonoTime
    // A focus request whose target row only appears in the next accepted scene
    // (an off-screen tree row that was just revealed). It is retried once right
    // after that commit instead of being silently dropped.
    public init(
        controller: CjguiComposableUiController,
        configuration!: CjguiMacosApplicationWindowConfiguration = CjguiMacosApplicationWindowConfiguration.standard()
    ) {
        this.controller = controller
        this.viewState = CjguiWindowViewState(instanceToken)
        this.configuration = configuration
        this.sessionToken = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        this.isWindowOpen = false
        this.currentWindowTitle = configuration.title
        this.textRangeEditDeltaDeliveryEnabled = false
        this.lastNativeStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        this.applicationExitRequested = false
        this.renderedRoot = cjguiComposableVertical(-1, "inactive-window", CjguiComposableUiStyle())
        this.renderedScene = CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
        this.nativeInputScene = CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
        this.previousNativeInputScene = CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
        this.acceptedSemanticBindings = HashMap<Int64, (String, UInt64)>()
        this.nextProjectionVersion = 0
        this.lastControllerSceneVersion = -1
        this.lastAcceptedBusinessOwnerRevision = -1
        this.lastViewportResizeVersion = 0u64
        this.lastResourceCompletionVersion = 0u64
        this.lastAttemptedControllerSceneVersion = -1
        this.lastAttemptedViewportResizeVersion = 0u64
        this.lastAttemptedResourceCompletionVersion = 0u64
        this.refreshRequested = false
        this.deferredInteractionPaint = false
        this.closeIntentPending = false
        this.startingPending = false
        this.lastSettlementFault = ""
        this.discardRetryReason = ""
        this.refreshRequestEpoch = 0
        this.deferredEventWork = false
        this.pendingRefreshReason = "none"
        this.lastNativeFailure = "none"
        this.lastReportedSceneRejection = ""
        this.startupPhase = "none"
        this.firstStartupFailure = "none"
        this.windowSessionIdentity = ""
        this.acceptedSceneVersion = 0
        this.submittedSceneVersion = -1
        this.lastRefusedEffectPathValue = ""
        this.submittedFrameIndex = -1
        this.observedMetalCompletionFrameIndex = -1
        this.observedMetalFailureFrameIndex = -1
        this.observedMetalGpuDurationMicros = -1
        this.overlayDrawnSceneVersion = -1
        this.effectSubmittedSceneVersion = -1
        this.effectSubmittedFrameIndex = -1
        this.effectSubmittedRadiusPoints = 0
        this.effectModeCode = 0u32
        this.effectFallbackReasonCode = 0u32
        this.effectCompletionCode = 0u32
        this.buildPassCount = 0
        this.layoutPassCount = 0
        this.nativeSubmissionCount = 0
        testCloseReason = ""
        testCloseEventKind = -1
        testCloseNativeStatus = 0
        sceneWriteTraceEnabled = false
        lastNativeSubmissionSnapshotValue = None
        this.lastBuildElapsedMs = 0
        this.lastLayoutElapsedMs = 0
        this.lastNativeMeasurementElapsedMs = 0
        this.lastNativeStageAndSubmitElapsedMs = 0
        this.lastNativeMeasurementCallCount = 0
        this.lastLayoutReuseHitCount = 0
        this.lastLayoutReuseMissCount = 0
        this.lastLayoutReuseRevalidationNodeCount = 0
        this.lastLayoutReuseReplayedNodeCount = 0
        this.lastLayoutReuseEntryCount = 0
        this.focusedNodeId = -1
        this.focusedResourceId = -1
        this.focusedNodeKind = -1
        this.focusedSelectionStart = 0
        this.focusedSelectionEnd = 0
        this.hoveredInteractionNode = CjguiComposableUiLayoutNode.missing()
        this.pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
        this.suppressedPressActivationNode = CjguiComposableUiLayoutNode.missing()
        this.lastTerminalPressIdentityChanged = false
        this.lastPressActivationSuppressed = false
        this.interactionVersion = 0
        this.textMeasurer = CjguiInternalRendererTextMeasurer(CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        this.identityRegistry = CjguiComposableUiIdentityRegistry()
        this.animationEpoch = MonoTime.now()
        this.animationDriver = CjguiComposableUiAnimationDriver(instanceToken)
    }

    /// A1：启动受理与 Ready 结果分别可观察。首帧 PENDING 不是失败：
    /// native 已受理票据、会话与候选持有保留，宿主把窗口留在泵送集合里，
    /// 由后续 turn 的前置结算门推进到 Ready/失败；失败/单次 close/Starting
    /// 时 stop 都留在同一实例状态机内直到真实收敛。
    public func startWithOutcome(): CjguiComposableUiWindowStartOutcome {
        return startWithProjectionPolicy(false)
    }

    // A sibling's cold layout belongs to a later normal application turn,
    // after ready work in existing windows. Native session creation remains
    // synchronous and errors retain the same existing start outcome.
    func startForApplicationWindow(deferInitialProjection: Bool): CjguiComposableUiWindowStartOutcome {
        return startWithProjectionPolicy(deferInitialProjection)
    }

    private func startWithProjectionPolicy(deferInitialProjection: Bool): CjguiComposableUiWindowStartOutcome {
        if (applicationExitCommitted || committedExitRetirementToken != 0u64) { return StartFailed }
        if (isWindowOpen) {
            if (isStartingPending()) { return StartAcceptedPending }
            if (isStartingPreparing()) { return StartPreparing }
            return StartReady
        }
        if (!configuration.isValid()) {
            lastNativeStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
            firstStartupFailure = "invalid_configuration"
            return StartFailed
        }
        // Charge all startup work, including renderer creation and native
        // bootstrap, to one allowance. A host that already owns an active
        // shared turn retains that turn and its trace envelope.
        var ownsStartupTurn = false
        var startupTurnAvailable = true
        var startupTraceStarted = false
        var startupTraceTurn: Int64 = 0
        var startupTraceSpan: UInt64 = 0u64
        var startupTraceSession: UInt64 = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        if (let Some(budget) <- ownerTurnBudget) {
            if (!budget.isActive()) {
                ownsStartupTurn = budget.begin()
                startupTurnAvailable = ownsStartupTurn
                if (ownsStartupTurn) { startupTraceTurn = budget.turnIdentity() }
            }
        }
        if (!startupTurnAvailable) {
            firstStartupFailure = "owner_turn_unavailable"
            return StartFailed
        }
        try {
        if (ownsStartupTurn) {
            // The bootstrap has no renderer token yet. Keep that same trace
            // identity through its end, so creation is included and pairing
            // cannot silently switch to the newly created session.
            startupTraceSession = sessionToken
            startupTraceSpan = beginOwnerTraceTurn(startupTraceTurn)
            startupTraceStarted = true
        }
        startupPhase = "renderer_create"
        let created = internalRendererCreate(
            CjguiInternalRendererConfig(
                windowWidth: configuration.width,
                windowHeight: configuration.height,
                clearColorRed: 0.08,
                clearColorGreen: 0.16,
                clearColorBlue: 0.20,
                clearColorAlpha: 1.0
            )
        )
        if (created.status != CJGUI_INTERNAL_RENDERER_OK || created.token ==
            CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            lastNativeStatus = created.status
            firstStartupFailure = if (created.status == CJGUI_INTERNAL_RENDERER_OK) {
                "renderer_create_invalid_token"
            } else {
                "renderer_create_${nativeStatusReason(created.status)}"
            }
            return StartFailed
        }
        sessionToken = created.token
        isWindowOpen = true
        textRangeEditDeltaDeliveryEnabled = false
        if (configuration.rangeTextEditDeltaDelivery) {
            let deltaStatus = internalRendererSetComposableRangeEditDelta(sessionToken, true)
            if (deltaStatus == CJGUI_INTERNAL_RENDERER_OK) {
                textRangeEditDeltaDeliveryEnabled = true
            } else {
                lastNativeStatus = deltaStatus
                firstStartupFailure = "renderer_range_edit_${nativeStatusReason(deltaStatus)}"
                discardSession("start_range_edit_failed")
                return StartFailed
            }
        }
        lastNativeStatus = internalRendererSetWindowTitle(sessionToken, configuration.title)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            firstStartupFailure = "renderer_title_${nativeStatusReason(lastNativeStatus)}"
            discardSession("start_title_failed")
            return StartFailed
        }
        // 新 native 会话不继承旧会话的任何声明：已绑定的正文会话在这里重新声明，
        // 否则该节点的组字相位不会以 kind 52 到达窗口。
        if (ownedTextSession.isSome()) {
            let declarationStatus = this.declareOwnedTextSession()
            if (declarationStatus != CJGUI_INTERNAL_RENDERER_OK) {
                lastNativeStatus = declarationStatus
                firstStartupFailure = "renderer_owned_text_session_${nativeStatusReason(declarationStatus)}"
                discardSession("start_owned_text_session_failed")
                return StartFailed
            }
        }
        windowSessionIdentity = CjguiComposableUiWindowSessionIdentityAllocator.allocate()
        // Native delivery ordinals belong to one renderer session. The
        // retained receipts/revision remain on this window object so an old
        // (session, event) can be read independently after restart.
        transferLedger.resetDeliveryOrdinal()
        // A reopened native session owns no prior scene snapshot. Retaining
        // the old Cangjie scene here could make `sameRenderedScene` suppress
        // the initial staging/submission into an empty new Metal view.
        renderedRoot = cjguiComposableVertical(-1, "inactive-window", CjguiComposableUiStyle())
        renderedScene = CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
        nativeInputScene = CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
        previousNativeInputScene = nativeInputScene
        acceptedSemanticBindings.clear()
        scrollState.clearWheelBindings()
        lastNativeFailure = "none"
        lastReportedSceneRejection = ""
        pendingRefreshReason = "none"
        deferredInteractionPaint = false
        deferredEventWork = false
        firstStartupFailure = "none"
        startupPhase = "viewport"
        acceptedSceneVersion = 0
        acceptedWindowBackgroundToken = CjguiWindowBackgroundPolicy.OPAQUE
        acceptedWindowBackgroundColorScheme = 2u32
        observedWindowBackgroundEnvironmentRevision = 0u64
        windowBackgroundRecoveryRequested = false
        submittedSceneVersion = -1
        lastRefusedEffectPathValue = ""
        submittedFrameIndex = -1
        observedMetalCompletionFrameIndex = -1
        observedMetalFailureFrameIndex = -1
        observedMetalGpuDurationMicros = -1
        overlayDrawnSceneVersion = -1
        effectSubmittedSceneVersion = -1
        effectSubmittedFrameIndex = -1
        effectSubmittedRadiusPoints = 0
        effectModeCode = 0u32
        effectFallbackReasonCode = 0u32
        effectCompletionCode = 0u32
        diagnostics.resetForOpen()
        buildPassCount = 0
        layoutPassCount = 0
        nativeSubmissionCount = 0
        testCloseReason = ""
        testCloseEventKind = -1
        testCloseNativeStatus = 0
        windowCloseLifecycleFailure = ""
        sceneWriteTraceEnabled = false
        lastNativeSubmissionSnapshotValue = None
        lastBuildElapsedMs = 0
        lastLayoutElapsedMs = 0
        lastNativeMeasurementElapsedMs = 0
        lastNativeStageAndSubmitElapsedMs = 0
        lastNativeMeasurementCallCount = 0
        layoutPreparation.resetWorkerStartCount()
        lastLayoutReuseHitCount = 0
        lastLayoutReuseMissCount = 0
        lastLayoutReuseRevalidationNodeCount = 0
        lastLayoutReuseReplayedNodeCount = 0
        lastLayoutReuseEntryCount = 0
        lastControllerSceneVersion = -1
        lastAcceptedBusinessOwnerRevision = -1
        lastViewportResizeVersion = 0u64
        lastResourceCompletionVersion = 0u64
        lastAttemptedControllerSceneVersion = -1
        lastAttemptedViewportResizeVersion = 0u64
        lastAttemptedResourceCompletionVersion = 0u64
        pointerCapture.resetForSession()
        hoveredInteractionNode = CjguiComposableUiLayoutNode.missing()
        pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
        suppressedPressActivationNode = CjguiComposableUiLayoutNode.missing()
        pressLease = None
        lastAdmittedPressSequence = 0u64
        lastTerminalPressIdentityChanged = false
        lastPressActivationSuppressed = false
        textMeasurer = CjguiInternalRendererTextMeasurer(sessionToken)
        layoutPreparation.resetCache()
        identityRegistry.clear()
        if (cjguiOrdinaryOwnerCostObservation.enabled) {
            let _ = setWorkloadDiagnostics(true)
            let _ = setTimingDiagnostics(true)
        }
        requestRefresh()
        var refreshedAtStart = false
        if (startupTurnAvailable && !deferInitialProjection) {
            refreshedAtStart = refreshIfNeeded()
        }
        if (!refreshedAtStart) {
            // A1：首帧 PENDING 不是启动失败。native 已受理首帧票据（终态未定），
            // 会话与原事务保留，宿主继续泵送至 Ready/失败；不得 discard——
            // 那会让 native 票据变成不可寻址的孤儿。
            var pendingNow = false
            match (presentSettlement.pending()) {
                case Some(_) => pendingNow = true
                case None => pendingNow = false
            }
            if (isWindowOpen && pendingNow) {
                startingPending = true
                startupPhase = "starting_pending"
                firstStartupFailure = "none"
                return StartAcceptedPending
            }
            // A cold layout may have yielded before any native scene ticket
            // exists. This is a live empty initial surface, not an accepted
            // first frame; normal owner turns continue the retained request.
            if (isWindowOpen && refreshRequested && firstStartupFailure == "none" &&
                lastNativeFailure == "none") {
                startupPhase = if (layoutPreparation.staticLayout().isSome()) {
                    "starting_preparation"
                } else {
                    "starting_preparation_deferred"
                }
                return StartPreparing
            }
            if (firstStartupFailure == "none") {
                firstStartupFailure = "refresh_unknown_failure"
            }
            discardSession("start_refresh_failed")
            return StartFailed
        }
        return StartReady
        } finally {
            if (startupTraceStarted) {
                let _ = cjguiOwnerTraceRecord(2u32, startupTraceSession, UInt64(startupTraceTurn),
                    0u64, 0u64, UInt64.Max, 0u32, startupTraceSpan)
            }
            if (ownsStartupTurn) {
                if (let Some(budget) <- ownerTurnBudget) {
                    let elapsedUs = budget.elapsedWorkMicroseconds()
                    if (diagnostics.timingEnabled() && elapsedUs > 16000) {
                        getStdOut().writeln("CJGUI_STARTUP_TURN_OVERRUN turn=${startupTraceTurn} " +
                            "elapsed_us=${elapsedUs} allowance_us=16000")
                        getStdOut().flush()
                    }
                    budget.end()
                }
            }
            if (startupTraceStarted) {
                cjguiOwnerTraceBoundary(startupTraceSession, UInt64(startupTraceTurn),
                    145u32, 0u32, 0u32, 0u64, UInt64.Max)
            }
        }
    }

    /// 兼容入口：Preparing、native 受理（首帧未定）与 Ready 都算窗口已打开，只有真实失败返回假。
    /// 需要区分受理/Ready 的宿主改用 startWithOutcome 与 isStartingPending。
    public func start(): Bool {
        let outcome = startWithOutcome()
        match (outcome) {
            case StartFailed => return false
            case _ => return true
        }
    }

    /// A1：首帧受理状态。native 已收下首帧票据但终态未定；真实 Ready 清零。
    public func isStartingPending(): Bool {
        return isWindowOpen && startingPending
    }

    /// The empty renderer has not received an accepted first scene yet, but a
    /// budgeted startup projection is retained for later owner turns.
    public func isStartingPreparing(): Bool {
        return isWindowOpen && renderedScene.version <= 0 && refreshRequested &&
            firstStartupFailure == "none" && lastNativeFailure == "none" && !presentSettlement.hasPending()
    }

    /// A1：最近一次「核心收尾未完整」的命名原因（终止收敛可观察出口）；
    /// 空串 = 无未收敛故障。
    public func settlementFault(): String {
        return lastSettlementFault
    }

    /// Compatibility entry point: request one explicit conservative rebuild.
    /// A caller that merely observes state should instead use
    /// `refreshIfNeeded`, which performs no build/layout/native submission
    /// while the Cangjie UI revision and native viewport are unchanged.
    public func refresh(): Bool {
        requestRefresh()
        return refreshIfNeeded()
    }

    /// Mark a real external domain/style change for one coalesced refresh.
    /// Repeated marks before `refreshIfNeeded` intentionally stay one pass.
    public func requestRefresh() {
        requestRefreshDiscardingCandidate("request_changed")
    }

    private func requestRefreshDiscardingCandidate(reason: String): Unit {
        cancelPreparedCandidate(reason)
        if (isWindowOpen) {
            refreshRequested = true
            // A1：推进刷新请求代际。等待中的原事务只消费它自己记录的 epoch，
            // 因此等待期间产生的任何新修改都会在结算后再走一轮，不会被吞掉。
            refreshRequestEpoch += 1
            this.traceProjectionGate("request")
        }
    }

    private func traceProjectionGate(reason: String): Unit {
        if (getVariable("CJGUI_PROJECTION_GATE_TRACE").isNone() || projectionGateTraceCount >= 96) { return }
        var restore: Int64 = -1; var requestBytes: Int64 = -1; var acceptedBytes: Int64 = -1
        var requestVersion: Int64 = -1
        if (let Some(request) <- selectionRestore.pending()) {
            restore = request.id; requestBytes = request.value.size
            requestVersion = request.semantic.sourceVersion
            acceptedBytes = nativeInputScene.nodeForId(request.nodeId).value.size
        }
        let state = "reason=${reason} dirty=${refreshRequested} epoch=${refreshRequestEpoch} " +
            "ui=${controller.uiSceneVersion()} accepted_ui=${lastControllerSceneVersion} " +
            "attempted_ui=${lastAttemptedControllerSceneVersion} scene=${nativeInputScene.version} " +
            "deferred=${deferredEventWork} pending_present=${presentSettlement.hasPending()} " +
            "prepared=${preparation.nativeCandidate().isSome()} static=${layoutPreparation.staticLayout().isSome()} " +
            "restore=${restore} request_version=${requestVersion} request_bytes=${requestBytes} " +
            "accepted_bytes=${acceptedBytes} failure=${lastNativeFailure}"
        if ((projectionGateTraceSignatures.get(reason) ?? "") == state) { return }
        projectionGateTraceSignatures.add(reason, state); projectionGateTraceCount += 1
        getStdOut().writeln("CJGUI_PROJECTION_GATE ${state}"); getStdOut().flush()
    }

    // A full layout has already frozen A, including its staged viewport solve.
    // An ordinary wheel may request B while native prepares those copied facts.
    // For continued motion, finish A and keep B scheduled. If the wheel has
    // reversed, publishing A can go farther in the old direction after B
    // is already known. Retire that unsubmitted solve; B's request survives.
    private func requestViewportRefresh(requests: CjguiWindowWheelBatch): Unit {
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            if (scrollPrivateStageTrace && requests.requestCount() == 1) {
                let latest = requests.requestAt(0).after
                let viewport = latest.viewport
                traceInputLink("scroll_candidate_stage", "preparation=${candidate.preparationId} " +
                    "scene=${candidate.paintScene.version} base=${candidate.previousScene.version} " +
                    "viewport=${viewport.viewStateIdentity()} requested=${latest.offset} " +
                    "projected=${viewport.projectedOffset()} accepted=${viewport.acceptedOffset()} " +
                    "generation=${latest.generation} request_epoch=${refreshRequestEpoch} " +
                    "kind=${candidate.packet.operationKind()} nonce=${candidate.packet.operationNonce()} " +
                    "owned=${candidate.packet.ownedProtocolUsed} begun=${candidate.packet.nativeBegun} " +
                    "prelude=${candidate.packet.preludeProgress()} local=${candidate.packet.nextLocalNode()} " +
                    "native=${candidate.packet.nextNativeNode()} ready=${candidate.packet.ready} " +
                    "staged=${candidate.nativeStaged} configured=${candidate.sceneBatchConfigured}")
            }
            if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                println("CJGUI_VIEWPORT_HANDOFF phase=admission preparation=${candidate.preparationId} " +
                    "ui=${candidate.declaredVersion}:${controller.uiSceneVersion()} " +
                    "owner=${candidate.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                    "demand=${candidate.viewportDemandEpoch}:${refreshRequestEpoch} " +
                    "binding=${candidate.bindingEpoch}:${textSessionBindingEpoch} " +
                    "focus=${candidate.focus == (focusedNodeId, focusedResourceId, focusedNodeKind)} " +
                    "selection=${staticLayoutSelectionMatches(candidate.selectionBasis)} " +
                    "session=${ownedTextSession.isSome()} ticket=${candidate.selectionBasis.isSome()} " +
                    "idle=${staticLayoutMovementIdle()} deferred_paint=${deferredInteractionPaint} requests=${requests.requestCount()}")
            }
            if (candidate.session == sessionToken && candidate.previousScene.version == nativeInputScene.version &&
                this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, controller.uiSceneVersion()) &&
                candidate.businessOwnerRevision == currentBusinessOwnerRevision() &&
                candidate.viewportDemandEpoch == refreshRequestEpoch &&
                candidate.bindingEpoch == textSessionBindingEpoch &&
                candidate.focus == (focusedNodeId, focusedResourceId, focusedNodeKind) &&
                (ownedTextSession.isNone() || candidate.selectionBasis.isSome()) &&
                staticLayoutSelectionMatches(candidate.selectionBasis) && staticLayoutMovementIdle() &&
                !deferredInteractionPaint && requests.requestCount() > 0) {
                if (let Some(nextBases) <- scrollState.continueViewportDemand(candidate.viewportDemandBases,
                    requests, instanceToken)) {
                    for (request in requests) {
                        if (shouldReplacePreparedWheel(candidate, request)) {
                            let target = request.after
                            traceInputLink("wheel_reversal_replace", "preparation=${candidate.preparationId} " +
                                "scene=${candidate.paintScene.version} viewport=${target.viewport.viewStateIdentity()} " +
                                "accepted=${target.viewport.acceptedOffset()} projected=${target.viewport.projectedOffset()} " +
                                "requested=${target.offset} request_generation=${target.generation}")
                            requestRefreshDiscardingCandidate("wheel_reversed")
                            return
                        }
                    }
                    refreshRequestEpoch += 1
                    refreshRequested = true
                    candidate.adoptViewportDemand(refreshRequestEpoch, nextBases)
                    if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                        println("CJGUI_PREPARE_TRACE preparation=${candidate.preparationId} status=retain_viewport " +
                            "original_epoch=${candidate.requestEpoch} demand_epoch=${refreshRequestEpoch}")
                    }
                    return
                }
            }
        }
        requestRefreshDiscardingCandidate("request_changed")
    }

    private let scrollPrivateStageTrace = getVariable("CJGUI_SCROLL_PRIVATE_STAGE_TRACE") == Some("1")

    private func shouldReplacePreparedWheel(candidate: CjguiComposableUiPreparedCandidate,
        request: CjguiWheelViewportRequest): Bool {
        return scrollState.shouldReplacePreparedWheel(request, { =>
            presentSettlement.hasPending() || candidate.modalReturn.isSome() || modalReturns.carrier().isSome() ||
                candidate.selectionTransfer.isSome() || candidate.selectionObservation.isSome() ||
                selectionRestore.pending().isSome() || ownerHandoff.current().isSome() || pointerInput.activeTextCapture().isSome()
        })
    }

    /// Bounded explicit recovery for a retained, temporarily unavailable
    /// renderer. It never loops or schedules background retries.
    public func retryPendingRefresh(): Bool {
        requestRefresh()
        return refreshIfNeeded()
    }

    private func imageResourceStatusFromNative(result: InternalRendererImageResourceResult): CjguiComposableUiImageResourceStatus {
        if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiComposableUiImageResourceStatus("failed", result.status)
        }
        let state = if (result.stateCode == 2u32) {
            "ready"
        } else if (result.stateCode == 1u32) {
            "loading"
        } else if (result.stateCode == 3u32) {
            "failed"
        } else if (result.stateCode == 4u32) {
            "busy"
        } else {
            "unrequested"
        }
        return CjguiComposableUiImageResourceStatus(state, result.status)
    }

    /// Explicitly starts a bounded preparation before a component references
    /// it. This does not schedule a timer or create a second state machine;
    /// the next ordinary host turn notices a completed resource version.
    public func prepareImageResource(resourcePath: String, resourceId: String, resourceVersion: Int64): CjguiComposableUiImageResourceStatus {
        if (!isWindowOpen) {
            return CjguiComposableUiImageResourceStatus("failed", CJGUI_INTERNAL_RENDERER_INVALID_SESSION)
        }
        return imageResourceStatusFromNative(
            internalRendererPrepareComposableImageResource(sessionToken, resourcePath, resourceId, resourceVersion))
    }

    /// Reads existing preparation state only. It does not start I/O, redraw,
    /// or mutate Cangjie application state.
    public func imageResourceStatus(resourcePath: String, resourceId: String, resourceVersion: Int64): CjguiComposableUiImageResourceStatus {
        if (!isWindowOpen) {
            return CjguiComposableUiImageResourceStatus("failed", CJGUI_INTERNAL_RENDERER_INVALID_SESSION)
        }
        return imageResourceStatusFromNative(
            internalRendererComposableImageResourceState(sessionToken, resourcePath, resourceId, resourceVersion))
    }

    /// Cheap invalidation check used from ordinary application loops. It reads
    /// only the controller's declared UI revision and native viewport until a
    /// real change, resize, or explicit request requires one full projection.
    public func refreshIfNeeded(): Bool {
        let phaseStarted = this.ownerPhaseStarted()
        try {
        if (!isWindowOpen) {
            this.traceProjectionGate("closed")
            return false
        }
        // A1 前置结算门：必须先结算原票据，再决定本轮是否提交新候选。它早于
        // viewport 失败判断，因此 PENDING 期间的 viewport 波动不会被误当成新失败。
        let settlementSpan = this.beginOwnerTracePhase(1u32)
        let settledPending = settlePendingPresent()
        this.endOwnerTracePhase(1u32, settlementSpan)
        if (settledPending) {
            this.traceProjectionGate("pending_present")
            return false
        }
        if (!isWindowOpen) {
            return false
        }
        // A prior destroy rejection leaves the native session and all accepted
        // resources with this window. Retry that exact close before any new
        // viewport, candidate or animation work on a legal owner turn.
        if (discardRetryReason.size > 0) {
            discardSession(discardRetryReason)
            return false
        }
        if (closeIntentPending) {
            if (isWindowOpen) {
                internalRendererRequestCloseBeforeDestroy(sessionToken)
            }
            discardSession("close_after_settlement")
            return false
        }
        if (activationPrefixPending()) { this.traceProjectionGate("activation_prefix"); return false }
        // A Ready result owns an actual event removed from the FIFO. Pending
        // is only an acquisition request; Present rechecks the real FIFO and
        // exact B dependency atomically on main before publication. The gate
        // decides and records demand in one ticket lock, so a completion
        // published during this gate cannot be notified twice.
        let ownerInputGate = internalRendererOwnerPumpClaimRefreshDemand(sessionToken,
            refreshRequested || windowBackgroundRecoveryRequested || deferredEventWork ||
            deferredInteractionPaint || hasRetainedSceneContinuation())
        if (ownerInputGate == 1u32 || ownerInputGate == 2u32) {
            rememberWheelEndInputGate(ownerInputGate)
            this.traceProjectionGate("owner_input"); return false
        }
        let nativeStateSpan = this.beginOwnerTracePhase(2u32)
        let _ = deliverPendingPlatformColorScheme()
        let _ = deliverPendingPlatformAccent()
        // A reduction request can hide the material immediately in AppKit.
        // When the preference turns off again, the last drawable may still
        // have the opaque fallback clear. Route recovery through this window's
        // ordinary accepted scene transaction so native/Cangjie frame indices
        // and staged input stay in one owner path. Reads of windowProgress()
        // remain observational and never schedule work.
        if (acceptedWindowBackgroundToken == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) {
            let backgroundEnvironment = internalRendererWindowBackgroundSnapshot(sessionToken)
            if (backgroundEnvironment.status == CJGUI_INTERNAL_RENDERER_OK) {
                let background = backgroundEnvironment.snapshot
                let changed = background.environmentRevision != observedWindowBackgroundEnvironmentRevision
                observedWindowBackgroundEnvironmentRevision = background.environmentRevision
                if (changed && background.reduceTransparency == 0u32 && background.actualMode == 2u32 &&
                    background.fallbackReason == 2u32) {
                    windowBackgroundRecoveryRequested = true
                    requestRefresh()
                }
            }
        }
        this.endOwnerTracePhase(2u32, nativeStateSpan)
        startupPhase = "viewport"
        let viewportSpan = this.beginOwnerTracePhase(3u32)
        let viewport = internalRendererComposableViewport(sessionToken)
        this.endOwnerTracePhase(3u32, viewportSpan)
        if (viewport.status != CJGUI_INTERNAL_RENDERER_OK || viewport.width == 0u32 || viewport.height == 0u32) {
            cancelPreparedCandidate("viewport_unavailable")
            return noteRefreshFailure(if (viewport.status == CJGUI_INTERNAL_RENDERER_OK) {
                CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
            } else {
                viewport.status
            })
        }
        let declaredVersion = controller.uiSceneVersion()
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            if ((candidate.packet.operationNonce() != 0u64 || candidate.packet.waitsForOperationCapacity()) &&
                internalRendererPreparationOperationWaiting(candidate.session)) { return false }
        }
        // Only actual retained work competes for preparation admission. Quiet
        // siblings must reach their unchanged check without queuing each other.
        if ((layoutPreparation.staticLayout().isSome() || preparation.nativeCandidate().isSome()) &&
            !this.ownerBudgetAdmits(if (layoutPreparation.staticLayout().isSome()) { 5000 } else { 2000 }, "refresh")) {
            // A retained native preparation advances in bounded 2ms steps, so
            // it must not be held behind a whole-refresh reserve that a shared
            // turn can no longer satisfy after sibling event drain.
            if (let Some(budget) <- ownerTurnBudget) { budget.needsReadyContinuation() }
            this.traceProjectionGate("budget"); return false
        }
        if (let Some(candidate) <- layoutPreparation.staticLayout()) {
            this.traceProjectionGate("static_layout")
            if (!staticLayoutBasisMatches(candidate, viewport, declaredVersion)) {
                recordCandidateLifecycle("invalidate", staticLayoutBasisChangeReason(candidate, viewport, declaredVersion))
                cancelPreparedCandidate("static_layout_basis_changed")
                return syncProjection(viewport, controller.uiSceneVersion())
            }
            return advanceStaticLayoutPreparation(candidate)
        }
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            this.traceProjectionGate("native_preparation")
            if (candidate.session != sessionToken || candidate.previousScene.version != nativeInputScene.version ||
                !this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion) ||
                candidate.businessOwnerRevision != currentBusinessOwnerRevision() ||
                (candidate.requestEpoch != refreshRequestEpoch && candidate.viewportDemandEpoch != refreshRequestEpoch) ||
                candidate.bindingEpoch != textSessionBindingEpoch ||
                candidate.focus != (focusedNodeId, focusedResourceId, focusedNodeKind) ||
                candidate.viewport.resizeVersion != viewport.resizeVersion ||
                candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion ||
                !preparedSelectionAndViewportBasisMatches(candidate)) {
                let reason = preparedCandidateBasisChangeReason(candidate, viewport, declaredVersion)
                if (candidate.viewportDemandEpoch != candidate.requestEpoch &&
                    getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                    println("CJGUI_VIEWPORT_HANDOFF phase=invalidate preparation=${candidate.preparationId} reason=${reason}")
                }
                recordCandidateLifecycle("invalidate", reason)
                cancelPreparedCandidate("owner_or_view_changed")
                // Rollback may legitimately advance the participant's UI revision.
                return syncProjection(viewport, controller.uiSceneVersion())
            }
            if (candidate.packet.ready && !preparedPreserveBasisStillMatches(candidate)) {
                cancelPreparedCandidate("preserve_basis_changed")
                return syncProjection(viewport, controller.uiSceneVersion())
            }
            if (let Some(budget) <- ownerTurnBudget) {
                // Reentry cannot allocate another preparation opportunity. Only
                // the real shared-wait tail may resume a newly ready resource,
                // under the SAME remaining owner allowance and submit reserve.
                if (!budget.isActive()) { return false }
                if (candidate.preparedTurn == budget.turnIdentity() && !servicingSharedWaitTail) { return false }
                candidate.preparedTurn = budget.turnIdentity()
                if (candidate.sceneBatchConfigured && !candidate.nativeStaged) {
                    // Resume the retained scene transfer at its cursor. The
                    // native generation, command menu and run declarations
                    // were installed on the first turn and must not be rebuilt.
                    if (!this.ownerBudgetAdmits(14000, "scene_batch_submit")) {
                        budget.needsReadyContinuation()
                        recordCandidateLifecycle("retain", "scene_batch_submit_allowance")
                        return false
                    }
                    preparation.releaseNativeCandidate()
                    return submitPreparedCandidate(candidate)
                }
                let progress = advancePreparedCandidate(candidate, budget)
                recordCandidateLifecycle(if (progress == 1) { "ready" } else { "retain" },
                    "native_preparation_progress_${progress}")
                if (progress == 0 || progress == 3) { return false }
                if (candidate.packet.ready && !preparedPreserveBasisStillMatches(candidate)) {
                    cancelPreparedCandidate("preserve_basis_changed")
                    return syncProjection(viewport, controller.uiSceneVersion())
                }
                // Ready does not reserve staging/present/accepted publication.
                // They are one indivisible transaction: retain the original
                // preparation until this SAME owner allowance admits its tail.
                // No idle or retry is inserted; hasPreparedWork keeps the host
                // demand active and input is drained against the accepted scene.
                if (!this.ownerBudgetAdmits(14000, "prepared_submit")) {
                    budget.needsReadyContinuation()
                    recordCandidateLifecycle("retain", "ready_submit_allowance")
                    return false
                }
                preparation.releaseNativeCandidate()
                budget.releasePreparedOwner(sessionToken)
                if (candidate.packet.syncFallback) {
                    traceFallbackCandidate(2u32, lastNativeStatus, candidate, 0u64)
                }
                return submitPreparedCandidate(candidate)
            }
            preparation.releaseNativeCandidate()
            return submitPreparedCandidate(candidate)
        }
        if (!refreshRequested && pendingRefreshReason != "none" && declaredVersion == lastAttemptedControllerSceneVersion &&
            viewport.resizeVersion == lastAttemptedViewportResizeVersion && viewport.resourceCompletionVersion ==
            lastAttemptedResourceCompletionVersion) {
            if (let Some(budget) <- ownerTurnBudget) { budget.retireRefreshDemand(sessionToken) }
            this.traceProjectionGate("old_failure"); return false
        }
        if (!refreshRequested && !windowBackgroundRecoveryRequested && renderedScene.version > 0 &&
            declaredVersion == lastControllerSceneVersion &&
            viewport.resizeVersion == lastViewportResizeVersion && viewport.resourceCompletionVersion ==
            lastResourceCompletionVersion) {
            if (let Some(budget) <- ownerTurnBudget) { budget.retireRefreshDemand(sessionToken) }
            this.traceProjectionGate("unchanged"); return true
        }
        // The scalar invalidation facts above prove that a new projection is
        // needed. Admission still precedes all candidate/staging mutations.
        if (!this.ownerBudgetAdmits(12000, "refresh")) {
            this.traceProjectionGate("budget"); return false
        }
        lastAttemptedControllerSceneVersion = declaredVersion
        lastAttemptedViewportResizeVersion = viewport.resizeVersion
        lastAttemptedResourceCompletionVersion = viewport.resourceCompletionVersion
        startupPhase = "scene_sync"
        this.traceProjectionGate("sync_begin")
        let synced = syncProjection(viewport, declaredVersion)
        this.traceProjectionGate(if (synced) { "sync_accepted" } else { "sync_pending_or_refused" })
        return synced
        } finally {
            this.traceOwnerPhase("refresh", phaseStarted)
        }
    }

    public func pump(timeoutMs: UInt32): CjguiComposableUiWindowPumpResult {
        return pumpWithRefreshPolicy(timeoutMs, true)
    }

    // Application turns drain every window's accepted FIFO before beginning
    // any potentially expensive scene preparation. Public pump keeps its
    // synchronous refresh semantics for direct callers.
    func pumpEventsWithoutRefresh(timeoutMs: UInt32): CjguiComposableUiWindowPumpResult {
        return pumpWithRefreshPolicy(timeoutMs, false)
    }

    // A resource completion may wake an owner without any human event.
    // The retained candidate/present already owns the continuation; readiness
    // is rechecked by the same refresh/FIFO/acceptance gates when serviced.
    func hasRetainedSceneContinuation(): Bool {
        return preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome() || presentSettlement.hasPending()
    }

    func schedulingObservation(): String {
        var packet = "none"
        if (let Some(value) <- preparation.nativeCandidate()) {
            packet = "${value.preparationId}:${value.packet.remainingRunSources()}:" +
                "${value.packet.nextLocalNode()}:${value.packet.nextNativeNode()}:${value.packet.imageCursor}:" +
                "${value.packet.ready}:${value.packet.nativeBegun}:${value.packet.syncFallback}"
        }
        return "session=${sessionToken} scene=${nativeInputScene.version} epoch=${refreshRequestEpoch} " +
            "refresh=${refreshRequested} deferred=${deferredEventWork}:${deferredInteractionPaint} " +
            "prefix=${activationPrefixPending()} packet=${packet} static=${layoutPreparation.staticLayout().isSome()} " +
            "present=${presentSettlement.hasPending()} focus_pending=${focusRequests.hasPendingSemanticFocus()} " +
            "close=${closeIntentPending} status=${lastNativeStatus} discard=${discardRetryReason} failure=${lastNativeFailure} " +
            "animation=${animationDriver.needsTick()} activity=${hasActiveWindowActivities()}"
    }

    // Package-only fixture for the public return-target query. The bookmark
    // is produced by the same accepted-focus path used by real input; the
    // replacement scene models an intervening accepted owner/identity change.
    func testEditingReturnAfterAcceptedScene(original: CjguiComposableUiLayoutNode,
        replacement: ?CjguiComposableUiLayoutNode, newSession!: Bool = false): Bool {
        windowSessionIdentity = "editing-return-original"
        focusedNodeId = original.nodeId
        focusedSelectionStart = 2; focusedSelectionEnd = 2
        refreshPageFocusBookmark(original)
        focusedNodeId = 99999
        let rows = ArrayList<CjguiComposableUiLayoutNode>()
        if (let Some(node) <- replacement) { rows.add(node) }
        nativeInputScene = CjguiComposableUiScene(2, CjguiComposableUiRect(0, 0, 400, 200), rows)
        if (newSession) { windowSessionIdentity = "editing-return-reopened" }
        return editingFocusReference().isSome()
    }

    // Package-only: drive public focus bookmarks through a real accepted identity
    // mapping and then the next modal candidate; no native focus is fabricated.
    func testScopedFocusReturnCandidate(editing: Bool): String {
        let root = cjguiComposableVertical(400, "scoped-return-root", CjguiComposableUiStyle())
        let field = CjguiComposableUiNode(-1, "scoped-return-field", CJGUI_COMPOSABLE_UI_TEXT_INPUT,
            "Name", "Scoped", "", 1041, CjguiComposableUiStyle(), fieldId: "name",
            identity: Some(CjguiComposableUiIdentityScope("scoped-return").local("field")))
        root.add(field)
        if (!identityRegistry.beginCandidate()) { return "fixture_begin" }
        let first = identityRegistry.resolveCandidate(root)
        if (first.size > 0 || !identityRegistry.prepareCandidate()) { return "fixture_identity" }
        identityRegistry.commitCandidate()
        if (field.nodeId < CJGUI_COMPOSABLE_UI_FIRST_SCOPED_NODE_ID) { return "fixture_not_scoped" }
        let rect = CjguiComposableUiRect(0, 0, 220, 36)
        let layout = CjguiComposableUiLayoutNode(field, rect, rect)
        nativeInputScene = CjguiComposableUiScene(1, rect, ArrayList<CjguiComposableUiLayoutNode>([layout]))
        windowSessionIdentity = "scoped-return-session"
        focusedNodeId = field.nodeId
        refreshPageFocusBookmark(layout)
        let target = if (editing) { editingFocusReference() } else { focusedNodeReference() }
        if (target.isNone()) { return "fixture_reference_missing" }
        root.add(cjguiComposableDialogLayerWithReference(401, "scoped-return-dialog", "scoped-return-dialog",
            "scoped-return-root", target.getOrThrow(), CjguiComposableUiStyle()))
        if (!identityRegistry.beginCandidate()) { return "fixture_second_begin" }
        let resolved = identityRegistry.resolveCandidate(root)
        if (resolved.size == 0) { let _ = identityRegistry.prepareCandidate() }
        let issue = identityRegistry.lastIssue()
        identityRegistry.rollbackCandidate()
        return issue
    }

    func hasDeferredEventWork(): Bool {
        return deferredEventWork || deferredInteractionPaint || hasRetainedSceneContinuation()
    }

    func refreshAfterDeferredPump(afterSharedWait!: Bool = false): Bool {
        let previous = servicingSharedWaitTail
        servicingSharedWaitTail = previous || afterSharedWait
        try {
            let refreshed = refreshIfNeeded()
            if (deferredInteractionPaint && isWindowOpen) {
                if (refreshInteractionPaintIfNeeded()) { deferredInteractionPaint = false }
            }
            if (!activationPrefixPending() && !deferredInteractionPaint && refreshed) { deferredEventWork = false }
            return refreshed
        } finally { servicingSharedWaitTail = previous }
    }

    // ===================== P2 动效公共入口 =====================

    /// 对 accepted 节点设置 paint 透明度目标。只改变节点 paint 的 alpha：
    /// 不触发布局、文本测量、图片解码或控制器重建。首次绑定从当前呈现值
    /// 1.0 起步；再次调用是改目标，从中途的当前视觉值继续（补间重新起步、
    /// 弹簧保留速度）。
    ///
    /// `identityKey` 与手写/生成/注册组合消费者使用的同一稳定身份（语义 id
    /// 或 scoped canonical key）。`atTime` 是显式单调时间，供确定性测试复用
    /// 同一推进序列。
    ///
    /// `acceptedToken` 供异步调用方携带发起时的槽位身份：若 accepted 已换绑，
    /// 携带旧 token 的调用会因与当前槽位不一致而被拒绝，不会落到新实例。
    public func animateNodeOpacity(identityKey: String, targetOpacity: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime,
        acceptedToken!: ?CjguiComposableUiAnimationBinding = None): Bool {
        if (!isWindowOpen || identityKey.size == 0) {
            return false
        }
        if (let Some(binding) <- acceptedBindingForAnimationIdentity(identityKey)) {
            if (let Some(expected) <- acceptedToken) {
                if (!expected.matches(binding)) {
                    return false
                }
            }
            let started = animationDriver.animateOpacity(identityKey, binding.nodeId, targetOpacity, spec: spec,
                nowMs: animationNowMs(atTime), resourceId: binding.resourceId, nodeKind: binding.nodeKind,
                actionName: binding.actionName, operationActionName: binding.operationActionName,
                operationResourceId: binding.operationResourceId, fieldId: binding.fieldId, token: acceptedToken,
                acceptedBindingEpoch: binding.acceptedBindingEpoch)
            if (!started) {
                return false
            }
            // 零时长补间 / 减少动态效果：通道创建即完成（inactive），普通模式的
            // 下一帧不会再报 changed，所以必须在这里立即提交终值。提交失败时脏
            // 标记保留，后续任一帧靠 hasPendingPresentation 可靠重试。
            if (animationDriver.hasPendingPresentation() &&
                (animationDriver.reduceMotion() || !animationDriver.isActiveFor(identityKey))) {
                let _ = presentAnimationValueOrKeepPending()
            }
            return true
        }
        return false
    }

    /// 以窗口已接受的节点引用（手工 node id 或 scoped 身份）绑定同一动效。
    public func animateNodeOpacity(reference: CjguiComposableUiNodeReference, targetOpacity: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime): Bool {
        if (!isWindowOpen || !reference.isValid()) {
            return false
        }
        let nodeId = identityRegistry.acceptedNodeIdForReference(reference)
        if (nodeId < 0) {
            return false
        }
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return false
        }
        return animateNodeOpacity(node.identityKey, targetOpacity, spec: spec, atTime: atTime)
    }

    /// Animate only the accepted isolated effect group's opacity. This channel
    /// is independent from node paint opacity and is applied once to the
    /// group's flattened subtree by the renderer.
    public func animateEffectGroupOpacity(identityKey: String, targetOpacity: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime,
        acceptedToken!: ?CjguiComposableUiAnimationBinding = None): Bool {
        if (!isWindowOpen || identityKey.size == 0) { return false }
        if (let Some(binding) <- interactionPaint.acceptedEffectBinding(identityKey)) {
            if (let Some(expected) <- acceptedToken) {
                if (!expected.matches(binding)) { return false }
            }
            let acceptedNode = nativeInputScene.nodeForId(binding.nodeId)
            if (acceptedNode.nodeId != binding.nodeId) { return false }
            let baseOpacity = match (acceptedNode.declaredStyle.effectGroup) {
                case Some(group) => group.opacity
                case None => return false
            }
            let started = animationDriver.animateEffectGroupOpacity(identityKey, binding.nodeId, baseOpacity,
                targetOpacity, spec: spec, nowMs: animationNowMs(atTime), resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, token: acceptedToken, acceptedBindingEpoch: binding.acceptedBindingEpoch)
            if (!started) { return false }
            if (animationDriver.reduceMotion() || !animationDriver.isEffectGroupActiveFor(identityKey)) {
                let _ = presentAnimationValueOrKeepPending()
            }
            return true
        }
        return false
    }

    /// Animate an accepted node's local post-layout translation in logical
    /// points. The value replaces that node's declared translateX/Y for the
    /// current picture; its ancestor motion is accumulated once by the scene.
    /// `acceptedToken` rejects an async request after rebinding. Experimental.
    public func animateNodeTranslation(identityKey: String, targetX: Float64, targetY: Float64,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(), atTime!: MonoTime,
        acceptedToken!: ?CjguiComposableUiAnimationBinding = None): Bool {
        if (!isWindowOpen || identityKey.size == 0) { return false }
        if (let Some(binding) <- acceptedBindingForAnimationIdentity(identityKey)) {
            if (let Some(expected) <- acceptedToken) {
                if (!expected.matches(binding)) { return false }
            }
            let node = nativeInputScene.nodeForId(binding.nodeId)
            if (node.nodeId != binding.nodeId || node.identityKey != identityKey) { return false }
            if (!positionTargetGeometryAllowed(identityKey, targetX, targetY)) { return false }
            let started = animationDriver.animatePosition(identityKey, binding,
                CjguiComposableUiPositionValue(node.style.translateX, node.style.translateY),
                CjguiComposableUiPositionValue(targetX, targetY), spec, animationNowMs(atTime))
            if (!started) { return false }
            interactionPaint.notePositionMotionRequest(identityKey, "set")
            if (animationDriver.reduceMotion() || !animationDriver.isPositionActiveFor(identityKey)) {
                let _ = presentAnimationValueOrKeepPending()
            }
            return true
        }
        return false
    }

    /// Animate several accepted nodes in one frame. Validation builds the
    /// target picture once instead of once per node; a rejected batch keeps
    /// every node at its previous value. Experimental.
    public func animateNodeTranslations(requests: Array<CjguiComposableUiTranslationRequest>,
        spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(),
        atTime!: MonoTime): Int64 {
        if (!isWindowOpen || requests.size == 0) { return 0 }
        let replacements = HashMap<String, CjguiComposableUiPositionValue>()
        for (request in requests) {
            if (request.identityKey.size == 0 || !cjguiAnimationIsFiniteScalar(request.x) ||
                !cjguiAnimationIsFiniteScalar(request.y) || request.x < -1024.0 || request.x > 1024.0 ||
                request.y < -1024.0 || request.y > 1024.0) { return 0 }
            if (replacements.get(request.identityKey).isSome()) { return 0 }
            if (let Some(binding) <- acceptedBindingForAnimationIdentity(request.identityKey)) {
                let node = nativeInputScene.nodeForId(binding.nodeId)
                if (node.nodeId != binding.nodeId || node.identityKey != request.identityKey) { return 0 }
            } else {
                return 0
            }
            replacements.add(request.identityKey, CjguiComposableUiPositionValue(request.x, request.y))
        }
        if (!positionTargetsGeometryAllowed(replacements)) { return 0 }
        var applied: Int64 = 0
        var active = false
        for (request in requests) {
            if (let Some(binding) <- acceptedBindingForAnimationIdentity(request.identityKey)) {
                let node = nativeInputScene.nodeForId(binding.nodeId)
                let started = animationDriver.animatePosition(request.identityKey, binding,
                    CjguiComposableUiPositionValue(node.style.translateX, node.style.translateY),
                    CjguiComposableUiPositionValue(request.x, request.y), spec, animationNowMs(atTime))
                if (started) {
                    applied += 1
                    interactionPaint.notePositionMotionRequest(request.identityKey, "set")
                    if (animationDriver.isPositionActiveFor(request.identityKey)) { active = true }
                }
            }
        }
        if (applied > 0 && (animationDriver.reduceMotion() || !active)) {
            let _ = presentAnimationValueOrKeepPending()
        }
        return applied
    }

    private func positionTargetsGeometryAllowed(
        replacements: HashMap<String, CjguiComposableUiPositionValue>, clearing!: ?HashSet<String> = None): Bool {
        if (!interactionPaint.positionTargetsGeometryAllowedInScene(nativeInputScene, animationDriver,
            replacements, clearing: clearing)) { return false }
        if (let Some(pending) <- presentSettlement.pending()) {
            if (!interactionPaint.positionTargetsGeometryAllowedInScene(pending.paintScene, animationDriver,
                replacements, originRebased: true, clearing: clearing)) { return false }
        }
        return true
    }

    private func positionTargetGeometryAllowed(identityKey: String, targetX: Float64, targetY: Float64,
        removing!: Bool = false): Bool {
        if (!cjguiAnimationIsFiniteScalar(targetX) || !cjguiAnimationIsFiniteScalar(targetY) ||
            targetX < -1024.0 || targetX > 1024.0 || targetY < -1024.0 || targetY > 1024.0) { return false }
        let replacement: ?CjguiComposableUiPositionValue = if (removing) { None } else {
            Some(CjguiComposableUiPositionValue(targetX, targetY))
        }
        if (!interactionPaint.positionTargetGeometryAllowedInScene(nativeInputScene, animationDriver,
            identityKey, replacement, removing)) { return false }
        if (let Some(pending) <- presentSettlement.pending()) {
            if (!interactionPaint.positionTargetGeometryAllowedInScene(pending.paintScene, animationDriver,
                identityKey, replacement, removing, originRebased: true)) { return false }
        }
        return true
    }

    public func animateNodeTranslation(reference: CjguiComposableUiNodeReference, targetX: Float64,
        targetY: Float64, spec!: CjguiComposableUiAnimationSpec = CjguiComposableUiAnimationSpec.spring(),
        atTime!: MonoTime): Bool {
        if (!isWindowOpen || !reference.isValid()) { return false }
        let nodeId = identityRegistry.acceptedNodeIdForReference(reference)
        if (nodeId < 0) { return false }
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) { return false }
        return animateNodeTranslation(node.identityKey, targetX, targetY, spec: spec, atTime: atTime)
    }

    /// Stop at the last accepted location. Clearing instead restores the
    /// accepted declaration's translation on the next picture.
    public func stopNodeTranslationAnimation(identityKey: String, atTime!: MonoTime): Bool {
        if (presentSettlement.hasPending() && interactionPaint.rebaseFor(identityKey).isSome()) { return false }
        let accepted = match (animationDriver.positionAcceptedFor(identityKey)) {
            case Some(value) => value
            case None => return false
        }
        if (!positionTargetGeometryAllowed(identityKey, accepted.x, accepted.y)) { return false }
        if (!isWindowOpen || !animationDriver.stopPositionAtAccepted(identityKey, animationNowMs(atTime))) {
            return false
        }
        interactionPaint.notePositionMotionRequest(identityKey, "stop")
        let _ = presentAnimationValueOrKeepPending()
        return true
    }

    public func cancelNodeTranslationAnimation(identityKey: String): Bool {
        if (!isWindowOpen || animationDriver.positionTargetFor(identityKey).isNone()) { return false }
        if (presentSettlement.hasPending() && interactionPaint.rebaseFor(identityKey).isSome()) { return false }
        if (!positionTargetGeometryAllowed(identityKey, 0.0, 0.0, removing: true)) { return false }
        if (!animationDriver.cancelPosition(identityKey)) { return false }
        interactionPaint.notePositionMotionRequest(identityKey, "clear")
        let _ = presentAnimationValueOrKeepPending()
        return true
    }

    /// Restore declared opacity and translation for a set of accepted nodes.
    /// Returns the number of distinct identities with a channel removed.
    /// Unbound identities are ignored. Geometry and pending origin rebases
    /// are checked before any channel is changed. Experimental.
    public func cancelNodeMotion(identities: Array<String>): Int64 {
        if (!isWindowOpen || identities.size == 0) { return 0 }
        let unique = HashSet<String>(identities)
        let positions = HashSet<String>()
        for (key in unique) {
            if (animationDriver.positionTargetFor(key).isNone()) { continue }
            if (presentSettlement.hasPending() && interactionPaint.rebaseFor(key).isSome()) { return 0 }
            positions.add(key)
        }
        if (positions.size > 0 &&
            !positionTargetsGeometryAllowed(HashMap<String, CjguiComposableUiPositionValue>(), clearing: Some(positions))) {
            return 0
        }
        var cleared: Int64 = 0
        for (key in unique) {
            let opacity = animationDriver.cancel(key)
            let translation = animationDriver.cancelPosition(key)
            if (translation) { interactionPaint.notePositionMotionRequest(key, "clear") }
            if (opacity || translation) { cleared += 1 }
        }
        if (cleared > 0) { let _ = presentAnimationValueOrKeepPending() }
        return cleared
    }

    public func animatedNodeTranslation(identityKey: String): ?CjguiComposableUiPositionStatus {
        if (let Some(binding) <- acceptedBindingForAnimationIdentity(identityKey)) {
            if (let Some(target) <- animationDriver.positionTargetFor(identityKey)) {
                if (let Some(presented) <- animationDriver.positionAcceptedFor(identityKey)) {
                    return Some(CjguiComposableUiPositionStatus(target, presented, binding, windowSessionIdentity,
                        nativeInputScene.version, submittedFrameIndex,
                        animationDriver.isPositionActiveFor(identityKey),
                        originTicket: positionOriginTicketFor(identityKey, binding)))
                }
            }
        }
        return None
    }

    private func positionOriginTicketFor(identityKey: String,
        binding: CjguiComposableUiAnimationBinding): ?CjguiComposableUiPositionOriginTicket {
        if (let Some(state) <- animationDriver.positionOriginStateFor(identityKey, binding)) {
            return Some(CjguiComposableUiPositionOriginTicket(identityKey, binding, windowSessionIdentity,
                nativeInputScene.version, Int64(lastViewportResizeVersion), state.channelGeneration,
                state.originRevision, interactionPaint.requestRevision(identityKey)))
        }
        return None
    }

    /// Attach a coordinate compensation to the full candidate being built.
    /// "staged" is admission, not acceptance; rejection discards the attachment.
    /// The window issues the opaque ticket from animatedNodeTranslation.
    /// Stability: experimental.
    public func stageNodeTranslationOriginRebase(ticket: CjguiComposableUiPositionOriginTicket,
        compensationX: Float64, compensationY: Float64): String {
        return interactionPaint.stageOriginRebase(ticket, compensationX, compensationY, isWindowOpen,
            presentSettlement.hasPending(), windowSessionIdentity, nativeInputScene.version, animationDriver)
    }

    /// An application opts in exact accepted identities before giving an
    /// external client the position-motion capability. No arbitrary node in a
    /// window becomes externally movable merely because it is discoverable.
    public func exposeAcceptedPositionMotionTarget(identityKey: String): Bool {
        return interactionPaint.exposeTarget(identityKey, isWindowOpen)
    }

    public func positionMotionTargets(): ArrayList<Int64> {
        return interactionPaint.positionMotionTargets(isWindowOpen, nativeInputScene)
    }

    public func positionMotionRead(nodeId: Int64): ?CjguiSharedOperationPositionMotionFact {
        return interactionPaint.positionMotionRead(nodeId, isWindowOpen, nativeInputScene, windowSessionIdentity,
            submittedFrameIndex, animationDriver)
    }

    public func positionMotionSet(nodeId: Int64, casToken: String, x: Float64, y: Float64,
        motionReference: String): CjguiSharedOperationPositionMotionDecision {
        let current = positionMotionRead(nodeId)
        let fact = match (current) {
            case Some(value) => value
            case None => return CjguiSharedOperationPositionMotionDecision(false,
                if (isWindowOpen) { "target_unavailable" } else { "window_closed" }, None)
        }
        if (casToken != fact.casToken) {
            return CjguiSharedOperationPositionMotionDecision(false, "version_conflict", current)
        }
        let spec = match (CjguiGeneratedMotionRegistry.specFor(motionReference)) {
            case Some(value) => value
            case None => return CjguiSharedOperationPositionMotionDecision(false, "unknown_motion_reference", current)
        }
        if (!cjguiAnimationIsFiniteScalar(x) || !cjguiAnimationIsFiniteScalar(y) ||
            x < -1024.0 || x > 1024.0 || y < -1024.0 || y > 1024.0) {
            return CjguiSharedOperationPositionMotionDecision(false, "invalid_target_geometry", current)
        }
        let acceptedToken = acceptedAnimationBindingToken(nativeInputScene.nodeForId(nodeId).identityKey)
        if (!animateNodeTranslation(nativeInputScene.nodeForId(nodeId).identityKey, x, y,
            spec: spec, atTime: MonoTime.now(), acceptedToken: acceptedToken)) {
            return CjguiSharedOperationPositionMotionDecision(false, "invalid_target_geometry", current)
        }
        return CjguiSharedOperationPositionMotionDecision(true, "none", positionMotionRead(nodeId))
    }

    public func positionMotionClear(nodeId: Int64, casToken: String): CjguiSharedOperationPositionMotionDecision {
        let current = positionMotionRead(nodeId)
        let fact = match (current) {
            case Some(value) => value
            case None => return CjguiSharedOperationPositionMotionDecision(false,
                if (isWindowOpen) { "target_unavailable" } else { "window_closed" }, None)
        }
        if (casToken != fact.casToken) {
            return CjguiSharedOperationPositionMotionDecision(false, "version_conflict", current)
        }
        if (!cancelNodeTranslationAnimation(nativeInputScene.nodeForId(nodeId).identityKey)) {
            let key = nativeInputScene.nodeForId(nodeId).identityKey
            return CjguiSharedOperationPositionMotionDecision(false,
                if (animationDriver.positionTargetFor(key).isSome()) { "invalid_target_geometry" } else { "motion_absent" }, current)
        }
        return CjguiSharedOperationPositionMotionDecision(true, "none", positionMotionRead(nodeId))
    }

    func testRejectNextPositionPresentation(): Unit {
        testPositionPresentFailuresRemaining += 1
    }

    func testHoldNextComposablePresent(): Bool {
        return isWindowOpen &&
            internalRendererTestHoldNextComposablePresent(sessionToken) == CJGUI_INTERNAL_RENDERER_OK
    }

    func testResolvePendingComposablePresent(): Bool {
        return presentSettlement.hasPending() &&
            internalRendererTestResolvePendingComposablePresent(sessionToken) == CJGUI_INTERNAL_RENDERER_OK
    }
    func testSelectionRestoreAttemptCount(): Int64 {
        return selectionRestore.attemptCount()
    }

    /// 取消一个身份上的动效，恢复该节点为它的 accepted 样式 paint。返回真表示
    /// 确有绑定被取消。
    public func cancelNodeOpacityAnimation(identityKey: String): Bool {
        if (!animationDriver.cancel(identityKey)) {
            return false
        }
        let _ = presentAnimationValueOrKeepPending()
        return true
    }

    /// Cancel the accepted effect group channel and restore its accepted opacity.
    public func cancelEffectGroupOpacityAnimation(identityKey: String): Bool {
        if (!animationDriver.cancelEffectGroupOpacity(identityKey)) { return false }
        let _ = refreshInteractionPaintIfNeeded()
        return true
    }

    /// 推进本窗所有活动动效。返回推进后是否仍需要为本窗申请下一次动画机会
    /// （有活动通道，或有尚未成功提交的终值）。有可见变化时走一次 paint-only
    /// 提交，不触发布局/测量/解码。
    ///
    /// 暂停时不推进、不提交、也不重建身份表，并直接报告“不需要下一次机会”，
    /// 宿主因此不再按动画帧预算唤醒本窗。
    public func advanceAnimations(atTime!: MonoTime): Bool {
        return advanceAnimationsAtMs(animationNowMs(atTime))
    }

    /// 以显式毫秒时间推进所有通道。生产入口用单调时钟换算的毫秒；确定性测试
    /// 直接用固定毫秒序列驱动同一条路径，不依赖真实时钟。
    private func advanceAnimationsAtMs(nowMs: Float64): Bool {
        if (!isWindowOpen || this.closeStopsNewOwnerWork()) {
            return false
        }
        if (animationDriver.isPaused()) {
            return false
        }
        if (dispatchingMotionTick) { return animationDriver.needsTick() }
        let hadActive = animationDriver.hasActive()
        let changed = animationDriver.advance(nowMs)

        // 仅在活动期间或刚静止的那一帧校验绑定存活：静止后不再每帧重建身份
        // 表，也不产生无关分配。只有 accepted 场景能判定绑定是否仍存活，被拒
        // 候选不改变 nativeInputScene，因此不会取消或污染当前动画。
        if (animationDriver.boundCount() > 0 && (changed || hadActive)) {
            interactionPaint.reconcileDriverBindings(animationDriver)
        }
        // 提交条件不止“本帧数值变了”：reduce-motion 收敛、零时长补间，以及上一
        // 帧提交失败的终值都靠 pending 标记驱动，保证终值一定落到画面（失败则
        // 保留脏标记并在后续帧重试，旧画面保持有效）。
        if (changed || animationDriver.hasPendingPresentation()) {
            let _ = presentAnimationValueOrKeepPending()
        }
        if (!animationDriver.reduceMotion() && (changed || hadActive)) {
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

    /// 调度是否需要为本窗申请下一次动画机会：有活动通道，或有未提交的终值。
    /// 暂停或窗口关闭时为假，宿主不再按动画帧预算唤醒本窗。
    public func needsAnimationTick(): Bool {
        return isWindowOpen && !this.closeStopsNewOwnerWork() && animationDriver.needsTick()
    }

    /// 提交一次动效视觉投影。成功清除驱动的未提交标记；失败则保留，使后续帧
    /// （needsAnimationTick 仍为真）可靠重试，并保持上次有效画面。
    private func presentAnimationValueOrKeepPending(): Bool {
        if (!isWindowOpen || nativeInputScene.version <= 0 || dispatchingMotionTick) {
            return false
        }
        if (drainingInputEvents) {
            deferredInteractionPaint = true
            return false
        }
        // A mutation can be queued while the old native ticket is unresolved.
        // Do not settle it as a side effect of the new request; the next pump
        // settles the original picture, then presents the current intent.
        if (presentSettlement.hasPending()) { return false }
        if (refreshInteractionPaintIfNeeded()) {
            return true
        }
        return false
    }

    /// accepted 场景成功切换后立即清理退役绑定：动画已停止（没有活动帧）时被
    /// 移除的节点也必须在这一刻释放，否则绑定会长期残留并占用绑定上限。只有
    /// 确有条目时才构造身份表，静止且无绑定时零成本。
    ///
    /// 该 accepted scene（paintScene）本身已按当前乘子投影并由 native 受理，因此
    /// 无论是否仍有绑定，此前的"未提交终值"都已经被这个 scene 表达：在这里确认
    /// pending，避免"暂停中接受换绑/终值已随普通 scene 提交"之后恢复出无意义的
    /// 动画 tick。候选被拒不会走到本函数，pending 因而在拒绝路径上被保留。
    private func reconcileAnimationBindingsAfterAcceptedChange(): Unit {
        interactionPaint.commitStagedAnimationPaint(animationDriver)
    }

    public func hasActiveAnimations(): Bool {
        return animationDriver.hasActive()
    }

    public func activeAnimationCount(): Int64 {
        return animationDriver.activeCount()
    }

    public func animationBindingCount(): Int64 {
        return animationDriver.boundCount()
    }

    /// 当前呈现的 paint alpha 乘子（已夹在 [0,1]）；未绑定时为 None。
    public func animatedNodeOpacity(identityKey: String): ?Float64 {
        return animationDriver.presentedFor(identityKey)
    }

    /// 动画目标 alpha；未绑定时为 None。它与 accepted 样式目标、业务目标分开
    /// 归属，外部只读这一事实，不需要每帧广播。
    public func animatedNodeOpacityTarget(identityKey: String): ?Float64 {
        return animationDriver.targetFor(identityKey)
    }

    public func animatedEffectGroupOpacity(identityKey: String): ?Float64 {
        return animationDriver.effectGroupOpacityPresented(identityKey)
    }

    public func animatedEffectGroupOpacityTarget(identityKey: String): ?Float64 {
        return animationDriver.effectGroupOpacityTarget(identityKey)
    }

    /// Read the accepted interaction-color channel through this window's
    /// binding generation. A retired or candidate-only identity has no value.
    public func interactionPaintPresented(identityKey: String): ?CjguiComposableUiPaintColorSet {
        if (let Some(binding) <- acceptedBindingForAnimationIdentity(identityKey)) {
            return animationDriver.paintColorFor(identityKey, binding.nodeId, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)
        }
        return None
    }

    public func interactionPaintTarget(identityKey: String): ?CjguiComposableUiPaintColorSet {
        if (let Some(binding) <- acceptedBindingForAnimationIdentity(identityKey)) {
            return animationDriver.paintColorTargetFor(identityKey, binding.nodeId, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)
        }
        return None
    }

    public func interactionPaintActive(identityKey: String): Bool {
        if (let Some(binding) <- acceptedBindingForAnimationIdentity(identityKey)) {
            return animationDriver.isColorActiveFor(identityKey, binding.nodeId, resourceId: binding.resourceId,
                nodeKind: binding.nodeKind, actionName: binding.actionName,
                operationActionName: binding.operationActionName, operationResourceId: binding.operationResourceId,
                fieldId: binding.fieldId, acceptedBindingEpoch: binding.acceptedBindingEpoch)
        }
        return false
    }

    /// 暂停/恢复本窗动效。暂停不推进也不申请帧；恢复用显式时间继续。
    public func setAnimationsPaused(paused: Bool): Unit {
        animationDriver.setPaused(paused)
    }

    public func animationsPaused(): Bool {
        return animationDriver.isPaused()
    }

    /// 接入 macOS“减少动态效果”偏好。开启时已有活动动画立即确定收敛；返回
    /// 真表示偏好状态发生变化。
    public func setReduceMotionEnabled(enabled: Bool): Bool {
        return animationDriver.setReduceMotion(enabled)
    }

    public func reduceMotionEnabled(): Bool {
        return animationDriver.reduceMotion()
    }

    private var observedReduceFactSeq: UInt64 = 0
    private var observedReduceFactValue: Bool = false
    private var hasObservedReduceFact: Bool = false

    func authoritativeReduceMotion(): Bool {
        var seq: UInt64 = 0
        var value: Int32 = 0
        let _ = unsafe { cjgui_internal_renderer_observed_reduce_motion(inout seq, inout value) }
        if (seq > observedReduceFactSeq) {
            observedReduceFactSeq = seq
            observedReduceFactValue = value != 0
            hasObservedReduceFact = true
        }
        if (hasObservedReduceFact) { return observedReduceFactValue }
        return CjguiComposableUiPlatformFacts.reduceMotionEnabled()
    }

    /// 注册应用层动效帧回调。回调只在窗口打开、未暂停且仍有活动动画通道
    /// （或本帧刚收敛）时调用；关闭窗口会清除回调。回调内可安全地发起新的
    /// 透明度/位移动画以形成有界循环，回调本身不做呈现或业务写入。
    public func setMotionTickHandler(handler: ?(Float64) -> Unit): Unit {
        this.motionTickHandler = handler
    }

    /// The host offers a value-only platform fact. A pending native candidate
    /// keeps its original controller projection; the new palette is delivered
    /// to the controller only after that ticket settles.
    public func offerPlatformColorScheme(scheme: CjguiComposableUiColorScheme): Bool {
        let token = CjguiComposableUiPlatformStateCodec.colorSchemeToken(scheme)
        if (token == deliveredPlatformColorSchemeToken && pendingPlatformColorScheme.isNone()) {
            return false
        }
        pendingPlatformColorScheme = Some(scheme)
        return deliverPendingPlatformColorScheme()
    }

    private func deliverPendingPlatformColorScheme(): Bool {
        if (presentSettlement.hasPending()) {
            return false
        }
        let scheme = match (pendingPlatformColorScheme) {
            case Some(value) => value
            case None => return false
        }
        let token = CjguiComposableUiPlatformStateCodec.colorSchemeToken(scheme)
        if (token == deliveredPlatformColorSchemeToken) {
            pendingPlatformColorScheme = None
            return false
        }
        if (let Some(consumer) <- (controller as CjguiComposableUiPlatformThemeConsumer)) {
            let _ = consumer.applyPlatformColorScheme(scheme)
            requestRefresh()
        } else if (acceptedWindowBackgroundToken == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) {
            // The material host still needs the resolved system appearance
            // even when this controller has no theme-specific content.
            requestRefresh()
        }
        deliveredPlatformColorSchemeToken = token
        pendingPlatformColorScheme = None
        return true
    }

    /// The host samples the system on its AppKit turn. The tracker retains the
    /// last successful sRGB8 value if conversion fails; a failed read never
    /// pushes an invented color into application paint.
    public func observeSystemAccent(): Bool {
        let changed = platformAccentTracker.observeSystem()
        if (changed) { let _ = offerEffectiveAccent() }
        return changed
    }

    /// Deterministic platform-source seam for controlled tests and alternate
    /// hosts. Native reports -1 for unavailable and 0x1000000|RRGGBB otherwise.
    public func observeAccentPacked(packed: Int64): Bool {
        let changed = platformAccentTracker.observePacked(packed)
        if (changed) { let _ = offerEffectiveAccent() }
        return changed
    }

    public func selectAccentPreference(token: String): Bool {
        let choice = match (CjguiComposableUiAccentPreference.fromToken(token)) {
            case Some(value) => value
            case None => return false
        }
        let oldFixed = match (accentPreference.fixedColor) {
            case Some(value) => cjguiComposableUiColorToken(value)
            case None => ""
        }
        let newFixed = match (choice.fixedColor) {
            case Some(value) => cjguiComposableUiColorToken(value)
            case None => ""
        }
        if (choice.source == accentPreference.source && newFixed == oldFixed) {
            return false
        }
        accentPreference = choice
        let _ = offerEffectiveAccent()
        return true
    }

    private func offerEffectiveAccent(): Bool {
        let color = match (accentPreference.effectiveColor(platformAccentTracker)) {
            case Some(value) => value
            case None => return false
        }
        let token = cjguiComposableUiColorToken(color)
        let source = accentPreference.effectiveSource(platformAccentTracker)
        if (token == deliveredPlatformAccentToken && source == deliveredPlatformAccentSource &&
            pendingPlatformAccentColor.isNone()) { return false }
        pendingPlatformAccentColor = Some(color)
        pendingPlatformAccentSource = source
        platformAccentDeliveryFailure = ""
        return deliverPendingPlatformAccent()
    }

    private func deliverPendingPlatformAccent(): Bool {
        if (presentSettlement.hasPending()) { return false }
        let color = match (pendingPlatformAccentColor) {
            case Some(value) => value
            case None => return false
        }
        let token = cjguiComposableUiColorToken(color)
        let source = pendingPlatformAccentSource
        pendingPlatformAccentColor = None
        pendingPlatformAccentSource = ""
        if (token == deliveredPlatformAccentToken && source == deliveredPlatformAccentSource) { return false }
        if (let Some(consumer) <- (controller as CjguiComposableUiPlatformAccentConsumer)) {
            if (!consumer.applyPlatformAccentColor(color, source)) {
                platformAccentDeliveryFailure = "consumer_rejected"
                return false
            }
            deliveredPlatformAccentToken = token
            deliveredPlatformAccentSource = source
            requestRefresh()
            return true
        }
        platformAccentDeliveryFailure = "no_consumer"
        return false
    }

    private func promoteAcceptedAccent(): Unit {
        if (deliveredPlatformAccentToken.size > 0) {
            adoptedPlatformAccentToken = deliveredPlatformAccentToken
            adoptedPlatformAccentSource = deliveredPlatformAccentSource
            adoptedPlatformAccentSceneVersion = acceptedSceneVersion
        }
    }

    public func platformAccentStatus(): CjguiComposableUiPlatformAccentStatus {
        let requested = match (accentPreference.effectiveColor(platformAccentTracker)) {
            case Some(value) => cjguiComposableUiColorToken(value)
            case None => "unavailable"
        }
        return CjguiComposableUiPlatformAccentStatus(CJGUI_COMPOSABLE_UI_PLATFORM_SYSTEM_ACCENT_COLOR,
            platformAccentTracker.readStatus(), platformAccentTracker.colorToken(),
            platformAccentTracker.observationRevision(), accentPreference.source, requested,
            adoptedPlatformAccentToken, adoptedPlatformAccentSource, adoptedPlatformAccentSceneVersion,
            deliveryFailure: platformAccentDeliveryFailure)
    }

    private func animationNowMs(now: MonoTime): Float64 {
        let elapsed = now - animationEpoch
        return Float64(elapsed.toMicroseconds()) / 1000.0
    }

    /// Window-issued token for an accepted binding. Callers retaining an async
    /// request must carry this token; reconstructing seven fields from a node
    /// cannot prove the generation after A→B→A or across windows.
    public func acceptedAnimationBindingToken(identityKey: String): ?CjguiComposableUiAnimationBinding {
        return interactionPaint.acceptedBinding(identityKey)
    }

    private func acceptedBindingForAnimationIdentity(identityKey: String): ?CjguiComposableUiAnimationBinding {
        return interactionPaint.acceptedBinding(identityKey)
    }

    private func pumpWithRefreshPolicy(timeoutMs: UInt32, refreshNow: Bool): CjguiComposableUiWindowPumpResult {
        if (!isWindowOpen) {
            return result(false, false)
        }
        // A failed installation keeps its exact restoration identity. Repair A
        // before any further AppKit acquisition, owner input, or projection.
        if (!this.retrySelectionTransferRecovery()) {
            if (closeLifecycleTraceEnabled && deferredSafeClose) { traceCloseLifecycle("stage=pump_blocked reason=selection_recovery") }
            return result(isWindowOpen, false)
        }
        // A captured range claim remains the native FIFO head until both its
        // ACK and managed memo retirement settle. Retry it before any other
        // operation can dequeue or replace the native sideband.
        if (textSelectionTransfer.installedRangeSettlement().isSome()) {
            if (!this.retryHeldInstalledRangeSettlement()) {
                if (closeLifecycleTraceEnabled && deferredSafeClose) { traceCloseLifecycle("stage=pump_blocked reason=range_ack") }
                return result(isWindowOpen, false)
            }
        }
        if (!this.retryHeldCaretOwnerReceipt()) {
            if (closeLifecycleTraceEnabled && deferredSafeClose) { traceCloseLifecycle("stage=pump_blocked reason=caret_ack") }
            return result(isWindowOpen, false)
        }
        if (closeIntentPending || discardRetryReason.size > 0) {
            let _ = refreshIfNeeded()
            return result(isWindowOpen, false)
        }
        // Native may already have accepted the frozen candidate whose input
        // snapshot Cangjie has yet to publish. Settle it before dequeueing any
        // dependent input; an unresolved ticket keeps the original FIFO intact.
        if (presentSettlement.hasPending()) {
            let _ = settlePendingPresent()
            if (!isWindowOpen || presentSettlement.hasPending()) {
                if (closeLifecycleTraceEnabled && deferredSafeClose) { traceCloseLifecycle("stage=pump_blocked reason=pending_present") }
                return result(isWindowOpen, false)
            }
        }
        var didApply = false
        var requiresProjection = false
        let wheelBatch = scrollState.beginWheelBatch()
        var requiresInteractionPaint = deferredInteractionPaint
        deferredInteractionPaint = false
        var waitMs = timeoutMs
        if (let Some(budget) <- ownerTurnBudget) {
            // Only a real retained preparation wakes the next turn. Stable
            // windows keep their ordinary wait, so idle does not become a spin.
            if (budget.hasPreparedWork()) { waitMs = 0u32 }
            if (animationDriver.needsTick() || this.hasActiveWindowActivities()) {
                budget.limitSchedulingWait(Int64(CJGUI_COMPOSABLE_UI_ANIMATION_FRAME_WAIT_MS) * 1000)
            }
        }
        // P2：有活动动效时不长睡。把等待上限压到一个帧预算，让本窗（以及共享
        // 宿主）每帧获得一次推进机会；无活动动效时保持原有休眠策略，静止后
        // 帧请求自然收敛。
        if (animationDriver.needsTick() && waitMs > CJGUI_COMPOSABLE_UI_ANIMATION_FRAME_WAIT_MS) {
            waitMs = CJGUI_COMPOSABLE_UI_ANIMATION_FRAME_WAIT_MS
        }
        let drainBudget = CjguiComposableUiEventDrainBudget()
        // The input trace follows one native FIFO drain as a local batch. The
        // request epoch is sampled before pumping because projection requests
        // are issued only after this drain completes.
        let inputLinkBatchTraceActive = inputLinkTraceEnabled && inputLinkTraceRows < 4096u64
        let inputLinkBatchRequestEpochBefore = if (inputLinkBatchTraceActive) { refreshRequestEpoch } else { -1 }
        var inputLinkBatchFirstOrdinal: UInt64 = 0u64
        var inputLinkBatchLastOrdinal: UInt64 = 0u64
        var inputLinkBatchEventCount: UInt64 = 0u64
        var ownerTraceTargetApplied = false
        // Consume the complete FIFO against its original rendered snapshot,
        // then publish once. Rebuilding after each event used to invalidate
        // later accepted keystrokes from that same displayed scene.
        drainingInputEvents = true
        let drainStarted = this.ownerPhaseStarted()
        try {
        while (drainBudget.consumeOne()) {
            // Leave the next event in the native FIFO when the outer owner
            // allowance is nearly spent. Accepted callbacks finish atomically;
            // a fast producer cannot reopen a budget or discard an input.
            if (!this.ownerBudgetAdmits(4000, "input_event")) { break }
            // A route may have accepted its owner edit but failed native ACK
            // earlier in this same drain. Retry the held claim before asking
            // native for another event, which would replace its pump sideband.
            if (textSelectionTransfer.installedRangeSettlement().isSome() &&
                !this.retryHeldInstalledRangeSettlement()) {
                break
            }
            if (!this.retryHeldCaretOwnerReceipt()) { break }
            let pollStarted = this.ownerPhaseStarted()
            let nativeEvent = internalRendererPumpEvent(sessionToken, waitMs, budget: ownerTurnBudget, inputLinkTrace: inputLinkTraceEnabled)
            if (focusScrollTraceEnabled && focusScrollTraceRaw != 0u64 && nativeEvent.eventKind != 0u32 &&
                nativeEvent.traceRawId != focusScrollTraceRaw) {
                if (focusScrollTraceRows < 128) {
                    this.traceFocusScrollLine("intervening_event", "kind=${nativeEvent.eventKind} next_raw=${nativeEvent.traceRawId}")
                }
                focusScrollTraceRaw = 0u64
            }
            let inputLinkOrdinal = if (inputLinkTraceEnabled && nativeEvent.eventKind != 0u32) {
                inputLinkEventOrdinal += 1u64
                if (inputLinkTraceRows < 4096u64) {
                    this.traceInputLink("pump", "ordinal=${inputLinkEventOrdinal} available=${cjguiInputLinkTraceAvailable()} " +
                        "status=${nativeEvent.status} kind=${nativeEvent.eventKind} " +
                        "node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                        "projection=${nativeEvent.projectionVersion} raw=${nativeEvent.traceRawId} " +
                        "received_ns=${nativeEvent.traceReceivedNs} dequeue=${nativeEvent.traceDequeueSerial} " +
                        "dequeue_ns=${nativeEvent.traceDequeueNs} origin=${nativeEvent.traceOrigin} " +
                        "pump_path=${nativeEvent.tracePumpPath}")
                } else if (inputLinkTraceRows == 4096u64) {
                    // Preserve the existing one-line truncation marker without
                    // formatting another full pump record after the cap.
                    this.traceInputLink("pump", "")
                }
                inputLinkEventOrdinal
            } else { 0u64 }
            if (inputLinkBatchTraceActive && inputLinkOrdinal != 0u64) {
                if (inputLinkBatchEventCount == 0u64) { inputLinkBatchFirstOrdinal = inputLinkOrdinal }
                inputLinkBatchLastOrdinal = inputLinkOrdinal
                inputLinkBatchEventCount += 1u64
            }
            if (inputLinkTraceEnabled && (ownerTraceTargetRaw != 0u64 || ownerTraceTargetUserdata != 0u64 ||
                ownerTraceTargetSourcePid != 0u64) &&
                sessionToken == ownerTraceTargetSession &&
                cjguiInputLinkTraceGeneration(sessionToken) == ownerTraceTargetGeneration) {
                let targetRaw = if (ownerTraceTargetRaw != 0u64) { ownerTraceTargetRaw } else {
                    cjguiOwnerTraceTargetSelectedRaw(sessionToken, ownerTraceTargetGeneration)
                }
                if (targetRaw != 0u64 && nativeEvent.traceRawId == targetRaw) {
                    ownerTraceChosenRaw = targetRaw
                    cjguiOwnerTraceTargetBegin(sessionToken, ownerTraceTargetGeneration,
                        nativeEvent.traceRawId, nativeEvent.traceReceivedNs)
                }
            }
            if (inputLinkTraceEnabled && nativeEvent.status != CJGUI_INTERNAL_RENDERER_OK) {
                this.traceInputLink("failure", "kind=pump status=${nativeEvent.status}")
            }
            cjguiOwnerTraceBoundary(sessionToken, 0u64, 305u32, nativeEvent.eventKind, 0u32,
                nativeEvent.inputSequence, UInt64.Max)
            this.traceOwnerPhase("pump_native_poll", pollStarted)
            cjguiOwnerTraceBoundary(sessionToken, 0u64, 306u32, nativeEvent.eventKind, 0u32,
                nativeEvent.inputSequence, UInt64.Max)
            if (nativeEvent.eventKind == 27u32 || (nativeEvent.eventKind >= 45u32 && nativeEvent.eventKind <= 47u32)) {
                traceTabsPointerEvent(nativeEvent)
            }
            waitMs = 0u32
            lastNativeStatus = nativeEvent.status
            if (nativeEvent.eventKind == 1u32) {
                testCloseEventKind = Int64(nativeEvent.eventKind)
                testCloseNativeStatus = nativeEvent.status
                discardSession("pump_session_closed")
                return result(isWindowOpen, didApply)
            }
            if (nativeEvent.status != CJGUI_INTERNAL_RENDERER_OK) {
                activationPrefixGate.cancel()
                if (nativeEvent.status == CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD) {
                    // AppKit rejected this call before reading the FIFO or touching
                    // the session. The accepted projection and pending work remain
                    // owned by this live window for a later legal owner turn.
                    lastNativeFailure = "not_main_thread"
                    return result(isWindowOpen, didApply)
                }
                if (!isRecoverableNativeStatus(nativeEvent.status)) {
                    testCloseEventKind = Int64(nativeEvent.eventKind)
                    testCloseNativeStatus = nativeEvent.status
                    discardSession("pump_native_status")
                    return result(isWindowOpen, didApply)
                }
                let _ = noteRefreshFailure(nativeEvent.status)
                return result(true, didApply)
            }
            if (nativeEvent.eventKind == 0u32) {
                wheelBatch.reachedInputBoundary()
                traceActivationPrefixMarker(34u32, activationPrefixGate.snapshot())
                break
            }
            let (consumedCommandPolicy, commandRetirement) = if (nativeEvent.eventKind == 34u32 ||
                nativeEvent.eventKind == 41u32) {
                internalRendererConsumedCommandClassification(sessionToken)
            } else {
                (0u32, 0u32)
            }
            let retiredCommand = commandRetirement == CJGUI_INTERNAL_COMMAND_SOURCE_DOCUMENT_BINDING_CHANGED
            if (!retiredCommand && (nativeEvent.eventKind == UInt32(CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) ||
                nativeEvent.eventKind == 34u32 || nativeEvent.eventKind == 36u32 || nativeEvent.eventKind == 41u32)) {
                let exitInteraction = internalRendererModalExitInteraction(sessionToken)
                if (exitInteraction != 0u64) {
                    modalReturns.beginExit(exitInteraction)
                    if (nativeEvent.eventKind == 36u32 || (nativeEvent.eventKind == 34u32 &&
                        internalRendererFormEventText(sessionToken) == "shortcut:escape")) {
                        modalReturns.markDismissal(exitInteraction)
                    }
                    // A rejected/no-op command also owes its original keys a
                    // decision, based on the actual next layer declaration.
                    requiresProjection = true
                }
            }
            if (modalReturns.traceEnabled()) { this.traceModalReturn("pump_event",
                "kind=${nativeEvent.eventKind} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                "event_scene=${nativeEvent.projectionVersion} captured_binding=${nativeEvent.bindingEpoch} " +
                "range=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} installed=${nativeEvent.installedRangeOwned}") }
            if (nativeEvent.eventKind == 51u32 && getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()) {
                println("CJGUI_EVENT51_PUMPED epoch=${nativeEvent.bindingEpoch} " +
                    "node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                    "scene=${nativeEvent.projectionVersion} installedOwned=${nativeEvent.installedRangeOwned}")
            }
            wheelBatch.recordInput(nativeEvent)
            // Windows keyboard edits carry the binding that owned their value
            // and UTF-16 range at capture time. Binding retirement can happen
            // before this queued event is consumed, so retire it here rather
            // than letting a controller reinterpret stale coordinates.
            // A sealed installed-range input names the actual presentation
            // proxy, which need not be the source mirror node. Its complete
            // receipt is settled below before legacy scene/binding routing.
            if (nativeEvent.eventKind == 51u32 && !nativeEvent.installedRangeOwned &&
                nativeEvent.bindingEpoch != 0u64 &&
                (nativeEvent.bindingEpoch != textSessionBindingEpoch || ownedTextSession.isNone() ||
                Int64(nativeEvent.nodeId) != ownedTextSessionNodeId ||
                nativeEvent.resourceId != ownedTextSessionResourceId ||
                Int64(nativeEvent.nodeKind) != ownedTextSessionNodeKind)) {
                if (getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()) {
                    println("CJGUI_EVENT51_IDENTITY_DROP evEpoch=${nativeEvent.bindingEpoch} " +
                        "ownedEpoch=${textSessionBindingEpoch} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                        "owned=${ownedTextSessionNodeId}:${ownedTextSessionResourceId}:${ownedTextSessionNodeKind}")
                }
                continue
            }
            let prefixTarget = nativeInputScene.resolvePointerTarget(Int64(nativeEvent.nodeId),
                nativeEvent.resourceId, Int64(nativeEvent.nodeKind), Int64(nativeEvent.projectionVersion))
            let prefixMember = activationPrefixGate.admit(nativeEvent, textSessionBindingEpoch,
                prefixTarget.nodeId == Int64(nativeEvent.nodeId))
            if (activationOrderTraceEnabled && (nativeEvent.activationPrefix.nonce != 0u64 ||
                nativeEvent.eventKind == 27u32 || nativeEvent.eventKind == 45u32 || nativeEvent.eventKind == 46u32 ||
                nativeEvent.eventKind == 47u32)) {
                let member = nativeEvent.activationPrefix
                println("CJGUI_ORIGINAL_ACTIVATION_DISPATCH dequeue_ns=${nativeEvent.traceDequeueNs} " +
                    "raw=${nativeEvent.traceRawId} kind=${nativeEvent.eventKind} node=${nativeEvent.nodeId} " +
                    "scene=${nativeEvent.projectionVersion} accepted=${nativeInputScene.version} " +
                    "actual_binding=${textSessionBindingEpoch} press=${nativeEvent.bindingEpoch} " +
                    "prefix_generation=${member.sessionGeneration} nonce=${member.nonce} " +
                    "member=${member.ordinal}:${member.memberCount} prefix_binding=${member.bindingEpoch} " +
                    "resolved=${prefixTarget.nodeId} admitted=${prefixMember}")
            }
            if (prefixMember < 0) {
                traceActivationPrefixMarker(36u32, nativeEvent.activationPrefix)
                // Prefix rejection cannot swallow cleanup of a retained old
                // press. This handler can only terminate the matching lease.
                if (nativeEvent.eventKind == 47u32 && nativeEvent.bindingEpoch != 0u64) {
                    requiresInteractionPaint = applyInteractionIntent(47u32, nativeEvent.nodeId,
                        nativeEvent.resourceId, nativeEvent.nodeKind, nativeEvent.projectionVersion,
                        pressSequence: nativeEvent.bindingEpoch,
                        pointX: if (nativeEvent.pointerGeometryAccepted) { nativeEvent.pointerVisualX } else { Float64(nativeEvent.pointerX) },
                        pointY: if (nativeEvent.pointerGeometryAccepted) { nativeEvent.pointerVisualY } else { Float64(nativeEvent.pointerY) }) || requiresInteractionPaint
                    continue
                }
                let rejection = controller.rejectUiEvent(Int64(nativeEvent.eventKind), Int64(nativeEvent.nodeId))
                didApply = didApply || rejection.didApply
                requiresProjection = true
                if (rejection.shouldClose) { close(); return result(isWindowOpen, didApply) }
                continue
            }
            if (prefixMember == 1) { traceActivationPrefixMarker(33u32, nativeEvent.activationPrefix) }
            var dragEdgeFractionConsumed = false
            try {
                    if ((nativeEvent.eventKind == 35u32 || nativeEvent.eventKind == 34u32) &&
                        nativeEvent.inputSequence != 0u64 && ownedTextSession.isSome()) {
                        caretInput.beginDispatch(nativeEvent, ownedTextSession.getOrThrow())
                        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                            println("CJGUI_CARET_ROUTE seq=${nativeEvent.inputSequence} " +
                                "native=${nativeEvent.nodeId}:${nativeEvent.nodeKind} " +
                                "resolved=${prefixTarget.nodeId}:${prefixTarget.nodeKind} " +
                                "owned=${ownedTextSessionNodeId}:${ownedTextSessionNodeKind} " +
                                "presentation=${presentationTextSessionNodeId} scene=${nativeInputScene.version}")
                        }
                    }
            if (nativeEvent.eventKind == 35u32 && nativeEvent.inputSequence != 0u64 &&
                prefixTarget.nodeId != Int64(nativeEvent.nodeId)) {
                let captured = this.captureResidentTextIntent(nativeEvent)
                let provider = controller as CjguiComposableUiInstalledTextIntentProvider
                if (captured.isSome() && provider.isSome()) {
                    let dispatch = provider.getOrThrow().applyInstalledTextIntent(captured.getOrThrow())
                    didApply = didApply || dispatch.didApply
                    if (dispatch.shouldClose) { close() }
                } else {
                    lastNativeFailure = "resident_text_intent_source_refused"
                    println("CJGUI_INPUT_REFUSED reason=resident_text_intent_source_refused " +
                        "sequence=${nativeEvent.inputSequence} wrote_owner=false")
                }
                // No fallback to another visible node. Original finally owns
                // retained or refused terminal confirmation for this same head.
                return result(isWindowOpen, didApply)
            }
            if (retiredCommand) {
                // A system open can supersede a command while the old scene
                // is still accepted. Settle only this dequeued command's
                // original keys, and preserve the new document's candidate.
                let reason = "command_document_binding_changed"
                let interaction = internalRendererModalExitInteraction(sessionToken)
                if (interaction != 0u64) {
                    if (modalReturns.pendingExit() == interaction) {
                        this.terminatePendingModalExit(reason)
                    } else {
                        let _ = internalRendererSettleModalExit(sessionToken, interaction, 2u32, 0u64, reason)
                    }
                }
                if (getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome()) {
                    println("CJGUI_COMMAND_ORIGIN_RETIRED reason=${reason} kind=${nativeEvent.eventKind} " +
                        "event_scene=${nativeEvent.projectionVersion} accepted_scene=${nativeInputScene.version} " +
                        "binding=${textSessionBindingEpoch} interaction=${interaction}")
                }
                continue
            }
            // Owner/selection input retires an unsubmitted candidate before its
            // callback. A proven framework viewport wheel only requests a new
            // position; its post-dispatch generation chain decides whether A
            // may finish. No incomplete layout or accepted event is reused.
            let deferOwnerDisplayRetirement = nativeEvent.eventKind == 34u32 &&
                internalRendererOwnerCommandReceiptSupported() &&
                consumedCommandPolicy == 1u32
            if (!deferOwnerDisplayRetirement && !canRetainPreparationForFrameworkWheel(nativeEvent, wheelBatch)) {
                cancelPreparedCandidate("accepted_input")
            }
            if (nativeEvent.eventKind == 51u32 && nativeEvent.installedRangeOwned) {
                if (getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()) {
                    println("CJGUI_EVENT51_INSTALLED_ROUTE node=${nativeEvent.nodeId} claim=${nativeEvent.installedRangeClaim.isSome()}")
                }
                // Captured source ranges are resolved by their actual installed
                // binding before scene lookup. They never fall back to the
                // product dispatcher if their old source is no longer valid.
                let accepted = this.routeCapturedInstalledRange(nativeEvent)
                didApply = didApply || accepted
                requiresProjection = true
                continue
            }
            if (nativeEvent.eventKind == 42u32) {
                // The native AppKit delegate already returned immediately
                // with NSTerminateCancel.  Keep this request outside the
                // controller's event vocabulary so a document cannot turn a
                // process-close decision into an ordinary content action.
                retainApplicationExitRequest()
            } else if (nativeEvent.eventKind == 11u32) {
                let _ = this.collectCaretInputRecovery()
                // A refused terminal cannot leave an admitted press visually
                // held or invent an activation after the FIFO has drained.
                if (pressLease.isSome()) {
                    pressLease = None
                    pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
                    requiresInteractionPaint = true
                }
                // Native refused a new interaction only after preserving the
                // accepted FIFO.  It is never a successful edit; give the
                // consumer an explicit retry-visible outcome.
                let rejection = controller.rejectUiEvent(11, 0)
                didApply = didApply || rejection.didApply
                if (rejection.shouldClose) {
                    close();
                    return result(isWindowOpen, didApply)
                }
                requiresProjection = true
            } else if (nativeEvent.eventKind == 24u32) {
                if (hostDeferredCloseDecisionEnabled) {
                    hostCloseDecisionRequested = true
                    cjguiNotifySchedulingWork()
                } else {
                    let closeResult = controller.requestWindowClose()
                    didApply = didApply || closeResult.didApply
                    if (closeResult.shouldClose) {
                        deferredSafeCloseDecision = Some(applicationExitDecisionVersion())
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                }
            } else if (nativeEvent.eventKind >= 37u32 && nativeEvent.eventKind <= 40u32) {
                if (inputLinkTraceEnabled && nativeEvent.nodeKind == UInt32(CJGUI_COMPOSABLE_UI_TEXT)) {
                    let inputKey = this.consumedPointerTraceIdentity(Int64(nativeEvent.eventKind))
                    if (inputKey.size > 0) {
                        this.traceInputLink("pointer_consumed", "ordinal=${inputLinkOrdinal} kind=${nativeEvent.eventKind} " +
                            "node=${nativeEvent.nodeId} scene=${nativeEvent.projectionVersion} input_key=${inputKey}")
                    }
                }
                let (dispatch, paintedOnAcceptedLayout) = pointerInput.dispatchPumpPointerEvent(pointerContext(),
                    nativeEvent, { => this.currentBusinessOwnerRevision() })
                didApply = didApply || dispatch.didApply
                if (dispatch.shouldClose) {
                    close()
                    return result(isWindowOpen, didApply)
                }
                // A verified text drag update can already be painted over
                // the accepted layout. All other pointer work retains the
                // ordinary projection path, including a refused paint batch.
                requiresProjection = requiresProjection || !paintedOnAcceptedLayout
            } else if (nativeEvent.eventKind >= 43u32 && nativeEvent.eventKind <= 47u32) {
                // Interaction-only intents are resolved against the exact
                // native input snapshot that produced them. They never enter
                // the controller/business event path; the framework owns
                // hover, press and focus projection locally.
                if (applyInteractionIntent(nativeEvent.eventKind, nativeEvent.nodeId, nativeEvent.resourceId,
                    nativeEvent.nodeKind, nativeEvent.projectionVersion,
                    pressSequence: nativeEvent.bindingEpoch,
                    pointX: if (nativeEvent.pointerGeometryAccepted) { nativeEvent.pointerVisualX } else {
                        Float64(nativeEvent.pointerX) },
                    pointY: if (nativeEvent.pointerGeometryAccepted) { nativeEvent.pointerVisualY } else {
                        Float64(nativeEvent.pointerY) })) {
                    requiresInteractionPaint = true
                }
                if (hoverHelpDispatchApplied) {
                    hoverHelpDispatchApplied = false
                    requiresProjection = true
                }
            } else if ((nativeEvent.eventKind >= 48u32 && nativeEvent.eventKind <= 50u32) ||
                nativeEvent.eventKind == 53u32 || nativeEvent.eventKind == 54u32) {
                let eventSessionIdentity = windowSessionIdentity
                let deliveryOrdinal = internalRendererDataTransferEventDeliveryOrdinal(sessionToken)
                // Match the receiver's accepted incarnation rather than the
                // global scene version: unrelated redraws do not revoke it,
                // while disable/rebind/re-add invalidates an older FIFO item.
                let nodeId = Int64(nativeEvent.nodeId)
                let nativeFormat = internalRendererDataTransferEventFormat(sessionToken)
                var resolved = CjguiComposableUiLayoutNode.missing()
                var receiptFormat = nativeFormat
                let wantedRole = if (nativeEvent.eventKind == 48u32) { "SOURCE" } else { "TARGET" }
                for (binding in dataTransferState.acceptedBindings()) {
                    if (binding.bindingEpoch == nativeEvent.bindingEpoch &&
                        binding.declaration.role == wantedRole && binding.nativeFormat == nativeFormat &&
                        binding.node.nodeId == nodeId && binding.node.resourceId == nativeEvent.resourceId &&
                        binding.node.nodeKind == Int64(nativeEvent.nodeKind)) {
                        resolved = binding.node
                        receiptFormat = binding.declaration.format.identifier
                        break
                    }
                }
                if (resolved.nodeId == nodeId) {
                    let eventKind = Int64(nativeEvent.eventKind)
                    let eventId = nativeEvent.dataTransferEventId
                    let dropCompletion = if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP ||
                        (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN &&
                         Int64(nativeEvent.recordIndex) == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP)) {
                        eventId
                    } else { 0u64 }
                    let sourceKind = internalRendererDataTransferEventSourceKind(sessionToken)
                    let capturedOwnerVersion = internalRendererDataTransferEventExpectedOwnerVersion(sessionToken)
                    var receiptAdmission = "copy"
                    if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
                        let originKind = if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN ||
                            eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_REJECTED) {
                            Int64(nativeEvent.recordIndex)
                        } else { eventKind }
                        receiptAdmission = beginTransferReceipt(eventSessionIdentity, eventId,
                            deliveryOrdinal, originKind, resolved, nativeEvent.bindingEpoch,
                            sourceKind, capturedOwnerVersion,
                            if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN) {
                                "reading"
                            } else { "queued" }, format: receiptFormat)
                        if (receiptAdmission == "capacity_rejected") {
                            internalRendererFinishDrop(sessionToken, dropCompletion, false)
                            if (let Some(provider) <- dataTransferProvider()) {
                                let _ = provider.rejectDataTransfer(nodeId, eventKind,
                                    "receipt_capacity_exceeded")
                            }
                            requiresProjection = true
                            continue
                        }
                        if (receiptAdmission == "replayed" || receiptAdmission == "invalid_delivery" ||
                            receiptAdmission == "capacity_unobservable") {
                            internalRendererFinishDrop(sessionToken, dropCompletion, false)
                            continue
                        }
                    }
                    if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN) {
                        continue
                    }
                    if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_REJECTED) {
                        let prior = transferReceipt(eventSessionIdentity, eventId)
                        if (let Some(value) <- prior.receipt) {
                            if (CjguiComposableUiTransferLedger.isFinal(value)) { continue }
                        }
                        let reason = internalRendererFormEventText(sessionToken)
                        settleTransferReceipt(eventSessionIdentity, eventId, "rejected", reason, "", None)
                        if (let Some(provider) <- dataTransferProvider()) {
                            let _ = provider.rejectDataTransfer(nodeId, eventKind, reason)
                        }
                        requiresProjection = true
                        continue
                    }
                    let existingReceipt = transferReceipt(eventSessionIdentity, eventId)
                    if (let Some(prior) <- existingReceipt.receipt) {
                        if (prior.state == "owner_accepted" || CjguiComposableUiTransferLedger.isFinal(prior)) {
                            internalRendererFinishDrop(sessionToken, dropCompletion, false)
                            continue
                        }
                    }
                    if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP &&
                        !internalRendererDropCanDispatch(sessionToken, eventId, sourceKind)) {
                        settleTransferReceipt(eventSessionIdentity, eventId, "cancelled",
                            "drop_retired", "", None)
                        internalRendererFinishDrop(sessionToken, dropCompletion, false)
                        continue
                    }
                    if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY &&
                        !transferLedger.beginDispatch(eventSessionIdentity, eventId)) { continue }
                    let binaryBytes: ?Array<Byte> = if ((nativeFormat == "image/png" ||
                        nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT) && eventKind !=
                        CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
                        internalRendererDataTransferEventBinary(sessionToken, eventId,
                            maximumBytes: if (nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT) {
                                UInt32(CJGUI_LOCAL_IMAGE_BATCH_MAX_BYTES)
                            } else { 512u32 * 1024u32 })
                    } else { None }
                    let dropOffset = if (nativeFormat == CJGUI_LOCAL_IMAGE_BATCH_FORMAT &&
                        eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP &&
                        nativeEvent.selectionStart != UInt32.Max) { Int64(nativeEvent.selectionStart) } else { -1 }
                    let outcome = try {
                        dataTransferState.apply(controller, sessionToken, isWindowOpen, resolved, eventKind,
                            internalRendererFormEventText(sessionToken),
                            binaryBytes, nativeFormat,
                            sourceKind,
                            internalRendererDataTransferEventSourceIdentity(sessionToken),
                            internalRendererDataTransferEventSourceId(sessionToken), Int64(nativeEvent.projectionVersion),
                            nativeEvent.bindingEpoch, capturedOwnerVersion, eventId, dropOffset)
                    } catch (error: Exception) {
                        transferLedger.finishDispatch(eventSessionIdentity, eventId)
                        settleTransferReceipt(eventSessionIdentity, eventId, "rejected", "provider_exception", "", None)
                        internalRendererFinishDrop(sessionToken, dropCompletion, false)
                        throw error
                    }
                    if (outcome.finishStatus != CJGUI_INTERNAL_RENDERER_OK) { lastNativeStatus = outcome.finishStatus }
                    let dispatch = outcome.dispatch
                    if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
                        transferLedger.finishDispatch(eventSessionIdentity, eventId)
                        let digest = dataTransferState.lastOfferDigest()
                        if (let Some(result) <- dispatch.transferResult) {
                            settleTransferReceipt(eventSessionIdentity, eventId,
                                if (result.applied) { "owner_accepted" } else {
                                "rejected"
                            }, result.reason, digest, Some(result))
                        } else {
                            settleTransferReceipt(eventSessionIdentity, eventId, if (dispatch.didApply) {
                                "owner_result_unavailable"
                            } else { "rejected" }, if (dispatch.didApply) {
                                "owner_result_unavailable"
                            } else if (dataTransferState.lastRejectionReason().size > 0) {
                                dataTransferState.lastRejectionReason()
                            } else { "provider_rejected" }, digest, None)
                        }
                        let accepted = if (let Some(result) <- dispatch.transferResult) { result.applied } else { false }
                        internalRendererFinishDrop(sessionToken, dropCompletion, accepted)
                    }
                    didApply = didApply || dispatch.didApply
                    if (dispatch.shouldClose) {
                        close()
                        return result(isWindowOpen, didApply)
                    }
                    // Copy acknowledgement and rejected paste/drop are visible
                    // consumer-local state.  A successful target consumes the
                    // owner mutation through the same coalesced projection
                    // path as every normal human action.
                    requiresProjection = true
                } else {
                    if (nativeEvent.eventKind >= 49u32 && nativeEvent.eventKind <= 54u32) {
                        let eventId = nativeEvent.dataTransferEventId
                        internalRendererFinishDrop(sessionToken, eventId, false)
                        var staleAdmission = "unbound"
                        for (captured in dataTransferState.bindingHistory()) {
                            if (captured.bindingEpoch == nativeEvent.bindingEpoch &&
                                captured.node.nodeId == nodeId &&
                                captured.node.resourceId == nativeEvent.resourceId &&
                                captured.node.nodeKind == Int64(nativeEvent.nodeKind)) {
                                let originKind = if (nativeEvent.eventKind == 53u32 ||
                                    nativeEvent.eventKind == 54u32) {
                                    Int64(nativeEvent.recordIndex)
                                } else { Int64(nativeEvent.eventKind) }
                                staleAdmission = beginTransferReceipt(eventSessionIdentity, eventId,
                                    deliveryOrdinal, originKind, captured.node,
                                    nativeEvent.bindingEpoch,
                                    internalRendererDataTransferEventSourceKind(sessionToken),
                                    internalRendererDataTransferEventExpectedOwnerVersion(sessionToken),
                                    "queued", format: captured.declaration.format.identifier)
                                break
                            }
                        }
                        if (staleAdmission == "replayed" || staleAdmission == "invalid_delivery" ||
                            staleAdmission == "capacity_unobservable") { continue }
                        if (staleAdmission == "existing") {
                            let prior = transferReceipt(eventSessionIdentity, eventId)
                            if (let Some(value) <- prior.receipt) {
                                if (CjguiComposableUiTransferLedger.isFinal(value)) { continue }
                            }
                        }
                        settleTransferReceipt(eventSessionIdentity, eventId,
                            "cancelled", "stale_target", "", None)
                    }
                    let rejection = controller.rejectUiEvent(Int64(nativeEvent.eventKind), nodeId)
                    didApply = didApply || rejection.didApply
                    if (rejection.shouldClose) {
                        close()
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                }
            } else if (nativeEvent.eventKind == 33u32) {
                var acceptedOriginalSourceChoice = false
                // Platform-owned selection is view state, not a domain
                // action. A document consumer may translate this UTF-16
                // range at its UI boundary, but it must not turn a caret
                // move into an external operation or force a scene rebuild.
                let nodeId = Int64(nativeEvent.nodeId)
                let resolved = if (nativeEvent.nodeId == 0u64) {
                    CjguiComposableUiLayoutNode.missing()
                } else {
                    nativeInputScene.resolveSelection(nodeId, nativeEvent.resourceId, Int64(nativeEvent.nodeKind),
                        Int64(nativeEvent.projectionVersion))
                }
                if (resolved.nodeId == nodeId) {
                    var acceptSelection = true
                    // Keep the bound session's UTF-16 selection in step with the
                    // accepted native proxy. A caret/selection move is view state:
                    // it must not become a range transaction or content version.
                    if (resolved.nodeId == ownedTextSessionNodeId &&
                        resolved.resourceId == ownedTextSessionResourceId) {
                        if (let Some(session) <- ownedTextSession) {
                            let pendingNative = session.needsNativeSelectionRestore()
                            let pacedSource = ownerTurnBudget.isSome() &&
                                resolved.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
                            let humanSourceSelection = pacedSource && nativeEvent.pointerGeometryAccepted
                            if (!pacedSource) {
                                // Preserve the existing recovery path for consumers
                                // that have not opted into source installation pacing.
                                if (pendingNative) {
                                    acceptSelection = false
                                } else {
                                    let current = internalRendererReadComposableSelection(sessionToken,
                                        resolved.nodeId, resolved.resourceId, resolved.nodeKind,
                                        nativeInputScene.version, resolved.value)
                                    if (current[0] != CJGUI_INTERNAL_RENDERER_OK ||
                                        current[1] != Int64(nativeEvent.selectionStart) ||
                                        current[2] != Int64(nativeEvent.selectionEnd) ||
                                        session.contentVersion() != session.mirrorSnapshot().sourceVersion) {
                                        acceptSelection = false
                                    } else {
                                        session.setSelection16(current[1], current[2])
                                    }
                                }
                            } else if ((pendingNative && !humanSourceSelection) || session.hasComposition() ||
                                session.awaitingCalibration() || session.mirrorText() != resolved.value ||
                                session.contentVersion() != session.mirrorSnapshot().sourceVersion) {
                                // Named attribution: a refused selection adoption also skips
                                // `registerInstalledRangeForNativeFocus`, so the NEXT keystroke is
                                // refused as an unclaimed range callback. Which sub-condition said no?
                                if (getVariable("CJGUI_SELECTION_ADOPT_TRACE").isSome()) {
                                    getStdOut().writeln("CJGUI_SELECTION_ADOPT_REFUSED pendingNative=${pendingNative} " +
                                        "humanSource=${humanSourceSelection} composition=${session.hasComposition()} " +
                                        "calibration=${session.awaitingCalibration()} " +
                                        "mirrorTextMatch=${session.mirrorText() == resolved.value} " +
                                        "versionMatch=${session.contentVersion() == session.mirrorSnapshot().sourceVersion} " +
                                        "sessionVersion=${session.contentVersion()} mirrorSource=${session.mirrorSnapshot().sourceVersion}")
                                    getStdOut().flush()
                                }
                                acceptSelection = false
                            } else {
                                // The exact readback is inside the same owner-version
                                // guard that publishes the new selection revision.
                                // A proven fresh pointer can supersede a pending
                                // installation; old callbacks cannot acknowledge it.
                                let semantic = session.freezeSelectionTicket()
                                let start16 = Int64(nativeEvent.selectionStart)
                                let end16 = Int64(nativeEvent.selectionEnd)
                                let reversed = humanSourceSelection && this.nativeSourceDragIsReversed(nativeEvent)
                                let anchor16 = if (reversed) { end16 } else { start16 }
                                let focus16 = if (reversed) { start16 } else { end16 }
                                acceptSelection = session.commitSelectionTicket(semantic, anchor16, focus16, { =>
                                        let current = internalRendererReadComposableSelection(sessionToken,
                                            resolved.nodeId, resolved.resourceId, resolved.nodeKind,
                                            nativeInputScene.version, resolved.value)
                                        return current[0] == CJGUI_INTERNAL_RENDERER_OK &&
                                            current[1] == Int64(nativeEvent.selectionStart) &&
                                            current[2] == Int64(nativeEvent.selectionEnd)
                                    })
                                if (acceptSelection && humanSourceSelection) {
                                    if (let Some(request) <- selectionRestore.pending()) {
                                        this.finishSelectionRestore(request.id, "human_selection_superseded")
                                    }
                                    this.invalidatePlainPositionBranch()
                                }
                            }
                            if (!acceptSelection) {
                                staleOwnedSelectionEvents += 1
                            }
                        }
                    }
                    if (acceptSelection) {
                        acceptedOriginalSourceChoice = resolved.nodeId == ownedTextSessionNodeId &&
                            resolved.resourceId == ownedTextSessionResourceId && ownedTextSession.isSome()
                        rememberInteraction(resolved, 33, Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd))
                        // Mouse/AX focus can install the real adapter without
                        // going through the Cangjie explicit-focus method.
                        // Register that adapter through the same candidate /
                        // actual-adoption / receipt handshake before later input.
                        this.registerInstalledRangeForNativeFocus(resolved, acceptedSourceSelection: true,
                            selectionStart16: Int64(nativeEvent.selectionStart),
                            selectionEnd16: Int64(nativeEvent.selectionEnd), traceOrigin: "native_selection")
                    let selectionBindingEpoch = textSessionBindingEpoch
                    let selection = controller.applyUiEvent(
                        CjguiComposableUiEvent(
                            resolved,
                            33,
                            "",
                            Int64(nativeEvent.selectionStart),
                            Int64(nativeEvent.selectionEnd),
                            Int64(nativeEvent.projectionVersion)
                        )
                    )
                    didApply = didApply || selection.didApply
                    if (selection.shouldClose) {
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    // The accepted native move publishes the owner's source
                    // choice through the UI callback. An older joint receipt
                    // cannot authorize that new choice. Renew it through the
                    // existing restore pump before admitting subsequent work.
                    if (acceptedOriginalSourceChoice &&
                        resolved.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                        textSessionBindingEpoch == selectionBindingEpoch &&
                        resolved.nodeId == ownedTextSessionNodeId &&
                        resolved.resourceId == ownedTextSessionResourceId &&
                        textSelectionTransfer.active().isSome() &&
                        !this.textOwnerSelectionInstallationPending() &&
                        this.installedSelectionCompletion().isNone()) {
                        let _ = this.enqueueOwnedSelectionRestore(false,
                            traceOrigin: "native_source_choice")
                    }
                    }
                }
                this.finishWindowsSelectionGestureDecision(nativeEvent, acceptedOriginalSourceChoice)
            } else if (nativeEvent.eventKind == 41u32) {
                let command = internalRendererFormEventText(sessionToken)
                let menuIntent = this.contextMenuOpenIntent(command)
                if (menuIntent.declared) {
                    if (menuIntent.target.nodeId >= 0 && this.requestContextMenuForFocusedNode()) {
                        didApply = true
                        requiresProjection = true
                    }
                }
                let sameAcceptedScene = nativeEvent.projectionVersion == UInt64(nativeInputScene.version)
                let originDispatch: ?CjguiResolvedNativeCommandDispatch = if (sameAcceptedScene) { None } else {
                    nativeBoundCommandDispatch(command, true, nativeEvent)
                }
                let target = if (sameAcceptedScene) {
                    boundCommandTarget(command, true, Int64(nativeEvent.projectionVersion))
                } else if (let Some(value) <- originDispatch) {
                    value.target
                } else {
                    CjguiComposableUiLayoutNode.missing()
                }
                if (!menuIntent.declared && target.nodeId >= 0) {
                    let proof: ?CjguiComposableUiCommandDispatchProof = if (let Some(value) <- originDispatch) {
                        Some(value.proof)
                    } else { None }
                    let dispatch = applyBoundCommand(target, Int64(nativeEvent.projectionVersion),
                        commandId: command, commandProof: proof)
                    didApply = didApply || dispatch.didApply
                    if (dispatch.shouldClose) {
                        close()
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                }
            } else if (nativeEvent.eventKind == 34u32) {
                let command = internalRendererFormEventText(sessionToken)
                let menuIntent = this.contextMenuOpenIntent(command)
                if (menuIntent.declared) {
                    if (menuIntent.target.nodeId >= 0 && this.requestContextMenuForFocusedNode()) {
                        didApply = true
                        requiresProjection = true
                    }
                }
                let sameAcceptedScene = nativeEvent.projectionVersion == UInt64(nativeInputScene.version)
                let ownerPolicy = deferOwnerDisplayRetirement
                let originDispatch: ?CjguiResolvedNativeCommandDispatch = if (sameAcceptedScene && !ownerPolicy) { None } else {
                    nativeBoundCommandDispatch(command, false, nativeEvent)
                }
                let target = if (sameAcceptedScene && !ownerPolicy) {
                    boundCommandTarget(command, false, Int64(nativeEvent.projectionVersion), currentOwnerAvailability: true)
                } else if (let Some(value) <- originDispatch) {
                    value.target
                } else {
                    CjguiComposableUiLayoutNode.missing()
                }
                if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                    let focused = nativeInputScene.nodeForId(focusedNodeId)
                    println("CJGUI_CARET_COMMAND seq=${nativeEvent.inputSequence} " +
                        "command=[${command}] captured_scene=${nativeEvent.projectionVersion} " +
                        "accepted_scene=${nativeInputScene.version} focus=${focusedNodeId} " +
                        "scope=[${focused.inputScopeId}] bindings=${commandState.acceptedCount()} " +
                        "target=${target.nodeId} action=[${target.actionName}]")
                    for (commandIndex in 0..commandState.acceptedCount()) {
                        let binding = commandState.acceptedAt(commandIndex)

                        let declaration = binding.declaration
                        if (commandMatches(declaration, command, false)) {
                            let node = commandTargetForAcceptedScene(nativeInputScene, declaration)
                            println("CJGUI_CARET_COMMAND_CANDIDATE id=${declaration.id} " +
                                "node=${node.nodeId} enabled=${declaration.isEnabled} " +
                                "declared=${commandTargetIsDeclared(node, declaration)} " +
                                "receives_input=${node.canReceiveInput()} " +
                                "scope=[${declaration.focusScopeId}]")
                        }
                    }
                }
                if (!menuIntent.declared && target.nodeId >= 0) {
                    if (ownerPolicy) {
                        for (commandIndex in 0..commandState.acceptedCount()) {
                            let binding = commandState.acceptedAt(commandIndex)

                            if (commandMatches(binding.declaration, command, false) &&
                                cjguiCommandCompletionPolicyCode(binding.declaration.completionPolicy) == 1u32) {
                                if (let Some(identity) <- binding.identity) {
                                    caretInput.requireOwnerCommandReceipt(identity.businessOwnerRevision)
                                }
                            }
                        }
                    }
                    let proof: ?CjguiComposableUiCommandDispatchProof = if (let Some(value) <- originDispatch) {
                        Some(value.proof)
                    } else { None }
                    let dispatch = applyBoundCommand(target, Int64(nativeEvent.projectionVersion),
                        commandId: command, commandProof: proof)
                    didApply = didApply || dispatch.didApply
                    if (dispatch.shouldClose) {
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                }
            } else if (nativeEvent.eventKind == 35u32) {
                // Native recognizes only a list-navigation gesture and its
                // scroll-container target. Cangjie resolves the current
                // stable-key range, so a recycled/off-screen row cannot be
                // mistaken for the prior materialized index.
                let nodeId = Int64(nativeEvent.nodeId)
                let resolved = if (nativeEvent.nodeId == 0u64) {
                    CjguiComposableUiLayoutNode.missing()
                } else {
                    nativeInputScene.resolveInput(nodeId, nativeEvent.resourceId, Int64(nativeEvent.nodeKind),
                        Int64(nativeEvent.projectionVersion))
                }
                // A tab TITLE owns Left/Right inside its OWN accepted group: the
                // focus moves to the next ENABLED title and nothing else moves.
                // Selecting a page is the ordinary ACTIVATE interaction, so the
                // arrow rule can never switch a page by itself.
                var resolvedNavigate = resolved
                if (resolvedNavigate.nodeId != nodeId && nativeEvent.nodeId != 0u64) {
                    // A pointer-reporting, non-input presentation node resolves
                    // through the pointer-target path: it owns caret intents but
                    // is deliberately not an editable input.
                    resolvedNavigate = nativeInputScene.resolvePointerTarget(nodeId, nativeEvent.resourceId,
                        Int64(nativeEvent.nodeKind), Int64(nativeEvent.projectionVersion))
                }
                let titleKeyboardText = internalRendererFormEventText(sessionToken)
                if (titleKeyboardText == "source_mirror_click") {
                    let applied = resolved.nodeId == nodeId && this.applyInstalledSourceClick(resolved,
                        Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd))
                    return result(isWindowOpen, didApply || applied)
                }
                if (titleKeyboardText.startsWith("source_reading_click:")) {
                    let applied = resolved.nodeId == nodeId && this.applyDetachedSourceClick(titleKeyboardText)
                    didApply = didApply || applied
                    return result(isWindowOpen, didApply)
                }
                if (titleKeyboardText.startsWith("selection_install_pending:")) {
                    textSessionRangeDecisions += 1
                    textSessionRefusedEdits += 1
                    composition.noteReason("selection_install_pending")
                    getStdOut().writeln("CJGUI_INPUT_REFUSED reason=selection_install_pending " +
                        "node=${nativeEvent.nodeId} scene=${nativeEvent.projectionVersion} wrote_owner=false")
                    getStdOut().flush()
                    continue
                }
                // 统一普通文字意图（Astra Q5）：会话**拥有**的文字表面（source 绑定
                // 节点）的 delete/move/Shift 扩选由框架文本会话共同处理器唯一裁决
                // （native 选择器已拦截，不再默认执行一遍）；presentation TEXT 仍
                // 先走产品语义层（SourceMap/reveal）。
                if (let Some(session) <- ownedTextSession) {
                    let sessionSurface = resolved.nodeId == Int64(nativeEvent.nodeId) &&
                        Int64(nativeEvent.nodeId) == ownedTextSessionNodeId &&
                        nativeEvent.resourceId == ownedTextSessionResourceId &&
                        Int64(nativeEvent.nodeKind) == ownedTextSessionNodeKind
                    let shiftHeld = (nativeEvent.modifierFlags & 0x020000) != 0
                    var plainIntent: ?CjguiTextPlainIntent = None
                    if (titleKeyboardText == "deleteBackward") {
                        plainIntent = Some(CjguiTextPlainIntent.DeleteBackward)
                    } else if (titleKeyboardText == "deleteForward") {
                        plainIntent = Some(CjguiTextPlainIntent.DeleteForward)
                    } else if (sessionSurface &&
                        (titleKeyboardText == "home" || titleKeyboardText == "end") &&
                        ((nativeEvent.modifierFlags & 0x040000) != 0 ||
                            resolved.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                            resolved.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT)) {
                        // A single-line field has the same line and document boundaries.
                        plainIntent = Some(if (titleKeyboardText == "home") {
                            if (shiftHeld) { CjguiTextPlainIntent.ExtendDocumentStart }
                            else { CjguiTextPlainIntent.MoveDocumentStart }
                        } else {
                            if (shiftHeld) { CjguiTextPlainIntent.ExtendDocumentEnd }
                            else { CjguiTextPlainIntent.MoveDocumentEnd }
                        })
                    } else if (titleKeyboardText == "left" || titleKeyboardText == "right") {
                        // Astra 终态分发（2026-09-30）：会话表面的水平箭头由视觉
                        // 导航处理器给出**终态**——Success/AtBoundary/NeedPrepare/
                        // Refused 一律终止该意图（不得回落逻辑移动或平台默认）；
                        // 只有 NotApplicable（接管前确定不归本处理器）才走旧逻辑。
                        if (sessionSurface && internalRendererSelectionTransferSupported()) {
                            match (this.handlePlainHorizontalIntent(titleKeyboardText == "left", shiftHeld)) {
                                case NotApplicable => ()
                                case AtBoundary =>
                                            let _ = this.finishMacCaretInput(2u32)
                                            didApply = true
                                            return result(isWindowOpen, didApply)
                                        case Success | Retained(_) | NeedPrepare(_) | Refused(_) =>
                                    didApply = true
                                    return result(isWindowOpen, didApply)
                            }
                        }
                        // Windows（无跨选择 transfer）：水平导航落到会话共同处理器，
                        // 选区零写入即时累积，并由 pushOwnedPlainSelectionToProxy
                        // 在同一排水步内同步推回 native 代理。
                        plainIntent = Some(if (titleKeyboardText == "left") {
                            if (shiftHeld) {
                                CjguiTextPlainIntent.ExtendLeft
                            } else {
                                CjguiTextPlainIntent.MoveLeft
                            }
                        } else {
                            if (shiftHeld) {
                                CjguiTextPlainIntent.ExtendRight
                            } else {
                                CjguiTextPlainIntent.MoveRight
                            }
                        })
                    }
                    if (sessionSurface && plainIntent.isNone() &&
                        (titleKeyboardText == "up" || titleKeyboardText == "down")) {
                        // 垂直意图走窗口级 accepted-排版路径（首选列位）；终态
                        // 同样唯一消费——拒绝/待准备不落滚动语义。
                        match (this.handlePlainVerticalIntent(titleKeyboardText == "down", shiftHeld)) {
                            case NotApplicable => ()
                            case AtBoundary =>
                                        let _ = this.finishMacCaretInput(2u32)
                                        didApply = true
                                        return result(isWindowOpen, didApply)
                                    case Success | Retained(_) | NeedPrepare(_) | Refused(_) =>
                                didApply = true
                                return result(isWindowOpen, didApply)
                        }
                    }
                            if (!shiftHeld && plainIntent.isSome() && (titleKeyboardText == "left" ||
                                titleKeyboardText == "right")) {
                                // 水平移动重置垂直首选列位（Astra 位置契约）。
                                this.resetPlainVerticalPreferredX()
                            }
                            if (caretInput.isDispatching() && caretInput.prefix().isSome() && (titleKeyboardText ==
                                "deleteBackward" || titleKeyboardText == "deleteForward")) {
                                let before = ownedTextSession.getOrThrow().sourceSelectionSnapshot()
                                if (before.isNone() ||
                                    !this.beginOwnerSelectionHandoff(before.getOrThrow(), 0u64,
                                    caretInput.prefix().getOrThrow().sequence)) {
                                    lastNativeFailure = "caret_mutation_actual_A_unavailable_before_write"
                                    let _ = this.finishMacCaretInput(3u32)
                                    requiresProjection = true
                                    continue
                                }
                                // The selector's original sequence remains on native's
                                // finite prefix. Keep its actual A before either the
                                // ordinary session or a presentation consumer writes.
                                caretInput.associateHandoff(ownerHandoff.current().getOrThrow().identity)
                            }
                            if (sessionSurface && plainIntent.isSome()) {
                                let plain = plainIntent.getOrThrow()
                                let plainBinding = textSessionBindingEpoch
                                let plainSelectionBefore = session.freezeSelectionTicket()
                                let plainSourceBefore = session.sourceSelectionSnapshot()
                                let outcome = session.handlePlainIntent(plain)
                                let plainSelectionChanged = outcome.handled && !outcome.wroteOwner &&
                                    this.plainSelectionChangedInBinding(session, plainBinding,
                                        plainSelectionBefore, plainSourceBefore)
                                // 三类守恒：正文接受 / 零写入选区意图 / 具名拒绝。
                                textSessionRangeDecisions += 1
                                if (outcome.wroteOwner) {
                                    // The actual Sink decision is recorded once against
                                    // this physical command before its restoration/ACK.
                                    if (caretInput.prefix().isSome()) {
                                        if (!this.recordMacCaretOwnerEditIfApplied()) {
                                        let _ = this.finishMacCaretInput(3u32)
                                    } else {
                                        // Close source admission before the new owner
                                        // projection can replace the actual old adapter.
                                        // This is the same restore slot and common B
                                        // terminal used by AUTO, carrying this edit's
                                        // immutable result and causal successors.
                                        let _ = this.requestOwnedSelectionRestore()
                                    }
                            } else {
                                // A plain single-line session has no installed
                                // caret prefix. Its owner write still leaves
                                // the old native proxy behind: use the same
                                // bounded restoration slot before more input.
                                let _ = this.requestOwnedSelectionRestore()
                            }
                            textSessionAcceptedEdits += 1
                        } else if (outcome.handled) {
                            textSessionZeroWriteSelections += 1
                        } else {
                            textSessionRefusedEdits += 1
                        }
                        composition.noteReason("plain_intent")
                        getStdOut().writeln("CJGUI_PLAIN_INTENT text=${titleKeyboardText} " +
                            "handled=${outcome.handled} wrote_owner=${outcome.wroteOwner} " +
                            "reason=${outcome.reason} sel=${outcome.selectionStart16}:${outcome.selectionEnd16}")
                        getStdOut().flush()
                        if (outcome.handled && !outcome.wroteOwner) {
                            // Push this accepted choice through the existing native
                            // confirmation path, then coalesce its projection at
                            // the bounded FIFO tail even when the UI version is unchanged.
                            this.pushOwnedPlainSelectionToProxy(session)
                            requiresProjection = requiresProjection || plainSelectionChanged
                        } else if (outcome.wroteOwner) {
                            requiresProjection = true
                            // Astra：写入改变文字——旧位置分支明确失效，下次意图
                            // 从新选择重解析（曾沿用到新位置产生分支错配）。
                            this.plainCaretAffinity = CJGUI_TEXT_AFFINITY_AUTO
                        }
                        if (outcome.handled) {
                            didApply = true
                            if (!outcome.wroteOwner) { continue }
                            // End this FIFO batch, then run its one common
                            // projection/restore settlement below. Returning
                            // here strands both the new owner body and its
                            // restore request behind the old accepted scene.
                            break
                        }
                    }
                }
                let titleOwnsKeyboard = resolved.nodeId == nodeId && resolved.isTabTitle() && resolved.isEnabled && (titleKeyboardText ==
                    "left" || titleKeyboardText == "right" || titleKeyboardText == "pageUp" || titleKeyboardText ==
                    "pageDown" || titleKeyboardText == "up" || titleKeyboardText == "down")
                let titleStepApplied = titleOwnsKeyboard && applyTabsTitleNavigation(resolved, titleKeyboardText)
                // A divider whose author bound shared split view state is owned by
                // the framework: the keyboard nudge is applied against the ACCEPTED
                // track and the event never reaches an application split owner.
                let splitKeyboardText = internalRendererFormEventText(sessionToken)
                let splitOwnsKeyboard = resolved.nodeId == nodeId && isSplitSizeNavigation(splitKeyboardText) &&
                    cjguiWindowSplitStateForDivider(resolved).isSome()
                let splitStepApplied = splitOwnsKeyboard && applySplitStateKeyboardStep(resolved, splitKeyboardText)
                // A visible scrollbar consumes the same navigation keys as the
                // scroll area it projects. Both write the shared viewport.
                let scrollbarKeyboardText = internalRendererFormEventText(sessionToken)
                let scrollbarKeyboardViewport = pointerInput.scrollbarViewportFor(resolved)
                let scrollbarOwnsKeyboard = resolved.nodeId == nodeId && scrollbarKeyboardViewport.isSome() &&
                    (scrollbarKeyboardText == "up" || scrollbarKeyboardText == "down" ||
                    scrollbarKeyboardText == "left" || scrollbarKeyboardText == "right" ||
                    scrollbarKeyboardText == "pageUp" || scrollbarKeyboardText == "pageDown")
                let scrollbarStepApplied = if (scrollbarOwnsKeyboard) {
                    match (scrollbarKeyboardViewport) {
                        case Some(viewport) => scrollState.applyScrollbarKeyboardStep(viewport, scrollbarKeyboardText)
                        case None => false
                    }
                } else { false }
                let caretIntentOwned = resolvedNavigate.nodeId == nodeId && resolvedNavigate.nodeKind ==
                    CJGUI_COMPOSABLE_UI_TEXT && resolvedNavigate.style.pointerInteractive && (titleKeyboardText ==
                    "deleteBackward" || titleKeyboardText == "deleteForward" || titleKeyboardText == "left" ||
                    titleKeyboardText == "right" || titleKeyboardText == "up" || titleKeyboardText == "down" ||
                        // Tab in a presentation text node is the product's own intent
                        // (e.g. table cell navigation), not a key the framework owns.
                        titleKeyboardText == "nextCell" ||
                        // Select All can be addressed to the focused TEXT
                        // itself when a long node's center is outside its
                        // scroll clip. Its source scope still belongs to the
                        // same product handler as the scroll-addressed intent.
                        titleKeyboardText == "select_all" ||
                        // Cmd+Z/Cmd+Shift+Z（自绘编辑器撤销——菜单 Undo 项已退役，
                        // native performKeyEquivalent 入队，产品 handleVisualCaretIntent
                        // 前的 undo 分支消费）。
                        titleKeyboardText == "undo" || titleKeyboardText == "redo")
                if (caretIntentOwned) {
                    // The product resolves this intent against its own SourceMap;
                    // the framework only reports which key was pressed.
                    let caretDispatch = controller.applyUiEvent(
                        CjguiComposableUiEvent(resolvedNavigate, 35, titleKeyboardText, 0, 0,
                        Int64(nativeEvent.projectionVersion),
                            // A caret key carries its own modifiers: Shift+Left/Right
                            // extends the product's range. Dropping them here made every
                            // real Shift+Arrow indistinguishable from a bare arrow
                            // (measured 2026-09-27: PHAROS_CARET_MOVE ... shift=false on a
                            // posted Shift+Right, while the native bridge had stamped the
                            // flag on this queued NAVIGATE).
                            modifierFlags: Int64(nativeEvent.modifierFlags),
                            inputSessionGeneration: nativeEvent.inputSessionGeneration,
                            inputSequence: nativeEvent.inputSequence,
                            inputPreviousSequence: nativeEvent.inputPreviousSequence))
                    didApply = didApply || caretDispatch.didApply
                    if (caretDispatch.shouldClose) {
                        close()
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                } else if (titleOwnsKeyboard) {
                    didApply = didApply || titleStepApplied
                    requiresProjection = true
                } else if (splitOwnsKeyboard) {
                    didApply = didApply || splitStepApplied
                    requiresProjection = true
                } else if (scrollbarOwnsKeyboard) {
                    didApply = didApply || scrollbarStepApplied
                    requiresProjection = true
                } else if (resolved.nodeId == nodeId && (resolved.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA || ((resolved
                    .nodeKind == CJGUI_COMPOSABLE_UI_SPLIT_HANDLE || resolved.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER) &&
                    (internalRendererFormEventText(sessionToken) == "left" ||
                    internalRendererFormEventText(sessionToken) == "right" ||
                    internalRendererFormEventText(sessionToken) == "up" ||
                    internalRendererFormEventText(sessionToken) == "down")))) {
                    let dispatch = controller.applyUiEvent(
                        CjguiComposableUiEvent(
                            resolved,
                            35,
                            internalRendererFormEventText(sessionToken),
                            0,
                            0,
                            Int64(nativeEvent.projectionVersion),
                            // The keyDown that produced this navigation carries
                            // its own modifiers (Shift extends a range, Command
                            // marks select-all); a programmatic/AX navigation is
                            // enqueued with zero and never inherits a mouse
                            // gesture's state.
                            modifierFlags: Int64(nativeEvent.modifierFlags),
                            inputSessionGeneration: nativeEvent.inputSessionGeneration,
                            inputSequence: nativeEvent.inputSequence,
                            inputPreviousSequence: nativeEvent.inputPreviousSequence
                        )
                    )
                    didApply = didApply || dispatch.didApply
                    if (dispatch.shouldClose) {
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                } else {
                    let rejection = controller.rejectUiEvent(35, nodeId)
                    didApply = didApply || rejection.didApply
                    if (rejection.shouldClose) {
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                }
            } else if (nativeEvent.eventKind == 52u32) {
                // 平台组字相位属于声明过的会话节点：窗口就地判决（update/commit/cancel），
                // owner 不参与，也不会出现同一次提交的第二写入者。
                let compositionCommitted = routeOwnedTextCompositionPhase(nativeEvent)
                didApply = didApply || compositionCommitted
                requiresProjection = requiresProjection ||
                    !this.isPaintedNativeSourcePreedit(nativeEvent, compositionCommitted)
            } else if (nativeEvent.eventKind == CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST) {
                if (routeContextMenuRequest(nativeEvent)) {
                    requiresProjection = true
                } else {
                    let rejection = controller.rejectUiEvent(Int64(nativeEvent.eventKind), Int64(nativeEvent.nodeId))
                    didApply = didApply || rejection.didApply
                    if (rejection.shouldClose) {
                        close()
                        return result(isWindowOpen, didApply)
                    }
                }
            } else if (nativeEvent.eventKind == 36u32 && routeContextMenuDismiss(nativeEvent)) {
                didApply = true
                requiresProjection = true
            } else if (nativeEvent.eventKind == 31u32 && routeContextMenuOutsideFocus(nativeEvent)) {
                // The outside focus and its paired activation come from the
                // same physical click. Dismiss through event 36, then suppress
                // only that target's activation for this FIFO turn.
                didApply = true
                requiresProjection = true
            } else if (nativeEvent.eventKind == 27u32 && contextMenu.consumeOutsideActivation(nativeEvent)) {
                // Deliberately consumed: a click outside dismisses the menu
                // without activating the underlying node on the same press.
            } else if ((nativeEvent.eventKind >= 27u32 && nativeEvent.eventKind <= 31u32) || nativeEvent.eventKind ==
                36u32 || nativeEvent.eventKind == 51u32) {
                let nodeId = Int64(nativeEvent.nodeId)
                let wheel = CjguiWindowWheelPayload(nativeEvent, internalRendererFormEventText(sessionToken))
                let eventText = wheel.text
                if (nativeEvent.eventKind == 36u32) {
                    if (let Some(request) <- contextMenu.currentRequest()) {
                        if (eventText == "escape:${request.requestId}") { contextMenu.setDismissReason("escape") }
                    }
                }
                var resolved = if (wheel.ordinary) {
                    scrollState.resolveAcceptedWheelTarget(nativeEvent, wheel.delta.isSome(), nativeInputScene, sceneWriteTraceEnabled)
                } else if (nativeEvent.nodeId == 0u64) {
                    CjguiComposableUiLayoutNode.missing()
                } else {
                    nativeInputScene.resolveInput(nodeId, nativeEvent.resourceId, Int64(nativeEvent.nodeKind),
                        Int64(nativeEvent.projectionVersion))
                }
                if (!wheel.ordinary && resolved.nodeId != nodeId && nativeEvent.nodeId != 0u64) {
                    // A pointer-reporting, non-input node (a read-only
                    // presentation fragment) resolves through the pointer-target
                    // path with the same identity checks.
                    resolved = nativeInputScene.resolvePointerTarget(nodeId, nativeEvent.resourceId,
                        Int64(nativeEvent.nodeKind), Int64(nativeEvent.projectionVersion))
                }
                if (!wheel.ordinary && resolved.nodeId != nodeId && wheel.isWheel && nativeEvent.nodeId != 0u64) {
                    // A wheel gesture resolves by DECLARATION, not by node kind:
                    // native routing already admits a plain container that
                    // declared wheelScrollable, and this is the other half of
                    // that capability. Without it the intent dies here even
                    // though the framework routed it (B, 2026-09-28). This
                    // resolver is scroll-only: such a container is still not a
                    // click/keyboard/focus input target.
                    resolved = nativeInputScene.resolveWheelTarget(nodeId, nativeEvent.resourceId,
                        Int64(nativeEvent.nodeKind), Int64(nativeEvent.projectionVersion))
                }
                var continuation = if (resolved.nodeId == nodeId || wheel.ordinary) {
                    resolved
                } else {
                    resolveLocalTextContinuation(
                        Int64(nativeEvent.eventKind),
                        nodeId,
                        nativeEvent.resourceId,
                        Int64(nativeEvent.nodeKind),
                        eventText,
                        Int64(nativeEvent.projectionVersion)
                    )
                }
                // This exception is only the paired terminal of an admitted
                // physical control press. Keyboard, AX, text, wheel and
                // pointer-capture events keep their existing version rules.
                let isPressActivation = (nativeEvent.eventKind == 27u32 || nativeEvent.eventKind == 29u32) &&
                    nativeEvent.bindingEpoch != 0u64 && nativeEvent.gestureEpoch == 0u64
                if (isPressActivation) {
                    continuation = consumePressActivation(nativeEvent.bindingEpoch, nodeId,
                        nativeEvent.resourceId, Int64(nativeEvent.nodeKind), Int64(nativeEvent.eventKind),
                        eventText,
                        if (nativeEvent.pointerGeometryAccepted) { nativeEvent.pointerVisualX } else {
                            Float64(nativeEvent.pointerX) },
                        if (nativeEvent.pointerGeometryAccepted) { nativeEvent.pointerVisualY } else {
                            Float64(nativeEvent.pointerY) })
                }
                let gestureBindingReady = nativeEvent.gestureEpoch == 0u64 ||
                    (nativeEvent.gestureAppInstance != 0u64 && nativeEvent.gestureComponentInstance != 0u64 &&
                    nativeEvent.gestureSurfaceGeneration != 0u64 && nativeEvent.gesturePointerId >= 0 &&
                    nativeEvent.acceptedBindingEpoch != 0u64 &&
                    currentAcceptedBindingEpoch(continuation) == nativeEvent.acceptedBindingEpoch)
                let wantsWheelDelta = wheel.isWheel &&
                    if (let Some(consumer) <- (controller as CjguiComposableUiWheelDeltaConsumer)) {
                        consumer.consumesWheelDelta(continuation)
                    } else { false }
                if (wheel.malformed()) {
                    let refusal = controller.rejectUiEvent(30, nodeId)
                    didApply = didApply || refusal.didApply
                    if (refusal.shouldClose) { close(); return result(isWindowOpen, didApply) }
                    continue
                }
                if (wheel.isWheel && scrollState.consumeWheelLifecycle(nativeEvent, continuation, wheel,
                    wantsWheelDelta, wheelBatch, refreshRequestEpoch, { stage, detail => this.traceInputLink(stage, detail) })) {
                    continue
                }
                let wheelDispatch = scrollState.beginWheelDispatch(nativeEvent, nativeInputScene, renderedRoot,
                    continuation, wheel, gestureBindingReady, wantsWheelDelta, wheelBatch)
                dragEdgeFractionConsumed = wheelDispatch.dragEdgeFractionConsumed
                // Tab can land on a legal control that is currently clipped out of
                // its viewport. Reveal it and let this commit present the new
                // offset: the focused identity does not change, so the keyboard
                // reaches an editor below the fold without a coordinate guess.
                if (gestureBindingReady && nativeEvent.eventKind == 31u32 && continuation.nodeId == nodeId &&
                    activationPrefixPending()) { deferredPairRevealNode = continuation.nodeId }
                let viewportFocusRevealed = gestureBindingReady && nativeEvent.eventKind == 31u32 && continuation.nodeId == nodeId &&
                    !activationPrefixPending() && revealAcceptedNodeIfNeeded(continuation.nodeId)
                // A tab TITLE is a framework-owned view intent: pointer activation
                // and the keyboard both switch the shared tab state, so a page
                // switch is presented by the next commit without a business write.
                let tabsIntentConsumed = gestureBindingReady && nativeEvent.eventKind == 27u32 && continuation.nodeId == nodeId &&
                    continuation.isTabTitle() && continuation.isEnabled && applyTabsActivationStep(continuation)
                if (tabsIntentConsumed) {
                    didApply = true
                    requiresProjection = true
                }
                let rejectsReboundPressActivation = !isPressActivation && gestureBindingReady && nativeEvent.eventKind == 27u32 && consumeSuppressedPressActivation(
                    continuation)
                if (gestureBindingReady && continuation.nodeId == nodeId && !rejectsReboundPressActivation && !tabsIntentConsumed) {
                    scrollState.recordDispatch(wheel)
                    let controllerVersionBefore = controller.uiSceneVersion()
                    let businessVersionBefore = currentBusinessOwnerRevision()
                    let positionRevisionBefore = animationDriver.positionRevision()
                    let bindingBeforeDispatch = textSessionBindingEpoch
                    var inputDispatchScope: ?CjguiInputLinkDispatchScope = None
                    var inputDispatchExact = false
                    rememberInteraction(continuation, Int64(nativeEvent.eventKind), Int64(nativeEvent.selectionStart),
                        Int64(nativeEvent.selectionEnd))
                    if (nativeEvent.eventKind == 31u32) {
                        if (continuation.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) {
                            composition.retirePointerPresentationCommit()
                        }
                        this.registerInstalledRangeForNativeFocus(continuation, traceOrigin: "native_focus")
                    }
                    // 窗口拥有该节点的会话时，范围意图就地判决：owner 只经会话的 Sink
                    // 被写一次，消费方不重复判决同一意图。None ⇒ 仍走原 owner 路径。
                    let dispatch = match (routeOwnedTextSessionRangeEdit(nativeEvent, continuation, eventText)) {
                        case Some(sessionDispatch) => sessionDispatch
                        case None =>
                            let commandSequence = if (isPressActivation) { nativeEvent.bindingEpoch }
                                else if (prefixMember == 2) {
                                    activationPrefixGate.commandActionSequence(nativeEvent, prefixMember, textSessionBindingEpoch)
                                } else { 0u64 }
                            if (nativeEvent.eventKind == 27u32 && getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && nativeEvent.inputSequence <= 64u64) {
                                println("CJGUI_ACTIVATE_CALL seq=${nativeEvent.inputSequence} prefix_member=${prefixMember} physical=${isPressActivation} action=${commandSequence} epoch=${nativeEvent.bindingEpoch} prefix_nonce=${nativeEvent.activationPrefix.nonce} target=${continuation.nodeId}")
                            }
                            let admittedSerial = if (nativeEvent.eventKind == 27u32 && commandSequence != 0u64) {
                                this.admitActivatedTextCommand(nativeEvent, continuation, commandSequence)
                            } else { 0u64 }
                            if (nativeEvent.eventKind == 27u32 && commandSequence != 0u64) {
                                let _ = internalRendererFinishCommandTextContextAdmission(sessionToken,
                                    commandSequence, UInt64(continuation.nodeId), continuation.resourceId,
                                    UInt32(continuation.nodeKind), admittedSerial)
                            }
                            dispatchAdmittedTextCommandSerial = admittedSerial
                            try {
                                let dispatchEvent = CjguiComposableUiEvent(
                                continuation,
                                Int64(nativeEvent.eventKind),
                                eventText,
                                Int64(nativeEvent.selectionStart),
                                Int64(nativeEvent.selectionEnd),
                                Int64(nativeEvent.projectionVersion),
                                // A pointer activation must carry WHERE it happened:
                                // a pointer-reporting, non-input node resolves the
                                // clicked display offset from this point through the
                                // framework hit test. Keyboard/AX activations keep
                                // zero here and are unaffected.
                                pointerX: Int64(nativeEvent.pointerX),
                                pointerY: Int64(nativeEvent.pointerY),
                                pointerVisualX: nativeEvent.pointerVisualX,
                                pointerVisualY: nativeEvent.pointerVisualY,
                                pointerTranslateX: nativeEvent.pointerTranslateX,
                                pointerTranslateY: nativeEvent.pointerTranslateY,
                                pointerGeometryAccepted: nativeEvent.pointerGeometryAccepted,
                                // A queued pointer activation keeps the modifier
                                // state observed when that pointer event happened;
                                // keyboard/AX activations are enqueued with zero
                                // in the native bridge and therefore never inherit
                                // a previous mouse gesture's Command/Shift.
                                modifierFlags: Int64(nativeEvent.modifierFlags),
                                wheelDelta: wheel.delta,
                                wheelEventSerial: scrollState.observationSerial(wheel),
                                frameworkScrollApplied: wheelDispatch.applied,
                                scrollRequestedBefore: wheelDispatch.before.requested,
                                scrollRequestedAfter: wheelDispatch.after.requested,
                                scrollAcceptedBefore: wheelDispatch.before.accepted,
                                scrollAcceptedAfter: wheelDispatch.after.accepted
                                )
                                if (inputLinkTraceEnabled) {
                                    inputDispatchScope = cjguiInputLinkBeginDispatch(dispatchEvent, windowSessionIdentity,
                                        sessionToken, cjguiInputLinkTraceGeneration(sessionToken), nativeEvent.traceRawId,
                                        inputLinkOrdinal)
                                    if (inputLinkOrdinal != 0u64 && inputLinkTraceRows < 4096u64) {
                                        let identity = inputDispatchScope.getOrThrow().snapshot
                                        let exact = cjguiInputLinkCurrentDispatch(dispatchEvent).isSome()
                                        this.traceInputLink("dispatch_begin", "ordinal=${inputLinkOrdinal} " +
                                            "dispatch_scope=${if (exact) { "exact" } else { "unknown" }} " +
                                            "cookie=${identity.cookie} window=${identity.windowIdentity} raw=${identity.raw} " +
                                            "managed_thread=${identity.managedThread} managed_thread_available=true " +
                                            "controller_before=${controllerVersionBefore} owner_before=${businessVersionBefore} " +
                                            "request_before=${refreshRequestEpoch}")
                                    }
                                }
                                if (focusScrollTraceEnabled && nativeEvent.eventKind == 30u32) {
                                    focusScrollTraceRaw = nativeEvent.traceRawId
                                    focusScrollTraceOrdinal = inputLinkOrdinal
                                    focusScrollTraceNode = continuation.nodeId
                                    this.traceFocusScrollScene("wheel_before", nativeInputScene, renderedRoot)
                                }
                                try { controller.applyUiEvent(dispatchEvent) } finally {
                                    if (focusScrollTraceEnabled && nativeEvent.eventKind == 30u32) {
                                        this.traceFocusScrollScene("wheel_after", nativeInputScene, renderedRoot)
                                    }
                                    if (inputLinkTraceEnabled) {
                                        inputDispatchExact = cjguiInputLinkEndDispatch(inputDispatchScope)
                                    }
                                }
                            } finally {
                                dispatchAdmittedTextCommandSerial = 0u64
                            }
                    }
                    let viewportScrollApplied = scrollState.finishWheelDispatch(nativeInputScene, continuation, wheel,
                        wheelDispatch, wheelBatch)
                    if (ownerTraceChosenRaw != 0u64 && nativeEvent.traceRawId == ownerTraceChosenRaw &&
                        sessionToken == ownerTraceTargetSession && dispatch.didApply) {
                        ownerTraceTargetApplied = true
                    }
                    didApply = didApply || dispatch.didApply || viewportScrollApplied
                    if (inputLinkOrdinal != 0u64 && inputLinkTraceRows < 4096u64) {
                        let controllerVersionAfter = controller.uiSceneVersion()
                        let businessVersionAfter = currentBusinessOwnerRevision()
                        let requestEpochAfter = refreshRequestEpoch
                        let identity = if (let Some(value) <- inputDispatchScope) { value.snapshot }
                            else { CjguiInputLinkDispatchSnapshot.unknown() }
                        this.traceInputLink("dispatch_end", "ordinal=${inputLinkOrdinal} " +
                            "dispatch_scope=${if (inputDispatchExact) { "exact" } else { "unknown" }} " +
                            "cookie=${identity.cookie} window=${identity.windowIdentity} raw=${identity.raw} " +
                            "managed_thread=${identity.managedThread} managed_thread_available=${inputDispatchScope.isSome()} " +
                            "applied=${dispatch.didApply} scroll_applied=${viewportScrollApplied} " +
                            "controller_after=${controllerVersionAfter} owner_after=${businessVersionAfter} " +
                            "request_after=${requestEpochAfter} request_phase=pre_batch_tail " +
                            "scroll_viewport=${wheelDispatch.viewport.isSome()} " +
                            "scroll_requested_before=${wheelDispatch.before.requested} scroll_requested_after=${wheelDispatch.after.requested} " +
                            "scroll_generation_before=${wheelDispatch.before.generation} scroll_generation_after=${wheelDispatch.after.generation} " +
                            "scroll_accepted_before=${wheelDispatch.before.accepted} scroll_accepted_after=${wheelDispatch.after.accepted}")
                    }
                    if (modalReturns.traceEnabled()) { this.traceModalReturn("event_settled",
                        "kind=${nativeEvent.eventKind} node=${continuation.nodeId} " +
                        "event_scene=${nativeEvent.projectionVersion} captured_binding=${nativeEvent.bindingEpoch} " +
                        "applied=${dispatch.didApply} text_hex=${CjguiSharedOperationFrame.encodeUtf8Hex(eventText)}") }
                    if (wheel.ordinary && !wantsWheelDelta &&
                        (viewportScrollApplied || !dispatch.didApply) &&
                        controller.uiSceneVersion() == controllerVersionBefore &&
                        currentBusinessOwnerRevision() == businessVersionBefore &&
                        animationDriver.positionRevision() == positionRevisionBefore) {
                        wheelDispatch.recordRequest(wheelBatch)
                    }
                    if (viewportScrollApplied || viewportFocusRevealed) {
                        requiresProjection = true
                    }
                    if (dispatch.shouldClose) {
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    if ((nativeEvent.eventKind == 28u32 || nativeEvent.eventKind == 51u32) && !dispatch.didApply &&
                        cjguiEditableTextFocusKind(continuation.nodeKind)) {
                        // The owner refused this edit. Native already applied it
                        // locally, so the accepted value must be written back on
                        // the next projection instead of being skipped as "same".
                        clearPendingLocalTextValue()
                    }
                    if (nativeEvent.eventKind == 51u32 && textRangeEditDeltaDeliveryEnabled && !dispatch.didApply &&
                        cjguiEditableTextFocusKind(continuation.nodeKind) && bindingBeforeDispatch == textSessionBindingEpoch &&
                        (nativeEvent.bindingEpoch == 0u64 || nativeEvent.bindingEpoch == textSessionBindingEpoch)) {
                        // A refused RANGE edit leaves a proxy that the ordinary
                        // projection path cannot repair: the Cangjie scene is
                        // unchanged, so staging would skip the node, and native
                        // reads "candidate == previous value" as a local edit to
                        // preserve. Record an explicit rollback intent instead.
                        scheduleRefusedRangeTextRecovery(continuation.nodeId, continuation.resourceId, continuation.nodeKind)
                    }
                    if (nativeEvent.eventKind == 28u32 && dispatch.didApply && cjguiEditableTextFocusKind(
                        continuation.nodeKind)) {
                        localText.rememberHumanValue(continuation, eventText,
                            { => this.currentBusinessOwnerRevision() }, { => controller.uiSceneVersion() })
                    } else if (nativeEvent.eventKind == 31u32) {
                        // A focus transfer ends the narrow adapter handoff.
                        // Returning to a field later is a new interaction,
                        // never authority for a stale callback captured
                        // before the blur/re-focus sequence.
                        clearLocalTextContinuation()
                    }
                    if (controller.uiSceneVersion() == controllerVersionBefore &&
                        (nativeEvent.eventKind == 31u32 || animationDriver.positionRevision() != positionRevisionBefore)) {
                        // Focus paint is framework-local when the owner did
                        // not change its declared scene. Preserve the system
                        // text proxy and reuse the accepted geometry.
                        requiresInteractionPaint = true
                    } else {
                        requiresProjection = true
                    }
                } else {
                    // S3（ACTIVATE 分发延迟追因）：大门未通过时留一行事实。
                    // 丢弃原因四选一：gestureBindingReady=false（绑定代次未就绪）、
                    // continuation.nodeId != nodeId（resolve 失败/换绑）、
                    // rejectsReboundPressActivation（按压身份翻转抑制）、
                    // tabsIntentConsumed（Tab 标题消费）。
                    if (nativeEvent.eventKind == 27u32) {
                        println("CJGUI_ACTIVATE_DROPPED evNode=${nodeId} evV=${nativeEvent.projectionVersion} " +
                            "evEpoch=${nativeEvent.acceptedBindingEpoch} resolvedNode=${continuation.nodeId} " +
                            "resolvedSceneV=${nativeInputScene.version} bindingReady=${gestureBindingReady} " +
                            "reboundSuppress=${rejectsReboundPressActivation} tabConsumed=${tabsIntentConsumed} " +
                            "sceneV=${nativeInputScene.version}")
                    }
                    let rejection = controller.rejectUiEvent(Int64(nativeEvent.eventKind), nodeId)
                    didApply = didApply || rejection.didApply
                    if (rejection.shouldClose) {
                        close();
                        return result(isWindowOpen, didApply)
                    }
                    requiresProjection = true
                }
            } else if (nativeEvent.eventKind == 32u32) {
                requiresProjection = true
            }
            } catch (error: Exception) {
                this.terminatePendingModalExit("modal_exit_dispatch_exception")
                if (prefixMember > 0) { activationPrefixGate.cancel() }
                throw error
            } finally {
                if (nativeEvent.eventKind == 30u32 && nativeEvent.bindingEpoch != 0u64) {
                    pointerInput.settleDragEdgeWheel(nativeEvent, sessionToken, nativeInputScene.version, dragEdgeFractionConsumed)
                    }
                    if (caretInput.isDispatching()) {
                        let _ = this.recordMacCaretOwnerEditIfApplied()
                        let sourceClick = this.macCaretHasSelectionOnlyHandoff()
                        if (!caretInput.editApplied() && !sourceClick && caretInput.handoffIdentity() != 0u64 && ownerHandoff.current().isSome() &&
                            ownerHandoff.current().getOrThrow().identity == caretInput.handoffIdentity()) {
                            this.retireOwnerSelectionHandoff("caret_mutation_no_owner_receipt")
                        }
                        caretInput.endDispatch()
                        let retained = caretInput.containsVisualHead(nativeEvent.inputSequence)
                        let arrivingIntent = if (nativeEvent.eventKind == 35u32) {
                            internalRendererFormEventText(sessionToken)
                        } else {
                            ""
                        }
                        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
                            let headSeq = caretInput.visualHeadSequenceOr(UInt64.Max)
                            println(
                                "CJGUI_CARET_FINISH kind=${nativeEvent.eventKind} " +
                                    "intent=[${arrivingIntent}] seq=${nativeEvent.inputSequence} " +
                                    "prev=${nativeEvent.inputPreviousSequence} head=${headSeq} " +
                                    "retained=${retained} " +
                                    "restoreId=${caretInput.restoreRequestId()} hasInput=${caretInput.prefix().isSome()}")
                        }
                        if (!retained && !caretInput.editApplied() && !sourceClick && caretInput.restoreRequestId() < 0 && caretInput.prefix().isSome()) {
                            let _ = this.finishMacCaretInput(3u32)
                        }
                    }
                    if (prefixMember == 2) {
                    traceActivationPrefixMarker(35u32, nativeEvent.activationPrefix)
                    activationPrefixGate.settleTerminal(nativeEvent.activationPrefix)
                }
            }
        }
        } finally {
            drainingInputEvents = false
            this.traceOwnerPhase("pump_fifo_drain", drainStarted)
        }
        // The native focus/activation pair is emitted adjacently for one
        // pointer-down. An unmatched suppression expires with this FIFO turn.
        if (!activationPrefixPending()) {
            contextMenu.clearOutsideActivation()
            if (deferredPairRevealNode >= 0) {
                if (focusedNodeId == deferredPairRevealNode) {
                    requiresProjection = revealAcceptedNodeIfNeeded(deferredPairRevealNode) || requiresProjection
                }
                deferredPairRevealNode = -1
            }
        }
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 307u32, 0u32, 0u32, 0u64, UInt64.Max)
        finishPendingSourceHandoffIfAllowed(activationPrefixPending())
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 308u32, 0u32, 0u32, 0u64, UInt64.Max)
        if (!activationPrefixPending() && finishFileChoice()) {
            if (!isWindowOpen) { return result(false, didApply) }
            didApply = true
            requiresProjection = true
            wheelBatch.includeOtherWork()
        }
        if (requiresProjection) {
            if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                println("CJGUI_VIEWPORT_HANDOFF phase=batch only_wheel=${wheelBatch.isWheelOnly()} " +
                    "wheel_count=${wheelBatch.inputCount()} requests=${wheelBatch.requestCount()} " +
                    "paint=${requiresInteractionPaint} prepared=${preparation.nativeCandidate().isSome()} " +
                    "static=${layoutPreparation.staticLayout().isSome()}")
            }
            if (wheelBatch.usesViewportRefresh(requiresInteractionPaint)) {
                requestViewportRefresh(wheelBatch)
                if (scrollState.wheelEndContinuationEnabled() && isWindowOpen) {
                    rememberWheelEndRefreshBasis(wheelBatch)
                }
            } else {
                requestRefresh()
            }
            if (ownerTraceTargetApplied && inputLinkBatchEventCount == 1u64 &&
                refreshRequestEpoch > inputLinkBatchRequestEpochBefore && sessionToken == ownerTraceTargetSession &&
                cjguiInputLinkTraceGeneration(sessionToken) == ownerTraceTargetGeneration) {
                cjguiOwnerTraceTargetBind(sessionToken, ownerTraceTargetGeneration, UInt64(refreshRequestEpoch))
            }
            if (inputLinkBatchTraceActive && inputLinkTraceRows < 4096u64 && inputLinkBatchEventCount > 0u64) {
                let requestEpochAfter = refreshRequestEpoch
                let projectionRequestIssued = requestEpochAfter > inputLinkBatchRequestEpochBefore
                let requestRoute = if (wheelBatch.usesViewportRefresh(requiresInteractionPaint)) {
                    "viewport"
                } else { "refresh" }
                this.traceInputLink("batch_tail", "first_ordinal=${inputLinkBatchFirstOrdinal} " +
                    "last_ordinal=${inputLinkBatchLastOrdinal} input_count=${inputLinkBatchEventCount} " +
                    "request_before=${inputLinkBatchRequestEpochBefore} request_after=${requestEpochAfter} " +
                    "projection_required=true projection_requested=${projectionRequestIssued} route=${requestRoute} " +
                    "interaction_paint=${requiresInteractionPaint} refresh_now=${refreshNow} " +
                    "refresh_requested=${refreshRequested} wheel_count=${wheelBatch.inputCount()} " +
                    "viewport_requests=${wheelBatch.requestCount()}")
            }
            if (!refreshNow) {
                deferredEventWork = true
            }
            if (refreshNow) {
                let refreshed = refreshIfNeeded()
                if (!refreshed && !isWindowOpen) {
                    return result(isWindowOpen, didApply)
                }
                if (refreshed) { reconcileContextMenuAfterAcceptedScene() }
            }
        } else if (requiresInteractionPaint) {
            if (inputLinkBatchTraceActive && inputLinkTraceRows < 4096u64 && inputLinkBatchEventCount > 0u64) {
                let requestEpochAfter = refreshRequestEpoch
                this.traceInputLink("batch_tail", "first_ordinal=${inputLinkBatchFirstOrdinal} " +
                    "last_ordinal=${inputLinkBatchLastOrdinal} input_count=${inputLinkBatchEventCount} " +
                    "request_before=${inputLinkBatchRequestEpochBefore} request_after=${requestEpochAfter} " +
                    "projection_required=false projection_requested=false route=interaction_paint " +
                    "interaction_paint=true refresh_now=${refreshNow} refresh_requested=${refreshRequested}")
            }
            if (refreshNow) {
                let _ = refreshInteractionPaintIfNeeded()
            } else {
                deferredInteractionPaint = true
                deferredEventWork = true
            }
        } else if (inputLinkBatchTraceActive && inputLinkTraceRows < 4096u64 && inputLinkBatchEventCount > 0u64) {
            this.traceInputLink("batch_tail", "first_ordinal=${inputLinkBatchFirstOrdinal} " +
                "last_ordinal=${inputLinkBatchLastOrdinal} input_count=${inputLinkBatchEventCount} " +
                "request_before=${inputLinkBatchRequestEpochBefore} request_after=${refreshRequestEpoch} " +
                "projection_required=false projection_requested=false route=none interaction_paint=false " +
                "refresh_now=${refreshNow} refresh_requested=${refreshRequested}")
        }
        // The FIFO is drained for this turn. Only now is it safe to roll a
        // refused range edit's proxy back: every queued delta has been judged
        // against the accepted value, and no later event is pending.
        let recoveryStarted = this.ownerPhaseStarted()
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 309u32, 0u32, 0u32, 0u64, UInt64.Max)
        recoverRefusedRangeTextProxy()
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 310u32, 0u32, 0u32, 0u64, UInt64.Max)
        this.traceOwnerPhase("pump_refused_proxy_recovery", recoveryStarted)
        if (deferredSafeClose && isWindowOpen) {
            if (let Some(previous) <- deferredSafeCloseDecision) {
                if (previous != applicationExitDecisionVersion()) {
                    let decision = controller.requestWindowClose()
                    if (!decision.shouldClose) {
                        deferredSafeClose = false
                        deferredSafeCloseDecision = None
                        if (decision.didApply) { requestRefresh() }
                    } else {
                        deferredSafeCloseDecision = Some(applicationExitDecisionVersion())
                    }
                }
            }
            if (deferredSafeClose) { close() }
        }
        // A rejected key still makes this a mixed batch. Leave further work to
        // normal FIFO scheduling when the drain stopped before its boundary.
        if (wheelBatch.mayResumeWheelEnd(requiresProjection, requiresInteractionPaint)) {
            resumeWheelEndRefresh(wheelBatch)
        }
        return result(isWindowOpen, didApply)
    }

    private func rememberWheelEndRefreshBasis(requests: CjguiWindowWheelBatch): Unit {
        scrollState.rememberWheelEndRefreshBasis(requests, refreshRequestEpoch,
            { => controller.uiSceneVersion() }, { => this.currentBusinessOwnerRevision() }, textSessionBindingEpoch)
    }

    private func rememberWheelEndInputGate(status: UInt32): Unit {
        if (!refreshRequested || hasRetainedSceneContinuation() || drainingInputEvents) { return }
        scrollState.rememberWheelEndInputGate(status, refreshRequestEpoch, sessionToken, nativeInputScene.version,
            ownerTurnBudget, { stage, detail => this.traceInputLink(stage, detail) })
    }

    private func resumeWheelEndRefresh(requests: CjguiWindowWheelBatch): Unit {
        if (!isWindowOpen || !refreshRequested || activationPrefixPending() || closeStopsNewOwnerWork() ||
            deferredSafeClose || hostCloseDecisionRequested || hasRetainedSceneContinuation() ||
            textSelectionTransfer.installedRangeSettlement().isSome() || deferredInteractionPaint) { return }
        scrollState.resumeWheelEndRefresh(requests, refreshRequestEpoch,
            { => controller.uiSceneVersion() }, { => this.currentBusinessOwnerRevision() }, textSessionBindingEpoch,
            instanceToken, sessionToken, nativeInputScene.version, ownerTurnBudget,
            { stage, detail => this.traceInputLink(stage, detail) })
    }

    private func closeStopsNewOwnerWork(): Bool {
        return internalRendererCloseStopsNewOwnerWork(closeIntentPending, discardRetryReason.size > 0)
    }

    private func traceCloseLifecycle(state: String): Unit {
        if (!closeLifecycleTraceEnabled || closeLifecycleTraceRows >= 64 || state == closeLifecycleTraceLast) { return }
        closeLifecycleTraceLast = state
        closeLifecycleTraceRows += 1
        println("CJGUI_CLOSE_LIFECYCLE scope=window session=${sessionToken} ${state}")
        getStdOut().flush()
    }

    // Application-wide exit never invokes the mutating unbind/close path as
    // preflight. Normal owner turns remain free to settle these dependencies.
    func applicationExitPreflight(ignoreHostCloseDecision!: Bool = false): ?(UInt64, UInt64) {
        if ((!ignoreHostCloseDecision && hostCloseDecisionRequested) || !isWindowOpen || sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN ||
            closeIntentPending || discardRetryReason.size > 0 || drainingInputEvents ||
            textSelectionTransfer.installedRangeSettlement().isSome() || caretInput.heldOwnerReceipt().isSome() ||
            caretInput.prefix().isSome() || caretInput.isDispatching() || selectionRestore.pending().isSome() ||
            modalReturns.carrier().isSome() || activationPrefixPending() || hasUnclaimedCaretRecovery() ||
            presentSettlement.hasPending() || preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome()) {
            if (closeLifecycleTraceEnabled) {
                let carrier = match (modalReturns.carrier()) {
                    case Some(value) => "${value.request}:${value.focusMode}:${value.scene}:${value.baseScene}:${value.binding}"
                    case None => "none"
                }
                traceCloseLifecycle("stage=preflight_cj open=${isWindowOpen} close=${closeIntentPending} " +
                    "discard=${discardRetryReason.size > 0} draining=${drainingInputEvents} " +
                    "held_range=${textSelectionTransfer.installedRangeSettlement().isSome()} held_caret=${caretInput.heldOwnerReceipt().isSome()} " +
                    "caret=${caretInput.prefix().isSome()} caret_dispatch=${caretInput.isDispatching()} " +
                    "selection=${selectionRestore.pending().isSome()} modal=${modalReturns.carrier().isSome()} " +
                    "prefix=${activationPrefixPending()} recovery=${hasUnclaimedCaretRecovery()} " +
                    "present=${presentSettlement.hasPending()} candidate=${preparation.nativeCandidate().isSome()} " +
                    "layout=${layoutPreparation.staticLayout().isSome()} deferred=${deferredSafeClose} " +
                    "carrier=${carrier} carrier_result=${modalReturns.outcome()} restore_id=${modalReturns.restoreId()} " +
                    "restore_terminal=${selectionRestore.terminalId()} exit_interaction=${modalReturns.pendingExit()}")
            }
            return None
        }
        let (status, generation) = internalRendererExitPreflight(sessionToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK || generation == 0u64) {
            if (closeLifecycleTraceEnabled) { traceCloseLifecycle("stage=preflight_native status=${status} generation=${generation}") }
            return None
        }
        return Some((sessionToken, generation))
    }

    func applicationExitDecisionVersion(): (Int64, Int64) {
        return (controller.uiSceneVersion(), currentBusinessOwnerRevision())
    }

    // The native batch already destroyed this exact generation. Reuse only
    // the existing post-destroy Cangjie retirement; never call close again.
    func markCommittedApplicationExit(token: UInt64): Bool {
        if (!isWindowOpen || token == 0u64 || token != sessionToken || committedExitRetirementToken != 0u64) {
            return false
        }
        committedExitRetirementToken = token
        applicationExitCommitted = true
        sessionToken = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        isWindowOpen = false
        return true
    }

    func finishCommittedApplicationExit(token: UInt64): Bool {
        if (token == 0u64 || committedExitRetirementToken != token) { return false }
        retireAfterNativeDestroy("application_exit_committed")
        committedExitRetirementToken = 0u64
        return true
    }

    func retireCommittedApplicationExit(token: UInt64): Bool {
        return markCommittedApplicationExit(token) && finishCommittedApplicationExit(token)
    }

    public func close() {
        if (!isWindowOpen) { return }
        if (!internalRendererAtomicExitCommitSupported()) {
            discardSession("close")
            return
        }
        if (closeLifecycleTraceEnabled && !deferredSafeClose) {
            traceCloseLifecycle("stage=close_attempt draining=${drainingInputEvents}")
        }
        // Single-window close uses the same atomic native preflight and commit
        // as application exit. If accepted input or settlement is pending,
        // retain the request while ordinary owner turns continue to run.
        let (token, generation) = match (applicationExitPreflight()) {
            case Some(value) => value
            case None =>
                deferredSafeClose = true
                return
        }
        let status = internalRendererExitCommit([token], [generation])
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            if (closeLifecycleTraceEnabled) { traceCloseLifecycle("stage=commit_refused status=${status}") }
            lastNativeStatus = status
            deferredSafeClose = true
            return
        }
        deferredSafeClose = false
        deferredSafeCloseDecision = None
        if (closeLifecycleTraceEnabled) { traceCloseLifecycle("stage=commit_success") }
        retireAfterNativeDestroy("close")
    }
    // The opt-in single Host keeps native-close and public local-close
    // requests until the original input/selection/present work settles.
    func enableDeferredHostCloseDecision(): Unit { hostDeferredCloseDecisionEnabled = true }

    func serviceDeferredHostCloseDecision(): Bool {
        if (!hostCloseDecisionRequested || !isWindowOpen) { return false }
        if (applicationExitPreflight(ignoreHostCloseDecision: true).isNone()) { return true }
        let basis = applicationExitDecisionVersion()
        let decision = controller.requestWindowClose()
        if (!isWindowOpen) { hostCloseDecisionRequested = false; return false }
        if (decision.shouldClose) {
            if (basis != applicationExitDecisionVersion() ||
                applicationExitPreflight(ignoreHostCloseDecision: true).isNone()) {
                cjguiNotifySchedulingWork()
                return true
            }
            hostCloseDecisionRequested = false
            deferredSafeCloseDecision = Some(basis)
            close()
            return true
        }
        hostCloseDecisionRequested = false
        if (decision.didApply) { requestRefresh() }
        return false
    }

    /// Ask the controller through the same close decision used by a native
    /// window-close event. A rejection leaves the Cangjie projection open;
    /// acceptance closes its session without exposing a platform object.
    public func requestCloseFromApplication(): Bool {
        if (!isWindowOpen) {
            return false
        }
        if (hostDeferredCloseDecisionEnabled) {
            hostCloseDecisionRequested = true
            cjguiNotifySchedulingWork()
            return true
        }
        let closeResult = controller.requestWindowClose()
        if (closeResult.shouldClose) {
            deferredSafeCloseDecision = Some(applicationExitDecisionVersion())
            close()
            return true
        }
        if (closeResult.didApply) {
            requestRefresh()
        }
        return false
    }
    public func cancelComposition(): String {
        var hadMarked: Int32 = 0
        var returned: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_cancel_composition(this.sessionToken, inout hadMarked, inout returned)
        }
        return "status=${status} had_marked=${hadMarked} returned=${returned}"
    }

    /// Reanchor the live platform composition onto a new proxy base instead of
    /// cancelling it. `newBaseText` is the new owner projection the platform
    /// should hold once the preedit is removed; the preedit itself is installed
    /// at `[replacementStart16, +replacementLength16)` of that base. The window
    /// supplies the native identity from its accepted binding (the presentation
    /// surface when one is adopted, else the owned text surface). Native
    /// validates the exact node/resource/kind/scene and the live marked run and
    /// reads back the installed text, marked range, attributes and selection
    /// before signing; a refused receipt changed nothing.
    public func reanchorActiveComposition(newBaseText: String, replacementStart16: Int64,
        replacementLength16: Int64): CjguiCompositionReanchorReceipt {
        if (!isWindowOpen) {
            return CjguiCompositionReanchorReceipt.refused(CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED)
        }
        let nodeId = if (presentationTextSessionNodeId >= 0) {
            presentationTextSessionNodeId
        } else {
            ownedTextSessionNodeId
        }
        let resourceId = if (presentationTextSessionNodeId >= 0) {
            presentationTextSessionResourceId
        } else {
            ownedTextSessionResourceId
        }
        let nodeKind = if (presentationTextSessionNodeId >= 0) {
            CJGUI_COMPOSABLE_UI_TEXT
        } else {
            ownedTextSessionNodeKind
        }
        if (nodeId < 0 || resourceId < 0 || nodeKind < 0) {
            return CjguiCompositionReanchorReceipt.refused(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let reanchored = internalRendererReanchorComposition(sessionToken, nodeId, resourceId, nodeKind,
            nativeInputScene.version, newBaseText, replacementStart16, replacementLength16)
        if (reanchored[0] != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiCompositionReanchorReceipt.refused(reanchored[0])
        }
        return CjguiCompositionReanchorReceipt(true, reanchored[1], reanchored[2], reanchored[3],
            reanchored[4], reanchored[5], reanchored[0])
    }

    /// The native window number of this window, so a capture can name the window it wants.
    /// Relying on "the frontmost window" silently produced all-black screenshots.
    func macosSystemWindowState(): ?CjguiMacosApplicationWindowState {
        if (!isOpen()) { return None }
        let (status, words) = internalRendererMacosWindowState(sessionToken)
        return if (status == CJGUI_INTERNAL_RENDERER_OK) { Some(CjguiMacosApplicationWindowState(words)) } else { None }
    }

    func requestMacosFullScreen(enabled: Bool): Bool {
        return isOpen() && internalRendererRequestFullScreen(sessionToken, enabled) == CJGUI_INTERNAL_RENDERER_OK
    }

    public func windowNumber(): Int64 {
        var number: Int64 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_window_number(this.sessionToken, inout number)
        }
        return if (status == CJGUI_INTERNAL_RENDERER_OK) {
            number
        } else {
            0
        }
    }

    public func probeImageTexture(nodeId: Int64): String {
        var found: Int32 = 0
        var hasTexture: Int32 = 0
        var keyLength: Int32 = 0
        var failed: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_probe_image_texture(this.sessionToken, UInt64(nodeId), inout found,
                inout hasTexture, inout keyLength, inout failed)
        }
        return "status=${status} found=${found} texture=${hasTexture} key_len=${keyLength} failed=${failed}"
    }
    public func isOpen(): Bool {
        return isWindowOpen
    }

    /// Runtime window title update reusing the startup title bridge. The window,
    /// target and session identity are unchanged; the title is presentation
    /// metadata, never an authorization or addressing identity. Returns false
    /// (named failure) when the window is closed, the title is empty, or the
    /// native session rejects it; the previously held title is kept on failure.
    public func setWindowTitle(title: String): Bool {
        if (!isWindowOpen || sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN || title.isEmpty()) {
            return false
        }
        let status = internalRendererSetWindowTitle(sessionToken, title)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return false
        }
        currentWindowTitle = title
        return true
    }

    /// The title the framework currently holds for this window (the startup
    /// title until a runtime update succeeds).
    public func windowTitle(): String {
        return currentWindowTitle
    }

    /// Experimental value-only bookmark for a modal's existing restore anchor.
    /// The accepted layer mechanism retains selection and restores this target.
    public func focusedNodeReference(): ?CjguiComposableUiNodeReference {
        return if (focusedNodeId > 0) { identityRegistry.referenceForAcceptedNode(focusedNodeId) } else { None }
    }

    /// Experimental existing text return target. Owned editors include their
    /// presentation surface; ordinary fields reuse the last real focus bookmark.
    /// This reference is a return address, never proof of restored selection.
    public func editingFocusReference(): ?CjguiComposableUiNodeReference {
        let id = if (presentationTextSessionNodeId >= 0) { presentationTextSessionNodeId } else { ownedTextSessionNodeId }
        let node = nativeInputScene.nodeForId(id)
        if (ownedTextSession.isSome()) {
            return if (node.nodeId == id && node.canReceiveFocus()) {
                identityRegistry.referenceForAcceptedNode(id)
            } else { None }
        }
        if (let Some(bookmark) <- lastTextFocusBookmark) {
            let field = nativeInputScene.nodeForId(bookmark.nodeId)
            if (modalBookmarkMatches(bookmark, field) && field.canReceiveFocus() &&
                (field.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                 field.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
                 field.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)) {
                return identityRegistry.referenceForAcceptedNode(field.nodeId)
            }
        }
        return None
    }

    func hasAcceptedLayer(layerId: String): Bool {
        return layerFocus.hasAcceptedLayer(layerId)
    }

    /// Existing live native window generation, including initial Preparing/Pending.
    /// This read does not advance a frame or prove focus, installation, or admission.
    /// Stability: experimental. No native handle is exposed.
    public func liveWindowSessionIdentity(): ?String {
        if (!isWindowOpen || windowSessionIdentity == "") { return None }
        return Some(windowSessionIdentity)
    }

    func retainApplicationExitRequest(): Unit { applicationExitRequested = true }

    /// Returns exactly one pending standard-Quit intent for this window.
    /// Acknowledgement clears native coalescing before the application asks
    /// its decision provider, so a rejected request leaves a later human Quit
    /// available while repeated clicks before that turn remain idempotent.
    public func consumeApplicationExitRequest(): Bool {
        if (!applicationExitRequested) {
            return false
        }
        applicationExitRequested = false
        internalRendererCompleteApplicationExitRequest()
        return true
    }
    /// True when this window opted in to explicit text edit deltas and the
    /// native renderer accepted the request. Readiness only; it says nothing
    /// about whether any edit has happened yet.
    public func isTextRangeEditDeltaDeliveryEnabled(): Bool {
        return textRangeEditDeltaDeliveryEnabled
    }

    public func nativeStatus(): Int32 {
        return lastNativeStatus
    }
    public func displayedSceneVersion(): Int64 {
        return renderedScene.version
    }

    /// Read-only view of the window's OWN accepted scene: the displayed text of
    /// the accepted node carrying this semantic id, or None when the accepted
    /// scene has no such node.
    ///
    /// It reports what the window actually committed, not the controller's
    /// latest build output, so a caller can verify that a content change really
    /// reached the accepted projection in the same step instead of inferring it
    /// from controller state or from a later full rebuild. A text node carries
    /// its string in `value` and a button in `label`, so the displayed text is
    /// whichever the node kind really uses.
    public func acceptedNodeText(semanticId: String): ?String {
        if (!isWindowOpen) {
            return None
        }
        for (node in renderedScene.nodes()) {
            if (node.semanticId == semanticId) {
                if (!node.label.isEmpty()) {
                    return Some(node.label)
                }
                return Some(node.value)
            }
        }
        return None
    }

    /// Read-only dump of the window's accepted scene, one line per node:
    /// node_id|kind|semantic_id|label|value|field_id|action|operation|
    /// operation_target|resource|role|gap|padding|x,y,w,h.
    ///
    /// A generation node's semantic id is its declared structural key, so a caller
    /// can address the node the window really accepted (content, binding, layout
    /// and style) instead of guessing a registry allocation. It reports the
    /// committed scene, never the controller's latest build.
    public func acceptedSceneDump(): String {
        if (!isWindowOpen) {
            return ""
        }
        let builder = StringBuilder()
        for (node in renderedScene.nodes()) {
            builder.append(
                "${node.nodeId}|${node.nodeKind}|${node.semanticId}|${node.label}|${node.value}|" +
                    "${node.fieldId}|${node.actionName}|${node.operationActionName}|" +
                    "${node.operationResourceId}|${node.resourceId}|${node.displayValueRole}|" +
                    "${node.style.gap}|${node.style.padding}|" +
                    "${node.bounds.x},${node.bounds.y},${node.bounds.width},${node.bounds.height}\n")
        }
        return builder.toString()
    }

    /// The historical debug representation for direct legacy callers.
    public func uiStructureDump(): String {
        return acceptedSceneDump()
    }

    /// Capture typed facts from the adopted scene on the owning thread.
    public func uiStructureSnapshot(maxNodes: Int64): ?CjguiSharedOperationUiStructureSnapshot {
        if (!isWindowOpen || maxNodes < 0) { return None }
        let scene = renderedScene
        let nodes = scene.nodes()
        let hierarchy = CjguiDiagnosticHierarchyCursor(nodes)
        let prefix = ArrayList<CjguiSharedOperationUiStructureNode>()
        var index: Int64 = 0
        while (index < nodes.size && index < maxNodes) {
            let node = nodes[index]
            hierarchy.advanceTo(index)
            prefix.add(CjguiSharedOperationUiStructureNode(node.nodeId, node.nodeKind,
                parentIndex: hierarchy.parentIndex, semanticId: node.semanticId, label: node.label, value: node.value,
                fieldId: node.fieldId, actionName: node.actionName, operationActionName: node.operationActionName,
                operationResourceId: node.operationResourceId, resourceId: node.resourceId,
                displayValueRole: node.displayValueRole, gap: node.style.gap, padding: node.style.padding,
                x: node.bounds.x, y: node.bounds.y, width: node.bounds.width, height: node.bounds.height,
                enabled: node.isEnabled, readOnly: node.isReadOnly))
            index += 1
        }
        return Some(CjguiSharedOperationUiStructureSnapshot(scene.version, scene.isValid(), nodes.size, prefix))
    }

    /// Accepted VALUE of the node carrying this semantic id, or None when the
    /// accepted scene has no such node. `acceptedNodeText` reports the accessible
    /// caption (a button's label, a text node's value); an editable control's
    /// displayed content is its value, and this is the precise probe for it.
    public func acceptedNodeValue(semanticId: String): ?String {
        if (!isWindowOpen) {
            return None
        }
        for (node in renderedScene.nodes()) {
            if (node.semanticId == semanticId) {
                return Some(node.value)
            }
        }
        return None
    }

    /// Accepted geometry of the node carrying this semantic id, or None when the
    /// accepted scene has no such node. Companion to `acceptedNodeText`: it lets a
    /// caller verify that a layout change really reached the accepted scene
    /// instead of inferring it from a controller counter.
    public func acceptedNodeBounds(semanticId: String): ?CjguiComposableUiRect {
        if (!isWindowOpen) {
            return None
        }
        for (node in renderedScene.nodes()) {
            if (node.semanticId == semanticId) {
                return Some(node.bounds)
            }
        }
        return None
    }
    /// Exact logical-point presentation bounds of an accepted semantic node.
    /// `acceptedNodeBounds` remains the integer layout rectangle.
    public func acceptedNodeVisualBounds(semanticId: String): ?CjguiComposableUiVisualRect {
        if (!isWindowOpen) { return None }
        let nodes = renderedScene.nodes()
        var index: Int64 = 0
        while (index < nodes.size) {
            if (nodes[index].semanticId == semanticId) {
                return Some(renderedScene.visualGeometryAt(index).visualBounds(nodes[index].bounds))
            }
            index += 1
        }
        return None
    }

    /// Number of nodes in the window's accepted scene (0 when nothing is
    /// accepted). Read-only: it reports what the window committed, so a caller
    /// can record the real expansion size of the scene it timed.
    public func acceptedNodeCount(): Int64 {
        if (!isWindowOpen) {
            return 0
        }
        return renderedScene.nodes().size
    }

    private func syncDiagnosticOverlayAfterAcceptance() {
        diagnostics.syncOverlayAfterAcceptance(sessionToken, isWindowOpen, windowSessionIdentity, renderedScene)
    }

    /// Toggle an independent developer paint layer. It never changes a scene,
    /// owner, hit target, focus target or AX tree and never requests Metal work.
    public func setDiagnosticOverlay(options: CjguiComposableUiDiagnosticOverlayOptions): Bool {
        return diagnostics.setOverlay(sessionToken, isWindowOpen, windowSessionIdentity, renderedScene, options)
    }

    /// Clear only this developer tool's layer. No business or focus mutation.
    public func clearDiagnosticOverlay(ownerKey: String): Bool {
        return diagnostics.clearOverlay(sessionToken, isWindowOpen, windowSessionIdentity, renderedScene, ownerKey)
    }

    /// Configured collection gates, not the availability of any last sample.
    /// First: workload. Second: timing. Pure read, including when disabled.
    public func diagnosticCollectionSettings(): (Bool, Bool) {
        return diagnostics.settings()
    }

    /// Explicitly enables publication of the bounded workload scalars in
    /// `diagnosticSnapshot`. Native counts the work points in normal builds and
    /// this call changes no scene, submission or refresh behavior: disabled
    /// reads publish -1 with status "disabled", enabled reads report the last
    /// completed refresh attempt and the session totals. Reads themselves never
    /// trigger a refresh, a clone or a submission.
    public func setWorkloadDiagnostics(enabled: Bool): Bool {
        let configured = diagnostics.setWorkloadDiagnostics(sessionToken, isWindowOpen, enabled)
        if (configured) { recordDiagnosticEnableTrace() }
        return configured
    }

    /// Experimental: enables normal-build monotonic timing for the current native window.
    /// This only toggles fixed scalar diagnostics and never requests a refresh
    /// or frame. Disabled snapshots publish -1/unavailable for all timings.
    public func setTimingDiagnostics(enabled: Bool): Bool {
        let configured = diagnostics.setTimingDiagnostics(sessionToken, isWindowOpen, enabled)
        if (configured) { recordDiagnosticEnableTrace() }
        return configured
    }

    private func diagnosticTimerStart(): ?MonoTime {
        if (!diagnostics.timingEnabled()) { return None }
        return Some(MonoTime.now())
    }

    private func ownerPhaseStarted(): UInt64 {
        return unsafe { cjgui_internal_renderer_owner_trace_ns() }
    }

    private func ownerTraceTurnIdentity(): UInt64 {
        if (let Some(budget) <- ownerTurnBudget) {
            if (budget.isActive()) { return UInt64(budget.turnIdentity()) }
        }
        return cjguiOrdinaryOwnerCostObservation.identity()
    }

    /// Diagnostic hooks used by the product's opt-in owner trace. Native
    /// session tokens stay owned by this window.
    public func beginOwnerTraceTurn(turn: Int64): UInt64 {
        cjguiOwnerTraceBoundary(sessionToken, UInt64(turn), 144u32, 1u32, 0u32, 0u64, UInt64.Max)
        return cjguiOwnerTraceRecord(1u32, sessionToken, UInt64(turn), 0u64, 0u64,
            UInt64.Max, 0u32, 0u64)
    }

    public func endOwnerTraceTurn(turn: Int64, span: UInt64): Unit {
        let _ = cjguiOwnerTraceRecord(2u32, sessionToken, UInt64(turn), 0u64, 0u64,
            UInt64.Max, 0u32, span)
    }

    /// Experimental diagnostic boundary. Fixed native storage only; this
    /// does not change the budget or ask for a managed thread identity.
    public func recordOwnerTraceBoundary(turn: Int64, phase: UInt32): Unit {
        cjguiOwnerTraceBoundary(sessionToken, UInt64(turn), phase, 0u32, 0u32, 0u64, UInt64.Max)
    }

    public func exportOwnerTrace(): Unit {
        cjguiOwnerTraceExport()
    }

    /// Experimental, read-only diagnostic for the current pointer callback.
    /// Reuses the native FIFO's identity; empty means unknown. This key is not
    /// selection authority and must not be retained as an input capability.
    public func consumedPointerTraceIdentity(expectedEventKind: Int64): String {
        let fifo = internalRendererConsumedPointerFifo(sessionToken)
        if (fifo.generation == 0u64 || fifo.binding == 0u64 || fifo.first == 0u64 ||
            fifo.last < fifo.first || Int64(fifo.phase) != expectedEventKind) { return "" }
        return "${sessionToken}:${fifo.generation}:${fifo.binding}:${fifo.first}:${fifo.last}"
    }

    public func recordOwnerTraceLegacyPhase(phase: UInt32, startedNs: UInt64): Unit {
        cjguiOwnerTraceLegacySpan(sessionToken, ownerTraceTurnIdentity(), 0u64, UInt64.Max,
            phase, startedNs)
    }

    public func beginOwnerTracePhase(phase: UInt32, request!: UInt64 = 0u64): UInt64 {
        if (phase == 63u32) { this.beginLayoutSliceObservation() }
        return cjguiOwnerTraceRecord(3u32, sessionToken, ownerTraceTurnIdentity(), request,
            0u64, UInt64.Max, phase, 0u64)
    }

    public func endOwnerTracePhase(phase: UInt32, span: UInt64, request!: UInt64 = 0u64): Unit {
        if (phase == 63u32) { this.endLayoutSliceObservation() }
        let _ = cjguiOwnerTraceRecord(4u32, sessionToken, ownerTraceTurnIdentity(), request,
            0u64, UInt64.Max, phase, span)
    }

    @When[os == "macOS"]
    private func beginLayoutSliceObservation(): Unit {
        if (!layoutSliceTraceEnabled || layoutSliceTraceCount >= 1024) { return }
        layoutSliceTraceThread = unsafe { cjgui_internal_renderer_owner_thread_id() }
        layoutSliceTraceCpu = unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
        layoutSliceTraceWall = unsafe { cjgui_internal_renderer_owner_clock_ns() }
    }
    @When[os != "macOS"]
    private func beginLayoutSliceObservation(): Unit {}
    @When[os == "macOS"]
    private func endLayoutSliceObservation(): Unit {
        if (!layoutSliceTraceEnabled || layoutSliceTraceWall == 0u64 || layoutSliceTraceCount >= 1024) { return }
        let wall = unsafe { cjgui_internal_renderer_owner_clock_ns() }
        let cpu = unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
        let thread = unsafe { cjgui_internal_renderer_owner_thread_id() }
        let validCpu = thread == layoutSliceTraceThread && thread != UInt64.Max &&
            cpu != UInt64.Max && layoutSliceTraceCpu != UInt64.Max && cpu >= layoutSliceTraceCpu
        let cpuValue = if (validCpu) { "${cpu - layoutSliceTraceCpu}" } else { "unknown" }
        let request = if (let Some(candidate) <- layoutPreparation.staticLayout()) { candidate.attemptId } else { 0u64 }
        layoutSliceTraceCount += 1
        getStdOut().writeln("CJGUI_LAYOUT_SLICE session=${sessionToken} turn=${ownerTraceTurnIdentity()} " +
            "request=${request} index=${layoutSliceTraceCount} begin_ns=${layoutSliceTraceWall} end_ns=${wall} " +
            "wall_ns=${wall - layoutSliceTraceWall} cpu_ns=${cpuValue} cpu_valid=${validCpu} " +
            "begin_tid=${layoutSliceTraceThread} end_tid=${thread} prepared=${layoutPreparation.staticLayout().isSome()} " +
            "movement_idle=${staticLayoutMovementIdle()}")
        getStdOut().flush()
        layoutSliceTraceWall = 0u64
        if (layoutSliceTraceCount == 1024) {
            getStdOut().writeln("CJGUI_LAYOUT_SLICE limit_exceeded=1 capacity=1024")
            getStdOut().flush()
        }
    }
    @When[os != "macOS"]
    private func endLayoutSliceObservation(): Unit {}

    // Nested intervals are intentionally retained; consumers take interval
    // unions rather than adding a refresh to its contained native work.
    private func traceOwnerPhase(name: String, started: UInt64): Unit {
        if (started == 0u64) { return }
        let phase = if (name == "pump_native_poll") { 9u32 }
            else if (name == "pump_fifo_drain") { 9u32 }
            else if (name == "sync_projection") { 4u32 }
            else if (name == "refresh") { 19u32 }
            else if (name == "pump_refused_proxy_recovery") { 317u32 }
            else { 0u32 }
        cjguiOwnerTraceLegacySpan(sessionToken, ownerTraceTurnIdentity(), 0u64, 0u64, phase, started)
    }

    private func diagnosticElapsedNanoseconds(started: ?MonoTime): Int64 {
        if (let Some(begin) <- started) {
            let elapsed = (MonoTime.now() - begin).toNanoseconds()
            return if (elapsed < 0) { 0 } else { elapsed }
        }
        return -1
    }

    /// Captures the session totals at the start of one refresh attempt so its
    /// own cost can be attributed at the accept/reject terminal.
    private func recordDiagnosticEnableTrace(): Unit {
        diagnostics.recordEnableTrace(sessionToken, ownerTraceTurnIdentity())
    }

    private func beginWorkloadAttempt(): Unit {
        // Close an observed wait before starting another attempt.
        if (diagnostics.attemptActive()) { finalizeWorkloadAttempt("cancelled") }
        diagnostics.beginWorkloadAttempt(sessionToken, isWindowOpen, { => ownerTraceTurnIdentity() },
            { => recordDiagnosticEnableTrace() }, { phase => beginOwnerTracePhase(phase) },
            { phase, span => endOwnerTracePhase(phase, span) })
    }

    /// Stores the attempt's deltas at its accept or reject terminal. It is a
    /// no-op when observation is disabled or the attempt never captured a base.
    private func finalizeWorkloadAttempt(result: String, acceptedScene!: Int64 = -1,
        acceptedFrame!: Int64 = -1): Unit {
        diagnostics.finalizeWorkloadAttempt(sessionToken, result, acceptedScene, acceptedFrame,
            { => CjguiWindowDiagnosticCostFacts(ownerTraceTurnIdentity(), nativeInputScene.version,
                lastNativeMeasurementCallCount, lastLayoutReuseHitCount, lastLayoutReuseReplayedNodeCount) },
            { phase => beginOwnerTracePhase(phase) }, { phase, span => endOwnerTracePhase(phase, span) })
    }

    /// Bounded immutable values from the currently accepted scene. Pagination
    /// requires the same window session and accepted version on every page.
    /// A read never invokes controller/build/layout/present or waits for GPU.
    /// Bounded, read-only location detail of the last REJECTED candidate
    /// layout. Returns "" when the last candidate was accepted. This is an
    /// additive observation path: it never refreshes, retries or changes the
    /// accepted scene, and `layoutError`/rollback reasons keep their tokens.
    public func lastCandidateLayoutDiagnostic(): String {
        return lastCandidateLayoutDiagnosticValue
    }

    public func diagnosticSnapshot(startIndex!: Int64 = 0, maximumNodes!: Int64 = 128,
        expectedSessionIdentity!: String = "", expectedAcceptedSceneVersion!: Int64 = -1,
        includeNonVisible!: Bool = false): CjguiComposableUiDiagnosticSnapshot {
        return diagnosticSnapshotImpl(startIndex, maximumNodes, expectedSessionIdentity, expectedAcceptedSceneVersion,
            false, includeNonVisible: includeNonVisible)
    }

    /// Experimental macOS read of one limited, ellipsizing TEXT node. Use
    /// the session and accepted scene from diagnosticSnapshot, whose bounds
    /// and clip remain separate. No layout, input or frame request is made.
    public func diagnosticTextLayout(node: CjguiComposableUiDiagnosticNode, expectedSessionIdentity: String,
        expectedAcceptedSceneVersion: Int64): CjguiComposableUiDiagnosticTextLayout {
        return diagnostics.diagnosticTextLayout(sessionToken, isWindowOpen, windowSessionIdentity,
            renderedScene.version, nativeInputScene.version, node, expectedSessionIdentity, expectedAcceptedSceneVersion)
    }

    /// Bounded read-only view of the accepted command declarations and their
    /// targets. Building it only resolves each reference against the accepted
    /// scene; it never invokes a command, executes a handler, or copies business
    /// values. A closed window returns `closed` instead of the last bindings, so
    /// a later window cannot be mistaken for the inspected one. Missing
    /// declarations, unresolved targets and rejected identities keep their own
    /// reason instead of being reported as executable.
    /// Paging walks the accepted set in declaration order: `startIndex` skips a
    /// bounded prefix and `nextIndex` names the next page. A reader that needs
    /// freshness passes `expectedPublicationRevision`; a replace/revoke that
    /// kept the same scene version still mismatches and answers
    /// `stale_publication` instead of posing as current.
    public func diagnosticCommandSnapshot(maximumCommands!: Int64 = 64, startIndex!: Int64 = 0,
        expectedPublicationRevision!: Int64 = -1): CjguiComposableUiCommandDiagnosticSnapshot {
        return diagnostics.commandSnapshot(isWindowOpen, liveWindowSessionIdentity().getOrDefault({=> "unavailable"}),
            nativeInputScene.version, commandState.publicationRevision(), Int64(commandState.acceptedCount()),
            maximumCommands, startIndex, expectedPublicationRevision,
            { index => commandState.acceptedAt(index).declaration },
            { declaration => commandTargetForAcceptedScene(nativeInputScene, declaration) },
            { node, declaration => commandTargetIsDeclared(node, declaration) })
    }

    /// Experimental macOS observation of the last published scalar facts.
    /// This does not refresh ACK/accepted/settlement state or query AppKit.
    /// Session/accepted-version mismatches fail closed; a missing publication
    /// is pending. Nodes, effect resources and traversed resource-byte totals
    /// are unavailable. Accepted, submitted and completed facts stay distinct.
    public func diagnosticScalarSnapshot(expectedSessionIdentity!: String = "",
        expectedAcceptedSceneVersion!: Int64 = -1): CjguiComposableUiDiagnosticSnapshot {
        return diagnosticSnapshotImpl(0, 1, expectedSessionIdentity, expectedAcceptedSceneVersion, true)
    }

    private func diagnosticSnapshotImpl(startIndex: Int64, maximumNodes: Int64, expectedSessionIdentity: String,
        expectedAcceptedSceneVersion: Int64, scalarOnly: Bool,
        includeNonVisible!: Bool = false): CjguiComposableUiDiagnosticSnapshot {
        recordDiagnosticEnableTrace()
        if (isWindowOpen && renderedScene.version > 0 && !scalarOnly) {
            observeDisplayProgress(153u32)
        }
        let facts = CjguiWindowDiagnosticSceneFacts(sessionToken, isWindowOpen, renderedScene, windowSessionIdentity,
            submittedSceneVersion, submittedFrameIndex, observedMetalCompletionFrameIndex, observedMetalFailureFrameIndex,
            observedMetalGpuDurationMicros, buildPassCount, layoutPassCount, nativeSubmissionCount, lastGeometry)
        return diagnostics.snapshot(facts, startIndex, maximumNodes, expectedSessionIdentity, expectedAcceptedSceneVersion,
            scalarOnly, includeNonVisible, { node => interactionStateFor(node) })
    }

    /// Test-only: enable/disable the bounded per-write trace above.
    public func testSetSceneWriteTrace(enabled: Bool): Unit {
        this.sceneWriteTraceEnabled = enabled
        this.tabsBindingTraceCount = 0
        scrollState.resetWheelTrace()
    }

    /// Test-only: why this window first stopped being open ("" while it is open),
    /// with the native event kind/status that triggered it when there was one.
    public func testCloseTrace(): String {
        if (testCloseReason.size == 0) {
            if (discardRetryReason.size > 0 || closeIntentPending) {
                return "pending reason=${discardRetryReason} close_intent=${closeIntentPending} " +
                    "refresh=${pendingRefreshReason} event_kind=${testCloseEventKind} " +
                    "native_status=${testCloseNativeStatus} last_status=${lastNativeStatus}"
            }
            return "open"
        }
        return "reason=${testCloseReason} event_kind=${testCloseEventKind} native_status=${testCloseNativeStatus} " +
            "lifecycle_error=${windowCloseLifecycleFailure}"
    }

    /// Test-only: the most recent successful native submission (monotonic time,
    /// accepted/submitted scene version and submission count). A bounded latency
    /// probe uses it to attribute the submission that carried a value; it is not
    /// a presentation claim and changes no normal path.
    public func testLastNativeSubmissionSnapshot(): ?CjguiComposableUiNativeSubmissionSnapshot {
        return lastNativeSubmissionSnapshotValue
    }

    /// The window's accepted scene nodes, so a caller can read the REAL accepted
    /// geometry/identity of each node instead of parsing the debug text dump.
    /// Read-only snapshot: it reports what the window committed, never a pending
    /// candidate, and exposes no native handle.
    /// The value the accepted INPUT scene currently holds for one TEXT node.
    /// A frame-loop proxy-selection sync must align against this scene, not the
    /// last rendered one (a render can lag one frame behind the input scene).
    public func inputSceneNodeValue(nodeId: Int64, resourceId: Int64): ?String {
        if (!isWindowOpen) {
            return None
        }
        let node = nativeInputScene.resolvePointerTarget(nodeId, resourceId,
            CJGUI_COMPOSABLE_UI_TEXT, nativeInputScene.version)
        if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) {
            return None
        }
        return node.value
    }

    /// The version of the accepted input scene the text surfaces align against
    /// (`usePresentationTextSessionSurface` rejects any other value). Consumers
    /// that sync a proxy selection outside an event read it here.
    public func inputSceneVersion(): Int64 {
        return nativeInputScene.version
    }

    /// Whether the window still owes a requested projection or is settling
    /// a candidate. This read does not start or retry a refresh.
    public func hasPendingSceneRefresh(): Bool {
        return isWindowOpen && (refreshRequested || hasRetainedSceneContinuation())
    }

    /// Exact logical-point metrics from the accepted active owned multiline
    /// control. An unavailable platform, view or edition returns None.
    /// Stability: experimental.
    public func ownedMultilineViewport(nodeId: Int64): ?CjguiOwnedMultilineViewport {
        if (!isWindowOpen || layerFocus.modalLayerId().size != 0 || nodeId <= 0 ||
            nodeId != ownedTextSessionNodeId || ownedTextSession.isNone() ||
            ownedTextSessionNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) { return None }
        let scene = nativeInputScene.version
        if (scene < 0) { return None }
        let identity = match (this.liveWindowSessionIdentity()) { case Some(value) => value; case None => return None }
        let mirror = ownedTextSession.getOrThrow().mirrorSnapshot()
        if (!mirror.prepared || mirror.contentVersion != mirror.sourceVersion) { return None }
        if (let Some((offset, extent, content)) <- internalRendererOwnedMultilineViewport(sessionToken,
            UInt64(scene), UInt64(nodeId), ownedTextSessionResourceId, textSessionBindingEpoch)) {
            return Some(CjguiOwnedMultilineViewport(nodeId, ownedTextSessionResourceId, scene,
                textSessionBindingEpoch, identity, mirror.contentVersion, offset, extent, content))
        }
        return None
    }

    /// Scrolls the same accepted multiline control without placing a caret,
    /// moving its selection or writing to the text owner.
    /// Stability: experimental.
    public func scrollOwnedMultilineViewport(viewport: CjguiOwnedMultilineViewport, offset: Float64): Bool {
        if (!isWindowOpen || layerFocus.modalLayerId().size != 0 || viewport.sceneVersion != nativeInputScene.version ||
            viewport.sceneVersion < 0 || viewport.nodeId <= 0 || viewport.nodeId != ownedTextSessionNodeId ||
            viewport.resourceId != ownedTextSessionResourceId || viewport.bindingEpoch != textSessionBindingEpoch ||
            this.liveWindowSessionIdentity() != Some(viewport.windowIdentity)) {
            return false
        }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
        if (session.contentVersion() != viewport.contentVersion) { return false }
        return internalRendererScrollOwnedMultilineViewport(sessionToken, UInt64(viewport.sceneVersion),
            UInt64(viewport.nodeId), viewport.resourceId, viewport.bindingEpoch, offset)
    }

    /// Read the source byte span of the actual accepted multiline text layout.
    /// The result is limited to the current mirror. It never installs a choice.
    /// Stability: experimental, macOS only.
    public func ownedMultilineSourceViewport(nodeId: Int64): ?CjguiOwnedMultilineSourceViewport {
        if (let Some(reading) <- detachedSourceReading) {
            if (reading.nodeId == nodeId) {
                if (let Some(view) <- this.measureDetachedSourceReading(reading, -1, false)) { return Some(view) }
                this.clearDetachedSourceReading()
            }
        }
        return this.measureOwnedMultilineSourceViewport(nodeId, -1, None)
    }

    /// Scroll to an exact source byte in the same accepted mirror. A reading
    /// return can prefer the still-installed input mirror when it covers
    /// the destination. Stale layout and changed ownership are refused.
    /// Stability: experimental, macOS only.
    public func scrollOwnedMultilineToSourceByte(viewport: CjguiOwnedMultilineSourceViewport,
        sourceByte: Int64, preferInstalled!: Bool = false): ?CjguiOwnedMultilineSourceViewport {
        if (viewport.detached) {
            if (let Some(reading) <- detachedSourceReading) {
                if (viewport.detachedLease == reading.lease && viewport.sceneVersion == nativeInputScene.version &&
                    viewport.bindingEpoch == textSessionBindingEpoch &&
                    this.liveWindowSessionIdentity() == Some(viewport.windowIdentity)) {
                    if (preferInstalled) {
                        return this.restoreInstalledMultilineViewport(viewport, reading, sourceByte)
                    }
                    if (sourceByte >= viewport.mirrorStartByte && sourceByte <= viewport.mirrorEndByte) {
                        return this.measureDetachedSourceReading(reading, sourceByte, false)
                    }
                }
            }
            return None
        }
        if (sourceByte < viewport.mirrorStartByte || sourceByte > viewport.mirrorEndByte) { return None }
        return this.measureOwnedMultilineSourceViewport(viewport.nodeId, sourceByte, Some(viewport))
    }

    private func restoreInstalledMultilineViewport(viewport: CjguiOwnedMultilineSourceViewport,
        reading: CjguiDetachedSourceReadingPane, sourceByte: Int64): ?CjguiOwnedMultilineSourceViewport {
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        let mirror = session.mirrorSnapshot()
        if (viewport.nodeId != reading.nodeId || viewport.resourceId != reading.resourceId ||
            viewport.contentVersion != mirror.contentVersion || viewport.contextEpoch != mirror.contextEpoch ||
            viewport.mirrorRevision != mirror.mirrorRevision || sourceByte < mirror.startByte ||
            sourceByte - mirror.startByte > mirror.text.size ||
            (sourceByte - mirror.startByte == mirror.text.size && sourceByte != mirror.sourceByteLength) ||
            this.measureDetachedSourceReading(reading, -1, false).isNone()) { return None }
        let revealed = this.measureOwnedMultilineSourceViewport(reading.nodeId, sourceByte, None)
        if (let Some(view) <- revealed) {
            if (view.visibleStartByte <= sourceByte &&
                (sourceByte < view.visibleEndByte ||
                 (sourceByte == view.visibleEndByte && sourceByte == mirror.sourceByteLength))) {
                this.clearDetachedSourceReading()
                return Some(view)
            }
        }
        return None
    }

    /// macOS experimental. Show an immutable, bounded source slice without
    /// moving the installed input mirror or changing the directed owner choice.
    /// This is a reading presentation. An actual pointer click is a separate,
    /// ordered selection operation against this same owner.
    public func presentDetachedSourceViewport(viewport: CjguiOwnedMultilineSourceViewport,
        slice: CjguiRangeTextSlice, sourceByte: Int64): ?CjguiOwnedMultilineSourceViewport {
        if (viewport.sceneVersion != nativeInputScene.version || viewport.bindingEpoch != textSessionBindingEpoch ||
            this.liveWindowSessionIdentity() != Some(viewport.windowIdentity) ||
            slice.contentVersion != viewport.contentVersion || !slice.complete || slice.actualStart < 0 ||
            slice.content.size == 0 || slice.content.size > 32768 ||
            sourceByte < slice.actualStart || sourceByte - slice.actualStart > slice.content.size ||
            detachedSourceReadingSequence == UInt64.Max || this.textOwnerSelectionInstallationPending()) { return None }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        let installed = match (this.installedSelectionCompletion()) {
            case Some(value) => value; case None => return None
        }
        let mirror = session.mirrorSnapshot()
        if (installed.targetNodeId != viewport.nodeId || installed.targetResourceId != viewport.resourceId ||
            installed.targetNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            installed.targetBody != mirror.text || slice.byteLength != mirror.sourceByteLength ||
            slice.actualStart > slice.byteLength - slice.content.size) { return None }
        detachedSourceReadingSequence += 1u64
        let reading = CjguiDetachedSourceReadingPane(detachedSourceReadingSequence, viewport, installed, slice)
        let result = this.measureDetachedSourceReading(reading, sourceByte, true)
        if (result.isSome()) { detachedSourceReading = Some(reading) }
        return result
    }

    private func measureDetachedSourceReading(reading: CjguiDetachedSourceReadingPane,
        byte: Int64, present: Bool): ?CjguiOwnedMultilineSourceViewport {
        if (!isWindowOpen || this.closeStopsNewOwnerWork() || layerFocus.modalLayerId().size != 0 ||
            reading.nodeId != ownedTextSessionNodeId || reading.resourceId != ownedTextSessionResourceId ||
            reading.binding != textSessionBindingEpoch || this.liveWindowSessionIdentity() != Some(reading.window)) {
            return None
        }
        let installed = match (this.installedSelectionCompletion()) {
            case Some(value) => value; case None => return None
        }
        if (installed.transferId != reading.transfer ||
            !cjguiSameSourceChoice(installed.sourceSelection, reading.selection)) { return None }
        let scene = nativeInputScene.version
        if (scene < 0) { return None }
        let content = reading.slice.content
        let reveal = if (byte < 0) { -1 } else {
            match (cjguiUtf8OffsetToUtf16(content, byte - reading.slice.actualStart)) {
                case Some(value) => value
                case None => return None
            }
        }
        let (offset, first16, last16) = match (internalRendererDetachedSourceViewport(sessionToken, UInt64(scene),
            UInt64(reading.nodeId), reading.resourceId, reading.binding, reading.lease,
            if (present) { Some(content) } else { None }, reveal)) {
            case Some(value) => value
            case None => return None
        }
        let first = match (cjguiUtf16OffsetToUtf8(content, first16)) { case Some(value) => value; case None => return None }
        let last = match (cjguiUtf16OffsetToUtf8(content, last16)) { case Some(value) => value; case None => return None }
        return Some(CjguiOwnedMultilineSourceViewport(reading.nodeId, reading.resourceId, scene, reading.binding,
            reading.window, ownedTextSession.getOrThrow().mirrorSnapshot(), offset, first, last,
            readingStart: reading.slice.actualStart, readingBytes: content.size, detachedLease: reading.lease))
    }

    private func clearDetachedSourceReading(): Unit {
        if (let Some(reading) <- detachedSourceReading) {
            internalRendererClearDetachedSourceViewport(sessionToken, reading.lease)
            detachedSourceReading = None
        }
    }

    // The native hit was captured against the still-installed choice. Bind the
    // absolute owner choice and its new proxy through the same terminal as a
    // click on a detached reading pane, before admitting its following keys.
    private func applyInstalledSourceClick(node: CjguiComposableUiLayoutNode, start16: Int64, end16: Int64): Bool {
        if (!caretInput.isDispatching() || start16 != end16 || start16 < 0) { return false }
        let input = match (caretInput.prefix()) { case Some(value) => value; case None => return false }
        let before = match (caretInput.sourceTicket()) { case Some(value) => value; case None => return false }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
        let old = match (this.installedSelectionCompletion()) { case Some(value) => value; case None => return false }
        let mirror = session.mirrorSnapshot()
        if (old.targetNodeId != node.nodeId || old.targetResourceId != node.resourceId ||
            old.targetNodeKind != node.nodeKind || node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            old.targetBindingEpoch != textSessionBindingEpoch || old.targetBody != node.value ||
            mirror.text != node.value || !mirror.prepared || mirror.contentVersion != mirror.sourceVersion ||
            !session.selectionTicketMatches(before) || cjguiUtf16OffsetToUtf8(mirror.text, start16).isNone()) { return false }
        let applied = this.performSourceSelectionMove({ =>
            session.setSelection16(start16, end16)
            return true
        }, clickSequence: input.sequence)
        if (getVariable("CJGUI_SOURCE_VIEWPORT_TRACE").isSome()) {
            println("CJGUI_SOURCE_MIRROR_CLICK sequence=${input.sequence} utf16=${start16} applied=${applied}")
        }
        return applied
    }

    private func applyDetachedSourceClick(intent: String): Bool {
        let reading = match (detachedSourceReading) { case Some(value) => value; case None => return false }
        let fields = intent.split(":")
        if (fields.size != 3 || UInt64.tryParse(fields[1]) != Some(reading.lease) ||
            reading.binding != textSessionBindingEpoch || this.liveWindowSessionIdentity() != Some(reading.window) ||
            !caretInput.isDispatching() || caretInput.prefix().isNone() || caretInput.sourceTicket().isNone()) { return false }
        let utf16 = match (Int64.tryParse(fields[2])) { case Some(value) => value; case None => return false }
        let local = match (cjguiUtf16OffsetToUtf8(reading.slice.content, utf16)) {
            case Some(value) => value; case None => return false
        }
        let sourceByte = reading.slice.actualStart + local
        let session = ownedTextSession.getOrThrow()
        let selection = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        let before = caretInput.sourceTicket().getOrThrow()
        let installation = this.installedSelectionCompletion()
        if (!cjguiSameSourceChoice(reading.selection, selection) || !session.selectionTicketMatches(before) ||
            installation.isNone() || installation.getOrThrow().transferId != reading.transfer) { return false }
        let applied = this.performSourceSelectionMove({ =>
            let _ = session.revealByte(sourceByte)
            if (session.prepareSourceRange(selection.version, sourceByte, sourceByte).isNone()) { return false }
            let mirror = session.mirrorSnapshot()
            let caret = match (cjguiUtf8OffsetToUtf16(mirror.text, sourceByte - mirror.startByte)) {
                case Some(value) => value; case None => return false
            }
            session.setSelection16(caret, caret)
            return true
        }, clickSequence: caretInput.prefix().getOrThrow().sequence)
        if (!applied) { this.clearDetachedSourceReading() }
        if (getVariable("CJGUI_SOURCE_VIEWPORT_TRACE").isSome()) {
            println("CJGUI_DETACHED_SOURCE_CLICK byte=${sourceByte} lease=${reading.lease} applied=${applied}")
        }
        return applied
    }

    private func measureOwnedMultilineSourceViewport(nodeId: Int64, sourceByte: Int64,
        prior: ?CjguiOwnedMultilineSourceViewport): ?CjguiOwnedMultilineSourceViewport {
        if (!isWindowOpen || this.closeStopsNewOwnerWork() || layerFocus.modalLayerId().size != 0 ||
            nodeId <= 0 || nodeId != ownedTextSessionNodeId ||
            ownedTextSessionNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) { return None }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        let identity = match (this.liveWindowSessionIdentity()) { case Some(value) => value; case None => return None }
        let mirror = session.mirrorSnapshot()
        let scene = nativeInputScene.version
        if (scene < 0 || !mirror.prepared || mirror.contentVersion != mirror.sourceVersion ||
            nativeInputScene.nodeForId(nodeId).value != mirror.text) { return None }
        let installed = match (this.installedSelectionCompletion()) {
            case Some(value) => value
            case None => return None
        }
        if (installed.targetNodeId != nodeId || installed.targetResourceId != ownedTextSessionResourceId ||
            installed.targetNodeKind != ownedTextSessionNodeKind || installed.targetBody != mirror.text) { return None }
        if (let Some(viewport) <- prior) {
            if (viewport.windowIdentity != identity || viewport.sceneVersion != scene ||
                viewport.resourceId != ownedTextSessionResourceId || viewport.bindingEpoch != textSessionBindingEpoch ||
                viewport.contextEpoch != mirror.contextEpoch || viewport.mirrorRevision != mirror.mirrorRevision ||
                viewport.contentVersion != mirror.contentVersion) { return None }
        }
        let reveal16 = if (sourceByte < 0) { -1 } else {
            match (cjguiUtf8OffsetToUtf16(mirror.text, sourceByte - mirror.startByte)) {
                case Some(value) => value
                case None => return None
            }
        }
        let (offset, start16, end16) = match (internalRendererOwnedMultilineSourceViewport(sessionToken,
            UInt64(scene), UInt64(nodeId), ownedTextSessionResourceId, textSessionBindingEpoch, reveal16)) {
            case Some(value) => value
            case None => return None
        }
        let start = match (cjguiUtf16OffsetToUtf8(mirror.text, start16)) {
            case Some(value) => value
            case None => return None
        }
        let end = match (cjguiUtf16OffsetToUtf8(mirror.text, end16)) {
            case Some(value) => value
            case None => return None
        }
        return Some(CjguiOwnedMultilineSourceViewport(nodeId, ownedTextSessionResourceId, scene,
            textSessionBindingEpoch, identity, mirror, offset, start, end))
    }

    /// Experimental on macOS. Reveal the start of the current installed owned
    /// multiline selection without changing focus, selection or text. A stale
    /// completion or an unavailable backend returns false.
    public func revealInstalledOwnedMultilineSelection(completion: CjguiInstalledSelectionCompletion): Bool {
        let scene = nativeInputScene.version
        if (scene <= 0 || layerFocus.modalLayerId().size != 0 ||
            completion.targetNodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
            completion.targetNodeId <= 0 || completion.targetNodeId != ownedTextSessionNodeId ||
            completion.targetResourceId != ownedTextSessionResourceId ||
            !this.selectionCompletionStillCurrent(completion)) { return false }
        return internalRendererRevealOwnedMultilineSelection(UInt64(scene), completion)
    }

    public func acceptedSceneNodes(): ArrayList<CjguiComposableUiLayoutNode> {
        if (!isWindowOpen) {
            return ArrayList<CjguiComposableUiLayoutNode>()
        }
        let snapshot = ArrayList<CjguiComposableUiLayoutNode>()
        for (node in renderedScene.nodes()) {
            snapshot.add(node)
        }
        return snapshot
    }

    @When[os == "Windows"]
    private func restageAcceptedPreviewSelectionDecoration(): Unit {
        let publication = match (selectionPaintPublication) { case Some(value) => value; case None => return }
        match (publication) {
            case CjguiPreviewSelectionPaintPublication.Clear =>
                if (internalRendererClearPreviewSelectionDecoration(sessionToken) == CJGUI_INTERNAL_RENDERER_OK) {
                    selectionPaintPublication = None
                }
                return
            case CjguiPreviewSelectionPaintPublication.Restore(basis, clearPending) =>
                this.restageOrdinaryRestoreSelectionPaint(basis, clearPending)
                return
            case _ => ()
        }
        let completion = match (publication) {
            case CjguiPreviewSelectionPaintPublication.Transfer(value) => value
            case _ => return
        }
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => selectionPaintPublication = None; return
        }
        if (!session.isBound() || completion.windowSession != sessionToken ||
            completion.targetBindingEpoch != textSessionBindingEpoch ||
            completion.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT) {
            selectionPaintPublication = None
            return
        }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None => selectionPaintPublication = None; return
        }
        let original = completion.sourceSelection
        if (selected.documentId != original.documentId ||
            selected.sessionEpoch != original.sessionEpoch ||
            selected.viewGeneration != original.viewGeneration ||
            selected.version < completion.sourceOwnerVersion ||
            selected.version != session.contentVersion() ||
            selected.revision != session.selectionRevisionValue()) {
            selectionPaintPublication = None
            return
        }
        let provider = match (controller as CjguiComposableUiSelectionDecorationProvider) {
            case Some(value) => value
            case None => selectionPaintPublication = None; return
        }
        let decoration = match (provider.acceptedSelectionDecoration(completion)) {
            case Some(value) => value
            case None => selectionPaintPublication = None; return
        }
        let result = internalRendererStagePreviewSelectionDecorationForCurrentOwner(sessionToken,
            completion, selected, decoration, acceptedSceneVersion, this.acceptedSceneNodes())
        if (result != CJGUI_INTERNAL_RENDERER_OK) {
            // This scene already carries its application-authored selection runs.
            // Retire the stale fast path; a later accepted owner selection may stage
            // a fresh batch against its own mapping.
            selectionPaintPublication = None
        }
    }

    @When[os != "Windows"]
    private func restageAcceptedPreviewSelectionDecoration(): Unit {}

    // A temporary mapping/prepare refusal retains this logical publication.
    // Only an identity change retires it; a normal scene is not an ACK.
    private func restageOrdinaryRestoreSelectionPaint(basis: CjguiAcceptedSelectionPaintBasis,
        clearPending: Bool): Unit {
        if (textSelectionTransfer.installInProgress()) { return }
        if (clearPending) {
            let status = internalRendererClearPreviewSelectionDecoration(sessionToken)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                lastNativeFailure = "selection_paint_clear_retained:${status}"
                return
            }
            selectionPaintPublication = Some(CjguiPreviewSelectionPaintPublication.Restore(basis, false))
        }
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => this.invalidateOrdinaryRestoreSelectionPaint(); return
        }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None => this.invalidateOrdinaryRestoreSelectionPaint(); return
        }
        if (this.closeStopsNewOwnerWork() || !session.isBound() ||
            !basis.matches(selected, sessionToken, textSessionBindingEpoch) ||
            selected.version != session.contentVersion() || selected.revision != session.selectionRevisionValue()) {
            this.invalidateOrdinaryRestoreSelectionPaint(); return
        }
        let provider = match (controller as CjguiComposableUiSelectionPaintProvider) {
            case Some(value) => value
            case None => return
        }
        let decoration = provider.acceptedSelectionPaint(basis)
        // A provider is an external callback too. Never rewrite the frozen
        // basis with whatever choice/body/binding it may have installed.
        let after = session.sourceSelectionSnapshot()
        if (this.closeStopsNewOwnerWork() || after.isNone() ||
            !basis.matches(after.getOrThrow(), sessionToken, textSessionBindingEpoch) ||
            after.getOrThrow().version != session.contentVersion() ||
            after.getOrThrow().revision != session.selectionRevisionValue()) {
            this.invalidateOrdinaryRestoreSelectionPaint(); return
        }
        if (let Some(value) <- decoration) {
            let status = internalRendererStagePreviewSelectionPaint(sessionToken, basis, value,
                acceptedSceneVersion, this.acceptedSceneNodes())
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                lastNativeFailure = "selection_paint_retained:${status}"
            }
        }
    }

    private func invalidateOrdinaryRestoreSelectionPaint(): Unit {
        selectionPaintPublication = if (internalRendererClearPreviewSelectionDecoration(sessionToken) ==
            CJGUI_INTERNAL_RENDERER_OK) { None } else { Some(CjguiPreviewSelectionPaintPublication.Clear) }
    }

    private func freezeOrdinaryRestoreSelectionPaint(request: CjguiPendingSelectionRestore,
        session: CjguiTextSession, native: ?CjguiSelectionPaintNativeRestore,
        before: ?CjguiSourceSelectionSnapshot): Bool {
        let actual = match (native) { case Some(value) => value; case None => return false }
        let selected = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        let original = match (before) { case Some(value) => value; case None => return false }
        if (!internalRendererSupportsStagedPreviewSelectionPaint() || request.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            actual.requestId != request.id || actual.commandId == 0u64 || actual.rendererGeneration == 0u64 ||
            actual.bindingEpoch != request.bindingEpoch || actual.sceneVersion != nativeInputScene.version ||
            actual.nodeId != request.nodeId || actual.resourceId != request.resourceId || actual.nodeKind != request.nodeKind ||
            actual.start16 != request.anchor16 || actual.end16 != request.focus16 ||
            selected.documentId != original.documentId || selected.sessionEpoch != original.sessionEpoch ||
            selected.viewGeneration != original.viewGeneration || selected.version != request.semantic.contentVersion ||
            selected.version != session.contentVersion() || selected.revision != session.selectionRevisionValue() ||
            (request.commitSourceSelection && request.sourceCoordinatesAreBytes &&
                (selected.anchorByte != request.sourceAnchor16 || selected.focusByte != request.sourceFocus16))) { return false }
        let node = nativeInputScene.nodeForId(request.nodeId)
        if (node.nodeId != request.nodeId || node.resourceId != request.resourceId ||
            node.nodeKind != request.nodeKind || node.value != request.value) { return false }
        selectionPaintPublicationSequence += 1u64
        if (selectionPaintPublicationSequence == 0u64) { selectionPaintPublicationSequence = 1u64 }
        let basis = CjguiAcceptedSelectionPaintBasis(selectionPaintPublicationSequence, sessionToken,
            UInt64(instanceToken), actual, textSessionBindingEpoch, request.value, selected)
        // A new accepted choice invalidates the previous native range even
        // while its new accepted mapping is temporarily unavailable.
        let clearStatus = internalRendererClearPreviewSelectionDecoration(sessionToken)
        selectionPaintPublication = Some(CjguiPreviewSelectionPaintPublication.Restore(basis,
            clearStatus != CJGUI_INTERNAL_RENDERER_OK))
        return true
    }

    /// R3补轮（2026-10-02）：当前 owned 范围文本会话绑定的节点号；-1 = 无会话。
    /// 生成字段的范围会话绑定用它判幂等——region 的记忆只描述"上次绑的身份"，
    /// 窗口的实际会话才代表绑定仍然活着（其他消费方 bind 会释放旧会话，关闭/
    /// 重开清空）；每次 bindRangeTextSession/release 都由窗口自己维护此值。
    public func ownedTextSessionBoundNodeId(): Int64 {
        return ownedTextSessionNodeId
    }

    /// Incremental compatibility declaration. Duplicate IDs and a matching
    /// shortcut *in the same focus scope* fail closed; mutually exclusive
    /// scopes may deliberately reuse one chord.
    // --- B2 text geometry seam (identity + named failures) -------------------------------------
    //
    // Astra's ruling for B2: build an accepted-layout geometry snapshot that carries IDENTITY and
    // VERSIONS, and refuse by NAME when it cannot answer. This first step deliberately answers
    // `pending`: the identity and the refusal vocabulary are established before any geometry is
    // computed, so consumers cannot silently invent a caret rect. Query contract (to be honoured when
    // the geometry lands): read only already-accepted/prepared layout and transform indices -- no
    // disk, no parsing, no shaping, no whole-document layout; coordinates in window content points.
    /// B2 geometry versions. Content/layout/transform are owned separately (Astra): a stale value must
    /// be REFUSABLE, so each gets its own counter instead of one "scene version" used as a hint.
    public var geometryContentVersion: Int64 = 1
    public var geometryLayoutVersion: Int64 = 1
    public var geometryTransformVersion: Int64 = 1

    public func textGeometryPendingReason(): String {
        return "pending"
    }

    public func textGeometryIdentity(nodeId: Int64): CjguiComposableTextGeometryIdentity {
        return CjguiComposableTextGeometryIdentity(nodeId, this.contentVersionForGeometry(),
            this.layoutVersionForGeometry(), this.transformVersionForGeometry())
    }

    public func contentVersionForGeometry(): Int64 {
        return this.geometryContentVersion
    }

    public func layoutVersionForGeometry(): Int64 {
        return this.geometryLayoutVersion
    }

    public func transformVersionForGeometry(): Int64 {
        return this.geometryTransformVersion
    }

    /// Atomic interaction declaration: one call binds the selection overlay, the caret and the IME
    /// insertion point to the SAME identity, which is what the ruling requires (the old
    /// pixel-carrying `declareInputCaret` could not do that).
    public func declareTextInteraction(nodeId: Int64, anchorDisplayByte: Int64, focusDisplayByte: Int64,
        contentVersion: Int64, layoutVersion: Int64, caretWidthPt: Float64,
        affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiComposableTextGeometry {
        return this.declareTextInteractionTicketed(nodeId, anchorDisplayByte, focusDisplayByte,
            contentVersion, layoutVersion, caretWidthPt, UInt64(nativeInputScene.version), affinity)
    }

    /// M1（2026-09-30）：带显式场景票的声明入口——垂直导航核心在意图开始冻结一次
    /// 场景版本，caret 矩形与命中都验**同一张票**；中途换景由 native 具名
    /// SCENE_STALE 拒绝，不混用两帧事实。M2：affinity 决定软折行边界的渲染侧
    /// （0=上一视觉行末 / 1=下一视觉行首 / 2=既有自动）。
    private func declareTextInteractionTicketed(nodeId: Int64, anchorDisplayByte: Int64, focusDisplayByte: Int64,
        contentVersion: Int64, layoutVersion: Int64, caretWidthPt: Float64,
        sceneTicket: UInt64, affinity: UInt32): CjguiComposableTextGeometry {
        let identity = CjguiComposableTextGeometryIdentity(nodeId, contentVersion, layoutVersion,
            this.geometryTransformVersion)
        if (contentVersion != this.geometryContentVersion) {
            return CjguiComposableTextGeometry.pending(identity, "stale_layout")
        }
        if (layoutVersion != this.geometryLayoutVersion) {
            return CjguiComposableTextGeometry.pending(identity, "stale_layout")
        }
        if (nodeId <= 0 || anchorDisplayByte < 0 || focusDisplayByte < 0) {
            return CjguiComposableTextGeometry.pending(identity, "out_of_coverage")
        }
        // B2(2026-09-26):读**已接受场景中已持留**的排版几何(只读、不重排);
        // 拿不到 ⇒ 按状态码给**具名**原因,绝不静默零矩形。
        // M1(2026-09-30):native 调用内验场景版本票,不再“仓颉查旧版本、原生读新节点”。
        if (sceneTicket != UInt64(nativeInputScene.version)) {
            return CjguiComposableTextGeometry.pending(identity, "scene_stale")
        }
        let point = this.acceptedPosition(nodeId, focusDisplayByte, affinity)
        if (point.status == CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiComposableTextGeometry(true, false, "", identity, point.x, point.y, caretWidthPt, point.height)
        }
        return CjguiComposableTextGeometry.pending(identity, cjguiTextGeometryReasonForStatus(point.status))
    }

    /// Experimental observation of the caret actually published by the common
    /// accepted candidate. A changed owner/choice/binding is pending until its
    /// own completion; observation never dispatches to AppKit or sets pixels.
    public func acceptedInputCaret(nodeId: Int64, displayByte: Int64, contentVersion: Int64,
        layoutVersion: Int64, affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiComposableTextGeometry {
        let identity = CjguiComposableTextGeometryIdentity(nodeId, contentVersion, layoutVersion,
            geometryTransformVersion)
        if (!isWindowOpen || contentVersion != geometryContentVersion || layoutVersion != geometryLayoutVersion) {
            return CjguiComposableTextGeometry.pending(identity, "stale_layout")
        }
        let declaration = match (acceptedCandidateSelection) {
            case Some(value) => value; case None => return CjguiComposableTextGeometry.pending(identity, "caret_unpublished")
        }
        let candidate = match (declaration.projection) {
            case Some(value) => value; case None => return CjguiComposableTextGeometry.pending(identity, "caret_absent")
        }
        let text = match (ownedTextSession) {
            case Some(value) => value; case None => return CjguiComposableTextGeometry.pending(identity, "caret_unbound")
        }
        let selected = text.sourceSelectionSnapshot()
        if (!text.isBound() || text.hasComposition() || text.awaitingCalibration() ||
            !text.selectionTicketMatches(candidate.semantic) || selected.isNone() ||
            !cjguiSameSourceChoice(candidate.selection, selected.getOrThrow()) ||
            candidate.targetNodeId != nodeId || candidate.localCaretByte != displayByte || candidate.affinity != affinity) {
            return CjguiComposableTextGeometry.pending(identity, "caret_selection_superseded")
        }
        let key = cjguiCandidateCaretIdentity(candidate, UInt64(instanceToken), textSessionBindingEpoch)
        let (status, meta, rect) = internalRendererAcceptedCaretValue(sessionToken,
            UInt64(nativeInputScene.version), nodeId, displayByte, affinity, key)
        if (status != CJGUI_INTERNAL_RENDERER_OK || meta[5] == 0u64 || meta[6] == 0u64 || rect[3] <= 0.0) {
            return CjguiComposableTextGeometry.pending(identity, cjguiTextGeometryReasonForStatus(status))
        }
        return CjguiComposableTextGeometry(true, false, "", identity, rect[0], rect[1], rect[2], rect[3])
    }

    public func textCaretRect(nodeId: Int64, displayByteOffset: Int64, contentVersion: Int64, layoutVersion: Int64): CjguiComposableTextGeometry {
        return this.declareTextInteraction(nodeId, displayByteOffset, displayByteOffset, contentVersion, layoutVersion,
            1.0)
    }

    /// B4(2026-09-26): the product re-declares its drawn caret EVERY turn with the
    /// accepted-layout rect; the renderer paints a real 1.5pt bar for it (the
    /// char-tint run cannot express a position caret). `nodeId < 0` withdraws the
    /// declaration (document switch / no caret), hiding the bar.
    public func declareInputCaretBar(nodeId: Int64, x: Float64, y: Float64, w: Float64, h: Float64): Int32 {
        return unsafe { cjgui_internal_renderer_declare_input_caret(this.sessionToken, nodeId, x, y, w, h) }
    }

    public func declareInputCaretBarAbsent(): Int32 {
        return unsafe { cjgui_internal_renderer_declare_input_caret(this.sessionToken, -1, 0.0, 0.0, 0.0, 0.0) }
    }

    /// B2:同一 session 下的状态查询(供 rangeRects 映射具名原因)。
    private func cjguiTextGeometryCaretStatus(nodeId: Int64, displayByte: Int64): Int32 {
        return cjguiTextGeometryCaretStatus(this.sessionToken, nodeId, displayByte, 1.0,
            UInt64(nativeInputScene.version))
    }

    public func textRangeRects(nodeId: Int64, startDisplayByte: Int64, endDisplayByte: Int64, maxRects: Int64): Array<CjguiComposableTextGeometry> {
        let out = ArrayList<CjguiComposableTextGeometry>()
        if (maxRects <= 0 || endDisplayByte < startDisplayByte) {
            // 无效范围 / 无容量:具名失败(绝不静默零矩形)。
            let guardIdentity = this.textGeometryIdentity(nodeId)
            out.add(CjguiComposableTextGeometry.pending(guardIdentity, "out_of_coverage"))
            return out.toArray()
        }
        let identity = this.textGeometryIdentity(nodeId)
        // 2026-09-26(B2/B3):逐行选择框(正常流程)—— 只读行矩形查询构造选择覆盖层几何;不重排。
        // M1(2026-09-30):入参保持 UTF-8 display byte 半开范围,同一 native 调用内验场景版本票;
        // native 精确换算 UTF-16 并用 Apple 选区原语枚举真实选区矩形(选区终点参与右边界)。
        let (lineStatus, lineFlat, linePartial) = cjguiTextLineRects(this.sessionToken, nodeId, startDisplayByte,
            endDisplayByte, Int32(maxRects), UInt64(nativeInputScene.version))
        if (lineStatus == 0 && Int64(lineFlat.size) >= 4) {
            var row = Int64(0)
            let total = Int64(lineFlat.size) / 4
            while (row < total) {
                out.add(
                    CjguiComposableTextGeometry(true, linePartial, if (linePartial) {
                        "partial"
                    } else {
                        ""
                    }, identity, lineFlat[row * 4], lineFlat[row * 4 + 1], lineFlat[row * 4 + 2], lineFlat[row * 4 + 3]))
                row += 1
            }
            return out.toArray()
        }
        let reason = cjguiTextGeometryReasonForStatus(lineStatus)
        out.add(CjguiComposableTextGeometry.pending(identity, reason))
        return out.toArray()
    }

    public func declareCommand(command: CjguiComposableUiCommand): Bool {
        if (!command.isValid()) {
            return false
        }
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            if (binding.declaration.id == command.id || (binding.declaration.hasShortcut() && command.hasShortcut() &&
                binding.declaration.shortcut.encoded() == command.shortcut.encoded() &&
                binding.declaration.focusScopeId == command.focusScopeId)) {
                return false
            }
        }
        if (isWindowOpen) {
            let replacement = ArrayList<CjguiComposableUiCommand>()
            for (commandIndex in 0..commandState.acceptedCount()) {
                let binding = commandState.acceptedAt(commandIndex)

                replacement.add(binding.declaration)
            }
            replacement.add(command)
            if (!commandsValidForAcceptedScene(replacement) ||
                !replaceNativeCommandMenu(replacement, UInt64(nativeInputScene.version),
                nativeInputScopesFor(nativeInputScene), nativeInputScene, false,
                currentBusinessOwnerRevision())) {
                return false
            }
            commandState.replaceCommandBindings(replacement)
            return true
        }
        commandState.addUnpublished(command)
        return true
    }
    /// Atomically replace bindings after a component composition changed. A
    /// failed candidate leaves the last accepted set intact. Callers use the
    /// scene already accepted by `refresh`; this prevents a new declaration
    /// from targeting a node that native has not accepted.
    public func replaceCommands(commands: ArrayList<CjguiComposableUiCommand>): Bool {
        if (!isWindowOpen || !commandsValidForAcceptedScene(commands)) {
            return false
        }
        if (!replaceNativeCommandMenu(commands, UInt64(nativeInputScene.version),
            nativeInputScopesFor(nativeInputScene), nativeInputScene, false, currentBusinessOwnerRevision())) {
            return false
        }
        commandState.replaceCommandBindings(commands)
        return true
    }
    /// Removing a component's declaration is explicit and bounded; a later
    /// mount can use the same business vocabulary only by declaring again.
    public func revokeCommand(commandId: String): Bool {
        var index: Int64 = 0
        while (index < commandState.acceptedCount()) {
            if (commandState.acceptedAt(index).declaration.id == commandId) {
                if (isWindowOpen) {
                    let replacement = ArrayList<CjguiComposableUiCommand>()
                    var replacementIndex: Int64 = 0
                    while (replacementIndex < commandState.acceptedCount()) {
                        if (replacementIndex != index) {
                            replacement.add(commandState.acceptedAt(replacementIndex).declaration)
                        }
                        replacementIndex += 1
                    }
                    if (!replaceNativeCommandMenu(replacement, UInt64(nativeInputScene.version),
                        nativeInputScopesFor(nativeInputScene), nativeInputScene, false,
                        currentBusinessOwnerRevision())) {
                        return false
                    }
                    commandState.replaceCommandBindings(replacement)
                    return true
                }
                commandState.removeUnpublished(index)
                return true
            }
            index += 1
        }
        return false
    }
    /// Legacy convenience for the original document commands. It remains a
    /// declaration layer, not a native save/undo/redo callback contract.
    public func bindCommand(command: String, nodeId: Int64): Bool {
        let shortcut = if (command == "save") {
            CjguiComposableUiShortcut("s")
        } else if (command == "undo") {
            CjguiComposableUiShortcut("z")
        } else if (command == "redo") {
            CjguiComposableUiShortcut("z", usesShift: true)
        } else {
            CjguiComposableUiShortcut("")
        }
        return declareCommand(CjguiComposableUiCommand(command, nodeId, shortcut))
    }
    /// A composable menu or another Cangjie-owned semantic surface may use
    /// the same command declaration. It has the exact same target, scope and
    /// controller event as a keyboard chord; it never calls an application
    /// operation directly.
    public func invokeCommand(commandId: String): Bool {
        if (!isWindowOpen) {
            return false
        }
        let target = boundCommandTarget(commandId, true, -1)
        if (target.nodeId < 0) {
            return false
        }
        cancelPreparedCandidate("accepted_command")
        let dispatch = applyBoundCommand(target, nativeInputScene.version)
        if (dispatch.shouldClose) {
            close();
            return dispatch.didApply
        }
        requestRefresh()
        let _ = refreshIfNeeded()
        return dispatch.didApply
    }
    /// Invoke the accepted declaration for an encoded shortcut through the
    /// SAME target/text route a native key event uses. It resolves nothing on
    /// its own: the focused-scope declaration, live target and component-owned
    /// intent stay the only authority.
    public func invokeShortcut(shortcut: String): Bool {
        if (!isWindowOpen) {
            return false
        }
        let target = boundCommandTarget(shortcut, false, -1)
        if (target.nodeId < 0) {
            return false
        }
        cancelPreparedCandidate("accepted_command")
        let dispatch = applyBoundCommand(target, nativeInputScene.version, commandId: shortcut)
        if (dispatch.shouldClose) {
            close();
            return dispatch.didApply
        }
        requestRefresh()
        let _ = refreshIfNeeded()
        return dispatch.didApply
    }
    /// Declare a command only while the accepted context request still names
    /// its original target, selection and binding. A newly focused node can
    /// never inherit an older menu's command. `WindowCommand` keeps the live
    /// revocation/disable/re-target checks; the default `RequestLocal` keeps
    /// the original contract for commands that exist only for this request and
    /// were never ordinary window bindings.
    public func declareContextMenuCommand(requestId: Int64, command: CjguiComposableUiCommand,
        source!: CjguiContextMenuCommandSource = CjguiContextMenuCommandSource.RequestLocal): Bool {
        let request = match (contextMenu.currentRequest()) { case Some(value) => value; case None => return false }
        if (request.requestId != requestId || !command.isValid() || command.id.size == 0 ||
            !command.isEnabled || !contextMenuRequestMatches(request, nativeInputScene)) { return false }
        var target = CjguiComposableUiLayoutNode.missing()
        var focusScopeId = command.focusScopeId
        match (source) {
            case CjguiContextMenuCommandSource.WindowCommand =>
                // The menu declaration must name a command that is still in the
                // window's current command source, with the same target
                // reference and scope. A caller cannot authorize a command the
                // application already disabled, removed, or re-targeted, even
                // if its id still looks valid. A missing binding is a refusal,
                // not a reason to treat the command as request-local.
                let live = match (commandState.declaredCommandForId(command.id)) {
                    case Some(value) => value
                    case None => return false
                }
                if (!live.isEnabled || !contextMenuCommandDeclarationMatches(command, live)) { return false }
                target = commandTargetForAcceptedScene(nativeInputScene, live)
                focusScopeId = live.focusScopeId
            case CjguiContextMenuCommandSource.RequestLocal =>
                target = commandTargetForAcceptedScene(nativeInputScene, command)
        }
        if (!contextMenuTargetOwnsRequest(target, request, focusScopeId)) { return false }
        return contextMenu.declareCommand(command, source)
    }
    private func contextMenuCommandDeclarationMatches(staged: CjguiComposableUiCommand,
        live: CjguiComposableUiCommand): Bool {
        return staged.id == live.id && commandTargetReferenceKey(staged) == commandTargetReferenceKey(live) &&
            staged.focusScopeId == live.focusScopeId &&
            cjguiCommandCompletionPolicyCode(staged.completionPolicy) ==
            cjguiCommandCompletionPolicyCode(live.completionPolicy)
    }
    private func contextMenuTargetOwnsRequest(target: CjguiComposableUiLayoutNode,
        request: CjguiComposableUiContextMenuRequest, focusScopeId: String): Bool {
        let ticketOwnsText = request.selectionTicket.isSome() && target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        return target.nodeId == request.nodeId && target.resourceId == request.resourceId &&
            target.nodeKind == request.nodeKind && target.identityKey == request.identityKey &&
            target.value == request.value && target.isEnabled && target.inputScopeId == focusScopeId &&
            (target.canReceiveInput() || ticketOwnsText)
    }

    public func invokeContextMenuCommand(requestId: Int64, commandId: String): Bool {
        let request = match (contextMenu.currentRequest()) {
            case Some(value) => value
            case None =>
                getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${nativeInputScene.version} reason=no_active_request")
                getStdOut().flush()
                return false
        }
        if (request.requestId != requestId) {
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${nativeInputScene.version} reason=request_identity_mismatch")
            getStdOut().flush()
            return false
        }
        if (contextMenu.acceptedVersion() != nativeInputScene.version) {
            reconcileContextMenuAfterAcceptedScene()
        }
        if (contextMenu.acceptedVersion() < 0 || contextMenu.acceptedVersion() != nativeInputScene.version ||
            !contextMenuRequestMatches(request, nativeInputScene) ||
            !cjguiContextMenuSceneHasLayer(nativeInputScene, request.layerId)) {
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${nativeInputScene.version} reason=accepted_target_stale")
            getStdOut().flush()
            return false
        }
        for (commandIndex in 0..contextMenu.commandCount()) {
            let declared = contextMenu.commandAt(commandIndex)
            let declaration = declared.command
            if (declaration.id != commandId || !declaration.isEnabled) { continue }
            var target = CjguiComposableUiLayoutNode.missing()
            var focusScopeId = declaration.focusScopeId
            match (declared.source) {
                case CjguiContextMenuCommandSource.WindowCommand =>
                    // A menu declaration authorizes only the command the
                    // application still declares for the same target. Re-read
                    // the live command source here so an old row or an old
                    // invocation cannot execute a command that was disabled,
                    // removed or re-targeted while the menu stayed open. The
                    // frozen declaration alone is not proof.
                    let live = match (commandState.declaredCommandForId(commandId)) {
                        case Some(value) => value
                        case None => return contextMenuCommandRefused(requestId, commandId, "command_revoked")
                    }
                    if (!live.isEnabled) {
                        return contextMenuCommandRefused(requestId, commandId, "command_disabled")
                    }
                    if (!contextMenuCommandDeclarationMatches(declaration, live)) {
                        return contextMenuCommandRefused(requestId, commandId, "command_declaration_changed")
                    }
                    target = commandTargetForAcceptedScene(nativeInputScene, live)
                    focusScopeId = live.focusScopeId
                case CjguiContextMenuCommandSource.RequestLocal =>
                    target = commandTargetForAcceptedScene(nativeInputScene, declaration)
            }
            if (contextMenuTargetOwnsRequest(target, request, focusScopeId)) {
                let dispatch = applyBoundCommand(target, nativeInputScene.version, commandId: commandId)
                getStdOut().writeln("CJGUI_CONTEXT_MENU phase=${if (dispatch.didApply) { "command_accepted" } else { "command_refused" }} request_id=${requestId} command_id=${commandId} scene=${nativeInputScene.version} source=${cjguiContextMenuCommandSourceCode(declared.source)} reason=${if (dispatch.didApply) { "none" } else { "controller_refused" }}")
                getStdOut().flush()
                if (dispatch.shouldClose) {
                    close()
                    return dispatch.didApply
                }
                requestRefresh()
                if (refreshIfNeeded()) { reconcileContextMenuAfterAcceptedScene() }
                return dispatch.didApply
            }
        }
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${nativeInputScene.version} reason=command_not_declared")
        getStdOut().flush()
        return false
    }
    private func contextMenuCommandRefused(requestId: Int64, commandId: String, reason: String): Bool {
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${nativeInputScene.version} reason=${reason}")
        getStdOut().flush()
        return false
    }
    // Probe-only package seam. It is intentionally not public: ordinary
    // consumers receive no native session handle, while the direct runtime
    // probe can enqueue the same native FIFO events that production input
    // consumes and verify controller routing end-to-end.
    // Read only: the real generic dispatch has already performed full native admission.
    func testAdmittedTextCommandSerial(): UInt64 { dispatchAdmittedTextCommandSerial }

    // Package-only fixture for a source captured before a scene replacement.
    // The native scheduler normally prioritizes pending input on its old scene.
    // Exercise the late-source guard without opening a window or changing that order.
    func testAcceptCommandOriginScene(scene: CjguiComposableUiScene, command: CjguiComposableUiCommand): UInt64 {
        if (isWindowOpen) { return 0u64 }
        let identity = commandOriginIdentityFor(command, scene, false,
            currentBusinessOwnerRevision(), textSessionBindingEpoch).getOrThrow()
        let token = commandState.reusableCommandOriginToken(identity, { before, after => this.ownerCommandBusinessConversion(before, after) })
        nativeInputScene = scene
        commandState.addStagedBinding(CjguiComposableUiWindowCommandBinding(command,
            originToken: token, identity: Some(identity)))
        commandState.replaceCommandBindings(ArrayList<CjguiComposableUiCommand>([command]))
        return token
    }

    func testApplyConsumedCommandSource(shortcut: String, source: CjguiInternalRendererCommandSource): Bool {
        if (isWindowOpen) { return false }
        let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, 34u32,
            0u32, 0u32, 0u32, source.targetNodeId, source.capturedScene, source.targetResourceId, source.targetNodeKind,
            0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0, 0u64, source.bindingEpoch,
            0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64, inputSessionGeneration: source.sessionGeneration)
        if (let Some(dispatch) <- this.resolveNativeCommandSource(shortcut, false, event, source, false)) {
            return applyBoundCommand(dispatch.target, Int64(event.projectionVersion), commandId: shortcut,
                commandProof: Some(dispatch.proof)).didApply
        }
        return false
    }

    func testSessionToken(): UInt64 {
        return sessionToken
    }

    func testCompletedPointerDispatch(): UInt64 {
        return pointerInput.completedDispatch()
    }

    func testContextMenuAcceptedForCurrentScene(): Bool {
        return contextMenu.acceptedVersion() >= 0 && contextMenu.acceptedVersion() == nativeInputScene.version
    }

    func testPreparedRunSourceCount(): Int64 {
        return match (preparation.nativeCandidate()) {
            case Some(candidate) => candidate.packet.remainingRunSources()
            case None => 0
        }
    }

    func testPreparedCandidateReady(): Bool {
        return match (preparation.nativeCandidate()) {
            case Some(candidate) => candidate.packet.ready
            case None => false
        }
    }
    // Read-only fixture observation of the real pending selection-bound menu.
    func testSelectionRefreshIdentity(): Array<Int64> {
        let preparation = match (preparation.nativeCandidate()) {
            case Some(value) => Int64(value.preparationId)
            case None => 0
        }
        return [Int64(refreshRequestEpoch), preparation,
            if (presentSettlement.hasPending()) { 1 } else { 0 }, if (refreshRequested) { 1 } else { 0 }]
    }
    func testSelectionBoundMenuPending(): Bool {
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            return candidate.selectionTransfer.isSome() && candidate.packet.operationNonce() != 0u64 &&
                candidate.packet.operationKind() == 7u32 &&
                candidate.packet.commandBindingEpoch == candidate.bindingEpoch + 1u64
        }
        return false
    }
    // Package-only: the dialog opened before an ordinary input ever supplied a
    // selection bookmark. Scalar focus coordinates are deliberately NOT proof.
    func testInitialLayerFocusPreservesReturnBookmark(nested!: Bool = false, observePreExit!: Bool = false,
        observedTarget!: Int64 = 401, preExitRefusal!: String = ""): ArrayList<String> {
        let facts = ArrayList<String>()
        let field = cjguiComposableTextInput(401, "return-field", "name", "Package", 1,
            CjguiComposableUiStyle(), fieldId: "name")
        let query = cjguiComposableTextInput(403, "layer-query", "query", "", -1, CjguiComposableUiStyle())
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, rect, rect, inputScopeId: if (nested) { "parent-dialog" } else { "" }),
            CjguiComposableUiLayoutNode(query, rect, rect, inputScopeId: "return-dialog")])
        nativeInputScene = CjguiComposableUiScene(1, rect, nodes)
        if (nested) { layerFocus.setModalForTest("parent-dialog", layerFocus.restoreNodeId()) }
        modalReturns.rememberTextBookmark(Some(CjguiComposableUiPageFocusBookmark(0, "", 401, 1,
            CJGUI_COMPOSABLE_UI_TEXT_INPUT, 3, 5, 7, windowSession: windowSessionIdentity,
            semanticId: "return-field", semanticIncarnation: 0, fieldId: "name", modalBody: "Package")))
        let intent = this.prepareCandidateLayerFocus(nodes[1], CjguiComposableUiScene(2, rect, nodes), 17u64).getOrThrow()
        nativeInputScene = CjguiComposableUiScene(2, rect, nodes)
        let wire = intent.wire(17u64)
        let receipt = Array<UInt64>(19, {i => if (i < 16) { wire[i] } else if (i == 17) { 1u64 } else { 0u64 }})
        facts.add(this.finishCandidateModalReturn(intent, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
        facts.add(modalReturns.textBookmark().isSome().toString())
        layerFocus.setModalForTest("return-dialog", 401)
        if (observePreExit) {
            if (preExitRefusal.size > 0) { this.abandonCandidateModalReturn(preExitRefusal) }
            facts.add(this.modalReturnPositionState(CjguiComposableUiNodeReference.manual(observedTarget)))
            return facts
        }
        let root = cjguiComposableVertical(1, "return-root", CjguiComposableUiStyle())
        if (nested) {
            let parent = cjguiComposableDialogLayerWithReference(81, "parent-dialog", "parent-dialog",
                "return-root", CjguiComposableUiNodeReference.manual(999), CjguiComposableUiStyle())
            parent.add(field); root.add(parent)
            layerFocus.seedAcceptedLayerForTest("parent-dialog", 999)
            layerFocus.seedAcceptedLayerForTest("return-dialog", 401)
        } else { root.add(field) }
        let returned = this.prepareCandidateModalReturn(root, CjguiComposableUiScene(3, rect, nodes), 18u64)
        facts.add(returned.isSome().toString())
        if (let Some(value) <- returned) { facts.add("${value.start}:${value.end}") }
        return facts
    }

    func testNontextLayerFocusCandidate(): ArrayList<String> {
        let facts = ArrayList<String>()
        let field = cjguiComposableButton(401, "focus-return-button", "继续", "CONTINUE", 1, CjguiComposableUiStyle())
        let root = cjguiComposableVertical(1, "focus-return-test", CjguiComposableUiStyle())
        root.add(field)
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        nodes.add(CjguiComposableUiLayoutNode(field, rect, rect))
        nativeInputScene = CjguiComposableUiScene(1, rect, nodes)
        layerFocus.setModalForTest("return-dialog", 401)
        let candidate = this.prepareCandidateModalReturn(root, CjguiComposableUiScene(2, rect, nodes), 17u64)
        facts.add(candidate.isSome().toString())
        if (let Some(intent) <- candidate) {
            facts.add(intent.focusMode.toString())
            let wire = intent.wire(17u64)
            facts.add(wire[7].toString()); facts.add(wire[8].toString())
            facts.add(intent.semantic.isSome().toString())
            facts.add(this.candidateModalReturnIsCurrent(intent).toString())
            nativeInputScene = CjguiComposableUiScene(2, rect, nodes)
            let receipt = Array<UInt64>(19, {i => if (i < 16) { wire[i] } else if (i == 17) { 1u64 } else { 0u64 }})
            facts.add(this.finishCandidateModalReturn(intent, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
            facts.add(modalReturns.carrier().isNone().toString())
            facts.add(modalReturns.outcome())
            let next = this.prepareCandidateLayerFocus(nodes[0], CjguiComposableUiScene(3, rect, nodes), 18u64)
            facts.add(match (next) { case Some(value) => (value.request != intent.request).toString(); case None => "false" })
        }
        return facts
    }

    // The production prepare/receipt seam while a panel's old accepted layer
    // is still present. A receipt is synthesized only in this package test;
    // native focus and business input are covered by the normal consumer.
    func testModalConfirmationClosingCandidate(withBookmark!: Bool = false,
        complete!: Bool = false, cancel!: Bool = false): ArrayList<String> {
        let field = cjguiComposableTextInput(9901, "return-body", "Endpoint", "abcdef", 9123,
            CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 32))
        let rect = CjguiComposableUiRect(0, 0, 400, 200)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, rect, rect)])
        if (complete) {
            let intent = match (modalReturns.carrier()) {
                case Some(value) => value; case None => return ArrayList<String>(["missing"])
            }
            if (cancel) {
                this.terminateCandidateModalReturn(intent, "candidate_cancelled_test")
                return ArrayList<String>([this.modalReturnPositionState(CjguiComposableUiNodeReference.manual(9901))])
            }
            nativeInputScene = CjguiComposableUiScene(3, rect, nodes)
            let wire = intent.wire(17u64)
            let receipt = Array<UInt64>(19, {i => if (i < 16) { wire[i] } else if (i == 17) { 1u64 } else { 0u64 }})
            let finished = this.finishCandidateModalReturn(intent, CJGUI_INTERNAL_RENDERER_OK, receipt)
            layerFocus.setModalForTest("", layerFocus.restoreNodeId())
            layerFocus.clearAcceptedLayersForTest()
            return ArrayList<String>([finished.toString(),
                this.modalReturnPositionState(CjguiComposableUiNodeReference.manual(9901))])
        }
        let layer = "search-panel-modal-return-confirmation"
        let query = cjguiComposableTextInput(9902, "return-query", "Query", "", -1, CjguiComposableUiStyle())
        let openNodes = ArrayList<CjguiComposableUiLayoutNode>(nodes)
        openNodes.add(CjguiComposableUiLayoutNode(query, rect, rect, inputScopeId: layer))
        nativeInputScene = CjguiComposableUiScene(2, rect, openNodes)
        layerFocus.setModalForTest(layer, 9901)
        layerFocus.clearAcceptedLayersForTest()
        layerFocus.seedAcceptedLayerForTest(layer, 9901)
        modalReturns.seedTestOutcome(9902, "focused")
        modalReturns.resetCarrier()
        modalReturns.rememberTextBookmark(if (withBookmark) {
            Some(CjguiComposableUiPageFocusBookmark(0, "", 9901, 9123, CJGUI_COMPOSABLE_UI_TEXT_INPUT,
                2, 4, 1, windowSession: windowSessionIdentity, semanticId: "return-body",
                semanticIncarnation: 0, modalBody: "abcdef"))
        } else { None })
        let root = cjguiComposableVertical(1, "return-root", CjguiComposableUiStyle())
        root.add(field)
        let prepared = this.prepareCandidateModalReturn(root, CjguiComposableUiScene(3, rect, nodes), 17u64)
        return ArrayList<String>([
            match (prepared) { case Some(value) => value.focusMode.toString(); case None => "none" },
            this.modalReturnPositionState(CjguiComposableUiNodeReference.manual(9901)),
            match (prepared) { case Some(value) => "${value.start}:${value.end}:${value.semantic.isSome()}"; case None => "none" }])
    }

    // Package-only protocol regression. Focus admission uses the existing
    // finite test seam; restoreModalReturnPosition and takeConfirmed remain
    // the production producer/consumer. Native focus itself needs GUI evidence.
    func testModalReturnConfirmationState(withBookmark!: Bool = false,
        body!: String = "abcdef", sourceSurface!: Bool = false): ArrayList<String> {
        let field = if (sourceSurface) {
            cjguiComposableMultilineTextInput(9901, "return-body", "Endpoint", body, 9123,
                CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 80))
        } else {
            cjguiComposableTextInput(9901, "return-body", "Endpoint", body, 9123,
                CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 32))
        }
        let rect = CjguiComposableUiRect(0, 0, 400, 200)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, rect, rect)])
        nativeInputScene = CjguiComposableUiScene(2, rect, nodes)
        modalReturns.resetCarrier()
        modalReturns.rememberTextBookmark(if (withBookmark) {
            Some(CjguiComposableUiPageFocusBookmark(0, "", 9901, 9123, field.nodeKind,
                2, 4, 1, windowSession: windowSessionIdentity, semanticId: "return-body",
                semanticIncarnation: 0, modalBody: "abcdef"))
        } else { None })
        textRangeEditDeltaDeliveryEnabled = sourceSurface
        this.setFocusNativeStatusesForTest(ArrayList<Int32>([CJGUI_INTERNAL_RENDERER_OK]))
        let restored = this.restoreModalReturnPosition(9901)
        return ArrayList<String>([restored.toString(),
            this.modalReturnPositionState(CjguiComposableUiNodeReference.manual(9901)),
            modalReturns.restoreId().toString(), this.focusNativeCallsForTest().toString()])
    }

    func testOrdinaryModalReturnWithoutBookmark(targetChanged!: Bool = false, localTarget!: Bool = false): ArrayList<String> {
        let facts = ArrayList<String>()
        let root = cjguiComposableVertical(1, "return-test", CjguiComposableUiStyle())
        let field = cjguiComposableTextInput(401, "return-field", "name", "Package", if (localTarget) { -1 } else { 1 },
            CjguiComposableUiStyle(), fieldId: "name")
        root.add(field)
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let oldNodes = ArrayList<CjguiComposableUiLayoutNode>()
        oldNodes.add(CjguiComposableUiLayoutNode(field, rect, rect))
        nativeInputScene = CjguiComposableUiScene(1, rect, oldNodes)
        let nextNodes = ArrayList<CjguiComposableUiLayoutNode>()
        let next = if (targetChanged) {
            cjguiComposableTextInput(401, "return-field", "name", "Other", 2,
                CjguiComposableUiStyle(), fieldId: "name")
        } else { field }
        nextNodes.add(CjguiComposableUiLayoutNode(next, rect, rect))
        layerFocus.setModalForTest("return-dialog", 401)
        modalReturns.seedTestOutcome(401, "pending")
        modalReturns.rememberTextBookmark(if (localTarget) {
            Some(CjguiComposableUiPageFocusBookmark(0, "", 401, -1, CJGUI_COMPOSABLE_UI_TEXT_INPUT,
                3, 5, 7, windowSession: windowSessionIdentity, semanticId: "return-field", semanticIncarnation: 0,
                fieldId: "name", modalBody: "Package"))
        } else { None })
        modalReturns.resetCarrier()
        focusedSelectionStart = 3; focusedSelectionEnd = 5
        let intent = this.prepareCandidateModalReturn(root, CjguiComposableUiScene(2, rect, nextNodes), 17u64)
        facts.add(if (intent.isSome()) { "present" } else { "none" })
        facts.add(match (intent) { case Some(value) => value.refusal; case None => "none" })
        facts.add(modalReturns.outcome())
        facts.add(modalReturns.carrier().isSome().toString())
        facts.add(modalReturns.restoreId().toString())
        facts.add("${focusedSelectionStart}:${focusedSelectionEnd}")
        if (let Some(value) <- intent) {
            if (value.refusal.size > 0) { this.terminateCandidateModalReturn(value, value.refusal) }
        }
        facts.add(modalReturns.outcome())
        if (localTarget) {
            facts.add(match (intent) { case Some(value) => value.wire(17u64)[5].toString(); case None => "missing" })
        }
        return facts
    }

    // Package-only, no native window: retire real unsubmitted candidate objects
    // through the production cancellation path, then change the binding. The
    // native modal fixture separately proves the AppKit installation receipt.
    func testModalReturnCarrierRebuild(rebind!: Bool = true, checkUnsettled!: Bool = false): ArrayList<String> {
        let facts = ArrayList<String>()
        let root = cjguiComposableVertical(1, "return-test", CjguiComposableUiStyle())
        let field = cjguiComposableTextInput(401, "return-field", "name", "邮件", 1,
            CjguiComposableUiStyle(), fieldId: "name")
        root.add(field)
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        nodes.add(CjguiComposableUiLayoutNode(field, rect, rect))
        nativeInputScene = CjguiComposableUiScene(1, rect, nodes)
        layerFocus.setModalForTest("return-dialog", 401)
        modalReturns.seedTestOutcome(401, "pending")
        modalReturns.rememberTextBookmark(Some(CjguiComposableUiPageFocusBookmark(0, "", 401, 1,
            CJGUI_COMPOSABLE_UI_TEXT_INPUT, 0, 2, 2, windowSession: windowSessionIdentity,
            semanticId: "return-field", semanticIncarnation: 0, fieldId: "name", modalBody: "邮件")))
        var firstRequest: Int64 = -1
        var previous: ?CjguiCandidateModalReturn = None
        for (version in 2..4) {
            let scene = CjguiComposableUiScene(version, rect, nodes)
            let candidate = CjguiComposableUiPreparedCandidate(None, root, scene, nativeInputScene,
                version, 0, InternalRendererViewportResult(0i32, 400u32, 40u32, 0u64, 0u64),
                ArrayList<CjguiComposableUiCommand>(), ArrayList<CjguiComposableUiDataTransferBinding>(),
                "opaque", 0u32, 0, sessionToken, textSessionBindingEpoch, (-1, -1, -1), nodes, nodes,
                CjguiComposableUiNativeInputScopeTable(), None, ArrayList<CjguiStaticLayoutViewportBasis>())
            let intent = this.prepareCandidateModalReturn(root, scene, candidate.preparationId).getOrThrow()
            if (firstRequest < 0) { firstRequest = intent.request }
            facts.add((intent.request == firstRequest).toString())
            facts.add("${intent.start}:${intent.end}")
            candidate.modalReturn = Some(intent); preparation.retainNativeCandidate(candidate)
            this.cancelPreparedCandidate("accepted_input")
            facts.add(modalReturns.outcome())
            previous = Some(intent)
        }
        if (rebind) { textSessionBindingEpoch += 1u64 }
        let changed = this.prepareCandidateModalReturn(root, CjguiComposableUiScene(4, rect, nodes),
            CjguiComposableUiPreparationIdAllocator.allocate()).getOrThrow()
        if (checkUnsettled) {
            this.retireTerminalModalReturnCarrier(changed)
            facts.add(modalReturns.carrier().isSome().toString())
            // A result can be recorded before a retained restore ACK reaches
            // its terminal; that result alone must not release the carrier.
            modalReturns.updateTestOutcome("settlement_pending")
            this.retireTerminalModalReturnCarrier(changed)
            facts.add(modalReturns.carrier().isSome().toString())
            modalReturns.updateTestOutcome("pending")
        }
        if (!rebind) {
            let old = previous.getOrThrow()
            let oldWords = old.wire(old.preparation)
            let oldReceipt = Array<UInt64>(19, { i => if (i < 16) { oldWords[i] } else if (i == 17) { 1u64 } else { 0u64 } })
            nativeInputScene = CjguiComposableUiScene(4, rect, nodes)
            facts.add(this.finishCandidateModalReturn(old, CJGUI_INTERNAL_RENDERER_OK, oldReceipt).toString())
            facts.add(modalReturns.outcome())
            let words = changed.wire(changed.preparation)
            let receipt = Array<UInt64>(19, { i => if (i < 16) { words[i] } else if (i == 17) { 1u64 } else { 0u64 } })
            facts.add(this.finishCandidateModalReturn(changed, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
            facts.add(this.finishCandidateModalReturn(changed, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
            this.terminateCandidateModalReturn(old, "old_carrier_cancel")
            this.terminateCandidateModalReturn(changed, "late_cancel")
            facts.add(modalReturns.outcome())
            facts.add("${focusedSelectionStart}:${focusedSelectionEnd}")
            return facts
        }
        facts.add(changed.refusal)
        this.terminateCandidateModalReturn(changed, changed.refusal)
        facts.add(modalReturns.outcome())
        return facts
    }
    // Read-only assertion of the real candidate/receipt retirement path.
    func testHasModalReturnCarrier(): Bool { return modalReturns.carrier().isSome() }
    // Package-only regression probe: coordinate and prepare one closing return
    // for an already-bound owned session, then reject the candidate through the
    // production terminal path. The caller owns the source/session setup and
    // observes owner selection writes around this call.
    func testOwnedModalReturnRejectedCandidateFacts(root: CjguiComposableUiNode,
        oldScene: CjguiComposableUiScene, newScene: CjguiComposableUiScene,
        nodeId: Int64): ArrayList<String> {
        let facts = ArrayList<String>()
        nativeInputScene = oldScene
        layerFocus.setModalForTest("return-dialog", nodeId)
        modalReturns.seedTestOutcome(nodeId, "pending")
        modalReturns.resetCarrier()
        let session = match (ownedTextSession) { case Some(value) => value; case None => return facts }
        this.coordinateOwnedModalReturnSelection(root, newScene)
        let basis = session.freezeSelectionTicket()
        let target = newScene.nodeForId(nodeId)
        facts.add((session.mirrorText() == target.value).toString())
        let selection = session.selection16()
        facts.add("${selection[0]}:${selection[1]}")
        facts.add(session.selectionCoordinatesMatchMirror().toString())
        let intent = this.prepareCandidateModalReturn(root, newScene, 17u64)
        if (let Some(value) <- intent) {
            facts.add("${value.start}:${value.end}")
            facts.add(value.refusal)
            facts.add(value.semantic.isSome().toString())
            facts.add(session.selectionTicketMatches(basis).toString())
            this.terminateCandidateModalReturn(value, "test_candidate_rejected")
            facts.add(modalReturns.outcome())
        } else {
            facts.add("none"); facts.add("no_intent"); facts.add("false")
            facts.add(session.selectionTicketMatches(basis).toString())
            facts.add(modalReturns.outcome())
        }
        return facts
    }
    // Probe-only snapshot of timings captured inside one actual
    // `syncProjection` execution. It cannot trigger a refresh or expose a
    // native handle, and it intentionally stays outside the public consumer
    // projection contract.
    func testRefreshTiming(): CjguiComposableUiRefreshTiming {
        return diagnostics.testTiming()
    }
    func testNativeMeasurementCallCount(): Int64 {
        return lastNativeMeasurementCallCount
    }
    func testStaticLayoutPreparing(): Bool {
        return layoutPreparation.staticLayout().isSome()
    }
    func testStaticLayoutWorkerStartCount(): Int64 {
        return layoutPreparation.workerStartCount()
    }
    /// Package-only trace of the bounded per-page focus bookmarks. It exposes
    /// view positions (identity + selection) only, never a business value, and no
    /// native handle or controller object reaches a probe.
    func testPageFocusBookmarkTrace(): String {
        var text = "focused=${focusedNodeId} sel=${focusedSelectionStart}-${focusedSelectionEnd}"
        for (index in 0..pageFocus.bookmarkCount()) {
            let bookmark = pageFocus.bookmarkAt(index)
            text += "|group=${bookmark.groupIdentity} page=${bookmark.pageKey} node=${bookmark.nodeId} kind=${bookmark.nodeKind} sel=${bookmark.selectionStart}-${bookmark.selectionEnd}"
        }
        return text
    }
    /// Package-only probe for the SELECTION half of the page bookmark. It runs the
    /// SAME bookkeeping the production SELECTION_CHANGED event (kind 33) takes, so a
    /// test can pin "a person's place in a page survives being hidden" without a
    /// native event. It is not a second input route and does not write the accepted
    /// scene; it reports whether a focused node existed to receive the position.
    func testRememberFocusedSelection(start: Int64, end: Int64): Bool {
        let node = nativeInputScene.nodeForId(focusedNodeId)
        if (node.nodeId != focusedNodeId) {
            return false
        }
        rememberInteraction(node, 33, start, end)
        return true
    }
    /// Package-only probe for the tab TITLE keyboard rule: it runs the SAME
    /// decision the native NAVIGATE branch takes (event 35 + left/right on a tab
    /// title), so the rule can be pinned without a native event. It is not a
    /// second input route: the production path is unchanged.
    func testNavigateTabTitle(nodeId: Int64, direction: String): Bool {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.isTabTitle() || !node.isEnabled) {
            return false
        }
        return applyTabsTitleNavigation(node, direction)
    }
    /// Package-only probe for the tab TITLE activation rule: the same decision the
    /// native ACTIVATE branch (Enter/Space, AXPress, pointer) takes for a title.
    func testActivateTabTitle(nodeId: Int64): Bool {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return false
        }
        return applyTabsActivationStep(node)
    }
    /// Package-only probe：用与真实事件循环相同的决策注入一个交互意图
    /// （43 hover / 44 leave / 45 press-down / 46 press-up / 47 cancel）。它不增加
    /// 第二条输入路由，只是让确定性测试能在离屏窗口上驱动同一状态机。
    func testApplyInteractionIntent(eventKind: UInt32, nodeId: Int64): Bool {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return false
        }
        return applyInteractionIntent(eventKind, UInt64(nodeId), node.resourceId, UInt32(node.nodeKind),
            UInt64(nativeInputScene.version))
    }
    /// Package-only probe：触发一次与事件循环尾部相同的交互绘制投影（含颜色过渡
    /// 目标同步），使被注入的交互状态真正进入投影。
    func testRefreshInteractionPaint(): Bool {
        return refreshInteractionPaintIfNeeded()
    }
    /// Package-only normal-window probe: re-present the accepted scene under
    /// a changed root clear. It changes no declaration or owner state and uses
    /// the actual native effect encoder and public progress readback.
    public func testPresentEffectClear(alpha: Float64): Bool {
        if (!isWindowOpen || alpha < 0.0 || alpha > 1.0) {
            return false
        }
        let result = internalRendererPresentClear(sessionToken,
            CjguiInternalRendererClearColor(red: 0.08, green: 0.16, blue: 0.20, alpha: alpha))
        return result.status == CJGUI_INTERNAL_RENDERER_OK
    }
    /// Package-only probe：以显式毫秒推进本窗动画/颜色过渡，确定性测试用它驱动
    /// 同一 `advanceAnimations` 路径，而不依赖真实时钟。
    func testAdvanceAnimationsAtMs(ms: Float64): Bool {
        return advanceAnimationsAtMs(ms)
    }
    /// Package-only probe：当前 hover 目标节点 id（未命中为 -1）。
    func testHoveredInteractionNodeId(): Int64 {
        return hoveredInteractionNode.nodeId
    }
    /// Package-only 诊断：把该节点交互颜色过渡的声明/绑定/活动/目标/呈现拼成
    /// 一行，供测试在不通关时直接读出原因。
    func testInteractionTransitionDiagnostic(nodeId: Int64): String {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return "node_absent"
        }
        let declares = CjguiWindowInteractionPaint.interactionStyleDeclaresPaint(node.interactionStyle)
        let bound = animationDriver.hasColorBinding(node.identityKey)
        let entryActive = animationDriver.hasActive()
        let epoch = match (interactionPaint.acceptedBinding(node.identityKey)) {
            case Some(value) => value.acceptedBindingEpoch
            case None => 0
        }
        let target = match (animationDriver.paintColorTargetFor(node.identityKey, node.nodeId,
            resourceId: node.resourceId, nodeKind: node.nodeKind, actionName: node.actionName,
            operationActionName: node.operationActionName, operationResourceId: node.operationResourceId,
            fieldId: node.fieldId, acceptedBindingEpoch: epoch)) {
            case Some(value) => value.background.red
            case None => -99.0
        }
        let presented = match (animationDriver.paintColorFor(node.identityKey, node.nodeId, resourceId: node.resourceId,
            nodeKind: node.nodeKind, actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, fieldId: node.fieldId, acceptedBindingEpoch: epoch)) {
            case Some(value) => value.background.red
            case None => -99.0
        }
        return "declares=${if (declares) { 1 } else { 0 }} bound=${if (bound) { 1 } else { 0 }} " +
            "active=${if (entryActive) { 1 } else { 0 }} target=${target} presented=${presented}"
    }
    /// Package-only probe：当前交互解析后的 paint 颜色目标（未过渡），供测试对照
    /// "过渡中间值落在起点与终点之间"。
    func testInteractionTargetColorFor(nodeId: Int64): ?CjguiComposableUiPaintColorSet {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return None
        }
        let style = node.interactionStyle.resolve(node.declaredStyle, interactionStateFor(node))
        return Some(CjguiComposableUiPaintColorSet(style.background, style.border, style.textColor))
    }
    /// Package-only probe：该节点当前的颜色过渡呈现值（未绑定时为 None）。
    func testInteractionColorFor(nodeId: Int64): ?CjguiComposableUiPaintColorSet {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId) {
            return None
        }
        let epoch = match (interactionPaint.acceptedBinding(node.identityKey)) {
            case Some(value) => value.acceptedBindingEpoch
            case None => 0
        }
        return animationDriver.paintColorFor(node.identityKey, node.nodeId, resourceId: node.resourceId,
            nodeKind: node.nodeKind, actionName: node.actionName, operationActionName: node.operationActionName,
            operationResourceId: node.operationResourceId, fieldId: node.fieldId, acceptedBindingEpoch: epoch)
    }
    /// Package-only input provenance trace. It exposes copied action text and
    /// booleans only; no native handle or controller object reaches probes.
    func testPressedInteractionActionName(): String {
        return pressedInteractionNode.actionName
    }
    func testLastTerminalPressIdentityChanged(): Bool {
        return lastTerminalPressIdentityChanged
    }
    func testLastPressActivationSuppressed(): Bool {
        return lastPressActivationSuppressed
    }
    // Package-only copied acceptance facts for owner-lifecycle counterexamples.
    func testAcceptedTabsBinding(nodeId: Int64): (Int64, UInt64, Bool) {
        let node = nativeInputScene.nodeForId(nodeId)
        let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
        let valid = if (let Some(lease) <- pressLease) { lease.valid } else { false }
        return (owner, currentAcceptedBindingEpoch(node), valid)
    }
    public func windowProjection(): CjguiSharedOperationWindowProjection {
        if (!isWindowOpen || renderedScene.version <= 0) {
            return CjguiSharedOperationWindowProjection.inactive()
        }
        observeDisplayProgress(154u32)
        let focused = renderedScene.nodeForId(focusedNodeId)
        let hasLiveFocusedIdentity = focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
            focused.nodeKind == focusedNodeKind
        return CjguiComposableUiWindowProjectionBuilder.fromScene(
            renderedRoot,
            renderedScene,
            focusedNodeId: if (hasLiveFocusedIdentity) {
                focusedNodeId
            } else {
                -1
            },
            selectionStart: if (hasLiveFocusedIdentity) {
                focusedSelectionStart
            } else {
                0
            },
            selectionEnd: if (hasLiveFocusedIdentity) {
                focusedSelectionEnd
            } else {
                0
            },
            nativeSubmissionVersion: submittedSceneVersion,
            sessionIdentity: windowSessionIdentity,
            acceptedSceneVersion: acceptedSceneVersion,
            submittedSceneVersion: submittedSceneVersion,
            submittedFrameIndex: submittedFrameIndex,
            observedMetalCompletionFrameIndex: observedMetalCompletionFrameIndex,
            observedMetalFailureFrameIndex: observedMetalFailureFrameIndex,
            observedMetalGpuDurationMicros: observedMetalGpuDurationMicros,
            overlayDrawnSceneVersion: overlayDrawnSceneVersion,
            pendingRefreshReason: pendingRefreshReason,
            lastNativeFailure: lastNativeFailure,
            buildPassCount: buildPassCount,
            layoutPassCount: layoutPassCount,
            nativeSubmissionCount: nativeSubmissionCount,
            lastBuildElapsedMs: lastBuildElapsedMs,
            lastLayoutElapsedMs: lastLayoutElapsedMs,
            lastNativeMeasurementElapsedMs: lastNativeMeasurementElapsedMs,
            lastNativeStageAndSubmitElapsedMs: lastNativeStageAndSubmitElapsedMs,
            lastNativeMeasurementCallCount: lastNativeMeasurementCallCount,
            layoutReuseHitCount: lastLayoutReuseHitCount,
            layoutReuseMissCount: lastLayoutReuseMissCount,
            layoutReuseRevalidationNodeCount: lastLayoutReuseRevalidationNodeCount,
            layoutReuseReplayedNodeCount: lastLayoutReuseReplayedNodeCount,
            layoutReuseEntryCount: lastLayoutReuseEntryCount
        )
    }

    /// Compact observation path: it observes only already-published native
    /// completion and interaction scalars and emits no scene tree, field
    /// values, resource IDs, collection metadata, or text. Reading it cannot
    /// request a refresh.
    public func windowProgress(): CjguiSharedOperationWindowProgress {
        if (!isWindowOpen || renderedScene.version <= 0) {
            let failure = if (firstStartupFailure != "none") {
                firstStartupFailure
            } else {
                lastNativeFailure
            }
            let pending = if (firstStartupFailure != "none") {
                "start_${firstStartupFailure}"
            } else {
                pendingRefreshReason
            }
            return CjguiSharedOperationWindowProgress(false, 0, -1, "unavailable", "", 0, -1, -1, -1, -1, -1, -1,
                pending, failure, interactionVersion, "none", false, 0, 0, "none")
        }
        observeDisplayProgress(155u32)
        let focused = renderedScene.nodeForId(focusedNodeId)
        let hasLiveFocusedIdentity = focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
            focused.nodeKind == focusedNodeKind
        // Three DIFFERENT facts, never collapsed: nothing focused, a live focus,
        // and a focus whose accepted identity can no longer be confirmed. The last
        // one must not publish the stale control id, and must not pretend the
        // window is simply unfocused.
        let focusState = if (focusedNodeId <= 0) {
            CJGUI_WINDOW_FOCUS_STATE_UNFOCUSED
        } else if (hasLiveFocusedIdentity) {
            CJGUI_WINDOW_FOCUS_STATE_VALID
        } else {
            CJGUI_WINDOW_FOCUS_STATE_UNKNOWN
        }
        let focusedControlId = if (hasLiveFocusedIdentity) {
            focused.semanticId
        } else {
            "none"
        }
        let hasTextSelection = hasLiveFocusedIdentity && (focused.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
            focused.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT || focused.nodeKind ==
            CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        let activeLayerId = layerFocus.topNonInlineLayer()
        var viewportFacts = ArrayList<String>()
        var effectRequestedRadiusPoints: Int64 = 0
        for (node in renderedScene.nodes()) {
            if (let Some(group) <- node.style.effectGroup) {
                if (group.backdropBlurRadiusPoints > 0) {
                    effectRequestedRadiusPoints = group.backdropBlurRadiusPoints
                }
            }
            if (node.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA) {
                continue
            }
            if (viewportFacts.size >= 4) {
                break
            }
            if (let Some(viewport) <- node.scrollViewport) {
                let pending = if (viewport.hasPendingRequest()) {
                    1
                } else {
                    0
                }
                viewportFacts.add(
                    "WINDOW_VIEWPORT ${node.semanticId} offset=${viewport.offset()} " +
                        "accepted=${viewport.acceptedOffset()} content=${viewport.contentExtent()} " +
                        "viewport=${viewport.viewportExtent()} pending=${pending} solves=${viewport.acceptedSolveCount()}")
            }
        }
        let effectMode = if (effectModeCode == 1u32) {
            "none"
        } else if (effectModeCode == 2u32) {
            "blurred"
        } else if (effectModeCode == 3u32) {
            "unblurred"
        } else {
            "unavailable"
        }
        let effectFallbackReason = if (effectFallbackReasonCode == 1u32) {
            "not_requested"
        } else if (effectFallbackReasonCode == 2u32) {
            "empty_roi"
        } else if (effectFallbackReasonCode == 3u32) {
            "non_opaque_clear"
        } else if (effectFallbackReasonCode == 4u32) {
            "kernel_limit"
        } else if (effectFallbackReasonCode == 5u32) {
            "resource_budget"
        } else if (effectFallbackReasonCode == 6u32) {
            "allocation_failed"
        } else if (effectFallbackReasonCode == 7u32) {
            "pipeline_unavailable"
        } else if (effectFallbackReasonCode == 8u32) {
            "encode_failed"
        } else {
            "none"
        }
        let effectCompletion = if (effectCompletionCode == 1u32) {
            "pending"
        } else if (effectCompletionCode == 2u32) {
            "succeeded"
        } else if (effectCompletionCode == 3u32) {
            "failed"
        } else {
            "unavailable"
        }
        // The native host owns environment changes and GPU completion. Query
        // its copied scalar snapshot without asking for a render or retry.
        let backgroundResult = internalRendererWindowBackgroundSnapshot(sessionToken)
        let background = backgroundResult.snapshot
        let backgroundReadable = backgroundResult.status == CJGUI_INTERNAL_RENDERER_OK
        // The requested value is the scene-accepted declaration. Native stage
        // may already hold the next candidate while the old scene is visible.
        let backgroundRequested = acceptedWindowBackgroundToken
        let backgroundBackend = if (backgroundReadable && background.backend == 1u32) {
            "appkit_behind_window"
        } else {
            "unavailable"
        }
        let backgroundActual = if (!backgroundReadable) {
            "unavailable"
        } else if (background.actualMode == 1u32) {
            "system_host_installed"
        } else if (background.actualMode == 2u32) {
            "opaque_fallback"
        } else {
            "opaque"
        }
        let backgroundReason = if (!backgroundReadable) {
            "backend_unavailable"
        } else if (background.fallbackReason == 0u32) {
            "not_requested"
        } else if (background.fallbackReason == 2u32) {
            "reduce_transparency"
        } else if (background.fallbackReason == 3u32) {
            "unsupported"
        } else if (background.fallbackReason == 4u32) {
            "material_prepare_failed"
        } else if (background.fallbackReason == 5u32) {
            "host_apply_failed"
        } else if (background.fallbackReason == 6u32) {
            "render_failed"
        } else {
            "none"
        }
        let backgroundCompletion = if (!backgroundReadable) {
            "unavailable"
        } else if (background.completion == 1u32) {
            "succeeded"
        } else if (background.completion == 2u32) {
            "failed"
        } else {
            "pending"
        }
        let backgroundColorScheme = if (!backgroundReadable) {
            "unavailable"
        } else if (background.colorScheme == 1u32) {
            CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_LIGHT
        } else if (background.colorScheme == 2u32) {
            CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_DARK
        } else {
            "unavailable"
        }
        let windowWorkload = diagnostics.progressWorkload(sessionToken)
        return CjguiSharedOperationWindowProgress(
            true,
            renderedScene.version,
            submittedSceneVersion,
            "unavailable",
            windowSessionIdentity,
            acceptedSceneVersion,
            submittedSceneVersion,
            submittedFrameIndex,
            observedMetalCompletionFrameIndex,
            observedMetalFailureFrameIndex,
            observedMetalGpuDurationMicros,
            overlayDrawnSceneVersion,
            pendingRefreshReason,
            lastNativeFailure,
            interactionVersion,
            focusedControlId,
            hasTextSelection,
            if (hasTextSelection) {
                focusedSelectionStart
            } else {
                0
            },
            if (hasTextSelection) {
                focusedSelectionEnd
            } else {
                0
            },
            activeLayerId,
            focusState: focusState,
            geometry: lastGeometry,
            workload: windowWorkload,
            viewportFacts: viewportFacts,
            effectIdentity: if (effectRequestedRadiusPoints > 0) { "root_backdrop" } else { "none" },
            effectRequestedRadiusPoints: effectRequestedRadiusPoints,
            effectSubmittedSceneVersion: effectSubmittedSceneVersion,
            effectSubmittedFrameIndex: effectSubmittedFrameIndex,
            effectSubmittedRadiusPoints: effectSubmittedRadiusPoints,
            effectSubmittedMode: effectMode,
            effectFallbackReason: effectFallbackReason,
            effectCompletion: effectCompletion,
            windowBackgroundRequested: backgroundRequested,
            windowBackgroundBackend: backgroundBackend,
            windowBackgroundActual: backgroundActual,
            windowBackgroundFallbackReason: backgroundReason,
            windowBackgroundAcceptedSceneVersion: if (backgroundReadable) {
                Int64(background.acceptedSceneVersion)
            } else {
                -1
            },
            windowBackgroundFrameIndex: if (backgroundReadable) { Int64(background.frameIndex) } else { -1 },
            windowBackgroundRequestRevision: if (backgroundReadable) { Int64(background.requestRevision) } else { 0 },
            windowBackgroundEnvironmentRevision: if (backgroundReadable) {
                Int64(background.environmentRevision)
            } else {
                0
            },
            windowBackgroundObservationRevision: if (backgroundReadable) {
                Int64(background.observationRevision)
            } else {
                0
            },
            windowBackgroundCompletion: backgroundCompletion,
            windowBackgroundReduceTransparency: backgroundReadable && background.reduceTransparency != 0u32,
            windowBackgroundActive: backgroundReadable && background.windowActive != 0u32,
            windowBackgroundColorScheme: backgroundColorScheme
        )
    }

    private func observeDisplayProgress(caller: UInt32) {
        cjguiOwnerTraceBoundary(sessionToken, 0u64, caller, 0u32, 75u32, 0u64, UInt64.Max)
        let progress = internalRendererPublishedComposableDisplayProgress(sessionToken, UInt64(renderedScene.version))
        if (progress.status != CJGUI_INTERNAL_RENDERER_OK) {
            return
        }
        if (progress.submittedFrameIndex > 0u64) {
            submittedFrameIndex = Int64(progress.submittedFrameIndex)
        }
        if (progress.observedMetalCompletionFrameIndex > 0u64) {
            observedMetalCompletionFrameIndex = Int64(progress.observedMetalCompletionFrameIndex)
        }
        if (progress.observedMetalFailureFrameIndex > 0u64) {
            observedMetalFailureFrameIndex = Int64(progress.observedMetalFailureFrameIndex)
        }
        observedMetalGpuDurationMicros = progress.observedMetalGpuDurationMicros
        if (progress.overlayDrawnProjectionVersion > 0u64) {
            overlayDrawnSceneVersion = Int64(progress.overlayDrawnProjectionVersion)
        }
        effectSubmittedSceneVersion = if (progress.effectSubmittedSceneVersion > 0u64) {
            Int64(progress.effectSubmittedSceneVersion)
        } else {
            -1
        }
        effectSubmittedFrameIndex = if (progress.effectSubmittedFrameIndex > 0u64) {
            Int64(progress.effectSubmittedFrameIndex)
        } else {
            -1
        }
        effectSubmittedRadiusPoints = Int64(progress.effectRequestedRadiusPoints)
        effectModeCode = progress.effectMode
        effectFallbackReasonCode = progress.effectFallbackReason
        effectCompletionCode = progress.effectCompletion
        let geometry = progress.geometry
        let committed = progress.submittedFrameIndex > 0u64 && geometry.submittedBackingScale > 0.0
        lastGeometry = CjguiSharedOperationWindowGeometry("available", geometry.currentPointWidth,
            geometry.currentPointHeight, geometry.currentBackingScale, Int64(geometry.currentDrawableWidthPixels),
            Int64(geometry.currentDrawableHeightPixels), Int64(geometry.currentGeometryRevision),
            if (committed) {
                "committed"
            } else {
                "none"
            }, if (committed) {
                geometry.submittedPointWidth
            } else {
                0.0
            }, if (committed) {
                geometry.submittedPointHeight
            } else {
                0.0
            }, if (committed) {
                geometry.submittedBackingScale
            } else {
                0.0
            }, if (committed) {
                Int64(geometry.submittedDrawableWidthPixels)
            } else {
                0
            }, if (committed) {
                Int64(geometry.submittedDrawableHeightPixels)
            } else {
                0
            }, if (committed) {
                Int64(geometry.submittedGeometryRevision)
            } else {
                -1
            }, if (committed) {
                Int64(geometry.submittedSceneVersion)
            } else {
                -1
            }, if (committed) {
                Int64(progress.submittedFrameIndex)
            } else {
                -1
            })
    }

    private func currentBusinessOwnerRevision(): Int64 {
        if (let Some(provider) <- (controller as CjguiComposableUiBusinessOwnerRevisionProvider)) {
            return provider.uiBusinessOwnerRevision()
        }
        return -1
    }

    private func recordLayoutMeasurementSlice(layoutStarted: ?MonoTime, layoutSpan: UInt64): Int64 {
        let layoutElapsed = diagnosticElapsedNanoseconds(layoutStarted)
        lastLayoutElapsedMs = if (layoutElapsed >= 0) { layoutElapsed / 1000000 } else { -1 }
        diagnostics.recordLayoutNanoseconds(layoutElapsed)
        lastNativeMeasurementElapsedMs = textMeasurer.measurementPassNativeElapsedMs()
        lastNativeMeasurementCallCount = textMeasurer.measurementPassNativeCallCount()
        this.endOwnerTracePhase(63u32, layoutSpan)
        // Scalar markers carry observed values in span, never an owner
        // request or window-generation identity. Unknown stays Max.
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 69u32, if (lastNativeMeasurementCallCount >= 0) {
                UInt64(lastNativeMeasurementCallCount)
            } else { UInt64.Max })
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 70u32, if (lastNativeMeasurementElapsedMs >= 0) {
                UInt64(lastNativeMeasurementElapsedMs)
            } else { UInt64.Max })
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 91u32, UInt64(textMeasurer.measurementPassCacheHitCount()))
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 92u32, UInt64(textMeasurer.measurementPassCacheEvictionCount()))
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), 0u64,
            0u64, UInt64.Max, 93u32, UInt64(textMeasurer.measurementCacheEntryCount()))
        return layoutElapsed
    }

    private func staticLayoutSelectionBasis(): ?CjguiTextSelectionTicket {
        if (let Some(session) <- ownedTextSession) { return Some(session.freezeSelectionTicket()) }
        return None
    }

    private func staticLayoutSelectionMatches(ticket: ?CjguiTextSelectionTicket): Bool {
        if (let Some(frozen) <- ticket) {
            return if (let Some(session) <- ownedTextSession) { session.selectionTicketMatches(frozen) } else { false }
        }
        return ownedTextSession.isNone()
    }

    private func preparedSelectionAndViewportBasisMatches(candidate: CjguiComposableUiPreparedCandidate,
        pendingWheels!: ?Iterable<CjguiWheelViewportRequest> = None): Bool {
        if (let Some(ticket) <- candidate.selectionBasis) {
            if (!staticLayoutSelectionMatches(Some(ticket))) { return false }
        }
        return viewState.preparedViewportBasisMatches(candidate, pendingWheels)
    }

    private func canRetainPreparationForFrameworkWheel(event: InternalRendererPumpResult,
        requests: Iterable<CjguiWheelViewportRequest>): Bool {
        if (event.eventKind != 30u32 || event.gestureEpoch != 0u64 || layoutPreparation.staticLayout().isSome()) { return false }
        let candidate = match (preparation.nativeCandidate()) { case Some(value) => value; case None => return false }
        if (candidate.session != sessionToken || candidate.previousScene.version != nativeInputScene.version ||
            !this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, controller.uiSceneVersion()) ||
            candidate.businessOwnerRevision != currentBusinessOwnerRevision() ||
            candidate.viewportDemandEpoch != refreshRequestEpoch || candidate.bindingEpoch != textSessionBindingEpoch ||
            candidate.focus != (focusedNodeId, focusedResourceId, focusedNodeKind) ||
            (ownedTextSession.isSome() && candidate.selectionBasis.isNone()) ||
            !preparedSelectionAndViewportBasisMatches(candidate, pendingWheels: Some(requests)) || !staticLayoutMovementIdle() ||
            (candidate.packet.ready && !preparedPreserveBasisStillMatches(candidate))) { return false }
        let wheel = cjguiParseWheelDelta(internalRendererFormEventText(sessionToken))
        if (wheel.isNone()) { return false }
        let node = scrollState.resolveAcceptedWheelTarget(event, true, nativeInputScene, sceneWriteTraceEnabled)
        if (node.nodeId != Int64(event.nodeId)) { return false }
        if (let Some(consumer) <- (controller as CjguiComposableUiWheelDeltaConsumer)) {
            if (consumer.consumesWheelDelta(node)) { return false }
        }
        if (let Some(viewport) <- node.scrollViewport) {
            if (viewport.ownerWindowToken() != instanceToken) { return false }
            for (basis in candidate.viewportDemandBases) {
                if (basis.viewport.viewStateIdentity() == viewport.viewStateIdentity()) { return true }
            }
        }
        return false
    }

    private func staticLayoutMovementIdle(): Bool {
        return !animationDriver.hasActive() && !animationDriver.hasPendingPresentation() &&
            interactionPaint.rebaseCount() == 0 && !hasActiveWindowActivities()
    }

    // A conservative lower bound on actual emitted nodes. Ordinary containers
    // emit every child; scroll emits only its first content child. Dynamic rows,
    // tabs, splits and layer hosts retain their canonical final capacity gate.
    // This probe never materializes rows or performs a text measurement.

    private func canPrepareStaticLayout(root: CjguiComposableUiNode): Bool {
        return layoutPreparation.canPrepare(root, instanceToken, ownedTextSession,
            { => this.staticLayoutMovementIdle() }, { reason, node, depth, nodes, bytes =>
                println(
                    "CJGUI_STATIC_LAYOUT_ADMISSION_REFUSED session=${sessionToken} " +
                        "turn=${ownerTraceTurnIdentity()} scene=${nativeInputScene.version} reason=${reason} " +
                        "node=${node} depth=${depth} nodes=${nodes} bytes=${bytes} " +
                        "animation=${animationDriver.hasActive()} presentation=${animationDriver.hasPendingPresentation()} " +
                        "origin_rebases=${interactionPaint.rebaseCount()} activities=${hasActiveWindowActivities()} " +
                        "capacity=16 first_for_reason=true")
            })
    }

    private func currentPreparationDependency(): ?Int64 {
        return match (controller as CjguiComposableUiPreparationDependencyProvider) {
            case Some(value) => Some(value.uiPreparationDependencyVersion()); case None => None
        }
    }

    private func preparationDeclarationMatches(declared: Int64, dependency: ?Int64, current: Int64): Bool {
        return cjguiRetainedPreparationDeclarationMatches(declared, current, dependency,
            this.currentPreparationDependency())
    }

    private func staticLayoutBasisMatches(candidate: CjguiComposableUiStaticLayoutPreparation,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): Bool {
        if (candidate.session != sessionToken || candidate.previousNativeSceneVersion != nativeInputScene.version ||
            !this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion) ||
            candidate.businessOwnerRevision != currentBusinessOwnerRevision() ||
            candidate.requestEpoch != refreshRequestEpoch || candidate.bindingEpoch != textSessionBindingEpoch ||
            candidate.focus != (focusedNodeId, focusedResourceId, focusedNodeKind) ||
            candidate.viewport.resizeVersion != viewport.resizeVersion ||
            candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion ||
            !staticLayoutSelectionMatches(candidate.selection) || !staticLayoutMovementIdle() ||
            !candidate.frozenRoot.preparedLayoutInputsMatch()) { return false }
        for (basis in candidate.viewports) {
            if (basis.viewport.requestGeneration() != basis.generation || basis.viewport.offset() != basis.offset ||
                (basis.viewport.ownerWindowToken() != instanceToken &&
                    !(basis.viewport.ownerWindowToken() == 0 && CjguiCandidateViewportReservations.matches(
                        basis.viewport.viewStateIdentity(), instanceToken)))) { return false }
        }
        return true
    }

    private func staticLayoutBasisChangeReason(candidate: CjguiComposableUiStaticLayoutPreparation,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): String {
        if (candidate.session != sessionToken) { return "session" }
        if (candidate.previousNativeSceneVersion != nativeInputScene.version) { return "accepted_scene" }
        if (!this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion)) {
            return if (candidate.preparationDependency.isSome() || this.currentPreparationDependency().isSome()) {
                "preparation_dependency"
            } else { "declared_version" }
        }
        if (candidate.businessOwnerRevision != currentBusinessOwnerRevision()) { return "owner_revision" }
        if (candidate.requestEpoch != refreshRequestEpoch) { return "request_epoch" }
        if (candidate.bindingEpoch != textSessionBindingEpoch) { return "binding_epoch" }
        if (candidate.focus != (focusedNodeId, focusedResourceId, focusedNodeKind)) { return "focus" }
        if (candidate.viewport.resizeVersion != viewport.resizeVersion) { return "resize" }
        if (candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion) { return "resource_completion" }
        if (!staticLayoutSelectionMatches(candidate.selection)) { return "source_selection" }
        if (!staticLayoutMovementIdle()) { return "movement" }
        for (basis in candidate.viewports) {
            if (basis.viewport.requestGeneration() != basis.generation) { return "viewport_request" }
            if (basis.viewport.offset() != basis.offset) { return "viewport_offset" }
            if (basis.viewport.ownerWindowToken() != instanceToken &&
                !(basis.viewport.ownerWindowToken() == 0 && CjguiCandidateViewportReservations.matches(
                    basis.viewport.viewStateIdentity(), instanceToken))) { return "viewport_owner" }
        }
        return "unclassified_basis"
    }

    private func preparedCandidateBasisChangeReason(candidate: CjguiComposableUiPreparedCandidate,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): String {
        if (candidate.session != sessionToken) { return "session" }
        if (candidate.previousScene.version != nativeInputScene.version) { return "accepted_scene" }
        if (!this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion)) {
            return if (candidate.preparationDependency.isSome() || this.currentPreparationDependency().isSome()) {
                "preparation_dependency"
            } else { "declared_version" }
        }
        if (candidate.businessOwnerRevision != currentBusinessOwnerRevision()) { return "owner_revision" }
        if (candidate.requestEpoch != refreshRequestEpoch && candidate.viewportDemandEpoch != refreshRequestEpoch) { return "request_epoch" }
        if (candidate.bindingEpoch != textSessionBindingEpoch) { return "binding_epoch" }
        if (candidate.focus != (focusedNodeId, focusedResourceId, focusedNodeKind)) { return "focus" }
        if (candidate.viewport.resizeVersion != viewport.resizeVersion) { return "resize" }
        if (candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion) { return "resource_completion" }
        if (!preparedSelectionAndViewportBasisMatches(candidate)) { return "selection_or_viewport" }
        return "unclassified_basis"
    }

    private func advanceStaticLayoutPreparation(candidate: CjguiComposableUiStaticLayoutPreparation): Bool {
        recordCandidateLifecycle("retain", "layout_preparation")
        let budget = match (ownerTurnBudget) { case Some(value) => value; case None => return false }
        if (!candidate.claimTurn(budget, servicingSharedWaitTail)) { return false }
        let trace = cjguiOwnerTraceRecord(3u32, sessionToken, ownerTraceTurnIdentity(), candidate.attemptId,
            0u64, UInt64.Max, 94u32, 0u64)
        try {
            if (!candidate.advanceLayout(layoutPreparation, budget, textMeasurer, identityRegistry, viewState,
                { => this.ownerBudgetAdmits(10000, "layout_advance") },
                { => (diagnosticTimerStart(), this.beginOwnerTracePhase(63u32)) },
                { started, span => this.recordLayoutMeasurementSlice(started, span) },
                { elapsed: Int64, attempt: UInt64, pins: UInt64, keyBytes: UInt64 =>
                    diagnostics.recordLayoutNanoseconds(elapsed)
                    let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), attempt,
                        0u64, UInt64.Max, 95u32, pins)
                    let _ = cjguiOwnerTraceRecord(21u32, sessionToken, ownerTraceTurnIdentity(), attempt,
                        0u64, UInt64.Max, 96u32, keyBytes)
                })) { return false }
            // Completed geometry is kept as Ready. A fresh full allowance is
            // still needed for command/paint/packet and semantic acceptance.
            if (!ownerBudgetAdmits(10000, "layout_finish")) {
                budget.needsReadyContinuation()
                return false
            }
            if (!staticLayoutBasisMatches(candidate, candidate.viewport, controller.uiSceneVersion())) {
                cancelPreparedCandidate("static_layout_finish_basis_changed")
                return false
            }
            let (root, result) = candidate.readyLayout()
            let issue = identityRegistry.replaceCandidateRoot(root)
            if (issue.size > 0) { throw CjguiLayoutPreparationFailure(issue) }
            lastLayoutElapsedMs = if (candidate.totalLayoutNanoseconds() >= 0) { candidate.totalLayoutNanoseconds() / 1000000 } else { -1 }
            diagnostics.recordLayoutNanoseconds(candidate.totalLayoutNanoseconds())
            lastNativeMeasurementCallCount = candidate.totalNativeCallCount()
            lastNativeMeasurementElapsedMs = candidate.totalNativeMeasurementMs()
            // Transfer once to the existing complete-layout/native path.
            // That path owns commit/rollback from this point onward.
            // Text measurements are scalar geometry for this exact font
            // environment. A valid solve can keep them for the next prepare
            // while scene publication remains owned by the transaction below.
            layoutPreparation.retire(candidate, Some(budget), remember: result.scene.isValid())
            return finishProjectionLayout(root, result, candidate.participant, candidate.viewport,
                candidate.declaredVersion, candidate.businessOwnerRevision, candidate.candidateVersion,
                candidate.backgroundToken, candidate.backgroundScheme, frozenCommands: Some(candidate.commands),
                selectionPaint: candidate.selectionPaint, candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
                preparationDependency: candidate.preparationDependency)
        } catch (failure: CjguiLayoutPreparationFailure) {
            cancelPreparedCandidate("static_layout_failed")
            startupPhase = failure.message
            lastReportedSceneRejection = failure.message
            getStdOut().writeln("CJGUI_STATIC_LAYOUT_REFUSED stage=preparation reason=${failure.message}")
            return noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        } catch (_: Exception) {
            cancelPreparedCandidate("static_layout_exception")
            getStdOut().writeln("CJGUI_STATIC_LAYOUT_REFUSED stage=exception")
            return noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        } finally {
            let _ = cjguiOwnerTraceRecord(4u32, sessionToken, ownerTraceTurnIdentity(), candidate.attemptId,
                0u64, UInt64.Max, 94u32, trace)
        }
    }

    private func syncProjection(viewport: InternalRendererViewportResult, declaredVersion: Int64): Bool {
        if (activationPrefixPending()) { return false }
        let phaseStarted = this.ownerPhaseStarted()
        let projectionSpan = this.beginOwnerTracePhase(4u32)
        // A participant prepares only a Cangjie candidate. It is deliberately
        // opened before buildUi, then either promoted with the accepted native
        // scene or rolled back on every early return below.
        let participant = controller as CjguiComposableUiSceneRefreshParticipant
        let frozenRequestEpoch = refreshRequestEpoch
        let frozenBindingEpoch = textSessionBindingEpoch
        let frozenPreparationDependency = this.currentPreparationDependency()
        let frozenFocus = (focusedNodeId, focusedResourceId, focusedNodeKind)
        let frozenSelection = staticLayoutSelectionBasis()
        // Reset at the exact real-refresh boundary. Unreached phases retain
        // -1 on a rejection rather than borrowing a prior successful pass.
        diagnostics.resetTiming()
        // R6: a layout diagnostic belongs to ONE candidate attempt. Clearing it
        // at the attempt boundary keeps the published diagnostic tied to the
        // CURRENT failure: a candidate that dies before layout (participant
        // preparation, ownership, capacity) has no layout diagnostic at all and
        // must not re-report the previous attempt's clip chain as its cause.
        lastCandidateLayoutDiagnosticValue = ""
        beginWorkloadAttempt()
        // A resize generation also advances for a same-point backing-scale
        // transition. AppKit text metrics may legitimately differ while the
        // logical bounds remain equal, so no per-session entry crosses it.
        if (viewport.resizeVersion != lastViewportResizeVersion) {
            layoutPreparation.resetCache()
        }
        textMeasurer.useMeasurementEnvironment(viewport.resizeVersion)
        // `Exception` is a recoverable language-level failure, distinct from
        // fatal runtime errors.  A controller can legitimately reject a
        // malformed candidate this way; it must not strand a registry
        // transaction merely because buildUi or a participant hook unwound.
        // We intentionally do not catch `Error`/fatal failures here.
        // This becomes true at the first irreversible accepted-state write.
        // Usually that is after native present and the Cangjie input snapshot;
        // a semantic-only refresh has no native present, but updating its
        // Cangjie containment/command projection is equally irreversible.
        // A later callback failure cannot truthfully be reported as a failed
        // candidate, because one of those accepted views is already live.
        var acceptedCandidate = false
        interactionPaint.openRebaseCandidate(viewport.resizeVersion)
        try {
            if (let Some(value) <- participant) {
                startupPhase = "participant_begin"
                let began = value.beginSceneRefresh()
                if (!began) {
                    return noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                }
            }
            startupPhase = "identity_begin"
            let identityBegan = identityRegistry.beginCandidate()
            if (!identityBegan) {
                if (let Some(value) <- participant) {
                    value.rollbackSceneRefresh(identityRegistry.lastIssue())
                }
                identityRegistry.rollbackCandidate()
                return noteIdentityRefreshFailure(identityRegistry.lastIssue())
            }
            let buildStarted = diagnosticTimerStart()
            let buildSpan = this.beginOwnerTracePhase(60u32)
            startupPhase = "controller_build"
            let ownerRevisionBeforeBuild = currentBusinessOwnerRevision()
            let selectionPaint = cjguiPreviewPaintCompletion(selectionPaintPublication)
            let declaredRoot = controller.buildUi()
            let candidateSelection: ?CjguiCandidateSelectionDeclaration =
                if (let Some(provider) <- (controller as CjguiComposableUiCandidateSelectionProvider)) {
                    Some(CjguiCandidateSelectionDeclaration(provider.candidateSelectionProjection()))
                } else { None }
            this.endOwnerTracePhase(60u32, buildSpan)
            let buildTimingSpan = this.beginOwnerTracePhase(86u32)
            let buildElapsed = diagnosticElapsedNanoseconds(buildStarted)
            lastBuildElapsedMs = if (buildElapsed >= 0) { buildElapsed / 1000000 } else { -1 }
            diagnostics.recordBuildNanoseconds(buildElapsed)
            buildPassCount += 1
            this.endOwnerTracePhase(86u32, buildTimingSpan)
            // 手写非法效果：与生成侧一致，在接受 scene 前拒绝整个候选（具名
            // reason + 声明路径），而不是静默丢弃效果后接受一个被改写的样式。
            let effectSpan = this.beginOwnerTracePhase(87u32)
            let effectRejection = candidateEffectRejection(declaredRoot)
            this.endOwnerTracePhase(87u32, effectSpan)
            if (let Some(rejection) <- effectRejection) {
                return noteEffectCandidateFailure(rejection, participant)
            }
            let identityResolutionStarted = diagnosticTimerStart()
            let identitySpan = this.beginOwnerTracePhase(61u32)
            startupPhase = "identity_resolve"
            let identityIssue = identityRegistry.resolveCandidate(declaredRoot)
            this.endOwnerTracePhase(61u32, identitySpan)
            diagnostics.recordIdentityResolutionNanoseconds(diagnosticElapsedNanoseconds(identityResolutionStarted))
            if (identityIssue.size > 0) {
                if (let Some(value) <- participant) {
                    value.rollbackSceneRefresh(identityIssue)
                }
                identityRegistry.rollbackCandidate()
                return noteIdentityRefreshFailure(identityIssue)
            }
            // Scoped resolution intentionally writes numeric IDs so a
            // participant can derive its ordinary command bindings from the
            // declaration it supplied. The rendered candidate is then a deep
            // Cangjie snapshot: another window may reuse that declaration but
            // cannot mutate this window's accepted projection or virtual rows.
            let candidateCloneStarted = diagnosticTimerStart()
            let cloneSpan = this.beginOwnerTracePhase(62u32)
            startupPhase = "candidate_clone"
            let root = declaredRoot.cloneForWindowCandidate()
            this.settleModalExitFromRoot(root)
            let selectionObservation = freezeCandidateSelectionObservation(root)
            this.endOwnerTracePhase(62u32, cloneSpan)
            traceTabsCandidateTree(root)
            // Shared MUTABLE view objects (scroll viewport, split size, active tab
            // page) belong to ONE window. A declaration that hands the same object
            // to a second window is refused deterministically HERE, instead of
            // letting either window move the other's accepted geometry. Ownership
            // is only VALIDATED here and published with the accepted scene, so a
            // candidate that fails later leaves nothing claimed.
            startupPhase = "view_state_ownership"
            let ownershipIssue = viewState.validateCandidateViewStateOwnership(root)
            if (ownershipIssue.size > 0) {
                viewState.discardStagedViewStateOwnership()
                if (let Some(value) <- participant) {
                    value.rollbackSceneRefresh(ownershipIssue)
                }
                identityRegistry.rollbackCandidate()
                return noteIdentityRefreshFailure(ownershipIssue)
            }
            startupPhase = "identity_replace_root"
            let candidateRootIssue = identityRegistry.replaceCandidateRoot(root)
            diagnostics.recordCandidateCloneNanoseconds(diagnosticElapsedNanoseconds(candidateCloneStarted))
            if (candidateRootIssue.size > 0) {
                if (let Some(value) <- participant) {
                    value.rollbackSceneRefresh(candidateRootIssue)
                }
                identityRegistry.rollbackCandidate()
                return noteIdentityRefreshFailure(candidateRootIssue)
            }
            if (let Some(value) <- participant) {
                let participantPreparationStarted = diagnosticTimerStart()
                startupPhase = "participant_prepare"
                let prepared = value.prepareSceneRefresh()
                diagnostics.recordParticipantPreparationNanoseconds(diagnosticElapsedNanoseconds(participantPreparationStarted))
                if (!prepared) {
                    return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                }
            } else {
                diagnostics.recordParticipantPreparationNanoseconds(if (diagnostics.timingEnabled()) { 0 } else { -1 })
            }
            let emittedMinimum = ArrayList<Int64>([0])
            layoutPreparation.collectKnownEmittedNodeMinimum(root, 0, emittedMinimum)
            if (emittedMinimum[0] > 1024) {
                // Reject this already impossible candidate at the common
                // participant/registry rollback seam, before any cold layout.
                // The final actual scene/paint node ceiling remains unchanged.
                startupPhase = "scene_node_capacity"
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "scene_node_count_invalid")
            }
            interactionPaint.closeRebaseCandidate()
            var candidateWindowBackgroundToken = CjguiWindowBackgroundPolicy.OPAQUE
            if (let Some(backgroundProvider) <- (controller as CjguiComposableUiWindowBackgroundProvider)) {
                candidateWindowBackgroundToken = backgroundProvider.candidateWindowBackground()
            }
            if (!CjguiWindowBackgroundPolicy.isValidToken(candidateWindowBackgroundToken)) {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "window_background_invalid")
            }
            // The host offered its effective scheme before this scene was
            // built. Freeze it with the candidate so a later host change
            // cannot restyle a pending native ticket.
            let candidateWindowBackgroundColorScheme = if (deliveredPlatformColorSchemeToken ==
                CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_LIGHT) { 1u32 } else { 2u32 }
            let candidateVersion = if (nextProjectionVersion <= 0) {
                1
            } else {
                nextProjectionVersion + 1
            }
            let scrollLayout: ?(Int64, Int64) = match (participant) {
                case Some(value) => value.candidateScrollContentLayout()
                case None => None
            }
            if (let Some(budget) <- ownerTurnBudget) {
                if (budget.isActive() && canPrepareStaticLayout(root)) {
                    if (!this.preparationDeclarationMatches(declaredVersion, frozenPreparationDependency, controller.uiSceneVersion()) ||
                        ownerRevisionBeforeBuild != currentBusinessOwnerRevision() ||
                        frozenRequestEpoch != refreshRequestEpoch || frozenBindingEpoch != textSessionBindingEpoch ||
                        frozenFocus != (focusedNodeId, focusedResourceId, focusedNodeKind) ||
                        !staticLayoutSelectionMatches(frozenSelection)) {
                        return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                            reason: "static_layout_build_basis_changed")
                    }
                    // Freeze business callbacks and mutable view inputs once.
                    // Subsequent slices clone only these candidate-owned values.
                    cjguiFreezePreparedLayoutInputs(root, Int64(viewport.width), Int64(viewport.height), identityRegistry)
                    let frozenCommands = ArrayList<CjguiComposableUiCommand>()
                    if (let Some(value) <- participant) {
                        for (command in value.candidateSceneCommands()) { frozenCommands.add(command) }
                    } else {
                        for (commandIndex in 0..commandState.acceptedCount()) {
                            let binding = commandState.acceptedAt(commandIndex)
                            frozenCommands.add(binding.declaration) }
                    }
                    if (frozenCommands.size > 1024 || !budget.retainPreparedOwner(sessionToken)) {
                        return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                            reason: "static_layout_preparation_capacity")
                    }
                    let viewportBases = ArrayList<CjguiStaticLayoutViewportBasis>()
                    viewState.collectStaticLayoutViewportBases(root, viewportBases)
                    let candidate = CjguiComposableUiStaticLayoutPreparation(participant, root,
                        nativeInputScene.version, declaredVersion, ownerRevisionBeforeBuild, viewport,
                        candidateVersion, candidateWindowBackgroundToken, candidateWindowBackgroundColorScheme,
                        frozenCommands, frozenRequestEpoch, sessionToken, frozenBindingEpoch, frozenFocus,
                        frozenSelection, viewportBases, CjguiPreparedStaticTextMeasurer(textMeasurer, budget),
                        selectionPaint: selectionPaint, candidateSelection: candidateSelection, selectionObservation: selectionObservation,
                        preparationDependency: frozenPreparationDependency, scrollLayout: scrollLayout)
                    layoutPreparation.retainStaticLayout(candidate)
                    recordCandidateLifecycle("create", "layout_preparation")
                    pendingRefreshReason = "refresh_preparing_measurements"
                    refreshRequested = true
                    return advanceStaticLayoutPreparation(candidate)
                }
            }
            let layoutStarted = diagnosticTimerStart()
            let layoutSpan = this.beginOwnerTracePhase(63u32)
            startupPhase = "layout"
            textMeasurer.beginMeasurementPass()
            // S1（Astra P4 顺序）：run 安装移到 configure 之后、stage 之前——
            // 「configure 之前预装给下一候选」与「候选期间声明」在 native 接缝
            // 上不可区分，是跨候选泄漏的根源。安装仍在本帧 raster 之前。
            let layoutResult = layoutPreparation.measureScene(root, viewport, candidateVersion,
                textMeasurer, identityRegistry, scrollLayout)
            recordLayoutMeasurementSlice(layoutStarted, layoutSpan)
            return finishProjectionLayout(root, layoutResult, participant, viewport, declaredVersion,
                ownerRevisionBeforeBuild, candidateVersion, candidateWindowBackgroundToken,
                candidateWindowBackgroundColorScheme, selectionPaint: selectionPaint,
                candidateSelection: candidateSelection, selectionObservation: selectionObservation, preparationDependency: frozenPreparationDependency)
        } catch (e: Exception) {
            let _ = e
            if (acceptedCandidate) {
                // Do not invoke participant rollback after native present or
                // a semantic-only Cangjie acceptance. The only honest
                // recovery boundary is a terminal close; reopening starts a
                // new transaction from durable application state.
                lastNativeFailure = "accepted_post_commit_exception"
                close()
                return false
            }
            // The participant API is Cangjie-only bookkeeping. Its rollback
            // implementation is required to be total/idempotent so an
            // ordinary controller exception can return to the accepted scene
            // and one later explicit retry may begin a fresh candidate.
            if (let Some(value) <- participant) {
                value.rollbackSceneRefresh("candidate_exception_after_${startupPhase}")
            }
            identityRegistry.rollbackCandidate()
            startupPhase = "candidate_exception_after_${startupPhase}"
            return noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        } finally {
            interactionPaint.closeRebaseCandidate()
            this.endOwnerTracePhase(4u32, projectionSpan)
            this.traceOwnerPhase("sync_projection", phaseStarted)
        }
    }

    private func finishProjectionLayout(root: CjguiComposableUiNode,
        layoutResult: CjguiComposableUiLayoutResult,
        participant: ?CjguiComposableUiSceneRefreshParticipant, viewport: InternalRendererViewportResult,
        declaredVersion: Int64, ownerRevisionBeforeBuild: Int64, candidateVersion: Int64,
        candidateWindowBackgroundToken: String, candidateWindowBackgroundColorScheme: UInt32,
        frozenCommands!: ?ArrayList<CjguiComposableUiCommand> = None,
        selectionPaint!: ?CjguiInstalledSelectionCompletion = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        preparationDependency!: ?Int64 = None): Bool {
        var acceptedCandidate = false
        try {
            let scene = layoutResult.scene
            traceTabsCandidateScene("layout", scene)
            // Candidate viewport facts belong to THIS attempt until the scene is
            // accepted (or rejected) below.
            viewState.stageLayoutFacts(layoutResult.viewports, layoutResult.splitTracks)
            lastLayoutReuseHitCount = layoutResult.metrics.subtreeReuseHitCount
            lastLayoutReuseMissCount = layoutResult.metrics.subtreeReuseMissCount
            lastLayoutReuseRevalidationNodeCount = layoutResult.metrics.subtreeReuseRevalidationNodeCount
            lastLayoutReuseReplayedNodeCount = layoutResult.metrics.subtreeReuseReplayedNodeCount
            lastLayoutReuseEntryCount = layoutResult.metrics.subtreeReuseEntryCount
            lastNativeStageAndSubmitElapsedMs = 0
            layoutPassCount += 1
            if (!scene.isValid()) {
                lastCandidateLayoutDiagnosticValue = scene.layoutDiagnostic()
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: if (scene.layoutError().size > 0) {
                        scene.layoutError()
                    } else {
                        "invalid_scene"
                    })
            }
            lastCandidateLayoutDiagnosticValue = ""
            let selectionBackgroundVersion = if (scene.hasSelectionBackground) {
                internalRendererSelectionBackgroundVersion()
            } else { 0u32 }
            if ((scene.hasSelectionBackground && selectionBackgroundVersion != 1u32 &&
                selectionBackgroundVersion != 2u32) ||
                (scene.hasPlatformSelectionBackground && selectionBackgroundVersion != 2u32)) {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED,
                    reason: "selection_background_backend_unsupported")
            }
            let candidateModal = if (let Some(layer) <- cjguiTopModalFocusLayer(root)) { layer.layerId() } else { "" }
            let paintScene = sceneWithResolvedInteractionPaint(scene, candidateModalLayerId: Some(candidateModal))
            traceTabsCandidateScene("paint", paintScene)
            if (!interactionPaint.positionTargetGeometryAllowedInScene(scene, animationDriver,
                "", None, false, originRebased: true) || !paintScene.isValid()) {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "invalid_target_geometry")
            }
            // Do not let deterministic fallback geometry look like a successful
            // production AppKit projection. The previous committed scene remains
            // live because no native staging call has occurred yet.
            startupPhase = "text_measurement"
            if (textMeasurer.measurementStatus() != CJGUI_INTERNAL_RENDERER_OK) {
                return rejectParticipantCandidate(participant, textMeasurer.measurementStatus())
            }
            let nodes = paintScene.nodes()
            diagnostics.recordCandidateNodeCount(nodes.size)
            if (nodes.size == 0 || nodes.size > 1024) {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "scene_node_count_invalid")
            }
            // The command menu and native scene must use one compact mapping:
            // AppKit can gate equal shortcuts by the same focus domain which
            // the Cangjie input route revalidates after FIFO delivery.
            let inputScopes = nativeInputScopesFor(paintScene)
            // Virtual rows are built during the canonical layout pass, so
            // their scoped declarations join this candidate before, never
            // after, the one irreversible prepare/commit boundary.
            let identityCandidatePrepareStarted = diagnosticTimerStart()
            startupPhase = "identity_prepare"
            let identityCandidatePrepared = identityRegistry.prepareCandidate()
            diagnostics.recordIdentityCandidatePrepareNanoseconds(diagnosticElapsedNanoseconds(identityCandidatePrepareStarted))
            if (!identityCandidatePrepared) {
                let dynamicIssue = identityRegistry.lastIssue()
                if (let Some(value) <- participant) {
                    value.rollbackSceneRefresh(dynamicIssue)
                }
                identityRegistry.rollbackCandidate()
                return noteIdentityRefreshFailure(dynamicIssue)
            }
            let commandBindingStarted = diagnosticTimerStart()
            startupPhase = "command_bindings"
            let candidateCommands = ArrayList<CjguiComposableUiCommand>()
            if (let Some(frozen) <- frozenCommands) {
                for (command in frozen) { candidateCommands.add(command) }
                if (!commandsValidForCandidateScene(candidateCommands, scene)) {
                    return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                        reason: "candidate_commands_invalid")
                }
            } else if (let Some(value) <- participant) {
                for (command in value.candidateSceneCommands()) {
                    candidateCommands.add(command)
                }
                if (!commandsValidForCandidateScene(candidateCommands, scene)) {
                    diagnostics.recordCommandBindingNanoseconds(diagnosticElapsedNanoseconds(commandBindingStarted))
                    return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                        reason: "candidate_commands_invalid")
                }
            } else {
                for (commandIndex in 0..commandState.acceptedCount()) {
                    let binding = commandState.acceptedAt(commandIndex)

                    candidateCommands.add(binding.declaration)
                }
            }
            diagnostics.recordCommandBindingNanoseconds(diagnosticElapsedNanoseconds(commandBindingStarted))
            this.rememberModalReturnPosition(root)
            startupPhase = "data_transfer_bindings"
            let candidateDataTransferBindings = if (let Some(bindings) <- dataTransferBindingsFor(paintScene)) {
                bindings
            } else {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                    reason: "data_transfer_bindings_invalid")
            }
            let candidateBusinessOwnerRevision = if (ownerRevisionBeforeBuild == currentBusinessOwnerRevision()) {
                ownerRevisionBeforeBuild
            } else {
                -1
            }
            // `refresh()` is deliberately conservative for compatibility. Once a
            // real invalidation reaches this point, compare the resolved scene as
            // the correctness gate: a Cangjie UI revision may describe an
            // hierarchy-only change that does not require a native resubmission.
            // Equal output keeps the prior native input snapshot intact.
            // Image completion is invisible in the controller's structural scene:
            // the path/id/version are unchanged while native now owns a texture.
            // Treat that completion epoch as a real refresh invalidation so a
            // loading placeholder cannot remain permanently accepted.
            let resourceCompletionChanged = viewport.resourceCompletionVersion != lastResourceCompletionVersion
            // A same-point backing-scale transition leaves Cangjie's logical
            // scene equal but changes the native drawable and scale-keyed derived
            // text resources. It shares the resize revision with ordinary size
            // changes, so it must reach configure/present rather than publish a
            // semantic-only refresh with former-scale textures still accepted.
            let geometryChanged = viewport.resizeVersion != lastViewportResizeVersion
            let sameSceneComparisonStarted = diagnosticTimerStart()
            let matchesRenderedScene = sameRenderedScene(paintScene)
            diagnostics.recordSameSceneComparisonNanoseconds(diagnosticElapsedNanoseconds(sameSceneComparisonStarted))
            let candidateSelectionMatchesAccepted = cjguiSameCandidateSelection(acceptedCandidateSelection,
                candidateSelection) && cjguiSelectionGeometryCanReuse(
                match (acceptedSelectionGeometry) { case Some(value) => Some(value.request); case None => None },
                selectionObservation)
            // Same pixels do not prove the text owner is unchanged. A same-value
            // external write still needs a native generation with hint=0 so its
            // old editing context cannot survive a semantic-only acceptance.
            let ownerRevisionRequiresNativeTextReconcile = focusedNodeId >= 0 &&
                cjguiOwnerRevisionRequiresNativeTextReconcile(
                lastAcceptedBusinessOwnerRevision, candidateBusinessOwnerRevision,
                nativeInputScene.nodeForId(focusedNodeId), focusedNodeId, focusedResourceId, focusedNodeKind)
            let focusedTextBindingRequiresNativeReconcile = focusedNodeId >= 0 &&
                cjguiFocusedTextBindingRequiresNativeReconcile(nativeInputScene.nodeForId(focusedNodeId),
                paintScene.nodeForId(focusedNodeId), focusedNodeId, focusedResourceId, focusedNodeKind)
            // The transfer changed native paint before this owner declaration
            // was published. Even equal declarations need one newer native
            // scene, otherwise non-focus fragments remain suppressed as old
            // selection geometry. Reuse the live receipt; no second selection
            // revision or independent publication state is introduced.
            let selectionRequiresNativePublication = match (textSelectionTransfer.active()) {
                case Some(proof) => proof.active &&
                    proof.candidate.targetSceneVersion == UInt64(nativeInputScene.version) &&
                    proof.receipt.sceneVersion == proof.candidate.targetSceneVersion &&
                    proof.receipt.bindingEpoch == textSessionBindingEpoch &&
                    installedSource.generation() != 0u64 &&
                    installedSource.generation() == proof.candidate.sourceRendererSessionGeneration
                case None => false
            }
            if (!resourceCompletionChanged && !geometryChanged && !windowBackgroundRecoveryRequested &&
                interactionPaint.rebaseCount() == 0 &&
                !viewState.stagedScrollOriginHandoffPending() &&
                matchesRenderedScene && candidateSelectionMatchesAccepted && !ownerRevisionRequiresNativeTextReconcile &&
                !focusedTextBindingRequiresNativeReconcile && !selectionRequiresNativePublication &&
                scrollState.candidateWheelBindingsMatchAccepted(paintScene) &&
                candidateWindowBackgroundToken == acceptedWindowBackgroundToken &&
                candidateWindowBackgroundColorScheme == acceptedWindowBackgroundColorScheme &&
                interactionPaint.stagedInteractionTargetsMatchAccepted(animationDriver) &&
                dataTransferState.matchesAcceptedBindings(candidateDataTransferBindings)) {
                // Transparent non-interactive grouping nodes can change only their
                // containment while leaving every rendered/hit-testable node
                // identical. Their native bounds are not pixels, but their tree
                // still is external context. Publish a new Cangjie projection
                // revision without a redundant Metal submission. Keep
                // nativeInputScene at the last native snapshot: native events
                // still carry that snapshot's version.
                // This branch has no native present, but from here it is about to
                // write accepted Cangjie state and promote the participant's
                // commands.  Mark that real acceptance boundary before either
                // write so an application callback cannot trigger a false
                // rollback of the already-published semantic candidate.
                startupPhase = "semantic_menu"
                traceTabsCandidateScene("semantic_candidate", paintScene)
                if (!replaceNativeCommandMenu(candidateCommands, UInt64(nativeInputScene.version), inputScopes,
                    paintScene, true, candidateBusinessOwnerRevision)) {
                    return rejectParticipantCandidate(participant, lastNativeStatus)
                }
                if (!viewState.canCommitStagedSceneViewports()) {
                    return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                        reason: "scroll_origin_anchor_superseded")
                }
                acceptedCandidate = true
                identityRegistry.commitCandidate()
                flushPendingScopedFocus()
                flushPendingSemanticFocus()
                if (!CjguiComposableUiProjectionComparison.sameComponentTree(renderedRoot, root)) {
                    nextProjectionVersion = candidateVersion
                    renderedRoot = root
                    renderedScene = paintScene
                }
                if (let Some(value) <- participant) {
                    value.commitSceneRefresh()
                }
                commandState.replaceCommandBindings(candidateCommands)
                acceptedCandidateSelection = candidateSelection
                dataTransferState.replaceBindings(candidateDataTransferBindings)
                settleTransferSceneReceipts(candidateDataTransferBindings, renderedScene.version, submittedFrameIndex)
                viewState.publishAcceptedLayout(root, { => pointerInput.retireAcceptedDragViewport() })
                reconcileScrollActivitiesAfterAcceptance()
                acceptedSceneVersion = renderedScene.version
                syncDiagnosticOverlayAfterAcceptance()
                promoteAcceptedAccent()
                reconcileAnimationBindingsAfterAcceptedChange()
                // 2026-09-26(B2):随 accept 一起发布三个几何版本 —— 此前三者恒为 1,
                // 使 declareTextInteraction 的 stale_layout 守卫永不触发;写入后守卫才真正生效
                // (契约 implementation order 3:版本/覆盖不匹配时保留既有具名 pending)。
                geometryContentVersion = declaredVersion
                geometryLayoutVersion = semanticSelectionGeometryVersion(candidateVersion)
                geometryTransformVersion = geometryTransformVersion + 1
                lastControllerSceneVersion = declaredVersion
                lastAcceptedBusinessOwnerRevision = candidateBusinessOwnerRevision
                lastViewportResizeVersion = viewport.resizeVersion
                lastResourceCompletionVersion = viewport.resourceCompletionVersion
                refreshRequested = false
                pendingRefreshReason = "none"
                promoteAcceptedSelectionGeometry(selectionObservation)
                // A semantic-only acceptance still clears a failure recorded by
                // an earlier rejected candidate: leaving it set would tell an
                // external operator that the window is still broken after it
                // recovered.
                lastNativeFailure = "none"
                // There is no native submission in this semantic-only branch,
                // but the Cangjie scene and commands are now accepted. Only this
                // boundary may promote derived layout candidates.
                layoutPreparation.commitPass()
                pointerInput.reconcilePointerCaptureAfterProjection(pointerContext())
                pointerInput.publishMacTextPointerBeginFrame(pointerContext())
                reconcilePressLeaseAfterProjection()
                traceTabsCandidateScene("semantic_accepted", renderedScene)
                lastReportedSceneRejection = ""
                finalizeWorkloadAttempt("accepted")
                return true
            }
            let viewportBases = ArrayList<CjguiStaticLayoutViewportBasis>()
            viewState.collectStaticLayoutViewportBases(root, viewportBases)
            // A closing modal may publish an owner body newer than the bound
            // session. Finish that mirror/selection coordination before the
            // candidate freezes its selection basis, so preparation cannot
            // invalidate the very candidate it is about to submit.
            this.coordinateOwnedModalReturnSelection(root, paintScene)
            let selectionBasis: ?CjguiTextSelectionTicket = if (let Some(session) <- ownedTextSession) {
                if (session.isBound() && !session.hasComposition() && !session.awaitingCalibration()) {
                    Some(session.freezeSelectionTicket())
                } else { None }
            } else { None }
            let candidate = CjguiComposableUiPreparedCandidate(participant, root, paintScene, nativeInputScene,
                declaredVersion, candidateBusinessOwnerRevision, viewport, candidateCommands,
                candidateDataTransferBindings, candidateWindowBackgroundToken,
                candidateWindowBackgroundColorScheme, refreshRequestEpoch, sessionToken,
                textSessionBindingEpoch, (focusedNodeId, focusedResourceId, focusedNodeKind), nodes,
                nativeInputScene.nodes(), inputScopes, selectionBasis, viewportBases, selectionPaint: selectionPaint,
                candidateSelection: candidateSelection, selectionObservation: selectionObservation, preparationDependency: preparationDependency)
            if (inputLinkTraceEnabled && inputLinkTraceRows < 4096u64) {
                this.traceInputLink("candidate_create", "window=${windowSessionIdentity} preparation=${candidate.preparationId} " +
                    "request_epoch=${candidate.requestEpoch} base_scene=${candidate.previousScene.version} " +
                    "target_scene=${candidate.paintScene.version}")
            }
            candidate.modalReturn = this.prepareCandidateModalReturn(root, paintScene, candidate.preparationId)
            if (candidate.modalReturn.isNone() && modalReturns.pendingExit() != 0u64 && cjguiTopModalFocusLayer(root).isNone()) {
                this.terminatePendingModalExit("modal_exit_return_unavailable")
            }
            if (let Some(intent) <- candidate.modalReturn) {
                if (intent.refusal.size > 0) {
                    this.terminateCandidateModalReturn(intent, intent.refusal)
                    return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                        reason: intent.refusal, selectionTransfer: candidate.selectionTransfer)
                }
            }
            if (let Some(budget) <- ownerTurnBudget) {
                if (budget.isActive()) {
                    if (!budget.retainPreparedOwner(sessionToken)) {
                        return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                            reason: "owner_preparation_capacity")
                    }
                    candidate.preparedTurn = budget.turnIdentity()
                    preparation.retainNativeCandidate(candidate)
                    budget.needsReadyContinuation()
                    recordCandidateLifecycle("create", "native_preparation")
                    pendingRefreshReason = "refresh_preparing_resources"
                    // Preparation is demand for a later legal turn, not a failed
                    // present and not permission to freeze the accepted FIFO.
                    refreshRequested = true
                    return false
                }
            }
            return submitPreparedCandidate(candidate)
        } catch (e: Exception) {
            let _ = e
            if (acceptedCandidate) {
                lastNativeFailure = "accepted_post_commit_exception"
                close()
                return false
            }
            if (let Some(value) <- participant) { value.rollbackSceneRefresh("candidate_exception_after_${startupPhase}") }
            identityRegistry.rollbackCandidate()
            startupPhase = "candidate_exception_after_${startupPhase}"
            return noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
    }

    private func cancelPreparedCandidate(reason: String): Unit {
        recordCandidateLifecycle("cancel", reason)
        cjguiOwnerTraceBoundary(sessionToken, 0u64, 169u32, 0u32, 163u32, 0u64, UInt64.Max)
        if (let Some(layout) <- layoutPreparation.staticLayout()) {
            layoutPreparation.retire(layout, ownerTurnBudget)
            interactionPaint.discardStagedAnimationPaint()
            layoutPreparation.discardPass()
            viewState.discardCandidateLayout()
            if (let Some(value) <- layout.participant) { value.rollbackSceneRefresh(reason) }
            identityRegistry.rollbackCandidate()
            finalizeWorkloadAttempt("cancelled")
            refreshRequested = true
        }
        let candidate = match (preparation.nativeCandidate()) {
            case Some(value) => value
            case None => return
        }
        traceFallbackCandidate(12u32, lastNativeStatus, candidate, 0u64)
        // Clear first: a participant rollback may request another refresh.
        preparation.releaseNativeCandidate()
        var nativeCancelled = true
        if (let Some(budget) <- ownerTurnBudget) { budget.releasePreparedOwner(candidate.session) }
        if (candidate.packet.ownedProtocolUsed) {
            // Admission owns a ticket before BEGIN has executed. Withdraw it
            // even when nativeBegun is still false; physical retirement stays
            // ordered on Main behind any already-running owned service.
            cancelNativePreparation(candidate)
        } else if (candidate.packet.nativeBegun) {
            let cancelStatus = internalRendererCancelComposablePreparation(candidate.session,
                candidate.preparationId)
            if (cancelStatus != CJGUI_INTERNAL_RENDERER_OK) {
                nativeCancelled = false
                lastNativeStatus = cancelStatus
                startupPhase = "prepare_cancel_native_${reason}"
            }
            candidate.packet.retireNativeAdmission()
        }
        // A candidate that yielded mid-transfer still owns a staged native
        // generation even though it was never presented. Discard it here so a
        // later owner turn cannot append to invalidated work.
        if (candidate.sceneBatchConfigured && !candidate.nativeStaged &&
            sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && isWindowOpen) {
            let discardStatus = internalRendererDiscardComposableSceneCandidate(candidate.session)
            if (discardStatus != CJGUI_INTERNAL_RENDERER_OK) {
                nativeCancelled = false
                lastNativeStatus = discardStatus
                startupPhase = "scene_batch_cancel_${reason}"
                recordCandidateLifecycle("cancel", "scene_batch_discard_failed", failure: true)
            }
        }
        // Owned retirement also releases a promoted/staged drawable proof on
        // Main. Do not follow it with a second synchronous cancellation.
        if (candidate.nativeStaged && !candidate.packet.ownedProtocolUsed) {
            let drawableCancel = internalRendererCancelComposableDrawable(candidate.session,
                candidate.preparationId)
            if (drawableCancel != CJGUI_INTERNAL_RENDERER_OK) {
                nativeCancelled = false
                lastNativeStatus = drawableCancel
                startupPhase = "drawable_cancel_${reason}"
                recordCandidateLifecycle("cancel", "drawable_cancel_failed", failure: true)
            }
        }
        if (let Some(intent) <- candidate.modalReturn) {
            // Accepted input invalidates only this unsubmitted carrier. Keep
            // the logical request, original range and ticket if still current;
            // the next prepare revalidates them against its own scene.
            if (!(reason == "accepted_input" && nativeCancelled &&
                this.candidateModalReturnIsCurrent(intent))) {
                this.terminateCandidateModalReturn(intent, "candidate_cancelled_${reason}")
            }
        }
        interactionPaint.discardStagedAnimationPaint()
        layoutPreparation.discardPass()
        viewState.discardCandidateLayout()
        if (let Some(value) <- candidate.selectionTransfer) { let _ = this.finishSelectionTransferAbort(value.context.candidate.transferId) }
        if (let Some(value) <- candidate.participant) { value.rollbackSceneRefresh(reason) }
        identityRegistry.rollbackCandidate()
        finalizeWorkloadAttempt("cancelled")
        refreshRequested = true
        pendingRefreshReason = "none"
        this.traceOwnerPhase("prepare_cancel_${reason}", this.ownerPhaseStarted())
    }

    // The packet has already left preparation.nativeCandidate() when native promotion
    // checks its actual source for the final time. A changed selection/body is
    // a supersession: keep the prior accepted scene and the new input, retire
    // only this packet, then build again from the current owner state.
    private func cancelSubmittedPreparedCandidate(candidate: CjguiComposableUiPreparedCandidate,
        reason: String): Bool {
        if (preparationHandoffTraceEnabled) {
            let reasonCode = if (reason == "drawable_basis_superseded") { 1u64 }
                else if (reason == "native_source_superseded") { 2u64 } else { 0u64 }
            traceFallbackCandidate(22u32, lastNativeStatus, candidate, 0u64, extra: reasonCode)
        }
        // A stale promotion is safe to retry only after native has actually
        // released the old private graph. Keep a failed cancellation visible
        // instead of overwriting its status with OK below.
        recordPreparationCorrelation("submitted_cancel:${candidate.preparationId}",
            "turn=${ownerTraceTurnIdentity()} phase=submitted_cancel reason=${reason} " +
                "candidate=${candidate.preparationId} scene=${candidate.paintScene.version} status=${lastNativeStatus}")
        lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
        if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) { cancelNativePreparation(candidate) }
        let cancelStatus = lastNativeStatus
        if (cancelStatus != CJGUI_INTERNAL_RENDERER_OK) {
            return rejectParticipantCandidate(candidate.participant, cancelStatus,
                reason: "native_preparation_cancel_failed", selectionTransfer: candidate.selectionTransfer)
        }
        if (let Some(value) <- candidate.selectionTransfer) {
            let _ = this.finishSelectionTransferAbort(value.context.candidate.transferId)
        }
        if (sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && isWindowOpen) {
            let _ = internalRendererDiscardComposableSceneCandidate(sessionToken)
        }
        interactionPaint.discardStagedAnimationPaint()
        layoutPreparation.discardPass()
        viewState.discardCandidateLayout()
        if (let Some(value) <- candidate.participant) { value.rollbackSceneRefresh(reason) }
        identityRegistry.rollbackCandidate()
        finalizeWorkloadAttempt("cancelled")
        lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
        lastNativeFailure = "none"
        pendingRefreshReason = "none"
        refreshRequested = true
        this.traceOwnerPhase("prepare_cancel_${reason}", this.ownerPhaseStarted())
        return false
    }

    private func mayPreserveActiveLocalText(node: CjguiComposableUiLayoutNode,
        recentLocalText: Bool, ownerStableText: Bool): Bool {
        // A refusal deliberately leaves the owner version unchanged. That is
        // not proof that the speculative native body was accepted. Preserve
        // hints must retire with the refusal, including packets prepared before
        // it; recovery then installs the real owner-backed value and receipt.
        if (proxyRecovery.targets(node)) {
            return false
        }
        if (node.nodeId == ownedTextSessionNodeId && node.resourceId == ownedTextSessionResourceId &&
            node.nodeKind == ownedTextSessionNodeKind) {
            if (let Some(session) <- ownedTextSession) {
                if (session.awaitingCalibration()) { return false }
            }
        }
        return recentLocalText || ownerStableText
    }

    // The native reuse ABI omits string pointers only after this exact
    // accepted-scene comparison. sameLayoutNode is a structural prefilter;
    // these are the actual eight UTF-8 values carried by the old packet.

    private let sceneNodeWriter = CjguiWindowSceneNodeWriter()

    private func nodeStagingFacts(): CjguiWindowNodeFacts {
        return CjguiWindowNodeFacts({ => sessionToken }, instanceToken, nativeInputScene,
            focusedNodeId, focusedResourceId, focusedNodeKind, lastAcceptedBusinessOwnerRevision, localText.pending(),
            controller as CjguiComposableUiTextPointerRegionProvider)
    }

    private func freezePreparedNode(candidate: CjguiComposableUiPreparedCandidate, index: Int64,
        hasBusinessOwnerRevisionProvider: Bool, resourceCompletionChanged: Bool): CjguiComposableUiPreparedNodePacket {
        return sceneNodeWriter.freezePreparedNode(candidate, index, hasBusinessOwnerRevisionProvider,
            resourceCompletionChanged, nodeStagingFacts(),
            { node, recent, stable => this.mayPreserveActiveLocalText(node, recent, stable) },
            { node, version => this.candidateBindingEpoch(node, version) })
    }

    private func tracePreparedScenePacket(candidate: CjguiComposableUiPreparedCandidate): Unit {
        if (!sceneWriteTraceEnabled) { return }
        let previousNodes = candidate.packet.previousNodes
        var index: Int64 = 0
        while (index < candidate.packet.preparedNodeCount()) {
            let packetNode = candidate.packet.preparedNode(index)
            if (packetNode.shouldPrepare) {
                let node = packetNode.node
                let previousScope = if (index < previousNodes.size) {
                    candidate.packet.previousInputScopes.codeFor(previousNodes[index].inputScopeId)
                } else { 0u64 }
                let currentScope = packetNode.nativeNode.inputScope
                var reason = "new_index"
                var previousRect = ""
                var previousClip = ""
                if (index < previousNodes.size) {
                    let previous = previousNodes[index]
                    previousRect = "${previous.bounds.x},${previous.bounds.y},${previous.bounds.width},${previous.bounds.height}"
                    previousClip = "${previous.clip.x},${previous.clip.y},${previous.clip.width},${previous.clip.height}"
                    if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previous, node)) {
                        if (CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(previous) && CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)) {
                            reason = "identity"
                        } else if (!CjguiComposableUiProjectionComparison.sameRect(previous.bounds, node.bounds)) {
                            reason = "rect"
                        } else if (!CjguiComposableUiProjectionComparison.sameRect(previous.clip, node.clip)) {
                            reason = "clip"
                        } else if (!CjguiComposableUiProjectionComparison.sameStyle(previous.style, node.style)) {
                            reason = "style"
                        } else { reason = "runs" }
                    } else if (previousScope != currentScope) {
                        reason = "scope"
                    } else { reason = "focused_editor" }
                }
                println("CJGUI_SCENE_WRITE index=${index} nodeId=${node.nodeId} kind=${node.nodeKind} " +
                    "layerKind=[${node.layerKind}] reason=${reason} " +
                    "prev=[${previousRect}] cur=[${node.bounds.x},${node.bounds.y},${node.bounds.width}," +
                    "${node.bounds.height}] prev_clip=[${previousClip}] cur_clip=[${node.clip.x}," +
                    "${node.clip.y},${node.clip.width},${node.clip.height}] neutral=${CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)} " +
                    "scope=${previousScope}->${currentScope} reuse_candidate=false")
            }
            index += 1
        }
    }

    private func installPreparedRunDeclarations(candidate: CjguiComposableUiPreparedCandidate): Int32 {
        return candidate.packet.installRunDeclarations(sessionToken, UInt64(candidate.paintScene.version))
    }

    private func cancelNativePreparation(candidate: CjguiComposableUiPreparedCandidate): Unit {
        candidate.packet.cancelNative(candidate, { status => lastNativeStatus = status })
    }

    // 0 = pending, 1 = ready/fallback, 3 = terminal failure.

    private func preparedCommandEffects(candidate: CjguiComposableUiPreparedCandidate): CjguiPreparedCommandEffects {
        return CjguiPreparedCommandEffects(
            { command, binding => this.commandOriginIdentityFor(command, candidate.paintScene, true,
                candidate.businessOwnerRevision, binding) },
            { identity => commandState.reusableCommandOriginToken(identity,
                { before, after => this.ownerCommandBusinessConversion(before, after) }) },
            { status => lastNativeStatus = status }, { reason => this.cancelPreparedCandidate(reason) })
    }

    private func advanceOwnedCommandMenu(candidate: CjguiComposableUiPreparedCandidate,
        budget: CjguiOwnerTurnBudget, selectionBinding!: ?UInt64 = None): Int64 {
        return candidate.packet.advanceCommandMenu(candidate, budget, selectionBinding, preparedCommandEffects(candidate))
    }

    private func advancePreparedCandidate(candidate: CjguiComposableUiPreparedCandidate,
        budget: CjguiOwnerTurnBudget): Int64 {
        let effects = CjguiNativePreparationEffects(preparedCommandEffects(candidate), instanceToken,
            lastResourceCompletionVersion, (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome(),
            scrollPrivateStageTrace, { index, hasOwnerRevision, resourceChanged =>
                this.freezePreparedNode(candidate, index, hasOwnerRevision, resourceChanged)
            }, { => this.residentSourceForCandidate(candidate) },
            { selection => this.candidateCaretInstalledOrigin(candidate, selection) },
            { usec, stage => this.ownerBudgetAdmits(usec, stage) },
            { stage, reason => this.recordCandidateLifecycle(stage, reason, failure: true) },
            { status => this.noteRefreshFailure(status) },
            { phase => this.beginOwnerTracePhase(phase, request: candidate.preparationId) },
            { phase, started => this.endOwnerTracePhase(phase, started, request: candidate.preparationId) },
            { stage, details => this.traceInputLink(stage, details) },
            { phase, status => this.traceFallbackCandidate(phase, status, candidate, 0u64) })
        return candidate.packet.advanceNative(candidate, budget, effects)
    }

    private func preparedPreserveBasisStillMatches(candidate: CjguiComposableUiPreparedCandidate): Bool {
        if (candidate.packet.preparedNodeCount() == 0) { return true }
        let hasOwnerRevision = (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome()
        if (hasOwnerRevision != candidate.packet.preparedNode(0).preserveHasOwnerRevisionProvider) { return false }
        for (index in 0..candidate.packet.preparedNodeCount()) {
            let packetNode = candidate.packet.preparedNode(index)
            if (packetNode.preserveOwnerRevisionBasis != lastAcceptedBusinessOwnerRevision ||
                packetNode.preserveHasOwnerRevisionProvider != hasOwnerRevision ||
                packetNode.pendingTextNodeIdBasis != localText.pending().nodeId ||
                packetNode.pendingTextResourceIdBasis != localText.pending().resourceId ||
                packetNode.pendingTextNodeKindBasis != localText.pending().nodeKind ||
                packetNode.pendingTextValueBasis != localText.pending().value ||
                packetNode.pendingTextOwnerRevisionBasis != localText.pending().revision) { return false }
            let node = packetNode.node
            let preservesOwnerStableText = node.nodeId == focusedNodeId && cjguiPreservesOwnerStableText(
                candidate.previousScene.nodeForId(node.nodeId), node, lastAcceptedBusinessOwnerRevision,
                candidate.businessOwnerRevision, focusedNodeId, focusedResourceId, focusedNodeKind)
            let preservesRecentLocalText = node.nodeId == localText.pending().nodeId &&
                node.resourceId == localText.pending().resourceId && node.nodeKind == localText.pending().nodeKind &&
                cjguiEditableTextFocusKind(node.nodeKind) && node.value == localText.pending().value &&
                focusedNodeId == node.nodeId && focusedResourceId == node.resourceId &&
                focusedNodeKind == node.nodeKind && cjguiLocalTextOwnerRevisionMatches(hasOwnerRevision,
                localText.pending().revision, candidate.businessOwnerRevision) &&
                cjguiSameFocusedTextBinding(candidate.previousScene.nodeForId(node.nodeId), node,
                    focusedNodeId, focusedResourceId, focusedNodeKind)
            if (this.mayPreserveActiveLocalText(node, preservesRecentLocalText, preservesOwnerStableText) !=
                packetNode.preservesActiveLocalText) { return false }
        }
        return true
    }

    private func candidateSelectionIsCurrent(value: CjguiComposableUiCandidateSelectionProjection): Bool {
        let session = match (ownedTextSession) { case Some(result) => result; case None => return false }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(result) => result;
            case None => return false
        }
        return value.mappingIdentity.size > 0 && cjguiSameSourceChoice(value.selection, selected) &&
            session.selectionTicketMatches(value.semantic)
    }

    private func stagePointerPresentationProjection(candidate: CjguiComposableUiPreparedCandidate): Unit {
        let commit = match (composition.pendingPointerPresentationCommit()) {
            case Some(value) => value
            case None => return
        }
        if (!candidate.nativeStaged || candidate.selectionTransfer.isSome() || candidate.modalReturn.isSome() ||
            candidate.session != sessionToken || candidate.bindingEpoch != textSessionBindingEpoch ||
            candidate.previousScene.version != nativeInputScene.version ||
            candidate.focus != (focusedNodeId, focusedResourceId, focusedNodeKind) ||
            commit.origin.session != candidate.session || commit.origin.window != UInt64(instanceToken)) { return }
        let proposed: ?CjguiComposableUiCandidateSelectionProjection = if (let Some(declaration) <- candidate.candidateSelection) {
            declaration.projection
        } else { None }
        let projection = match (proposed) {
            case Some(value) => value
            case None =>
                if (inputLinkTraceEnabled) {
                    this.traceInputLink("pointer_presentation_projection", "reason=no_projection " +
                        "ticket=${commit.decision.ticket} preparation=${candidate.preparationId} scene=${candidate.paintScene.version}")
                }
                return
        }
        if (!commit.matchesProjection(projection, candidate.bindingEpoch) ||
            !this.candidateSelectionIsCurrent(projection)) {
            if (inputLinkTraceEnabled) {
                this.traceInputLink("pointer_presentation_projection", "reason=selection_mismatch " +
                    "ticket=${commit.decision.ticket} preparation=${candidate.preparationId} scene=${candidate.paintScene.version} " +
                    "choice=${projection.selection.version}:${projection.selection.revision}:" +
                    "${projection.selection.anchorByte}:${projection.selection.focusByte} target=${projection.targetNodeId}")
            }
            return
        }
        let target = candidate.paintScene.nodeForId(projection.targetNodeId)
        if (target.nodeId != projection.targetNodeId || target.resourceId != projection.targetResourceId ||
            target.nodeKind != projection.targetNodeKind || target.value != projection.targetBody) { return }
        let status = internalRendererStagePointerPresentationProjection(commit, candidate.preparationId,
            UInt64(candidate.previousScene.version), UInt64(candidate.paintScene.version))
        if (inputLinkTraceEnabled) {
            this.traceInputLink("pointer_presentation_projection", "status=${status} ticket=${commit.decision.ticket} " +
                "terminal_scene=${commit.origin.scene} preparation=${candidate.preparationId} " +
                "base_scene=${candidate.previousScene.version} scene=${candidate.paintScene.version} target=${target.nodeId}")
        }
    }
    private let passiveSelectionTraceLeaves = ArrayList<String>()
    private func tracePassiveSelectionLeaf(leaf: String, value: CjguiComposableUiCandidateSelectionProjection): Unit {
        if (getVariable("CJGUI_TRACE_IME_PUMP") != Some("1")) { return }
        for (seen in passiveSelectionTraceLeaves) { if (seen == leaf) { return } }
        if (passiveSelectionTraceLeaves.size >= 16) { return }
        passiveSelectionTraceLeaves.add(leaf)
        let oldMirror = match (value.sourceCompletion) { case Some(v) => v.semantic.mirrorRevision; case None => -1 }
        let oldContext = match (value.sourceCompletion) { case Some(v) => v.semantic.contextEpoch; case None => -1 }
        let oldTransfer = match (value.sourceCompletion) { case Some(v) => v.transferId; case None => 0u64 }
        getStdOut().writeln("CJGUI_PASSIVE_SELECTION mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
            "session=${sessionToken} leaf=${leaf} source_transfer=${oldTransfer} " +
            "owner_version=${value.selection.version} owner_revision=${value.selection.revision} " +
            "old_context=${oldContext} context=${value.semantic.contextEpoch} " +
            "old_mirror=${oldMirror} mirror=${value.semantic.mirrorRevision} " +
            "node=${value.targetNodeId} local_anchor16=${value.localAnchor16} local_focus16=${value.localFocus16}")
        getStdOut().flush()
    }
    private func candidateSelectionNeedsInstall(value: CjguiComposableUiCandidateSelectionProjection): Bool {
        if (ownerHandoff.current().isSome()) {
            return true
        }
        let source = match (value.sourceCompletion) {
            case Some(result) => result;
            case None => this.tracePassiveSelectionLeaf("source_missing_no_install", value); return false
        }
        let previous: ?CjguiComposableUiCandidateSelectionProjection = match (acceptedCandidateSelection) {
            case Some(result) => result.projection;
            case None => None
        }
        let needs = previous.isNone() || previous.getOrThrow().mappingIdentity != value.mappingIdentity ||
            source.targetNodeId != value.targetNodeId || source.targetResourceId != value.targetResourceId ||
            source.targetNodeKind != value.targetNodeKind || source.targetBody != value.targetBody ||
            source.targetSelectionStart16 != min(value.localAnchor16, value.localFocus16) ||
            source.targetSelectionEnd16 != max(value.localAnchor16, value.localFocus16)
        let semanticChanged = source.semantic.contextEpoch != value.semantic.contextEpoch ||
            source.semantic.mirrorRevision != value.semantic.mirrorRevision ||
            source.semantic.contentVersion != value.semantic.contentVersion ||
            source.semantic.sourceVersion != value.semantic.sourceVersion ||
            source.semantic.selectionRevision != value.semantic.selectionRevision
        this.tracePassiveSelectionLeaf(if (needs) { "install_required" }
            else if (semanticChanged) { "semantic_changed_no_install" } else { "reuse_same_semantic" }, value)
        return needs
    }
    // An accepted global choice may move to another SourceMap fragment while
    // its original navigation is still pending. This is not that key's result.
    private func retainedCaretProjectionInput(projected: CjguiComposableUiCandidateSelectionProjection,
        source: CjguiInstalledSelectionCompletion): ?InternalRendererInputProvenance {
        if (caretInput.editApplied() || ownerHandoff.current().isSome()) { return None }
        let head = match (this.pendingVisualInputIntent()) { case Some(v) => v; case None => return None }
        let input = match (caretInput.prefix()) { case Some(v) => v; case None => return None }
        let choice = match (head.sourceChoice) { case Some(v) => v; case None => return None }
        let original = if (let Some(proof) <- head.installedSource) { proof.completed.semantic }
            else { head.sourceTicket.semantic }
        let target = projected.semantic
        if (head.confirmationSource.isSome() || input.sequence != head.sequence ||
            input.previousSequence != head.previousSequence || input.sessionGeneration != head.rendererSessionGeneration ||
            source.rendererSessionGeneration != input.sessionGeneration || source.windowSession != sessionToken ||
            !cjguiSameSourceChoice(choice, source.sourceSelection) || !cjguiSameSourceChoice(choice, projected.selection) ||
            original.contextEpoch != target.contextEpoch || original.contentVersion != target.contentVersion ||
            original.sourceVersion != target.sourceVersion || original.selectionRevision != target.selectionRevision ||
            source.semantic.contextEpoch != target.contextEpoch ||
            source.semantic.contentVersion != target.contentVersion || source.semantic.sourceVersion != target.sourceVersion ||
            source.semantic.selectionRevision != target.selectionRevision ||
            internalRendererCaretInputWasRetired(sessionToken, input)) { return None }
        return Some(input)
    }

    private func prepareCandidateSelection(candidate: CjguiComposableUiPreparedCandidate): Int64 {
        if (let Some(layer) <- candidate.modalReturn) {
            if (layer.focusMode == 4u64) {
                // Closing proves only scope removal. Installing a second
                // selection here would change the old binding and bypass the
                // independently mapped owner's completion.
                return 1
            }
            if (layer.opensInlineLayer && layer.focusMode == 3u64) {
                // This accepted scene has one input recipient. Installing the
                // body as well would make its receipt stale when the new
                // inline text field acquires the actual responder. Leave any
                // previous owner handoff to actual focus/transaction settlement.
                if (modalReturns.traceEnabled()) {
                    this.traceModalReturn("inline_focus_arbitrated",
                        "candidate=${candidate.paintScene.version} target=${layer.target.nodeId}")
                }
                return 1
            }
        }
        return textSelectionTransfer.prepareCandidateSelection(candidate, ownerHandoff, caretInput,
            { selection => this.candidateSelectionIsCurrent(selection) },
            { selection => this.candidateSelectionNeedsInstall(selection) },
            { node, resource => this.acceptedSelectionTransferId(node, resource) },
            { transfer => this.currentCandidatePointerContinuation(transfer) },
            { projected, source => this.retainedCaretProjectionInput(projected, source) },
            { reason => this.recordCandidateLifecycle("retain", reason) },
            { phase, status, transfer => this.traceFallbackCandidate(phase, status, candidate, transfer) },
            { status => lastNativeStatus = status }, { reason => lastNativeFailure = reason },
            { => match (ownerTurnBudget) { case Some(value) => value.deadlineNs(); case None => 0u64 } },
            { transfer => this.finishSelectionTransferAbort(transfer) })
    }

    private func currentCandidatePointerContinuation(sourceTransfer: UInt64): ?CjguiMacTextPointerContinuation {
        if (let Some(value) <- pointerInput.textContinuation()) {
            if (value.completed.transferId == sourceTransfer &&
                pointerInput.macTextContinuationIsCurrent(pointerContext(), value)) { return Some(value) }
        }
        return None
    }

    private func adoptCandidateSelectionCompletion(transfer: ?CjguiCandidateSelectionTransfer):
        (?CjguiInstalledSelectionCompletion, Bool) {
        let value = match (transfer) { case Some(result) => result; case None => return (None, false) }
        let result = internalRendererCandidateSelectionReceipt(sessionToken, UInt64(nativeInputScene.version),
            value.context.candidate.transferId)
        if (result.status != CJGUI_INTERNAL_RENDERER_OK) {
            throw Exception("candidate_installation_receipt_unavailable:${result.status}")
        }
        value.context.activate(result.receipt)
        textSelectionTransfer.adoptActivated(value.context)
        textSessionBindingEpoch = result.receipt.bindingEpoch
        if (value.projection.targetNodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            presentationTextSessionNodeId = value.projection.targetNodeId
            presentationTextSessionResourceId = value.projection.targetResourceId
            presentationTextSessionSceneVersion = nativeInputScene.version
        } else {
            presentationTextSessionNodeId = -1
            presentationTextSessionResourceId = -1
            presentationTextSessionSceneVersion = -1
        }
        installedSource.adoptGeneration(value.context.candidate.sourceRendererSessionGeneration)
        let target = nativeInputScene.nodeForId(value.projection.targetNodeId)
        recordProjectedFocus(target, rememberBookmark: false,
            installedRange: Some((Int64(result.receipt.selectionStart16), Int64(result.receipt.selectionEnd16))))
        focusedSelectionStart = Int64(result.receipt.selectionStart16)
        focusedSelectionEnd = Int64(result.receipt.selectionEnd16)
        selectionPaintPublication = None
        let session = ownedTextSession.getOrThrow()
        let completed = this.recordInstalledSelectionCompletion(-1, session)
        let authorFocusSuperseded = completed.isNone() &&
            lastNativeStatus == CJGUI_INTERNAL_RENDERER_INSTALLED_OWNER_FOCUS_SUPERSEDED
        if (authorFocusSuperseded) {
            // The original body edit and this scene are already committed.
            // The original FOCUS event will publish the author's actual choice.
            selectionCompletionPublication.clear()
            lastPublishedOwnedSourceSelectionCompletion = None
            textSelectionTransfer.invalidateActive()
            residentInstalledSelectionSource = None
            this.clearProjectedFocus()
            if (let Some(owner) <- ownerHandoff.current()) {
                if (value.ownerHandoffIdentity == owner.identity) {
                    this.retireOwnerSelectionHandoff("human_selection_superseded")
                }
            }
            if (modalReturns.traceEnabled()) {
                this.traceModalReturn("owner_installation_superseded",
                    "transfer=${value.context.candidate.transferId} scene=${nativeInputScene.version}")
            }
            lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
        } else {
            if (completed.isNone()) {
                if (modalReturns.traceEnabled()) {
                    this.traceModalReturn("owner_installation_refused",
                        "node=${target.nodeId} transfer=${value.context.candidate.transferId} binding=${textSessionBindingEpoch} " +
                        "status=${lastNativeStatus} reason=${lastNativeFailure}")
                }
                throw Exception("candidate_installation_identity_changed")
            }
            selectionPaintPublication = cjguiPreviewPaintTransfer(selectionPaintPublicationForAcceptedPreview(completed.getOrThrow(),
                internalRendererSupportsStagedPreviewSelectionPaint()))
        }
        let cleanup = internalRendererDiscardSelectionTransferCapsule(sessionToken, value.context.candidate.transferId)
        if (cleanup == CJGUI_INTERNAL_RENDERER_OK) {
            let _ = internalRendererReleaseSelectionTransfer(sessionToken, value.context.candidate.transferId)
        } else { textSelectionTransfer.deferRetirement(value.context.candidate.transferId) }
        return (completed, authorFocusSuperseded)
    }

    // The actual receipt is adopted before focus reconciliation. The managed
    // capture additionally depends on the product's accepted mapping and the
    // committed viewport, so freeze its successor only after participant commit.
    // Its original dispatch/gesture and actual predecessor remain immutable.
    private func adoptCandidatePointerContinuation(transfer: ?CjguiCandidateSelectionTransfer,
        completed: ?CjguiInstalledSelectionCompletion): Unit {
        let value = match (transfer) { case Some(result) => result; case None => return }
        let installed = match (completed) { case Some(result) => result; case None => return }
        if (installed.transferId != value.context.candidate.transferId ||
            !candidateSelectionIsCurrent(value.projection)) { return }
        let target = nativeInputScene.nodeForId(value.projection.targetNodeId)
        if (let Some(old) <- value.continuation) {
            let actual = match (pointerInput.activeTextCapture()) { case Some(item) => item; case None => return }
            if (pointerCapture.isActive() && actual.serial == old.capture.serial && actual.gestureEpoch == old.capture.gestureEpoch) {
                if (let Some(successor) <- pointerInput.freezeMacTextCaptureTarget(pointerContext(), target, actual.gestureEpoch,
                    actual.nativeGeneration, actual.coordinateGeneration)) {
                    pointerInput.adoptAcceptedSuccessor(pointerContext(), actual, successor, target, old.dispatch,
                        installed, value.projection.selection)
                }
            }
        }
    }

    private func selectionCompletionStillCurrent(value: CjguiInstalledSelectionCompletion): Bool {
        let current = match (this.installedSelectionCompletion()) {
            case Some(result) => result;
            case None => return false
        }
        return current.windowSession == value.windowSession && current.rendererSessionGeneration == value
            .rendererSessionGeneration && current.windowInstanceToken == value.windowInstanceToken &&
            current.transferId == value.transferId && current.targetBindingEpoch == value.targetBindingEpoch &&
            current.targetProxyGeneration == value.targetProxyGeneration && current.targetSelectionRevision == value
            .targetSelectionRevision
    }

    private func publishAcceptedSelectionDecoration(completion: CjguiInstalledSelectionCompletion): Bool {
        if (!this.selectionCompletionStillCurrent(completion)) { return false }
        let prior = match (acceptedCandidateSelection) {
            case Some(value) => match (value.projection) { case Some(p) => p; case None =>
                this.traceSelectionDecoration(completion, "no_accepted_projection", -1)
                return false }
            case None =>
                this.traceSelectionDecoration(completion, "no_accepted_candidate", -1)
                return false
        }
        let provider = match (controller as CjguiComposableUiSelectionDecorationProvider) {
            case Some(value) => value; case None => return false
        }
        let decoration = match (provider.acceptedSelectionDecoration(completion)) {
            case Some(value) => value
            case None =>
                this.traceSelectionDecoration(completion, "provider_declined", -1)
                return false
        }
        if (!this.selectionCompletionStillCurrent(completion)) { return false }
        let nodes = this.acceptedSceneNodes()
        if (getVariable("CJGUI_SELECTION_DECORATION_TRACE").isSome()) {
            for (fragment in decoration.fragments) {
                let node = renderedScene.nodeForId(fragment.nodeId)
                if (node.nodeId != fragment.nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
                    node.value != fragment.body) {
                    this.traceInputLink("selection_decoration_fragment", "transfer=${completion.transferId} " +
                        "expected_node=${fragment.nodeId} actual_node=${node.nodeId} kind=${node.nodeKind} " +
                        "expected_bytes=${fragment.body.size} actual_bytes=${node.value.size}")
                    break
                }
            }
        }
        let status = internalRendererStageAcceptedSelectionDecoration(sessionToken, completion, decoration,
            nativeInputScene.version, prior.mappingIdentity, nodes)
        this.traceSelectionDecoration(completion,
            if (decoration.mappingIdentity == prior.mappingIdentity) { "stage" } else { "mapping_changed" }, status)
        return status == CJGUI_INTERNAL_RENDERER_OK
    }

    private func traceSelectionDecoration(completion: CjguiInstalledSelectionCompletion, phase: String,
        status: Int32): Unit {
        if (getVariable("CJGUI_SELECTION_DECORATION_TRACE").isSome()) {
            this.traceInputLink("selection_decoration", "phase=${phase} status=${status} " +
                "transfer=${completion.transferId} owner_revision=${completion.sourceSelection.revision} " +
                "scene=${nativeInputScene.version} node=${completion.targetNodeId}")
        }
    }

    private func candidateCaretInstalledOrigin(candidate: CjguiComposableUiPreparedCandidate,
        value: CjguiComposableUiCandidateSelectionProjection): Array<Int64> {
        return cjguiCandidateCaretInstalledOrigin(value, candidate.bindingEpoch, candidate.session,
            candidate.selectionTransfer.isSome())
    }

    private func stageCandidateCaret(candidate: CjguiComposableUiPreparedCandidate, preparationId: UInt64): Int32 {
        let declaration = match (candidate.candidateSelection) { case Some(value) => value; case None => return CJGUI_INTERNAL_RENDERER_OK }
        let projection = declaration.projection
        if (let Some(value) <- projection) {
            let target = candidate.paintScene.nodeForId(value.targetNodeId)
            if (target.nodeId != value.targetNodeId || target.resourceId != value.targetResourceId ||
                target.nodeKind != value.targetNodeKind) { return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID }
            if (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
                return internalRendererStageCandidateCaret(candidate.session, preparationId,
                    UInt64(candidate.paintScene.version), 1u8, value.targetNodeId, value.localCaretByte, value.affinity,
                    cjguiCandidateCaretIdentity(value, UInt64(instanceToken), candidate.bindingEpoch),
                    candidateCaretInstalledOrigin(candidate, value))
            }
            if (target.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT &&
                target.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
                return CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID
            }
            // Editable text obtains caret geometry from the installed input
            // proxy/selection transfer. Clear only the static declaration;
            // prepareCandidateSelection still installs and completes B.
        }
        return internalRendererStageCandidateCaret(candidate.session, preparationId,
            UInt64(candidate.paintScene.version), 0u8, -1, -1, 2u32,
            Array<UInt64>(12, repeat: 0u64), Array<Int64>(16, repeat: 0))
    }

    private func prepareSynchronousNodeText(node: CjguiComposableUiLayoutNode,
        candidate: CjguiComposableUiPreparedCandidate, hasBusinessOwnerRevisionProvider: Bool): Bool {
        let previous = candidate.previousScene.nodeForId(node.nodeId)
        let preservesOwnerStableText = node.nodeId == focusedNodeId && cjguiPreservesOwnerStableText(
            previous, node, lastAcceptedBusinessOwnerRevision, candidate.businessOwnerRevision,
            focusedNodeId, focusedResourceId, focusedNodeKind)
        let preservesRecentLocalText = node.nodeId == localText.pending().nodeId &&
            node.resourceId == localText.pending().resourceId && node.nodeKind == localText.pending().nodeKind &&
            cjguiEditableTextFocusKind(node.nodeKind) && node.value == localText.pending().value &&
            focusedNodeId == node.nodeId && focusedResourceId == node.resourceId && focusedNodeKind == node.nodeKind &&
            cjguiLocalTextOwnerRevisionMatches(hasBusinessOwnerRevisionProvider, localText.pending().revision,
                candidate.businessOwnerRevision) &&
            cjguiSameFocusedTextBinding(previous, node, focusedNodeId, focusedResourceId, focusedNodeKind)
        let preserves = this.mayPreserveActiveLocalText(node, preservesRecentLocalText, preservesOwnerStableText)
        if (!preserves) {
            this.noteOwnedCompositionExternalDisruption(node, nativeInputScene)
            this.armOwnedCompositionReanchor(node, nativeInputScene)
        }
        return preserves
    }

    private func submitPreparedCandidate(candidate: CjguiComposableUiPreparedCandidate): Bool {
        let submitSpan = this.beginOwnerTracePhase(78u32, request: candidate.preparationId)
        let participant = candidate.participant
        let root = candidate.root
        let paintScene = candidate.paintScene
        let previouslySubmittedScene = candidate.previousScene
        let nodes = candidate.packet.sceneNodes
        let declaredVersion = candidate.declaredVersion
        let candidateBusinessOwnerRevision = candidate.businessOwnerRevision
        let viewport = candidate.viewport
        let candidateCommands = candidate.commands
        let candidateDataTransferBindings = candidate.transfers
        let candidateWindowBackgroundToken = candidate.backgroundToken
        let candidateWindowBackgroundColorScheme = candidate.backgroundColorScheme
        let resourceCompletionChanged = viewport.resourceCompletionVersion != lastResourceCompletionVersion
        let inputScopes = candidate.packet.inputScopes
        var acceptedCandidate = false
        try {
            if (!viewState.canCommitStagedSceneViewports()) {
                if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) { cancelNativePreparation(candidate) }
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE, selectionTransfer: candidate.selectionTransfer,
                    reason: "scroll_origin_anchor_superseded")
            }
            nextProjectionVersion = paintScene.version
            let stageAndSubmitStarted = diagnosticTimerStart()
            if (!candidate.nativeStaged) {
            if (!candidate.sceneBatchConfigured) {
            startupPhase = "native_menu"
            if (candidate.packet.commandMenuReady) {
                candidate.packet.stagePendingMenuBindings(commandState)
                lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
            } else {
                lastNativeStatus = stageNativeCommandMenu(candidateCommands, UInt64(paintScene.version), inputScopes,
                    paintScene, true, candidateBusinessOwnerRevision)
            }
            if (candidate.packet.syncFallback) {
                traceFallbackCandidate(18u32, lastNativeStatus, candidate, 0u64)
            }
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) { cancelNativePreparation(candidate) }
                diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(stageAndSubmitStarted))
                return rejectParticipantCandidate(participant, lastNativeStatus, selectionTransfer: candidate.selectionTransfer)
            }
            startupPhase = "native_prepare"
            lastNativeStatus = internalRendererConfigureComposableScene(sessionToken, UInt64(paintScene.version),
                UInt32(nodes.size))
            if (candidate.packet.syncFallback) {
                traceFallbackCandidate(4u32, lastNativeStatus, candidate, 0u64)
            }
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) { cancelNativePreparation(candidate) }
                diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(stageAndSubmitStarted))
                return rejectParticipantCandidate(participant, lastNativeStatus, selectionTransfer: candidate.selectionTransfer)
            }
            // S1（Astra P4 顺序）：configure 成功后安装本候选的 run 声明（含空）。
            // 失败必须终止本次窗口尝试（native 已把候选标 Failed），不得把错误
            // 留给后续 stage 覆盖成 OK。
            let runSpan = this.beginOwnerTracePhase(108u32, request: candidate.preparationId)
            let runInstallStatus = try {
                if (candidate.packet.ready && candidate.packet.nativeBegun) {
                installPreparedRunDeclarations(candidate)
            } else {
                internalRendererInstallComposableTextRuns(sessionToken, root, UInt64(paintScene.version))
                }
            } finally {
                this.endOwnerTracePhase(108u32, runSpan, request: candidate.preparationId)
            }
            if (runInstallStatus != CJGUI_INTERNAL_RENDERER_OK) {
                if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) { cancelNativePreparation(candidate) }
                diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(stageAndSubmitStarted))
                return rejectParticipantCandidate(participant, runInstallStatus, selectionTransfer: candidate.selectionTransfer)
            }
            if (candidate.packet.ready && candidate.packet.nativeBegun) {
                tracePreparedScenePacket(candidate)
                startupPhase = "native_promote_prepared"
                lastNativeStatus = internalRendererPromoteComposablePreparation(sessionToken,
                    candidate.preparationId)
                if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
                    return cancelSubmittedPreparedCandidate(candidate, "native_source_superseded")
                }
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) { cancelNativePreparation(candidate) }
                    diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(stageAndSubmitStarted))
                    return rejectParticipantCandidate(participant, lastNativeStatus, selectionTransfer: candidate.selectionTransfer)
                }
                candidate.packet.retireNativeAdmission()
                candidate.staging.beginNodeWrites(nodes.size)
                // These effects belong to the accepted source transition.
                // A stale private graph must not disturb the still-live A.
                for (index in 0..candidate.packet.preparedNodeCount()) {
                    let packetNode = candidate.packet.preparedNode(index)
                    if (packetNode.shouldPrepare && packetNode.hasDisruptionIntent) {
                        this.noteOwnedCompositionExternalDisruption(packetNode.node, nativeInputScene)
                        this.armOwnedCompositionReanchor(packetNode.node, nativeInputScene)
                    }
                }
            } else {
                candidate.staging.beginNodeWrites(0)
            }
            candidate.staging.completeConfiguration()
            }
            if (candidate.staging.needsNodes(nodes.size)) {
                let hasBusinessOwnerRevisionProvider =
                    (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome()
                let (batchStatus, refusal) = candidate.staging.sendNext(candidate, sceneNodeWriter,
                    sceneBatchChunkNodeLimit(), resourceCompletionChanged, sceneWriteTraceEnabled,
                    instanceToken, controller as CjguiComposableUiTextPointerRegionProvider,
                    { => sessionToken }, { => focusedNodeId },
                    { node => this.prepareSynchronousNodeText(node, candidate, hasBusinessOwnerRevisionProvider) },
                    { node, version => this.candidateBindingEpoch(node, version) },
                    { phase => startupPhase = phase }, { status => lastNativeStatus = status })
                if (batchStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(stageAndSubmitStarted))
                    return rejectParticipantCandidate(participant, batchStatus, selectionTransfer: candidate.selectionTransfer,
                        reason: refusal)
                }
                if (candidate.staging.needsNodes(nodes.size)) {
                    preparation.retainNativeCandidate(candidate)
                    if (let Some(budget) <- ownerTurnBudget) { let _ = budget.retainPreparedOwner(sessionToken) }
                    refreshRequested = true
                    pendingRefreshReason = "refresh_preparing_scene_batch"
                    recordCandidateLifecycle("retain", "scene_batch_progress")
                    return false
                }
            }
            startupPhase = "native_data_transfer"
            lastNativeStatus = dataTransferState.stageNative(sessionToken, candidateDataTransferBindings, paintScene.version)
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(stageAndSubmitStarted))
                return rejectParticipantCandidate(participant, lastNativeStatus, selectionTransfer: candidate.selectionTransfer)
            }
            startupPhase = "native_window_background"
            lastNativeStatus = internalRendererStageWindowBackground(sessionToken, UInt64(paintScene.version),
                if (candidateWindowBackgroundToken == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) {
                    1u32
                } else {
                    0u32
                }, candidateWindowBackgroundColorScheme)
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    diagnostics.recordNativeStageAndSubmitNanoseconds(diagnosticElapsedNanoseconds(
                        stageAndSubmitStarted))
                    return rejectParticipantCandidate(participant, lastNativeStatus,
                        selectionTransfer: candidate.selectionTransfer)
                }
                candidate.staging.completeStaging()
                traceFallbackCandidate(8u32, lastNativeStatus, candidate, 0u64)
            }
            let selectionProgress = prepareCandidateSelection(candidate)
            traceFallbackCandidate(14u32, Int32(selectionProgress), candidate, 0u64)
            if (selectionProgress == 3) { traceFallbackCandidate(15u32, lastNativeStatus, candidate, 0u64) }
            if (selectionProgress == 3) {
                return rejectParticipantCandidate(participant, lastNativeStatus,
                    selectionTransfer: candidate.selectionTransfer, reason: "candidate_selection_superseded")
            }
            if (selectionProgress == 0) {
                preparation.retainNativeCandidate(candidate)
                if (let Some(budget) <- ownerTurnBudget) {
                    let _ = budget.retainPreparedOwner(sessionToken)
                }
                refreshRequested = true
                pendingRefreshReason = "refresh_preparing_selection_target"
                recordCandidateLifecycle("retain", "selection_target_preparation")
                return false
            }
            // Selection preparation can retain this already-promoted packet
            // over several turns. Acquire only after it is Ready, so A paint
            // keeps its display opportunities while B is still being built.
            // A window keeps its application budget between turns. Outside an
            // active turn its deadline is zero, so use the existing direct
            // preparation path instead of admitting an invalid owned request.
            let useOwnedPreparation = if (let Some(budget) <- ownerTurnBudget) {
                internalRendererUsesOwnedPreparationOperations() && budget.isActive()
            } else { false }
            if (candidate.selectionTransfer.isSome()) {
                // Selection capture happens AFTER native packet staging. Its B
                // binding is reserved now; replace the still-unpublished command
                // group before the same atomic scene/selection Present.
                if (useOwnedPreparation) {
                    if (let Some(budget) <- ownerTurnBudget) {
                        let menuProgress = advanceOwnedCommandMenu(candidate, budget,
                            selectionBinding: Some(candidate.bindingEpoch + 1u64))
                        if (menuProgress == 0) {
                            preparation.retainNativeCandidate(candidate)
                            let _ = budget.retainPreparedOwner(sessionToken)
                            refreshRequested = true; pendingRefreshReason = "refresh_preparing_command_binding"
                            recordCandidateLifecycle("retain", "candidate_command_binding_preparation")
                            return false
                        }
                        if (menuProgress != 1) {
                            return rejectParticipantCandidate(participant, lastNativeStatus,
                                selectionTransfer: candidate.selectionTransfer, reason: "candidate_command_binding_prepare")
                        }
                        candidate.packet.stagePendingMenuBindings(commandState)
                        lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
                    }
                } else {
                    lastNativeStatus = stageNativeCommandMenu(candidateCommands, UInt64(paintScene.version), inputScopes,
                        paintScene, true, candidateBusinessOwnerRevision,
                        selectionBinding: Some(candidate.bindingEpoch + 1u64))
                }
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    return rejectParticipantCandidate(participant, lastNativeStatus,
                        selectionTransfer: candidate.selectionTransfer, reason: "candidate_command_binding_stage")
                }
            }
            // Finish the selection-bound menu before acquiring the drawable.
            // If menu preparation yields, its kind 7/8 ticket must resume as
            // itself on the next turn; kind 10 must not poll that ticket.
            let (drawableStatus, drawableReady) = if (useOwnedPreparation) {
                let data = CjguiPreparationOperationData(10u32)
                data.values[0] = UInt64(paintScene.version)
                let result = candidate.packet.stepOperation(candidate, ownerTurnBudget.getOrThrow(), data)
                if (preparationHandoffTraceEnabled) {
                    let facts = UInt64(result.state) | (UInt64(result.stop) << 8) | (UInt64(result.prefix) << 16)
                    traceFallbackCandidate(21u32, result.status, candidate, 0u64, extra: facts)
                }
                if (result.status != CJGUI_INTERNAL_RENDERER_OK &&
                    getVariable("CJGUI_PREPARE_FAILURE_TRACE").isSome()) {
                    println("CJGUI_DRAWABLE_PREPARATION_OPERATION status=${result.status} " +
                        "state=${result.state} stop=${result.stop} prefix=${result.prefix}")
                }
                (result.status, result.state == 2u32 && result.stop != 2u32 && result.prefix == 1u32)
            } else {
                internalRendererReserveComposableDrawable(sessionToken, candidate.preparationId,
                    UInt64(paintScene.version))
            }
            lastNativeStatus = drawableStatus
            if (drawableStatus == CJGUI_INTERNAL_RENDERER_SCENE_STALE) {
                return cancelSubmittedPreparedCandidate(candidate, "drawable_basis_superseded")
            }
            if (drawableStatus != CJGUI_INTERNAL_RENDERER_OK) {
                if (getVariable("CJGUI_PREPARE_FAILURE_TRACE").isSome()) {
                    println("CJGUI_DRAWABLE_PREPARATION_FAILURE status=${drawableStatus} " +
                        "preparation=${candidate.preparationId} " +
                        "scene=${paintScene.version} sync_fallback=${candidate.packet.syncFallback}")
                }
                return rejectParticipantCandidate(participant, drawableStatus,
                    selectionTransfer: candidate.selectionTransfer, reason: "drawable_preparation_failed")
            }
            if (!drawableReady) {
                preparation.retainNativeCandidate(candidate)
                if (let Some(budget) <- ownerTurnBudget) {
                    let _ = budget.retainPreparedOwner(sessionToken)
                }
                refreshRequested = true
                pendingRefreshReason = "refresh_preparing_drawable"
                recordCandidateLifecycle("retain", "drawable_resource_preparation")
                return false
            }
            let paintPublication: ?CjguiInstalledSelectionCompletion = if (candidate.selectionTransfer.isNone()) {
                candidate.selectionPaint
            } else {
                None
            }
            if (let Some(publication) <- paintPublication) {
                lastNativeStatus = internalRendererStageSelectionPaint(publication, UInt64(paintScene.version))
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    return rejectParticipantCandidate(participant, lastNativeStatus,
                        selectionTransfer: candidate.selectionTransfer, reason: "selection_paint_publication_superseded")
                }
            }
            if (candidate.packet.syncFallback || !candidate.packet.nativeBegun) {
                lastNativeStatus = stageCandidateCaret(candidate, 0u64)
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    return rejectParticipantCandidate(participant, lastNativeStatus,
                        selectionTransfer: candidate.selectionTransfer, reason: "candidate_caret_stale")
                }
            }
            startupPhase = "native_present"
            if (!this.residentSourceCandidateStillCurrent(candidate)) {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                    selectionTransfer: candidate.selectionTransfer, reason: "resident_source_superseded")
            }
            if (!viewState.canCommitStagedSceneViewports()) {
                return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                    selectionTransfer: candidate.selectionTransfer, reason: "scroll_origin_anchor_superseded")
            }
            if (candidate.selectionTransfer.isNone()) {
                pointerInput.offerMacTextCaptureContinuation(pointerContext(), paintScene)
            }
            if (let Some(intent) <- candidate.modalReturn) {
                if (getVariable("CJGUI_MODAL_RETURN_TRACE").isSome()) {
                    println("CJGUI_MODAL_SUBMIT request=${intent.request} scene=${intent.scene} refusal=${intent.refusal} current=${this.candidateModalReturnIsCurrent(intent)}")
                }
                if (intent.refusal.size > 0 || !this.candidateModalReturnIsCurrent(intent)) {
                    return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                        reason: if (intent.refusal.size > 0) { intent.refusal } else { "modal_return_superseded" },
                        selectionTransfer: candidate.selectionTransfer)
                }
                lastNativeStatus = internalRendererStageModalReturn(sessionToken,
                    intent.wire(candidate.preparationId), if (intent.focusMode == 4u64) { "" } else { intent.target.value })
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    return rejectParticipantCandidate(participant, lastNativeStatus,
                        reason: "modal_return_prepare_refused", selectionTransfer: candidate.selectionTransfer)
                }
            }
            this.stagePointerPresentationProjection(candidate)
            let frame = internalRendererPresentComposableScene(sessionToken)
            if (candidate.packet.syncFallback) {
                traceFallbackCandidate(9u32, frame.status, candidate, 0u64)
            }
            let nativeStageAndSubmitElapsed = diagnosticElapsedNanoseconds(stageAndSubmitStarted)
            lastNativeStageAndSubmitElapsedMs = if (nativeStageAndSubmitElapsed >= 0) {
                nativeStageAndSubmitElapsed / 1000000
            } else {
                -1
            }
            diagnostics.recordNativeStageAndSubmitNanoseconds(nativeStageAndSubmitElapsed)
            lastNativeStatus = frame.status
            if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING) {
                // No Present ticket exists. Keep this finite candidate until
                // the original A event is consumed or its owner basis changes.
                preparation.retainNativeCandidate(candidate)
                recordCandidateLifecycle("retain", "original_A_input")
                return false
            }
            if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
                // 提交未定：不得回滚候选，也不得声称拒绝。把本次提交的原事实
                // 收进事务，等 native 票据的终态由前置结算门一次性接受或回滚。
                // 不再由下一次 present“顺便结算”。
                return beginPendingTransaction(participant: participant, root: root, paintScene: paintScene,
                    previouslySubmittedScene: previouslySubmittedScene, declaredVersion: declaredVersion,
                    candidateBusinessOwnerRevision: candidateBusinessOwnerRevision, viewport: viewport,
                    candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
                    ticketId: frame.ticketId, windowBackgroundToken: candidateWindowBackgroundToken,
                    windowBackgroundColorScheme: candidateWindowBackgroundColorScheme,
                    consumedRequestEpoch: candidate.requestEpoch, selectionTransfer: candidate.selectionTransfer,
                    candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
                    residentSource: candidate.residentSource, modalReturn: candidate.modalReturn)
            }
            if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK && lastNativeStatus !=
                CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
                if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_METAL_DRAWABLE_UNAVAILABLE) {
                    // native 在跳过不可绘制窗口前已经把候选提交为接受场景（首帧
                    // 早于真实窗口管理器完成映射，或交换链暂时 out-of-date），因此
                    // 这是"已接受、尚无帧"，不是场景失败：保留接受投影并把重绘交给
                    // 后续 Map/EXPOSE 或下一次刷新，窗口打开本身仍成功。若在这里按
                    // 终止拒绝处理，真实 WM 下第二个窗口的首次提交会失败并关闭应用。
                    acceptedCandidate = true
                    traceFallbackCandidate(11u32, lastNativeStatus, candidate, 0u64)
                    return finishAcceptedScene(root: root, paintScene: paintScene,
                        previouslySubmittedScene: previouslySubmittedScene, participant: participant,
                        candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
                        declaredVersion: declaredVersion, candidateBusinessOwnerRevision: candidateBusinessOwnerRevision,
                        viewportResizeVersion: viewport.resizeVersion,
                        viewportResourceCompletionVersion: viewport.resourceCompletionVersion,
                        frameIndex: Int64(frame.frameIndex), readbackCompleted: 0u8,
                        windowBackgroundToken: candidateWindowBackgroundToken,
                        windowBackgroundColorScheme: candidateWindowBackgroundColorScheme,
                        consumedRequestEpoch: candidate.requestEpoch, selectionTransfer: candidate.selectionTransfer,
                        candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
                        residentSource: candidate.residentSource, modalReturn: candidate.modalReturn)
                }
                // Native rolled back its input/overlay snapshot before this
                // terminal presentation refusal. Keep the accepted scene and
                // owner body intact while retiring only its matching handoff.
                return rejectParticipantCandidate(participant, lastNativeStatus,
                    selectionTransfer: candidate.selectionTransfer, reason: "present_settlement_rejected",
                    terminalPresentRejected: true)
            }
            // 同步成功：native 已当场接受。先标记不可回滚（收到 Accepted 后必须
            // 在任何焦点恢复或 participant 调用之前设置），再执行共用的收尾链。
            acceptedCandidate = true
            traceFallbackCandidate(10u32, lastNativeStatus, candidate, 0u64)
            return finishAcceptedScene(root: root, paintScene: paintScene,
                previouslySubmittedScene: previouslySubmittedScene, participant: participant,
                candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
                declaredVersion: declaredVersion, candidateBusinessOwnerRevision: candidateBusinessOwnerRevision,
                viewportResizeVersion: viewport.resizeVersion,
                viewportResourceCompletionVersion: viewport.resourceCompletionVersion,
                frameIndex: Int64(frame.frameIndex), readbackCompleted: frame.readbackCompleted,
                windowBackgroundToken: candidateWindowBackgroundToken,
                windowBackgroundColorScheme: candidateWindowBackgroundColorScheme,
                consumedRequestEpoch: candidate.requestEpoch, selectionTransfer: candidate.selectionTransfer,
                candidateSelection: candidate.candidateSelection, selectionObservation: candidate.selectionObservation,
                residentSource: candidate.residentSource, modalReturn: candidate.modalReturn)
        } catch (_: Exception) {
            if (acceptedCandidate) {
                lastNativeFailure = "accepted_post_commit_exception"
                close()
                return false
            }
            if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) {
                cancelNativePreparation(candidate)
            }
            return rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                selectionTransfer: candidate.selectionTransfer, reason: "prepared_candidate_exception")
        } finally {
            if (!acceptedCandidate) {
                if (let Some(intent) <- candidate.modalReturn) {
                    let retained = match (preparation.nativeCandidate()) {
                        case Some(value) => value.preparationId == candidate.preparationId
                        case None => false
                    }
                    let pending = match (presentSettlement.pending()) {
                        case Some(value) => match (value.modalReturn) {
                            case Some(returning) => returning.request == intent.request
                            case None => false
                        }
                        case None => false
                    }
                    if (!retained && !pending) {
                        this.terminateCandidateModalReturn(intent,
                            if (lastNativeFailure != "none") { lastNativeFailure } else { "candidate_rejected" })
                    }
                }
            }
            this.endOwnerTracePhase(78u32, submitSpan, request: candidate.preparationId)
        }
    }

    private func elapsedNanoseconds(started: MonoTime): Int64 {
        let elapsed = (MonoTime.now() - started).toNanoseconds()
        return if (elapsed >= 0) {
            elapsed
        } else {
            0
        }
    }
    /// The text editor a closing non-modal layer should hand the keyboard to:
    /// the field the person focused while the layer was open when it still exists
    /// in the scene, otherwise the editor the layer displaced when it opened.
    /// A menu that focuses its own text field would otherwise replace the page
    /// bookmark with a node that disappears together with the layer.
    private func returnTextBookmark(root: CjguiComposableUiNode, scene: CjguiComposableUiScene,
        layerId: String): ?CjguiComposableUiPageFocusBookmark {
        var candidates = ArrayList<CjguiComposableUiPageFocusBookmark>()
        if (let Some(bookmark) <- lastTextFocusBookmark) { candidates.add(bookmark) }
        if (let Some(bookmark) <- layerFocus.displacedBookmark(layerId)) { candidates.add(bookmark) }
        for (bookmark in candidates) {
            if (!cjguiFocusTreeContainsNode(root, bookmark.nodeId)) { continue }
            let node = scene.nodeForId(bookmark.nodeId)
            if (this.modalBookmarkMatches(bookmark, node) && node.canReceiveFocus() &&
                cjguiEditableTextFocusKind(node.nodeKind)) {
                return Some(bookmark)
            }
        }
        return None
    }

    private func liveTextBookmark(bookmark: CjguiComposableUiPageFocusBookmark, root: CjguiComposableUiNode): Bool {
        if (!cjguiFocusTreeContainsNode(root, bookmark.nodeId)) { return false }
        let node = nativeInputScene.nodeForId(bookmark.nodeId)
        return this.modalBookmarkMatches(bookmark, node) && node.canReceiveFocus() &&
            cjguiEditableTextFocusKind(node.nodeKind)
    }

    private func modalBookmarkMatches(bookmark: CjguiComposableUiPageFocusBookmark,
        node: CjguiComposableUiLayoutNode): Bool {
        return bookmark.windowSession == windowSessionIdentity && bookmark.nodeId == node.nodeId &&
            bookmark.resourceId == node.resourceId && bookmark.nodeKind == node.nodeKind &&
            bookmark.semanticId == node.semanticId && bookmark.semanticIncarnation == node.semanticIncarnation &&
            bookmark.fieldId == node.fieldId && bookmark.operationResourceId == node.operationResourceId &&
            bookmark.operationActionName == node.operationActionName
    }

    // One bounded diagnostic stream orders candidate facts, accepted focus,
    // owner calibration and native receipts. It never advances a session.
    private func traceInputLink(stage: String, details: String): Unit {
        if (!inputLinkTraceEnabled || inputLinkTraceRows > 4096u64) { return }
        inputLinkTraceRows += 1u64
        if (inputLinkTraceRows > 4096u64) {
            getStdOut().writeln("CJGUI_INPUT_LINK stage=truncated source=owner")
            return
        }
        let generation = cjguiInputLinkTraceGeneration(sessionToken)
        getStdOut().writeln("CJGUI_INPUT_LINK session=${sessionToken} generation=${generation} stage=${stage} " +
            "ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} ${details}")
    }

    private let preparationHandoffTraceEnabled: Bool = getVariable("CJGUI_PREPARATION_SOURCE_FIRST_REFUSAL") == Some("1")
    private func traceFallbackCandidate(stage: UInt32, status: Int32,
        candidate: CjguiComposableUiPreparedCandidate, transfer: UInt64, extra!: UInt64 = 0u64): Unit {
        if (!preparationHandoffTraceEnabled) { return }
        let handoff = ownerHandoff.current()
        if (handoff.isNone()) { return }
        var identity = 0u64; var owner: Int64 = -1; var context: Int64 = -1
        var start = UInt64.Max; var end = UInt64.Max
        if (let Some(value) <- handoff) {
            identity = value.identity; owner = value.presentationBefore.version; context = value.context
            if (let Some(source) <- value.sourceCompletion) {
                if (source.sourceStartByte >= 0) { start = UInt64(source.sourceStartByte) }
                if (source.sourceEndByte >= 0) { end = UInt64(source.sourceEndByte) }
            }
        }
        let flags = (if (candidate.nativeStaged) { 1u64 } else { 0u64 }) | (extra << 1)
        let actualTransfer = if (transfer != 0u64) { transfer }
            else if (let Some(value) <- candidate.selectionTransfer) { value.context.candidate.transferId }
            else { 0u64 }
        internalRendererFallbackTrace(sessionToken, cjguiInputLinkTraceGeneration(sessionToken), identity,
            candidate.preparationId, stage, status, UInt64(candidate.previousScene.version),
            UInt64(candidate.paintScene.version), UInt64(candidate.requestEpoch), candidate.bindingEpoch,
            actualTransfer, owner, context, 0u64, 0u64, start, end, flags)
    }
    private func traceFallbackReject(status: Int32, reason: String,
        transfer: ?CjguiCandidateSelectionTransfer): Unit {
        if (!preparationHandoffTraceEnabled) { return }
        if (ownerHandoff.current().isNone()) { return }
        var identity = 0u64; var owner: Int64 = -1; var context: Int64 = -1
        if (let Some(value) <- ownerHandoff.current()) {
            identity = value.identity; owner = value.presentationBefore.version; context = value.context
        }
        let transferId = if (let Some(value) <- transfer) { value.context.candidate.transferId } else { 0u64 }
        let reasonCode = if (reason == "candidate_selection_superseded") { 1u64 }
            else if (reason == "drawable_preparation_failed") { 2u64 }
            else if (reason == "prepared_candidate_exception") { 3u64 }
            else if (reason == "scroll_origin_anchor_superseded") { 4u64 }
            else { 0u64 }
        internalRendererFallbackTrace(sessionToken, cjguiInputLinkTraceGeneration(sessionToken), identity,
            0u64, 13u32, status, UInt64(nativeInputScene.version), 0u64, UInt64(refreshRequestEpoch),
            textSessionBindingEpoch, transferId, owner, context, 0u64, 0u64, UInt64.Max, UInt64.Max, reasonCode)
    }
    private func traceFallbackAccepted(scene: Int64, base: Int64, request: Int64,
        transfer: ?CjguiCandidateSelectionTransfer): Unit {
        if (!preparationHandoffTraceEnabled) { return }
        if (let Some(value) <- ownerHandoff.current()) {
            let transferId = if (let Some(item) <- transfer) { item.context.candidate.transferId } else { 0u64 }
            internalRendererFallbackTrace(sessionToken, cjguiInputLinkTraceGeneration(sessionToken), value.identity,
                0u64, 20u32, CJGUI_INTERNAL_RENDERER_OK, UInt64(base), UInt64(scene), UInt64(request),
                textSessionBindingEpoch, transferId, value.presentationBefore.version, value.context,
                0u64, 0u64, UInt64.Max, UInt64.Max, 0u64)
        }
    }

    private func traceModalReturn(stage: String, details: String): Unit {
        if (!modalReturns.traceEnabled() || modalReturns.traceSequence() > 2048u64) { return }
        let modalTraceSequence = modalReturns.nextTraceSequence()
        if (modalReturns.traceSequence() > 2048u64) {
            getStdOut().writeln("CJGUI_MODAL_FLOW seq=${modalTraceSequence} stage=trace_limit truncated=true")
            getStdOut().flush()
            return
        }
        var calibration = false
        var composition = false
        var mirrorVersion: Int64 = -1
        var sourceVersion: Int64 = -1
        if (let Some(session) <- ownedTextSession) {
            calibration = session.awaitingCalibration()
            composition = session.hasComposition()
            let mirror = session.mirrorSnapshot()
            mirrorVersion = mirror.contentVersion; sourceVersion = mirror.sourceVersion
        }
        getStdOut().writeln("CJGUI_MODAL_FLOW seq=${modalTraceSequence} " +
            "ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} session=${sessionToken} stage=${stage} " +
            "accepted=${nativeInputScene.version} focus=${focusedNodeId}:${focusedResourceId}:${focusedNodeKind} " +
            "active=[${layerFocus.modalLayerId()}] anchor=${layerFocus.restoreNodeId()} binding=${textSessionBindingEpoch} " +
            "owned=${ownedTextSessionNodeId}:${ownedTextSessionResourceId}:${ownedTextSessionNodeKind} " +
            "calibration=${calibration} composition=${composition} mirror=${mirrorVersion} source=${sourceVersion} " +
            "restore=${modalReturns.restoreId()}:${modalReturns.outcome()} ${details}")
        getStdOut().flush()
    }

    private func traceModalCandidate(stage: String, root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene): Unit {
        if (!modalReturns.traceEnabled()) { return }
        let layer = cjguiTopModalFocusLayer(root)
        if (layerFocus.modalLayerId().isEmpty() && layer.isNone()) { return }
        let candidate = match (layer) {
            case Some(value) => "modal=[${value.layerId()}] candidate_anchor=${value.layerAnchorNodeId()} initial=${value.layerInitialFocusNodeId()}"
            case None => "modal=[] candidate_anchor=-1 initial=-1"
        }
        this.traceModalReturn(stage, "candidate=${scene.version} root=${root.nodeId} ${candidate}")
    }

    private func rememberModalReturnPosition(root: CjguiComposableUiNode): Unit {
        modalReturns.rememberReturnPosition(root, installedSourceFacts(), layerFocus, lastTextFocusBookmark,
            selectionCompletionPublication, { bookmark, target => this.modalBookmarkMatches(bookmark, target) },
            { intent, reason => this.terminateCandidateModalReturn(intent, reason) }, { stage, detail => this.traceModalReturn(stage, detail) })
    }

    /// Observation only. A focused responder is not an installed selection.
    /// Terminal failures cancel a panel confirmation; callers may reopen it.
    /// Stability: experimental.
    public func modalReturnPositionState(target: CjguiComposableUiNodeReference): String {
        return modalReturns.returnPositionState(identityRegistry.acceptedNodeIdForReference(target),
            installedSourceFacts(), layerFocus, selectionRestore)
    }

    private func restoreModalReturnPosition(nodeId: Int64): Bool {
        return modalReturns.restorePosition(nodeId, installedSourceFacts(), { => nativeInputScene.version },
            { => this.requestOwnedSelectionRestore() }, { => this.pendingSelectionRestoreId() },
            { id => this.freezeAcceptedSelection(id) },
            { ticket, anchor, focus, start, end => this.requestAcceptedSelectionRestore(ticket, anchor, focus, start, end,
                { => }, sourceCoordinatesAreBytes: true) }, { id => this.focusProjectedNode(id) }, { start, end =>
                    focusedSelectionStart = start
                    focusedSelectionEnd = end
                }, { failure => lastNativeFailure = failure }, { stage, detail => this.traceModalReturn(stage, detail) })
    }

    /// Coordinate the owned mirror and selection with the closing candidate's
    /// published body BEFORE any candidate basis is frozen. The source adapter
    /// owns the replacement policy (a generated field's external whole-value
    /// write moves its choice to the end); this window only adopts the exact
    /// body that candidate publishes. No owner write happens here.
    private func coordinateOwnedModalReturnSelection(root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene): Unit {
        this.traceModalCandidate("coordinate_begin", root, scene)
        if (layerFocus.modalLayerId().size == 0 || cjguiTopModalFocusLayer(root).isSome() || layerFocus.restoreNodeId() < 0) { return }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return }
        if (!session.isBound() || session.hasComposition() || session.awaitingCalibration()) { return }
        let target = scene.nodeForId(layerFocus.restoreNodeId())
        if (target.nodeId != ownedTextSessionNodeId || target.resourceId != ownedTextSessionResourceId ||
            target.nodeKind != ownedTextSessionNodeKind) { return }
        let _ = session.refreshMirrorForAcceptedScene(target.value)
        if (modalReturns.traceEnabled()) { this.traceModalReturn("coordinate_end", "target=${target.nodeId}") }
    }

    /// Consume the selection the owner/source adapter has already provided for
    /// the closing candidate. Candidate preparation never invents or writes a
    /// selection; an invalid mapping stays a named failure.

    private func terminatePendingModalExit(reason: String): Unit {
        modalReturns.terminateExit(reason, sessionToken)
    }

    /// Experimental. Called only by the focused inline control's dismissal.
    /// The next declaration must remove its real scope. The normal mapped
    /// restore subsequently supplies the target; this does not request focus.
    public func retainInlineDismissalUntilOwnedRestore(): Bool {
        return modalReturns.retainInlineDismissal(installedSourceFacts(), layerFocus, renderedRoot, focusedNodeId,
            { stage, detail => this.traceModalReturn(stage, detail) })
    }

    private func inlineDismissalSourceCurrent(returning: CjguiInlineDismissalReturn): Bool {
        return modalReturns.inlineSourceCurrent(returning, installedSourceFacts())
    }

    private func matchingInlineDismissalRestore(ticket: CjguiAcceptedSelectionTicket,
        anchor: Int64, focus: Int64): ?CjguiInlineDismissalReturn {
        return modalReturns.matchingInlineRestore(ticket, anchor, focus, installedSourceFacts())
    }

    private func inlineDismissalAwaitingClose(returning: CjguiInlineDismissalReturn): Bool {
        return modalReturns.inlineAwaitingClose(returning, installedSourceFacts(), layerFocus, focusedNodeId)
    }

    private func retireInlineDismissalReturn(returning: CjguiInlineDismissalReturn, reason: String): Unit {
        modalReturns.retireInline(returning, reason, sessionToken)
    }

    private func settleModalExitFromRoot(root: CjguiComposableUiNode): Unit {
        modalReturns.settleExitFromRoot(root, layerFocus, sessionToken)
    }

    /// A closing candidate cannot install its atomic return. Clear the carrier
    /// and publish a terminal reason so the layer may still close through the
    /// ordinary restore path; never leave the panel waiting on a stale carrier.
    private func abandonCandidateModalReturn(reason: String): Unit {
        modalReturns.abandonCandidate(reason, sessionToken, { intent, reason => this.terminateCandidateModalReturn(intent, reason) },
            { stage, detail => this.traceModalReturn(stage, detail) })
    }

    private func prepareCandidateModalReturn(root: CjguiComposableUiNode,
        scene: CjguiComposableUiScene, preparation: UInt64): ?CjguiCandidateModalReturn {
        this.traceModalCandidate("prepare_return", root, scene)
        return modalReturns.prepareCandidate(root, scene, preparation, installedSourceFacts(), layerFocus, selectionRestore, lastTextFocusBookmark,
            { layer => this.returnTextBookmark(root, scene, layer) },
            { bookmark, node => this.modalBookmarkMatches(bookmark, node) },
            { intent, reason => this.terminateCandidateModalReturn(intent, reason) }, { stage, detail => this.traceModalReturn(stage, detail) })
    }

    private func prepareCandidateLayerFocus(target: CjguiComposableUiLayoutNode,
        scene: CjguiComposableUiScene, preparation: UInt64,
        opensInlineLayer!: Bool = false): ?CjguiCandidateModalReturn {
        return modalReturns.prepareLayerFocus(target, scene, preparation, installedSourceFacts(), layerFocus, selectionRestore,
            { intent, reason => this.terminateCandidateModalReturn(intent, reason) }, opensInlineLayer)
    }

    private func modalReturnCarrierMatches(intent: CjguiCandidateModalReturn): Bool {
        return modalReturns.carrierMatches(intent)
    }

    private func candidateModalReturnIsCurrent(intent: CjguiCandidateModalReturn): Bool {
        return modalReturns.candidateIsCurrent(intent, installedSourceFacts(), layerFocus)
    }

    // The scene carrier is only metadata after its own selection restore has
    // reached a terminal result. Native ACK/recovery and caret-input obligations
    // remain governed by their existing separate preflight gates.
    private func retireTerminalModalReturnCarrier(intent: CjguiCandidateModalReturn): Unit {
        modalReturns.retireTerminalCarrier(intent, selectionRestore)
    }

    private func terminateCandidateModalReturn(intent: CjguiCandidateModalReturn, reason: String): Unit {
        modalReturns.terminateCandidate(intent, reason, sessionToken, selectionRestore, { requestId, reason => this.finishSelectionRestore(requestId, reason) },
            { failure => lastNativeFailure = failure }, { stage, detail => this.traceModalReturn(stage, detail) })
    }

    private func consumeCandidateModalReturn(intent: CjguiCandidateModalReturn): Bool {
        // Old rolled-back carriers cannot consume or terminate a replacement,
        // and a late cancellation cannot overwrite an already installed fact.
        if (!this.modalReturnCarrierMatches(intent)) { return false }
        let (status, receipt) = internalRendererModalReturnReceipt(sessionToken,
            UInt64(intent.scene), UInt64(intent.request))
        if (modalReturns.traceEnabled()) { this.traceModalReturn("native_receipt",
            "request=${intent.request} candidate=${intent.scene} status=${status} receipt=${receipt}") }
        return this.finishCandidateModalReturn(intent, status, receipt)
    }

    private func finishCandidateModalReturn(intent: CjguiCandidateModalReturn,
        status: Int32, receipt: Array<UInt64>): Bool {
        return modalReturns.finishCandidate(intent, status, receipt, installedSourceFacts(), selectionRestore,
            { id, selection => this.recordProjectedFocus(nativeInputScene.nodeForId(id), installedRange: selection) },
            { => this.enqueueOwnedSelectionRestore(false, traceOrigin: "modal_owned_return") },
            { requestId, reason => this.finishSelectionRestore(requestId, reason) }, { failure => lastNativeFailure = failure }, { stage, detail => this.traceModalReturn(stage, detail) })
    }

    private func updateModalFocus(root: CjguiComposableUiNode,
        modalReturn!: ?CjguiCandidateModalReturn = None, focusAlreadyChosen!: Bool = false): Unit {
        let traceTransition = modalReturns.traceEnabled() &&
            (layerFocus.modalLayerId().size > 0 || cjguiTopModalFocusLayer(root).isSome())
        if (traceTransition) { this.traceModalCandidate("update_modal_before", root, nativeInputScene) }
        let visibleLayers = ArrayList<CjguiComposableUiNode>()
        cjguiCollectFocusLayers(root, visibleLayers)
        let layersChanged = !layerFocus.matchesAcceptedLayers(visibleLayers)
        var didSetFocus = focusAlreadyChosen
        var attemptedReturn = false
        if (let Some(intent) <- modalReturn) {
            attemptedReturn = true
            let acceptedReturn = this.consumeCandidateModalReturn(intent)
            didSetFocus = didSetFocus || acceptedReturn
        }
        match (layerFocus.updateModal(cjguiTopModalFocusLayer(root))) {
            case CjguiWindowModalFocusChange.Enter(initialNodeId) =>
                if (!didSetFocus && initialNodeId >= 0) {
                    didSetFocus = this.focusLayerInitialNode(initialNodeId)
                }
            case CjguiWindowModalFocusChange.Leave(restoreNodeId) =>
                if (restoreNodeId >= 0) {
                    // A source editor must reinstall its prior owner choice
                    // after the modal query proxy has displaced it.
                    attemptedReturn = true
                    if (!didSetFocus) {
                        didSetFocus = if (let Some(intent) <- modalReturn) {
                            this.consumeCandidateModalReturn(intent)
                        } else { this.restoreModalReturnPosition(restoreNodeId) }
                    }
                }
            case CjguiWindowModalFocusChange.Unchanged => ()
        }
        if (!didSetFocus && !attemptedReturn) {
            let (restoreNodeId, textBookmark) = layerFocus.focusAfterLayerClose(visibleLayers, root,
                nativeInputScene, lastTextFocusBookmark, { bookmark => this.liveTextBookmark(bookmark, root) })
            if (let Some(bookmark) <- textBookmark) { modalReturns.rememberTextBookmark(Some(bookmark)) }
            if (restoreNodeId >= 0) { didSetFocus = this.restoreModalReturnPosition(restoreNodeId) }
        }
        if (!didSetFocus) {
            let nodeId = layerFocus.focusAfterLayerOpen(visibleLayers, renderedScene, lastTextFocusBookmark)
            if (nodeId >= 0) { didSetFocus = this.focusLayerInitialNode(nodeId) }
        }
        if (layerFocus.modalLayerId() == "") {
            modalReturns.clearSelectionCoordinates()
            if (didSetFocus) { modalReturns.rememberTextBookmark(None) }
        }
        if (let Some(bookmark) <- modalReturns.textBookmark()) {
            if (!this.modalBookmarkMatches(bookmark, nativeInputScene.nodeForId(bookmark.nodeId))) {
                modalReturns.rememberTextBookmark(None)
            }
        }
        layerFocus.acceptLayers(visibleLayers, renderedScene)
        if (layersChanged) {
            interactionVersion += 1
        }
        if (traceTransition) { this.traceModalReturn("update_modal_after",
            "attempted=${attemptedReturn} did_focus=${didSetFocus} layers=${layerFocus.acceptedLayerCount()}") }
    }
    /// Keep the framework's focus projection in step with a focus move that
    /// it requested while committing a new scene.  Native objects stay
    /// private; Cangjie records only the same stable layout identity used for
    /// every FIFO event.
    /// Focus the layout node declared with this scoped identity, when the
    /// accepted scene still contains it. A controller whose own model moved its
    /// focus (for example tree keyboard navigation) calls this so the native
    /// focus, the component's logical focus and the materialized row stay one
    /// thing: a later key event is routed by the native focus, and a row removed
    /// in between would otherwise leave the keyboard with no target.
    ///
    /// Experimental: the identity vocabulary is the same one the component
    /// declaration uses; nothing native crosses this boundary.
    public func focusScopedNode(scope: CjguiComposableUiIdentityScope, localKey: String): Bool {
        focusRequests.clearSemanticTarget()
        let reference = CjguiComposableUiNodeReference.scoped(scope, localKey)
        let nodeId = identityRegistry.acceptedNodeIdForReference(reference)
        if (nodeId >= 0 && revealAcceptedNodeIfNeeded(nodeId)) {
            // The target exists but is outside the visible part of its scroll
            // viewport. Reveal it, remember the SAME request, and let the commit
            // that makes it visible satisfy the focus: keyboard navigation must
            // reach an editor below the fold instead of silently doing nothing.
            focusRequests.rememberScopedFocus(scope, localKey)
            requestRefresh()
            return false
        }
        if (nodeId < 0) {
            // The row may only exist once the scene that materializes it has
            // been accepted (an off-screen tree target that was just revealed).
            // Remember the request and retry right after the next commit
            // instead of dropping it and leaving the keyboard without a target.
            focusRequests.rememberScopedFocus(scope, localKey)
            return false
        }
        focusRequests.clearScopedFocus()
        return focusProjectedNode(nodeId)
    }

    /// Satisfies a focus request whose row was not in the accepted scene yet.
    private func flushPendingScopedFocus(): Unit {
        if (let Some((scope, key)) <- focusRequests.takeScopedFocus()) {
            let _ = focusScopedNode(scope, key)
        }
    }

    /// Focus a node named by the accepted scene's semantic identity. Generated
    /// controls expose that identity through accepted instances, and do not
    /// require a caller to know native ids or invent a scoped declaration.
    /// A reveal can need one more accepted scene; the saved request is valid
    /// only while the same owner binding and incarnation survive that commit.
    /// Focus one accepted node by id (E/macOS 连续写作)：产品按钮处理器（撤销/
    /// 重做等）把框架焦点移到按钮后，用它把 IME 焦点还给 caret 所在的文字节点
    /// ——走同一正式 focus 路径（安装代理文本与 responder），不是私自改状态。
    public func focusAcceptedNodeById(nodeId: Int64): Bool {
        let phaseStarted = this.ownerPhaseStarted()
        try {
        focusRequests.clearSemanticTarget()
        if (!isWindowOpen || nodeId < 0) {
            lastNativeFailure = "focus_request_invalid"
            return false
        }
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.canReceiveFocus()) {
            lastNativeFailure = "focus_target_missing"
            return false
        }
        cancelPreparedCandidate("accepted_focus")
        if (revealAcceptedNodeIfNeeded(node.nodeId)) {
            focusRequests.rememberSemanticFocus(node, currentAcceptedBindingEpoch(node))
            focusRequests.clearScopedFocus()
            requestRefresh()
            return true
        }
        return focusProjectedNode(node.nodeId)
        } finally {
            this.traceOwnerPhase("focus_accepted", phaseStarted)
        }
    }

    public func focusAcceptedSemanticNode(semanticId: String): Bool {
        focusRequests.resetSemanticFocus()
        if (!isWindowOpen || semanticId.size == 0) {
            lastNativeFailure = "focus_request_invalid"
            return false
        }
        for (node in nativeInputScene.nodes()) {
            if (node.semanticId != semanticId || !node.canReceiveFocus()) { continue }
            focusRequests.clearScopedFocus()
            if (revealAcceptedNodeIfNeeded(node.nodeId)) {
                focusRequests.rememberSemanticFocus(node, currentAcceptedBindingEpoch(node))
                requestRefresh()
                return true
            }
            if (focusProjectedNode(node.nodeId)) {
                return true
            }
            if (lastNativeFailure == "focus_native_unavailable" &&
                focusRequests.semanticRetryAllowed()) {
                focusRequests.rememberSemanticFocus(node, currentAcceptedBindingEpoch(node))
                requestRefresh()
            }
            return false
        }
        lastNativeFailure = "focus_semantic_target_missing"
        return false
    }

    /// Experimental. Focus and reveal a UTF-8 byte range of one accepted
    /// ordinary multiline editor. The owner validates its content version
    /// before calling and records the selection after "installed". The window
    /// checks the accepted scene, node, resource and exact body. No document
    /// edit is dispatched here. Window interaction readback uses UTF-16.
    /// This is an owner-turn operation; an outstanding scene or input refuses
    /// immediately. A caller must revalidate the original target to try later.
    public func locateAcceptedMultilineRange(nodeId: Int64, resourceId: Int64, sceneVersion: Int64,
        value: String, startByte: Int64, endByte: Int64): String {
        return this.installAcceptedMultilineSelection(nodeId, resourceId, sceneVersion, value,
            startByte, endByte, preserveViewport: false)
    }

    /// Experimental macOS page return. After an explicit document-open intent,
    /// focus the accepted ordinary multiline editor and restore its saved
    /// UTF-16 half-open selection while retaining its reading viewport.
    /// Call on the owner turn, after validating document identity and version.
    /// Keep an already restored page bookmark. Another accepted text focus or
    /// an outstanding scene/input is grounds to refuse the restore.
    public func restoreAcceptedMultilineSelection(nodeId: Int64, resourceId: Int64, sceneVersion: Int64,
        value: String, start16: Int64, end16: Int64): String {
        return this.installAcceptedMultilineSelection(nodeId, resourceId, sceneVersion, value,
            start16, end16, preserveViewport: true)
    }

    private func installAcceptedMultilineSelection(nodeId: Int64, resourceId: Int64, sceneVersion: Int64,
        value: String, start: Int64, end: Int64, preserveViewport!: Bool): String {
        if (!isWindowOpen || this.closeStopsNewOwnerWork()) { return "window_unavailable" }
        if (sceneVersion <= 0 || sceneVersion != nativeInputScene.version) { return "stale_scene" }
        if (presentSettlement.hasPending() || preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome() ||
            selectionRestore.pending().isSome() || textSelectionTransfer.installInProgress() || activationPrefixPending()) {
            return "selection_busy"
        }
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || node.resourceId != resourceId || node.value != value ||
            node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || !node.canReceiveFocus() || node.isReadOnly ||
            (layerFocus.modalLayerId().size > 0 && node.inputScopeId != layerFocus.modalLayerId())) {
            return "stale_text_target"
        }
        if (ownedTextSession.isSome() && nodeId == ownedTextSessionNodeId &&
            resourceId == ownedTextSessionResourceId) { return "owned_text_target" }
        if (preserveViewport && focusedNodeId >= 0 && focusedNodeId != nodeId) {
            let focused = nativeInputScene.nodeForId(focusedNodeId)
            if (focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
                focused.nodeKind == focusedNodeKind && focused.canReceiveFocus() &&
                (cjguiEditableTextFocusKind(focused.nodeKind) || focused.nodeKind == CJGUI_COMPOSABLE_UI_TEXT)) {
                return "text_focus_retained"
            }
        }
        if (start < 0 || end < start) { return "invalid_text_boundary" }
        let (start16, end16) = if (preserveViewport) { (start, end) } else {
            let first = match (cjguiUtf8OffsetToUtf16(value, start)) {
                case Some(units) => units
                case None => return "invalid_text_boundary"
            }
            let last = match (cjguiUtf8OffsetToUtf16(value, end)) {
                case Some(units) => units
                case None => return "invalid_text_boundary"
            }
            if ((start < value.size && !this.isMultilineLocateBoundary(value, start)) ||
                (end != start && end < value.size && !this.isMultilineLocateBoundary(value, end))) {
                return "invalid_text_boundary"
            }
            (first, last)
        }
        let result = internalRendererLocateComposableMultiline(sessionToken, nodeId, resourceId, sceneVersion,
            value, start16, end16, preserveViewport)
        if (result == CJGUI_INTERNAL_RENDERER_OK) {
            rememberInteraction(node, CJGUI_COMPOSABLE_UI_EVENT_SELECTION_CHANGED, start16, end16)
            return "installed"
        }
        if (result == CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID) { return "invalid_text_boundary" }
        if (result == CJGUI_INTERNAL_RENDERER_SCENE_STALE ||
            result == CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND) { return "stale_text_target" }
        if (result == CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING) { return "selection_busy" }
        if (result == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) { return "unsupported_backend" }
        if (result == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) { return "text_target_clipped" }
        return "selection_native_refused"
    }

    @When[os == "macOS"]
    private func isMultilineLocateBoundary(value: String, offset: Int64): Bool {
        if (offset == 0) { return true }
        if (let Some(cluster) <- cjguiGraphemeClusterRangeUtf8(value, offset)) {
            return cluster[0] == offset
        }
        return false
    }

    @When[os != "macOS"]
    private func isMultilineLocateBoundary(value: String, offset: Int64): Bool { return true }

    /// A new layer may name an initial row that the accepted scene already
    /// contains but a constrained viewport clips completely. Reveal it through
    /// the ordinary scroll planner and remember the SAME accepted node for the
    /// commit that makes it visible; a direct focus would refuse a fully
    /// clipped node. Closing or replacing the layer drops the pending target
    /// because the flush below also compares the accepted layer identity.
    private func focusLayerInitialNode(nodeId: Int64): Bool {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.canReceiveFocus()) {
            lastNativeFailure = "focus_target_unavailable"
            return false
        }
        if (revealAcceptedNodeIfNeeded(nodeId)) {
            focusRequests.rememberSemanticFocus(node, currentAcceptedBindingEpoch(node), fresh: true)
            focusRequests.clearScopedFocus()
            requestRefresh()
            return true
        }
        return focusProjectedNode(nodeId)
    }

    private func flushPendingSemanticFocus(): Unit {
        if (!focusRequests.hasPendingSemanticFocus()) { return }
        focusRequests.flushPendingSemanticFocus(nativeInputScene,
            { node => this.currentAcceptedBindingEpoch(node) },
            { nodeId => this.revealAcceptedNodeIfNeeded(nodeId) },
            { nodeId => this.focusProjectedNode(nodeId) },
            { => lastNativeFailure },
            { failure => lastNativeFailure = failure },
            { => this.requestRefresh() })
    }

    private func isSplitSizeNavigation(text: String): Bool {
        return text == "left" || text == "right" || text == "up" || text == "down"
    }

    /// The keyboard size rule for a state-bound divider: the same ±8 nudge the
    /// handwritten split uses, bounded by the framework's ONE rule against the
    /// track the ACCEPTED scene really solved. Returns true when the size moved.
    private func applySplitStateKeyboardStep(node: CjguiComposableUiLayoutNode, text: String): Bool {
        if (let Some(state) <- cjguiWindowSplitStateForDivider(node)) {
            let direction = if (text == "left" || text == "up") {
                -1
            } else if (text == "right" || text == "down") {
                1
            } else {
                0
            }
            if (direction == 0) {
                return false
            }
            // The nudge starts from the size the ACCEPTED scene really shows when
            // one exists, so a not-yet-solved request cannot compound.
            let before = if (state.acceptedTrack() > 0) {
                state.acceptedFirstSize()
            } else {
                state.firstSize()
            }
            // A bounded ±8 nudge: the ONE rule below still clamps it to the
            // accepted track and to both declared minimums.
            let requested = if (direction < 0) {
                if (before < 8) {
                    0
                } else {
                    before - 8
                }
            } else if (before > Int64.Max - 8) {
                Int64.Max
            } else {
                before + 8
            }
            let _ = state.applyAcceptedFirstSize(requested)
            return state.firstSize() != before
        }
        return false
    }

    /// ONE tab view intent, shared by pointer activation and the keyboard: a
    /// title whose container bound shared tab view state is owned by the
    /// framework, so switching a page never invents a business write and never
    /// depends on which author built the container. Returns true when the active
    /// page moved and the caller must present a new projection.
    private func applyTabsActivationStep(node: CjguiComposableUiLayoutNode): Bool {
        if (!node.isTabTitle() || !node.isEnabled) {
            return false
        }
        if (let Some(state) <- node.tabsState) {
            // The page being LEFT keeps the person's place: the accepted scene is
            // still presenting it, so this is the moment the bookmark is exact.
            if (focusedNodeId >= 0) {
                let focused = nativeInputScene.nodeForId(focusedNodeId)
                if (focused.nodeId == focusedNodeId) {
                    refreshPageFocusBookmark(focused)
                }
            }
            if (state.select(node.tabsPageKey)) {
                // The focus/selection restore is driven by the commit that really
                // presents the new page (see restorePageFocusAfterAcceptedScene).
                return true
            }
            // The page is already active: the intent is consumed (the title is
            // framework-owned) even though nothing has to be re-presented.
            return true
        }
        return false
    }

    // Internal native focus metadata is a projection of the same tabs state
    // that owns page selection. The native side chooses one Tab stop per group
    // and falls back to its first enabled title if the selected key vanished.

    // Epochs are derived against the last accepted scene and published only
    // after native acceptance. The accepted projection version is monotonic;
    // using it for a changed binding distinguishes remove/recreate and ABA.
    private func acceptedBindingEpochForKey(nodeId: Int64, key: String): UInt64 {
        if (let Some((acceptedKey, epoch)) <- acceptedSemanticBindings.get(nodeId)) {
            if (acceptedKey == key) { return epoch }
        }
        return 0u64
    }

    private func candidateBindingEpoch(node: CjguiComposableUiLayoutNode, version: Int64): UInt64 {
        let prior = acceptedBindingEpochForKey(node.nodeId, cjguiWindowNativeSemanticBindingKey(node))
        return if (prior == 0u64) { UInt64(version) } else { prior }
    }
    private func publishAcceptedBindingEpochs(scene: CjguiComposableUiScene): Unit {
        // Prepared packets walk the new layout in order. A retained node may
        // now precede its old index, so binding lookup uses the whole accepted
        // scene rather than the old prefix the packet has visited so far.
        let bindings = HashMap<Int64, (String, UInt64)>()
        for (node in scene.nodes()) {
            let key = cjguiWindowNativeSemanticBindingKey(node)
            let prior = acceptedBindingEpochForKey(node.nodeId, key)
            let epoch = if (prior == 0u64) { UInt64(scene.version) } else { prior }
            bindings.add(node.nodeId, (key, epoch))
        }
        acceptedSemanticBindings = bindings
        scrollState.publishAcceptedWheelBindings(scene)
    }

    private func currentAcceptedBindingEpoch(node: CjguiComposableUiLayoutNode): UInt64 {
        return acceptedBindingEpochForKey(node.nodeId, cjguiWindowNativeSemanticBindingKey(node))
    }

    private func nativeSceneBatchDeadlineNs(): UInt64 {
        if (let Some(budget) <- ownerTurnBudget) {
            let remaining = budget.remainingMicroseconds()
            if (remaining <= 0) { return 1u64 }
            if (remaining > 1_000_000) { return 0u64 }
            let now = Int64(unsafe { cjgui_internal_renderer_owner_clock_ns() })
            return UInt64(now + remaining * 1000)
        }
        return 0u64
    }

    private func stageNativeSemanticMetadata(index: Int64, node: CjguiComposableUiLayoutNode): Int32 {
        return sceneNodeWriter.stageSemanticMetadata(sessionToken, index, node)
    }

    /// Moves the TITLE focus inside ONE accepted tab group. Left/Right only move
    /// the title focus; selecting a page stays the ordinary ACTIVATE interaction,
    /// so an arrow can never switch a page by itself. Disabled titles are skipped
    /// and both ends clamp, which keeps the rule deterministic for a person and
    /// for a program (a press at the end is simply consumed).
    private func applyTabsTitleNavigation(node: CjguiComposableUiLayoutNode, direction: String): Bool {
        let state = match (node.tabsState) {
            case Some(value) => value
            case None => return false
        }
        // The GROUP is the accepted tab container instance, identified by the
        // shared view-state object itself rather than by title text or a
        // controller-owned state machine.
        let groupIdentity = state.viewStateIdentity()
        let titles = ArrayList<CjguiComposableUiLayoutNode>()
        for (candidate in nativeInputScene.nodes()) {
            if (!candidate.isTabTitle()) {
                continue
            }
            if (let Some(candidateState) <- candidate.tabsState) {
                if (candidateState.viewStateIdentity() == groupIdentity) {
                    titles.add(candidate)
                }
            }
        }
        var current = -1
        var index = 0
        while (index < titles.size) {
            if (titles[index].nodeId == node.nodeId) {
                current = index
            }
            index += 1
        }
        if (current < 0) {
            return false
        }
        let step = if (direction == "left") {
            -1
        } else {
            1
        }
        var next = current + step
        while (next >= 0 && next < titles.size && !titles[next].isEnabled) {
            next += step
        }
        if (next < 0 || next >= titles.size) {
            return false
        }
        return focusProjectedNode(titles[next].nodeId)
    }

    /// Experimental stable-key reveal for an accepted virtual list. Uses its
    /// existing measured/sparse index and viewport; it never builds every row.
    /// True means the view request was accepted, not that a frame has presented.
    /// The declared viewport must match, so another collection cannot receive it.
    public func revealVirtualListItem(semanticId: String, itemKey: String,
        viewport: CjguiComposableUiScrollViewport): Bool {
        if (!isWindowOpen || semanticId.isEmpty() || itemKey.isEmpty()) {
            lastNativeFailure = "virtual_reveal_invalid"
            return false
        }
        var targetId: Int64 = -1
        for (node in nativeInputScene.nodes()) {
            if (node.semanticId == semanticId && node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA &&
                node.canReceiveFocus()) {
                targetId = node.nodeId
                break
            }
        }
        let declaration = match (cjguiWindowDeclaredNodeForId(renderedRoot, targetId)) {
            case Some(value) => value
            case None => lastNativeFailure = "virtual_reveal_target_missing"; return false
        }
        let declaredViewport = match (declaration.scrollViewport) {
            case Some(value) => value
            case None => lastNativeFailure = "virtual_reveal_viewport_missing"; return false
        }
        if (!refEq(declaredViewport, viewport)) {
            lastNativeFailure = "virtual_reveal_viewport_mismatch"
            return false
        }
        let state = match (declaration.virtualListState()) {
            case Some(value) => value
            case None => lastNativeFailure = "virtual_reveal_source_missing"; return false
        }
        let keyIsLive = if (let Some(source) <- declaration.variableHeightListSource()) {
            state.hasRevealKey(source, itemKey)
        } else if (let Some(source) <- declaration.virtualListSource()) {
            state.hasRevealKey(source, itemKey)
        } else { false }
        if (!keyIsLive) {
            lastNativeFailure = "virtual_reveal_key_missing"
            return false
        }
        // A rollback may change the source. Resolve again after cancellation;
        // no stale index from the preflight is used to mutate the view state.
        cancelPreparedCandidate("virtual_list_key_reveal")
        let found = if (let Some(source) <- declaration.variableHeightListSource()) {
            state.revealKey(source, itemKey)
        } else if (let Some(source) <- declaration.virtualListSource()) {
            state.revealKey(source, itemKey)
        } else { false }
        if (!found) {
            lastNativeFailure = "virtual_reveal_key_missing"
            return false
        }
        viewport.stopInertialScroll()
        let _ = viewport.requestOffset(state.scrollOffset())
        state.completeRevealViewportRequest(viewport)
        requestRefresh()
        return true
    }

    /// Reveals an accepted node that is outside the visible part of its scroll
    /// viewport. Returns true when a new offset was requested; the caller then
    /// re-focuses after the commit instead of focusing an unreachable node.
    private func revealAcceptedNodeIfNeeded(nodeId: Int64): Bool {
        return scrollState.revealAcceptedNodeIfNeeded(nativeInputScene, nodeId)
    }

    private func focusProjectedNode(nodeId: Int64, rememberBookmark!: Bool = true): Bool {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.canReceiveFocus()) {
            lastNativeFailure = "focus_target_unavailable"
            return false
        }
        // Focus must use the same accepted visual geometry as reveal, hit and
        // AX. A child can move independently of the owner of each clip.
        lastNativeFailure = "focus_target_geometry_unavailable"
        let geometry = match (nativeInputScene.visualGeometryForId(nodeId)) {
            case Some(value) => value
            case None => return false
        }
        let constraints = node.clipConstraints()
        if (constraints.size != geometry.clipCount()) {
            lastNativeFailure = "focus_target_geometry_unavailable"
            return false
        }
        let bounds = geometry.visualBounds(node.bounds)
        var left = bounds.x
        var top = bounds.y
        var right = bounds.x + bounds.width
        var bottom = bounds.y + bounds.height
        var clipIndex: Int64 = 0
        while (clipIndex < constraints.size) {
            let clip = geometry.visualClipAt(constraints, clipIndex)
            if (clip.x > left) { left = clip.x }
            if (clip.y > top) { top = clip.y }
            if (clip.x + clip.width < right) { right = clip.x + clip.width }
            if (clip.y + clip.height < bottom) { bottom = clip.y + clip.height }
            clipIndex += 1
        }
        if (right <= left || bottom <= top) {
            lastNativeFailure = "focus_target_fully_clipped"
            return false
        }
        let status = focusNativeStatus(nodeId)
        lastNativeStatus = status
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            lastNativeFailure = if (cjguiFocusNativeFailureIsRetryable(status)) {
                "focus_native_unavailable"
            } else {
                "focus_native_terminal"
            }
            return false
        }
        lastNativeFailure = "none"
        recordProjectedFocus(node, rememberBookmark: rememberBookmark)
        return true
    }
    // A committed common installation owns its native adapter. Legacy chain
    // absence cannot authorize replacing it. A stale common proof waits for
    // the common recovery path; it never falls through to first-focus arm.
    private func jointSourceRegistrationStatus(node: CjguiComposableUiLayoutNode): ?Int32 {
        if (!internalRendererInstalledRangeSupported()) { return None }
        let context = match (textSelectionTransfer.active()) {
            case Some(value) => value; case None => return None
        }
        let completed = match (this.installedSelectionCompletion()) {
            case Some(value) => value; case None => return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        if (!context.active || completed.transferId != context.candidate.transferId ||
            context.receipt.transferId != completed.transferId ||
            completed.windowSession != sessionToken || completed.windowInstanceToken != UInt64(instanceToken) ||
            completed.rendererSessionGeneration != installedSource.generation() ||
            completed.targetBindingEpoch != textSessionBindingEpoch ||
            completed.targetNodeId != node.nodeId || completed.targetResourceId != node.resourceId ||
            completed.targetNodeKind != node.nodeKind || completed.targetBody != node.value ||
            completed.targetSceneVersion != nativeInputScene.version ||
            completed.targetProxyGeneration != context.receipt.proxyGeneration ||
            completed.targetSelectionRevision != context.receipt.selectionRevision) {
            return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        let actual = match (internalRendererActiveInstalledRangeReceipt(sessionToken, completed.transferId)) {
            case Some(value) => value; case None => return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        // This existing query verifies the actual adapter, body, unconsumed
        // inputs and ACK boundary; it never arms, focuses or issues a receipt.
        if (actual.nonce != completed.transferId ||
            actual.rendererSessionGeneration != completed.rendererSessionGeneration ||
            actual.windowInstanceToken != completed.windowInstanceToken ||
            actual.bindingEpoch != completed.targetBindingEpoch ||
            actual.contextEpoch != UInt64(completed.semantic.contextEpoch) ||
            actual.ownerVersion != completed.sourceSelection.version ||
            actual.acceptedVersion != completed.sourceSelection.version ||
            actual.installedSceneVersion != UInt64(completed.targetSceneVersion) ||
            actual.nodeId != UInt64(completed.targetNodeId) || actual.resourceId != completed.targetResourceId ||
            actual.proxyGeneration != completed.targetProxyGeneration ||
            actual.selectionRevision != completed.targetSelectionRevision ||
            Int64(actual.actualSelectionStart16) != completed.targetSelectionStart16 ||
            Int64(actual.actualSelectionEnd16) != completed.targetSelectionEnd16) {
            return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        return Some(CJGUI_INTERNAL_RENDERER_OK)
    }

    private func focusNativeStatus(nodeId: Int64): Int32 {
        if (let Some(status) <- focusRequests.nextNativeTestStatus()) { return status }
        let node = nativeInputScene.nodeForId(nodeId)
        let sourceOwned = internalRendererSourceRangeSupported() && textRangeEditDeltaDeliveryEnabled &&
            nodeId == ownedTextSessionNodeId && node.resourceId == ownedTextSessionResourceId &&
            node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        if (!sourceOwned) { return internalRendererFocusComposableNode(sessionToken, nodeId) }
        let session = match (ownedTextSession) { case Some(s) => s; case None => return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND }
        // 跨选择 source-handoff 仍是 macOS-only 能力；Windows 走直接安装路径。
        if (presentationTextSessionNodeId >= 0 && internalRendererInstalledRangeSupported()) {
            if (!installedSource.hasPendingHandoff() && !this.preparePendingSourceHandoff()) {
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE
            }
            let status = internalRendererFocusComposableNode(sessionToken, nodeId)
            if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
            this.finishPendingSourceHandoffIfAllowed(activationPrefixPending())
            // The native focus itself succeeded; a paired action or missing
            // actual receipt keeps the source input gate closed for now.
            return status
        }
        if (let Some(status) <- this.jointSourceRegistrationStatus(node)) { return status }
        let basisNonce = installedSource.nextNonce()
        let basis = match (session.freezeInstalledRangeBasis(basisNonce,
                UInt64(instanceToken), textSessionBindingEpoch)) {
            case Some(b) => b
            case None => return CJGUI_INTERNAL_RENDERER_SCENE_STALE
        }
        if (basis.text != node.value || internalRendererArmInstalledRange(sessionToken, basis,
            UInt64(nativeInputScene.version), UInt64(nodeId), node.resourceId) != CJGUI_INTERNAL_RENDERER_OK) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE
        }
        let status = internalRendererFocusComposableNode(sessionToken, nodeId)
        if (status != CJGUI_INTERNAL_RENDERER_OK ||
            !this.finishInstalledRangeBasis(session, basis, nativeInputScene.version, nodeId, node.resourceId)) {
            internalRendererCancelInstalledRange(sessionToken, basis.nonce)
            return if (status != CJGUI_INTERNAL_RENDERER_OK) { status } else { CJGUI_INTERNAL_RENDERER_SCENE_STALE }
        }
        return status
    }
    private func registerInstalledRangeForNativeFocus(node: CjguiComposableUiLayoutNode,
        acceptedSourceSelection!: Bool = false, selectionStart16!: Int64 = -1,
        selectionEnd16!: Int64 = -1, traceOrigin!: String = "native_selection_or_focus"): Unit {
        if (!internalRendererSourceRangeSupported() || !textRangeEditDeltaDeliveryEnabled ||
            node.nodeId != ownedTextSessionNodeId ||
            node.resourceId != ownedTextSessionResourceId ||
            node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) { return }
        let session = match (ownedTextSession) { case Some(s) => s; case None => return }
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
            let transfer=match(textSelectionTransfer.active()){case Some(v)=>v.candidate.transferId;case None=>0u64}
            let proxy=match(textSelectionTransfer.active()){case Some(v)=>v.receipt.proxyGeneration;case None=>0u64}
            println("CJGUI_INSTALL_REGISTER caller=${traceOrigin} pending=${this.pendingSelectionRestoreId()} transfer=${transfer} proxy=${proxy} legacy_version=${session.installedRangeExpectedVersion()} binding=${textSessionBindingEpoch} node=${node.nodeId}")
        }
        // 跨选择 source-handoff 仍是 macOS-only 能力；Windows 走直接安装路径。
        if (presentationTextSessionNodeId >= 0 && internalRendererInstalledRangeSupported()) {
            // The candidate is normally armed when the presentation declaration
            // is published, before native can move the proxy to this source.
            // A late registration may prepare only; without its actual receipt
            // this path never certifies an already-installed adapter by equality.
            if (!installedSource.hasPendingHandoff()) { this.preparePendingSourceHandoff() }
            if (acceptedSourceSelection) {
                if (!installedSource.confirmSourceHandoffSelection(sessionToken, session,
                    selectionStart16, selectionEnd16)) {
                    this.clearPendingSourceHandoff()
                    return
                }
            }
            this.finishPendingSourceHandoffIfAllowed(activationPrefixPending())
            return
        }
        if (let Some(status) <- this.jointSourceRegistrationStatus(node)) {
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                lastNativeStatus = status
                lastNativeFailure = "joint_source_registration_not_current"
                this.requestRefresh()
            }
            return
        }
        // A live prefix belongs to its actual adapter and must not be reset by
        // selection callbacks. New source installation remains on the existing
        // restoration path; this only closes the first native-focus connection.
        if (installedSource.generation() != 0u64 && session.installedRangeExpectedVersion() >= 0) { return }
        let status = this.focusNativeStatus(node.nodeId)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            lastNativeStatus = status
            lastNativeFailure = "installed_range_native_focus_unconfirmed"
        }
    }

    private func installedSourceFacts(): CjguiInstalledSourceFacts {
        return CjguiInstalledSourceFacts(sessionToken, instanceToken, nativeInputScene, textSessionBindingEpoch,
            ownedTextSession, ownedTextSessionNodeId, ownedTextSessionResourceId, ownedTextSessionNodeKind,
            presentationTextSessionNodeId, presentationTextSessionResourceId, isWindowOpen,
            textRangeEditDeltaDeliveryEnabled)
    }

    private func clearPendingSourceHandoff(): Unit {
        installedSource.clearPendingSourceHandoff(sessionToken, ownedTextSession)
    }

    private func preparePendingSourceHandoff(): Bool {
        return installedSource.preparePendingSourceHandoff(installedSourceFacts(), selectionRestore.pending().isSome())
    }

    // Called once after the FIFO drain and pair-prefix settlement. It never
    // manufactures a receipt: only the candidate captured by native at the
    // actual source proxy installation can cross this boundary.
    private func finishPendingSourceHandoffIfAllowed(pairPrefixPending: Bool): Unit {
        installedSource.finishPendingSourceHandoff(pairPrefixPending, installedSourceFacts(),
            selectionRestore.pending().isSome(), { binding =>
                let oldBinding = textSessionBindingEpoch
                let oldPreviewNode = presentationTextSessionNodeId
                let oldPreviewResource = presentationTextSessionResourceId
                let oldPreviewScene = presentationTextSessionSceneVersion
                textSessionBindingEpoch = binding
                presentationTextSessionNodeId = -1
                presentationTextSessionResourceId = -1
                presentationTextSessionSceneVersion = -1
                { =>
                    textSessionBindingEpoch = oldBinding
                    presentationTextSessionNodeId = oldPreviewNode
                    presentationTextSessionResourceId = oldPreviewResource
                    presentationTextSessionSceneVersion = oldPreviewScene
                }
            }, { => this.declareOwnedTextSession() })
    }
    private func recordProjectedFocus(node: CjguiComposableUiLayoutNode, rememberBookmark!: Bool = true,
        installedRange!: ?(Int64, Int64) = None): Unit {
        if (layerFocus.modalLayerId().size == 0 && node.inputScopeId.isEmpty()) {
            if (let Some(bookmark) <- modalReturns.textBookmark()) {
                if (!this.modalBookmarkMatches(bookmark, node)) { modalReturns.rememberTextBookmark(None) }
            }
        }
        let changed = focusedNodeId != node.nodeId || focusedResourceId != node.resourceId || focusedNodeKind != node
            .nodeKind
        focusedNodeId = node.nodeId
        focusedResourceId = node.resourceId
        focusedNodeKind = node.nodeKind
        if (changed) {
            // Native focus starts a newly focused editor at the end of its
            // current UTF-16 value. Keep the projection in the same unit.
            let caret = if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind ==
                CJGUI_COMPOSABLE_UI_INTEGER_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
                cjguiSelectionUtf16Length(node.value)
            } else {
                0
            }
            if (let Some(range) <- installedRange) {
                focusedSelectionStart = range[0]
                focusedSelectionEnd = range[1]
            } else {
                focusedSelectionStart = caret
                focusedSelectionEnd = caret
            }
            interactionVersion += 1
            // R3（h-source-preview-followup 2026-10-02）：程序化聚焦（语义定位/
            // 层初始焦点/Tab 导航）不回发原生 FOCUS 事件，控制器因此看不到
            // 「编辑器已挂载」这一事实——生成字段的范围会话绑定正是靠它触发。
            // 聚焦成功点补发一条合成 FOCUS 通知（只进 controller.applyUiEvent，
            // 不入 native FIFO，无事件环）；触摸路径的原生 FOCUS 事件不受影响
            //（本函数只在程序化路径被调用）。
            if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind ==
                CJGUI_COMPOSABLE_UI_INTEGER_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
                let _ = controller.applyUiEvent(CjguiComposableUiEvent(
                    node, CJGUI_COMPOSABLE_UI_EVENT_FOCUS, "",
                    focusedSelectionStart, focusedSelectionEnd, acceptedSceneVersion))
            }
        }
        if (rememberBookmark) {
            refreshPageFocusBookmark(node)
        }
    }

    /// Resolve the innermost active page in the accepted component ancestry.
    /// Flat paint order and coincident bounds cannot establish ownership.
    private func pageContextForNode(node: CjguiComposableUiLayoutNode): ?(Int64, String) {
        if (nativeInputScene.nodeForId(node.nodeId).nodeId != node.nodeId) {
            return None
        }
        return pageContextInAcceptedTree(renderedRoot, node.nodeId, None)
    }

    private func pageContextInAcceptedTree(root: CjguiComposableUiNode, nodeId: Int64, parentContext: ?(Int64, String)): ?(Int64,
        String) {
        var context = parentContext
        if (root.isTabPage() && root.tabsPageActive) {
            if (let Some(state) <- root.tabsState) {
                context = Some((state.viewStateIdentity(), root.tabsPageKey))
            }
        }
        if (root.nodeId == nodeId) {
            return context
        }
        for (child in root.children()) {
            let found = pageContextInAcceptedTree(child, nodeId, context)
            if (found.isSome()) {
                return found
            }
        }
        return None
    }

    /// Records where the person is INSIDE the page they are on. Only a valid,
    /// focused, page-owned identity is recorded, so a title or a foreign node can
    /// never seed a page bookmark.
    private func refreshPageFocusBookmark(node: CjguiComposableUiLayoutNode): Unit {
        if (focusedNodeId != node.nodeId || !node.canReceiveFocus()) {
            return
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            lastTextFocusBookmark = Some(CjguiComposableUiPageFocusBookmark(0, "", node.nodeId, node.resourceId,
                node.nodeKind, focusedSelectionStart, focusedSelectionEnd, cjguiSelectionUtf16Length(node.value),
                windowSession: windowSessionIdentity, semanticId: node.semanticId,
                semanticIncarnation: node.semanticIncarnation, fieldId: node.fieldId,
                operationResourceId: node.operationResourceId, operationActionName: node.operationActionName,
                modalBody: if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                    node.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT) { node.value } else { "" }))
        }
        let context = pageContextForNode(node)
        if (context.isNone()) {
            return
        }
        let resolved = context.getOrThrow()
        let groupIdentity = resolved[0]
        let pageKey = resolved[1]
        let bookmark = CjguiComposableUiPageFocusBookmark(groupIdentity, pageKey, node.nodeId, node.resourceId,
            node.nodeKind, focusedSelectionStart, focusedSelectionEnd, cjguiSelectionUtf16Length(node.value))
        pageFocus.rememberBookmark(bookmark)
    }

    /// Runs on every accepted scene. A tab container whose ACTIVE page changed in
    /// THIS scene is a real page switch (pointer, keyboard, AX or a public
    /// `select`), and only then does that page restore its bookmark. A background
    /// business write cannot change the active page, so it can never steal focus.
    private func restorePageFocusAfterAcceptedScene(allowRestore!: Bool = true): Unit {
        let switched = pageFocus.publishActivePages(nativeInputScene)
        if (!allowRestore) { return }
        for (entry in switched) {
            restorePageFocusFor(entry[0], entry[1])
        }
    }

    /// Applies the bookmark of the page a person just switched TO. It validates the
    /// recorded identity against the ACCEPTED scene and bounds the stale selection
    /// against the value the OWNER has now. An identity that was rebound, disabled
    /// or removed keeps the title focus instead, which is the legal fallback.
    private func restorePageFocusFor(groupIdentity: Int64, pageKey: String): Unit {
        let record = pageFocus.bookmarkFor(groupIdentity, pageKey)
        if (record.isNone()) {
            return
        }
        let bookmark = record.getOrThrow()
        let current = nativeInputScene.nodeForId(bookmark.nodeId)
        if (current.nodeId != bookmark.nodeId || current.resourceId != bookmark.resourceId || current.nodeKind != bookmark
            .nodeKind || !current.canReceiveFocus()) {
            return
        }
        let context = pageContextForNode(current)
        if (context.isNone()) {
            return
        }
        let resolved = context.getOrThrow()
        if (resolved[0] != groupIdentity || resolved[1] != pageKey) {
            return
        }
        if (!focusProjectedNode(current.nodeId, rememberBookmark: false)) {
            return
        }
        // The position is bounded by the value the owner has NOW; the value itself
        // is never replayed from the bookmark.
        let currentLength = cjguiSelectionUtf16Length(current.value)
        let bound = if (currentLength < bookmark.valueLength) {
            currentLength
        } else {
            bookmark.valueLength
        }
        var start = if (bookmark.selectionStart > bound) {
            bound
        } else {
            bookmark.selectionStart
        }
        var end = if (bookmark.selectionEnd > bound) {
            bound
        } else {
            bookmark.selectionEnd
        }
        if (end < start) {
            end = start
        }
        let nativeSelection = internalRendererRestoreComposableSelection(sessionToken, current.nodeId,
            current.resourceId, current.nodeKind, nativeInputScene.version, current.value, start, end,
            preserveViewport: current.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        lastNativeStatus = nativeSelection[0]
        if (nativeSelection[0] != CJGUI_INTERNAL_RENDERER_OK) {
            return
        }
        focusedSelectionStart = nativeSelection[1]
        focusedSelectionEnd = nativeSelection[2]
        // Publish only the selection actually accepted by the native input proxy.
        refreshPageFocusBookmark(current)
        interactionVersion += 1
    }
    private func clearProjectedFocus(): Unit {
        if (focusedNodeId >= 0 || focusedResourceId >= 0 || focusedNodeKind >= 0) {
            interactionVersion += 1
        }
        focusedNodeId = -1
        focusedResourceId = -1
        focusedNodeKind = -1
        focusedSelectionStart = 0
        focusedSelectionEnd = 0
    }
    // Bounded, opt-in scalar observation only. A virtual list exposes its
    // current mutable offset, not a separate accepted-offset receipt.
    private func traceFocusScrollLine(stage: String, details: String): Unit {
        if (!focusScrollTraceEnabled || focusScrollTraceRows >= 128) { return }
        focusScrollTraceRows += 1
        if (focusScrollTraceRows == 128) {
            getStdOut().writeln("CJGUI_FOCUS_SCROLL stage=truncated session=${sessionToken}")
            return
        }
        let turn = if (let Some(budget) <- ownerTurnBudget) { budget.turnIdentity() } else { 0 }
        getStdOut().writeln("CJGUI_FOCUS_SCROLL stage=${stage} window=${windowSessionIdentity} " +
            "session=${sessionToken} generation=${cjguiInputLinkTraceGeneration(sessionToken)} turn=${turn} " +
            "raw=${focusScrollTraceRaw} ordinal=${focusScrollTraceOrdinal} scroll_node=${focusScrollTraceNode} " +
            "request_epoch=${refreshRequestEpoch} ${details}")
    }
    private func traceViewportCommit(phase: String, scene: CjguiComposableUiScene, basis: Int64, frame!: Int64 = -1): Unit {
        if (viewportCommitTraceId == "" || (viewportCommitTraceAcceptedOnly && phase != "accepted")) { return }
        let limit = if (viewportCommitTraceAcceptedOnly) { 512 } else { 150 }
        if (viewportCommitTraceRows >= limit) {
            if (viewportCommitTraceRows == limit && viewportCommitTraceAcceptedOnly) {
                viewportCommitTraceRows += 1
                println("CJGUI_VIEWPORT_COMMIT_LIMIT session=${sessionToken} truncated=true limit=${limit}")
            }
            return
        }
        for (node in scene.nodes()) {
            if (node.semanticId != viewportCommitTraceId) { continue }
            if (let Some(viewport) <- node.scrollViewport) {
                viewportCommitTraceRows += 1
                if (viewportCommitTraceAcceptedOnly) {
                    println("CJGUI_VIEWPORT_COMMIT phase=accepted basis=${basis} frame=${frame} " +
                        "session=${sessionToken} generation=${cjguiInputLinkTraceGeneration(sessionToken)} node=${node.nodeId} " +
                        "window_session=${windowSessionIdentity} layout_scene=${geometryLayoutVersion} " +
                        cjguiFocusScrollViewportTargetFacts(viewport, scene.version,
                            unsafe { cjgui_internal_renderer_owner_clock_ns() }) +
                        " projected=${viewport.projectedOffset()}")
                    return
                }
                let target = scene.nodeForId(viewportCommitTraceTarget)
                let focused = scene.nodeForId(focusedNodeId)
                let position = scene.visualGeometryForId(target.nodeId)
                let visualY = match (position) {
                    case Some(value) => value.visualBounds(target.bounds).y
                    case None => Float64(target.bounds.y)
                }
                println("CJGUI_VIEWPORT_COMMIT phase=${phase} basis=${basis} " +
                    cjguiFocusScrollViewportTargetFacts(viewport, scene.version,
                        unsafe { cjgui_internal_renderer_owner_clock_ns() }) +
                    " projected=${viewport.projectedOffset()} clip=${node.bounds.y}:${node.bounds.height}" +
                    " focus=${focusedNodeId}:${focusedResourceId}:${focusedNodeKind} focus_y=${focused.bounds.y}" +
                    " focus_h=${focused.bounds.height} focus_w=${focused.bounds.width}" +
                    " target=${target.nodeId} target_y=${visualY} target_h=${target.bounds.height}" +
                    " target_clip=${target.clip.y}:${target.clip.height}")
                return
            }
        }
    }
    private func traceFocusScrollScene(stage: String, scene: CjguiComposableUiScene,
        root: CjguiComposableUiNode): Unit {
        if (!focusScrollTraceEnabled || focusScrollTraceRaw == 0u64 || focusScrollTraceRows >= 128) { return }
        let focus = scene.nodeForId(focusedNodeId)
        let scroll = scene.nodeForId(focusScrollTraceNode)
        if (scroll.nodeId == focusScrollTraceNode) {
            if (let Some(viewport) <- scroll.scrollViewport) {
                let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
                this.traceFocusScrollLine(stage, cjguiFocusScrollViewportTargetFacts(viewport, scene.version, now))
            }
        }
        var descendant = false
        for (clip in focus.clipConstraints()) {
            if (scroll.nodeId == focusScrollTraceNode && clip.ownerIdentity == scroll.identityKey) {
                descendant = true
            }
        }
        this.traceFocusScrollLine(stage, "scene=${scene.version} focus=${focusedNodeId}:${focusedResourceId}:${focusedNodeKind} " +
            "node=${focus.nodeId}:${focus.resourceId}:${focus.nodeKind} semantic=${focus.semanticId} " +
            "incarnation=${focus.semanticIncarnation} descendant=${descendant} " +
            "bounds=${focus.bounds.x}:${focus.bounds.y}:${focus.bounds.width}:${focus.bounds.height} " +
            "clip=${focus.clip.x}:${focus.clip.y}:${focus.clip.width}:${focus.clip.height}")
        let diagnosticGeometry = scene.visualGeometryForId(focusedNodeId)
        if (let Some(geometry) <- diagnosticGeometry) {
            let visual = geometry.visualBounds(focus.bounds)
            this.traceFocusScrollLine(stage, "visual_bounds=${visual.x}:${visual.y}:${visual.width}:${visual.height} " +
                "translation=${geometry.translateX}:${geometry.translateY}")
        }
        var clipIndex: Int64 = 0
        for (constraint in focus.clipConstraints()) {
            if (focusScrollTraceRows >= 128) { break }
            this.traceFocusScrollLine(stage, "clip_index=${clipIndex} owner=${constraint.ownerIdentity} " +
                "rect=${constraint.rect.x}:${constraint.rect.y}:${constraint.rect.width}:${constraint.rect.height}")
            if (let Some(geometry) <- diagnosticGeometry) {
                if (clipIndex < geometry.clipCount() && focusScrollTraceRows < 128) {
                    this.traceFocusScrollLine(stage, "clip_index=${clipIndex} " +
                        "clip_translation=${geometry.clipTranslateX(clipIndex)}:${geometry.clipTranslateY(clipIndex)}")
                }
            }
            clipIndex += 1
        }
        if (let Some(declaration) <- cjguiWindowDeclaredNodeForId(root, focusScrollTraceNode)) {
            if (let Some(state) <- declaration.virtualListState()) {
                this.traceFocusScrollLine(stage, "virtual_node=${focusScrollTraceNode} " +
                    "virtual_current=${state.scrollOffset()} virtual_accepted=unknown " +
                    "materialized=${state.materializedStart()}:${state.materializedEnd()}")
            }
        }
        for (viewportNode in cjguiWindowViewportAncestorsInScene(scene, focus)) {
            if (let Some(viewport) <- viewportNode.scrollViewport) {
                this.traceFocusScrollLine(stage, "ancestor=${viewportNode.nodeId} identity=${viewportNode.identityKey} " +
                    "requested=${viewport.offset()} accepted=${viewport.acceptedOffset()} " +
                    "generation=${viewport.requestGeneration()}")
            }
        }
    }
    /// A disabled or removed focus target is never allowed to survive as a
    /// Cangjie identity.  Prefer the next focusable node in its prior scope,
    /// wrapping once, so an unrelated newly visible layer cannot receive an
    /// edit merely because an earlier sibling disappeared.
    // Freeze A's offsets before this same acceptance promotes B's staged
    // viewport facts. They are temporary projection evidence, never another
    // scroll position or a long-lived focus/scroll state machine.
    private func freezeFocusedScrollOffsets(previous: CjguiComposableUiScene,
        next: CjguiComposableUiScene): ?ArrayList<(CjguiComposableUiScrollViewport, Int64)> {
        return scrollState.freezeFocusedScrollOffsets(previous, next, focusedNodeId, instanceToken)
    }

    private func focusMovedOnlyByAcceptedScroll(prior: CjguiComposableUiLayoutNode,
        current: CjguiComposableUiLayoutNode,
        offsets: ?ArrayList<(CjguiComposableUiScrollViewport, Int64)>): Bool {
        return scrollState.focusMovedOnlyByAcceptedScroll(prior, current, offsets)
    }

    /// An acknowledged reading layout may move the viewport while the same
    /// document selection continues to receive input. Freeze that separation
    /// for its next accepted layout, including a font-only reflow.
    public func preserveFocusDuringReadingLayout(viewport: CjguiComposableUiScrollViewport): Unit {
        readingLayoutFocus.preserve(viewport, instanceToken, nativeInputScene,
            (focusedNodeId, focusedResourceId, focusedNodeKind), ownedTextSession, textSessionBindingEpoch,
            isWindowOpen, closeIntentPending, layerFocus, focusRequests, { => controller.uiSceneVersion() })
    }

    private func consumeReadingLayoutFocus(declaredVersion: Int64): Bool {
        return readingLayoutFocus.consume(declaredVersion, instanceToken, nativeInputScene,
            (focusedNodeId, focusedResourceId, focusedNodeKind), ownedTextSession, textSessionBindingEpoch,
            layerFocus, focusRequests)
    }

    private func restoreFocusAfterProjectionChange(previousScene: CjguiComposableUiScene,
        scrollOffsets: ?ArrayList<(CjguiComposableUiScrollViewport, Int64)>, readingLayout: Bool): Unit {
        if (focusedNodeId < 0) {
            return
        }
        let current = nativeInputScene.nodeForId(focusedNodeId)
        if (current.nodeId == focusedNodeId && current.resourceId == focusedResourceId && current.nodeKind ==
            focusedNodeKind && current.canReceiveFocus()) {
            let prior = previousScene.nodeForId(focusedNodeId)
            // A surviving identity can move beyond the accepted viewport after
            // an owner reorder or a preceding paragraph's size change. Finish
            // the existing reveal/focus protocol before that target is used.
            if (!focusRequests.hasPendingSemanticFocus() && prior.nodeId == current.nodeId &&
                prior.semanticId == current.semanticId && prior.semanticIncarnation == current.semanticIncarnation &&
                prior.fieldId == current.fieldId && prior.resourceId == current.resourceId &&
                (prior.bounds.x != current.bounds.x || prior.bounds.y != current.bounds.y)) {
                let explained = focusMovedOnlyByAcceptedScroll(prior, current, scrollOffsets)
                if (focusScrollTraceEnabled && focusScrollTraceRaw != 0u64 && focusScrollTraceRows < 128) {
                    this.traceFocusScrollLine("restore_decision", "focus=${current.nodeId}:${current.resourceId} " +
                        "accepted_scroll_explains=${explained} pending_focus=false")
                }
                if (!explained && !readingLayout) {
                    let epochBefore = refreshRequestEpoch
                    let revealed = revealAcceptedNodeIfNeeded(current.nodeId)
                    if (revealed) {
                        focusRequests.rememberSemanticFocus(current, currentAcceptedBindingEpoch(current), fresh: true)
                        requestRefresh()
                    }
                    if (focusScrollTraceEnabled && focusScrollTraceRaw != 0u64 && focusScrollTraceRows < 128) {
                        this.traceFocusScrollLine("restore_reveal", "focus=${current.nodeId}:${current.resourceId} " +
                            "revealed=${revealed} epoch_before=${epochBefore} epoch_after=${refreshRequestEpoch}")
                    }
                }
            }
            return
        }
        // Reusing a raw node id for a different resource/kind is an identity
        // rebind, not a disabled/deleted continuation. Do not carry focus,
        // selection or a pending platform text target into that new object.
        if (current.nodeId == focusedNodeId && (current.resourceId != focusedResourceId || current.nodeKind !=
            focusedNodeKind)) {
            clearProjectedFocus()
            return
        }
        // A completed owner edit can temporarily omit the old presentation
        // while its real installed A still owns the responder and FIFO. This
        // is parked input responsibility, not focus on an accepted paint node.
        if (current.nodeId != focusedNodeId && this.hasParkedOwnerTextFocus()) { return }
        let previous = previousScene.nodeForId(focusedNodeId)
        if (previous.nodeId != focusedNodeId || previous.resourceId != focusedResourceId || previous.nodeKind !=
            focusedNodeKind) {
            clearProjectedFocus()
            return
        }
        let previousNodes = previousScene.nodes()
        var previousIndex: Int64 = 0
        while (previousIndex < previousNodes.size && previousNodes[previousIndex].nodeId != focusedNodeId) {
            previousIndex += 1
        }
        let nextNodes = nativeInputScene.nodes()
        if (nextNodes.size == 0) {
            clearProjectedFocus();
            return
        }
        var candidateIndex = if (previousIndex < nextNodes.size) {
            previousIndex
        } else {
            0
        }
        var checked: Int64 = 0
        while (checked < nextNodes.size) {
            let candidate = nextNodes[candidateIndex]
            if (candidate.inputScopeId == previous.inputScopeId && candidate.canReceiveFocus()) {
                if (revealAcceptedNodeIfNeeded(candidate.nodeId)) {
                    // Reuse the bounded accepted-focus continuation. A valid
                    // fallback in overscan still needs its existing reveal.
                    focusRequests.rememberSemanticFocus(candidate, currentAcceptedBindingEpoch(candidate), fresh: true)
                    focusRequests.clearScopedFocus()
                    requestRefresh()
                    return
                }
                if (focusProjectedNode(candidate.nodeId)) {
                    return
                }
                break
            }
            candidateIndex += 1
            if (candidateIndex >= nextNodes.size) {
                candidateIndex = 0
            }
            checked += 1
        }
        clearProjectedFocus()
    }
    private func sameRenderedScene(candidate: CjguiComposableUiScene): Bool {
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
    /// 处理一个真实指针交互意图（43 hover / 44 leave / 45 press-down / 46 press-up /
    /// 47 cancel）。它与真实事件循环使用同一决策；返回真表示需要一次交互绘制投影。
    /// 抽成独立函数是为了让该状态机能被确定性地驱动（probe 使用同一条路径），
    /// 而不是为测试另开一条输入路由。
    private func applyInteractionIntent(eventKind: UInt32, nodeIdValue: UInt64, resourceId: Int64, nodeKind: UInt32,
        projectionVersion: UInt64, pressSequence!: UInt64 = 0, pointX!: Float64 = 0.0,
        pointY!: Float64 = 0.0): Bool {
        let nodeId = Int64(nodeIdValue)
        if (getVariable("CJGUI_PRESS_LEASE_TRACE").isSome() &&
            eventKind >= 45u32 && eventKind <= 47u32) {
            println("CJGUI_PRESS_INPUT kind=${eventKind} node=${nodeId} sequence=${pressSequence} " +
                "event_scene=${projectionVersion} accepted_scene=${nativeInputScene.version} " +
                "point=${pointX}:${pointY} lease=${pressLease.isSome()}")
        }
        // Terminating an old admitted press is independent from authorizing
        // its action. It can clear only its own visual press, never a newer
        // sequence, even when its original scene is no longer current.
        if ((eventKind == 46u32 || eventKind == 47u32) && pressSequence != 0u64) {
            if (let Some(lease) <- pressLease) {
                if (lease.sequence != pressSequence || lease.ended || lease.node.nodeId != nodeId ||
                    lease.node.resourceId != resourceId || lease.node.nodeKind != Int64(nodeKind)) { return false }
                lease.valid = lease.valid && eventKind == 46u32 && pressLeaseIsContinuous(lease) &&
                    samePressActivationIdentity(nativeInputScene.hitTestVisual(pointX, pointY), lease.node)
                lease.ended = true
                lease.endX = pointX; lease.endY = pointY
                tracePressLease("terminal", lease)
                lastTerminalPressIdentityChanged = !lease.valid
                if (sameInteractionSlot(pressedInteractionNode, lease.node)) {
                    pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
                }
                return true
            }
            return false
        }
        let resolved = if (nodeIdValue == 0u64 || Int64(projectionVersion) != nativeInputScene.version) {
            CjguiComposableUiLayoutNode.missing()
        } else {
            let candidate = nativeInputScene.nodeForId(nodeId)
            if (candidate.nodeId == nodeId && candidate.resourceId == resourceId && candidate.nodeKind == Int64(nodeKind) &&
                candidate.isEnabled && (candidate.canReceiveInput() || candidate.canReceiveFocus())) {
                candidate
            } else {
                CjguiComposableUiLayoutNode.missing()
            }
        }
        if (resolved.nodeId != nodeId) {
            return false
        }
        if (eventKind == 43u32) {
            let previous = hoveredInteractionNode
            hoveredInteractionNode = resolved
            if (resolved.semanticHelp.size > 0 && !sameInteractionSlot(previous, resolved)) {
                let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(resolved,
                    CJGUI_COMPOSABLE_UI_EVENT_HOVER_ENTER, "", 0, 0, acceptedSceneVersion))
                if (dispatch.didApply) { hoverHelpDispatchApplied = true }
            }
        } else if (eventKind == 44u32) {
            if (sameInteractionSlot(hoveredInteractionNode, resolved)) {
                let leaving = hoveredInteractionNode
                hoveredInteractionNode = CjguiComposableUiLayoutNode.missing()
                if (leaving.semanticHelp.size > 0) {
                    let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(leaving,
                        CJGUI_COMPOSABLE_UI_EVENT_HOVER_LEAVE, "", 0, 0, acceptedSceneVersion))
                    if (dispatch.didApply) { hoverHelpDispatchApplied = true }
                }
            }
        } else if (eventKind == 45u32) {
            if (pressSequence != 0u64) {
                if (pressSequence <= lastAdmittedPressSequence || resolved.isReadOnly) { return false }
                let geometry = nativeInputScene.visualGeometryForId(nodeId)
                if (let Some(value) <- geometry) {
                    if (!samePressActivationIdentity(nativeInputScene.hitTestVisual(pointX, pointY), resolved)) {
                        return false
                    }
                    let epoch = currentAcceptedBindingEpoch(resolved)
                    if (epoch == 0u64) { return false }
                    pressLease = Some(CjguiComposableUiPressLease(pressSequence, resolved, epoch, value,
                        nativeInputScene.viewport, layerFocus.modalLayerId(), pointX, pointY))
                    tracePressLease("begin", pressLease.getOrThrow())
                    lastAdmittedPressSequence = pressSequence
                } else { return false }
            }
            pressedInteractionNode = resolved
            suppressedPressActivationNode = CjguiComposableUiLayoutNode.missing()
            lastTerminalPressIdentityChanged = false
            lastPressActivationSuppressed = false
            recordProjectedFocus(resolved)
        } else if (eventKind == 46u32) {
            if (sameInteractionSlot(pressedInteractionNode, resolved)) {
                let identityChanged = !samePressActivationIdentity(pressedInteractionNode, resolved)
                lastTerminalPressIdentityChanged = identityChanged
                if (identityChanged) {
                    suppressedPressActivationNode = resolved
                }
                pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
            }
        } else if (eventKind == 47u32) {
            if (sameInteractionSlot(pressedInteractionNode, resolved)) {
                pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
            }
        } else {
            return false
        }
        return true
    }
    private func sameInteractionSlot(left: CjguiComposableUiLayoutNode, right: CjguiComposableUiLayoutNode): Bool {
        return left.nodeId >= 0 && left.nodeId == right.nodeId && left.resourceId == right.resourceId &&
            left.nodeKind == right.nodeKind
    }
    /// A press is bound to the declarative action and focus context seen at
    /// press-down, not merely to a recyclable renderer slot. Hover may retain
    /// its visual slot across a caption/action refresh, but a later release
    /// must never turn an old press into the replacement action.
    private func samePressActivationIdentity(left: CjguiComposableUiLayoutNode, right: CjguiComposableUiLayoutNode): Bool {
        return sameInteractionSlot(left, right) && left.semanticId == right.semanticId && left.actionName == right
            .actionName && left.fieldId == right.fieldId && left.operationActionName == right.operationActionName &&
            left.operationResourceId == right.operationResourceId && left.inputScopeId == right.inputScopeId &&
            left.identityKey == right.identityKey && left.semanticKey == right.semanticKey &&
            left.semanticIncarnation == right.semanticIncarnation && left.layerId == right.layerId &&
            left.layerKind == right.layerKind && left.semanticRole == right.semanticRole &&
            left.semanticParentKey == right.semanticParentKey &&
            CjguiComposableUiProjectionComparison.sameTabsBinding(left.tabsState, left.tabsPageKey, right.tabsState, right.tabsPageKey)
    }

    private func traceTabsCandidateTree(node: CjguiComposableUiNode): Unit {
        if (!sceneWriteTraceEnabled || tabsBindingTraceCount >= 256) { return }
        if (let Some(state) <- node.tabsState) {
            tabsBindingTraceCount += 1
            println("CJGUI_TABS_BINDING phase=clone node=${node.nodeId} owner=${state.viewStateIdentity()} " +
                "page=${node.tabsPageKey} active=${state.activeKey()}")
        }
        for (child in node.children()) { traceTabsCandidateTree(child) }
    }
    private func traceTabsCandidateScene(phase: String, scene: CjguiComposableUiScene): Unit {
        if (!sceneWriteTraceEnabled) { return }
        for (node in scene.nodes()) {
            if (tabsBindingTraceCount >= 256) { return }
            if (node.isTabTitle()) {
                let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
                let input = nativeInputScene.nodeForId(node.nodeId)
                let inputOwner = if (let Some(state) <- input.tabsState) { state.viewStateIdentity() } else { 0 }
                let leaseEpoch = if (let Some(lease) <- pressLease) { lease.bindingEpoch } else { 0u64 }
                let leaseValid = if (let Some(lease) <- pressLease) { lease.valid } else { false }
                tabsBindingTraceCount += 1
                println("CJGUI_TABS_BINDING phase=${phase} node=${node.nodeId} owner=${owner} page=${node.tabsPageKey} " +
                    "input_owner=${inputOwner} current_epoch=${currentAcceptedBindingEpoch(input)} " +
                    "candidate_epoch=${candidateBindingEpoch(node, scene.version)} lease_epoch=${leaseEpoch} " +
                    "lease_valid=${leaseValid} scene=${scene.version} input_scene=${nativeInputScene.version}")
            }
        }
    }
    private func traceTabsPointerEvent(event: InternalRendererPumpResult): Unit {
        if (!sceneWriteTraceEnabled || tabsBindingTraceCount >= 256) { return }
        let node = nativeInputScene.nodeForId(Int64(event.nodeId))
        if (!node.isTabTitle()) { return }
        tabsBindingTraceCount += 1
        let owner = if (let Some(state) <- node.tabsState) { state.viewStateIdentity() } else { 0 }
        let leaseEpoch = if (let Some(lease) <- pressLease) { lease.bindingEpoch } else { 0u64 }
        let leaseValid = if (let Some(lease) <- pressLease) { lease.valid } else { false }
        println("CJGUI_TABS_POINTER kind=${event.eventKind} node=${node.nodeId} owner=${owner} " +
            "press_seq=${event.bindingEpoch} event_accepted_epoch=${event.acceptedBindingEpoch} " +
            "current_epoch=${currentAcceptedBindingEpoch(node)} lease_epoch=${leaseEpoch} lease_valid=${leaseValid}")
    }
    private func pressLeaseIsContinuous(lease: CjguiComposableUiPressLease): Bool {
        let current = nativeInputScene.nodeForId(lease.node.nodeId)
        return pressLeaseIsContinuousInScene(lease, nativeInputScene, layerFocus.modalLayerId(),
            currentAcceptedBindingEpoch(current))
    }
    // Pure candidate inspection never revokes an accepted lease or publishes
    // epochs/focus. Rejected pictures leave the original press authorized.
    private func pressLeaseIsContinuousInScene(lease: CjguiComposableUiPressLease,
        scene: CjguiComposableUiScene, modalLayerId: String, bindingEpoch: UInt64): Bool {
        let current = scene.nodeForId(lease.node.nodeId)
        if (!samePressActivationIdentity(current, lease.node) || !current.isEnabled || current.isReadOnly ||
            !current.canReceiveInput() || bindingEpoch != lease.bindingEpoch ||
            modalLayerId != lease.modalLayerId || !CjguiComposableUiProjectionComparison.sameRect(scene.viewport, lease.viewport) ||
            !CjguiComposableUiProjectionComparison.sameRect(current.bounds, lease.node.bounds) || !CjguiComposableUiProjectionComparison.sameRect(current.clip, lease.node.clip) ||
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
        return samePressActivationIdentity(scene.hitTestVisual(lease.downX, lease.downY), lease.node)
    }
    private func reconcilePressLeaseAfterProjection(): Unit {
        if (let Some(lease) <- pressLease) {
            if (lease.valid && !pressLeaseIsContinuous(lease)) {
                tracePressLease("revoke", lease)
                // Revocation is latched at each accepted boundary. Restoring
                // the same final strings, scope or geometry cannot revive it.
                lease.valid = false
                if (sameInteractionSlot(pressedInteractionNode, lease.node)) {
                    pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
                    deferredInteractionPaint = true
                }
            }
        }
    }
    private func consumePressActivation(sequence: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        eventKind: Int64, text: String, pointX: Float64, pointY: Float64): CjguiComposableUiLayoutNode {
        if (let Some(lease) <- pressLease) {
            tracePressLease("activation", lease)
            if (lease.sequence != sequence) { return CjguiComposableUiLayoutNode.missing() }
            pressLease = None
            let pairedKind = if (lease.node.nodeKind == CJGUI_COMPOSABLE_UI_BOOLEAN_INPUT) { 29 } else { 27 }
            let expectedBoolean = if (lease.node.value == "true") { "false" } else { "true" }
            let allowed = lease.valid && lease.ended && lease.node.nodeId == nodeId &&
                lease.node.resourceId == resourceId && lease.node.nodeKind == nodeKind && eventKind == pairedKind &&
                lease.endX == pointX && lease.endY == pointY && pressLeaseIsContinuous(lease) &&
                samePressActivationIdentity(nativeInputScene.hitTestVisual(pointX, pointY), lease.node) &&
                (eventKind != 29 || text == expectedBoolean)
            lastPressActivationSuppressed = !allowed
            if (allowed) { return lease.node }
        }
        return CjguiComposableUiLayoutNode.missing()
    }
    // Read-only, opt-in facts at the actual press decision. No input is
    // fetched, replayed or authorized by this observation.
    private func tracePressLease(phase: String, lease: CjguiComposableUiPressLease): Unit {
        if (getVariable("CJGUI_PRESS_LEASE_TRACE").isNone()) { return }
        let current = nativeInputScene.nodeForId(lease.node.nodeId)
        let geometry = nativeInputScene.visualGeometryForId(current.nodeId)
        println("CJGUI_PRESS_LEASE phase=${phase} node=${lease.node.nodeId} sequence=${lease.sequence} " +
            "valid=${lease.valid} ended=${lease.ended} continuous=${pressLeaseIsContinuous(lease)} " +
            "identity=${samePressActivationIdentity(current, lease.node)} enabled=${current.isEnabled} " +
            "readonly=${current.isReadOnly} input=${current.canReceiveInput()} " +
            "epoch=${lease.bindingEpoch}:${currentAcceptedBindingEpoch(current)} " +
            "modal=${layerFocus.modalLayerId() == lease.modalLayerId} viewport=${CjguiComposableUiProjectionComparison.sameRect(nativeInputScene.viewport, lease.viewport)} " +
            "bounds=${CjguiComposableUiProjectionComparison.sameRect(current.bounds, lease.node.bounds)} clip=${CjguiComposableUiProjectionComparison.sameRect(current.clip, lease.node.clip)} " +
            "clips=${lease.node.clipConstraints().size}:${current.clipConstraints().size} geometry=${geometry.isSome()} " +
            "down_hit=${samePressActivationIdentity(nativeInputScene.hitTestVisual(lease.downX, lease.downY), lease.node)} " +
            "down=${lease.downX}:${lease.downY} end=${lease.endX}:${lease.endY}")
    }
    private func consumeSuppressedPressActivation(target: CjguiComposableUiLayoutNode): Bool {
        if (!sameInteractionSlot(suppressedPressActivationNode, target)) {
            return false
        }
        suppressedPressActivationNode = CjguiComposableUiLayoutNode.missing()
        lastPressActivationSuppressed = true
        return true
    }
    private func interactionStateFor(node: CjguiComposableUiLayoutNode, pressedAllowed!: Bool = true): Int64 {
        var state = node.ownerInteractionState
        if (node.semanticSelected) { state = state | CjguiComposableUiInteractionState.SELECTED }
        if (!node.isEnabled) {
            state = state | CjguiComposableUiInteractionState.DISABLED
        } else {
            if (sameInteractionSlot(node, hoveredInteractionNode)) {
                state = state | CjguiComposableUiInteractionState.HOVER
            }
            if (pressedAllowed && samePressActivationIdentity(node, pressedInteractionNode)) {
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
    /// Resolve one accepted layout snapshot into paint output without calling
    /// a controller, text measurer or layout engine. The returned nodes keep
    /// their declared style and every geometry/input identity intact.
    private let reuseUnchangedScrollPaint = getVariable("CJGUI_SCROLL_UNCHANGED_PAINT_REUSE") != Some("0")

    private func sceneWithResolvedInteractionPaint(source: CjguiComposableUiScene, version!: Int64 = -1,
        candidateModalLayerId!: ?String = None): CjguiComposableUiScene {
        return interactionPaint.resolveScene(source, version, animationDriver, deliveredPlatformAccentToken,
            reuseUnchangedScrollPaint, pressLease, { node, sceneVersion => candidateBindingEpoch(node, sceneVersion) },
            { lease, scene =>
                let node = scene.nodeForId(lease.node.nodeId)
                pressLeaseIsContinuousInScene(lease, scene, candidateModalLayerId ?? layerFocus.modalLayerId(),
                    candidateBindingEpoch(node, scene.version)) },
            { node, pressed => interactionStateFor(node, pressedAllowed: pressed) })
    }
    private func reconcileInteractionProjection(): Bool {
        let currentHover = nativeInputScene.nodeForId(hoveredInteractionNode.nodeId)
        if (!sameInteractionSlot(currentHover, hoveredInteractionNode) || !currentHover.isEnabled) {
            hoveredInteractionNode = CjguiComposableUiLayoutNode.missing()
        }
        // A repaint may run between a domain replacement and the paired
        // terminal interaction event.  Keep the press-down snapshot until
        // that release/cancel is drained: event 46 compares it with the
        // current native target and records the one-shot activation
        // suppression when their semantic identity changed.  Clearing it
        // here would make a later generic activation indistinguishable from
        // a new action on the replacement node.  Rendering remains safe:
        // `interactionStateFor` applies PRESSED only when the current node
        // still has that same activation identity, and a later press simply
        // replaces this bounded snapshot.
        return true
    }

    /// Stage one already-resolved node into the native transaction. This is
    /// shared by the normal scene path and the interaction-only paint path;
    /// callers decide whether an unchanged node can be reused before entering
    /// here. No layout, measurement, or controller callback happens here.
    private func stageComposableSceneNode(node: CjguiComposableUiLayoutNode, projectionVersion: Int64, index: Int64,
        nativeInputScope: UInt64, candidateBusinessOwnerRevision: Int64,
        preservesOwnerStableText: Bool, batch: CjguiComposableUiNativeSceneBatch,
        geometry: CjguiInternalRendererComposableGeometry): Int32 {
        return sceneNodeWriter.stageNode(node, projectionVersion, index, nativeInputScope, candidateBusinessOwnerRevision,
            preservesOwnerStableText, batch, geometry, (controller as CjguiComposableUiBusinessOwnerRevisionProvider).isSome(),
            nodeStagingFacts(), { target, recent, stable => this.mayPreserveActiveLocalText(target, recent, stable) },
            { target, version => this.candidateBindingEpoch(target, version) }, { target =>
                this.noteOwnedCompositionExternalDisruption(target, nativeInputScene)
                this.armOwnedCompositionReanchor(target, nativeInputScene)
            }, { status => lastNativeStatus = status })
    }

    /// Stage every resolved node's exact visual geometry even when its integer
    /// POD was COW-reused. The native candidate owns this snapshot until
    /// presentation succeeds or the whole candidate is discarded.
    private func stageNativeVisualGeometry(scene: CjguiComposableUiScene): Int32 {
        return sceneNodeWriter.stageVisualGeometry(sessionToken, scene)
    }

    /// Repaint interaction state from the accepted layout snapshot. This is
    /// intentionally independent of `refreshIfNeeded`: a hover/press/focus
    /// change cannot call buildUi, layout or text measurement and does not
    /// advance the controller's UI revision.
    @When[os == "macOS"]
    private func interactionDrawableReadiness(projection: Int64): (Int32, Bool) {
        return internalRendererReserveComposableDrawable(sessionToken, 0u64, UInt64(projection))
    }

    @When[os != "macOS"]
    private func interactionDrawableReadiness(projection: Int64): (Int32, Bool) {
        return (CJGUI_INTERNAL_RENDERER_OK, true)
    }

    @When[os == "macOS"]
    private func releaseInteractionDrawable(): Unit {
        let _ = internalRendererCancelComposablePreparation(sessionToken, 0u64)
    }

    @When[os != "macOS"]
    private func releaseInteractionDrawable(): Unit {}

    private func refreshInteractionPaintIfNeeded(): Bool {
        if (this.closeStopsNewOwnerWork()) { return false }
        if (activationPrefixPending()) { deferredInteractionPaint = true; return false }
        let interactionGate = internalRendererOwnerPumpClaimRefreshDemand(sessionToken, true)
        if (interactionGate == 1u32 || interactionGate == 2u32) {
            deferredInteractionPaint = true
            return false
        }
        if (!isWindowOpen || nativeInputScene.version <= 0) {
            return true
        }
        // A paint opportunity is not a new semantic intent. Advancing it by
        // retiring the full candidate starves a moving origin rebase until
        // the spring rests. Keep that frozen candidate and its native source
        // scene intact; its acceptance merges the staged animation sample,
        // and the remaining channel/deferred paint still owns the next tick.
        // Real input, rebinding, owner/viewport changes and close retain their
        // existing explicit cancellation paths.
        if (preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome()) {
            deferredInteractionPaint = true
            return false
        }
        // A1 前置结算门：有未决票据时不提交交互投影，否则会与在途候选争用
        // native 的唯一未确认槽，让原候选被裁决两次。
        if (settlePendingPresent()) {
            return false
        }
        // Reusing accepted layout is safe only while its declaration and
        // owner base are current. An outstanding full refresh must publish
        // before paint can restage the focused editor under a newer scene.
        let candidateBusinessOwnerRevision = currentBusinessOwnerRevision()
        if (refreshRequested || lastControllerSceneVersion != controller.uiSceneVersion() ||
            lastAcceptedBusinessOwnerRevision != candidateBusinessOwnerRevision) {
            // Owner-only movement otherwise passes refreshIfNeeded's scalar
            // unchanged gate. Establish that existing demand once and keep
            // the replaceable paint intent for its ordinary continuation.
            if (!refreshRequested) { requestRefresh() }
            deferredInteractionPaint = true
            releaseInteractionDrawable()
            return false
        }
        // Keep this package-only timing snapshot at the same boundary as the
        // ordinary refresh transaction.  A probe can then distinguish style
        // resolution, comparison and native stage/present without exposing
        // diagnostics to public consumers.
        if (!diagnostics.attemptActive()) {
            diagnostics.resetTiming()
            beginWorkloadAttempt()
        }
        // Use the existing bounded, opt-in causal stream. In particular, do
        // not charge a drawable wait to paint resolution or call it CPU work.
        let observePaintCost = inputLinkTraceEnabled && inputLinkTraceRows < 4096u64
        let paintBeginNs = if (observePaintCost) {
            unsafe { cjgui_internal_renderer_owner_clock_ns() }
        } else { 0u64 }
        let paintBeginThread = if (observePaintCost) { preparationCorrelationThread() } else { UInt64.Max }
        let paintBeginCpu = if (observePaintCost) {
            unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
        } else { 0u64 }
        let _ = reconcileInteractionProjection()
        let candidateVersion = if (nextProjectionVersion <= 0) {
            1
        } else {
            nextProjectionVersion + 1
        }
        let resolutionStarted = MonoTime.now()
        let paintScene = sceneWithResolvedInteractionPaint(nativeInputScene, version: candidateVersion)
        diagnostics.recordInteractionPaintResolutionNanoseconds(elapsedNanoseconds(resolutionStarted))
        if (!paintScene.isValid()) {
            // A legal spring target may have an illegal cumulative overshoot.
            // Snap its two channels to that preflighted target and retry from
            // the last accepted picture on the next bounded animation chance.
            animationDriver.convergePositions()
            return noteInteractionPaintFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let previousNodes = nativeInputScene.nodes()
        let nextNodes = paintScene.nodes()
        diagnostics.recordCandidateNodeCount(nextNodes.size)
        if (previousNodes.size != nextNodes.size) {
            return noteInteractionPaintFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        var samePaint = true
        let comparisonStarted = MonoTime.now()
        var compareIndex: Int64 = 0
        while (compareIndex < nextNodes.size) {
            if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNodes[compareIndex], nextNodes[compareIndex])) {
                samePaint = false
                break
            }
            compareIndex += 1
        }
        diagnostics.recordInteractionPaintComparisonNanoseconds(elapsedNanoseconds(comparisonStarted))
        if (observePaintCost) {
            let paintEndCpu = unsafe { cjgui_internal_renderer_owner_thread_cpu_ns() }
            let paintEndThread = preparationCorrelationThread()
            // Enclose both CPU samples inside the wall-clock interval. A
            // CPU-bound resolve must not fail validity just because reading
            // the ending CPU clock occurred after the ending wall clock.
            let paintEndNs = unsafe { cjgui_internal_renderer_owner_clock_ns() }
            let cpuValid = paintBeginThread != UInt64.Max && paintBeginThread == paintEndThread &&
                paintBeginCpu > 0u64 && paintEndCpu >= paintBeginCpu && paintEndNs >= paintBeginNs &&
                paintEndCpu - paintBeginCpu <= paintEndNs - paintBeginNs
            let cpu = if (cpuValid) { "${paintEndCpu - paintBeginCpu}" } else { "unknown" }
            this.traceInputLink("interaction_cost", "turn=${ownerTraceTurnIdentity()} " +
                "base_scene=${nativeInputScene.version} candidate_scene=${candidateVersion} " +
                "declared_base=${lastControllerSceneVersion} request_current=${refreshRequestEpoch} " +
                "begin_ns=${paintBeginNs} end_ns=${paintEndNs} tid=${paintEndThread} " +
                "thread_cpu_ns=${cpu} cpu_valid=${cpuValid} " +
                "resolve_ns=${diagnostics.paintResolutionNanoseconds()} " +
                "compare_ns=${diagnostics.paintComparisonNanoseconds()} " +
                "nodes=${nextNodes.size} same_paint=${samePaint}")
        }
        if (samePaint) {
            // The first hover can have exactly the old pixels at t=0 while its
            // accepted target has changed. Publish that target and request the
            // next animation frame even without a native resubmission.
            interactionPaint.commitStagedAnimationPaint(animationDriver, positionPresented: interactionPaint.stagedPositionRequestAlreadyVisible(nativeInputScene, animationDriver))
            releaseInteractionDrawable()
            finalizeWorkloadAttempt("unchanged")
            return true
        }
        // Bounded transfer preflight. Interaction paint restages the accepted
        // layout synchronously; a scene beyond one chunk must use the existing
        // resumable refresh candidate instead of a monolithic native entry.
        // Nothing here touches native configure or a drawable yet, so an
        // over-budget paint keeps the live accepted scene and its animation
        // responsibility untouched.
        let preflightStarted = MonoTime.now()
        let previousInputScopes = CjguiComposableUiNativeInputScopeTable()
        let nextInputScopes = CjguiComposableUiNativeInputScopeTable()
        for (node in previousNodes) {
            let _ = previousInputScopes.codeFor(node.inputScopeId)
        }
        for (node in nextNodes) {
            let _ = nextInputScopes.codeFor(node.inputScopeId)
        }
        let interactionDataTransferBindings = if (let Some(bindings) <- dataTransferState.bindingsForAcceptedScene(paintScene)) {
            bindings
        } else {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
            return noteInteractionPaintFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let nativeBatch = CjguiComposableUiNativeSceneBatch()
        nativeBatch.configureChunk(sceneBatchChunkNodeLimit(),
            CJGUI_NATIVE_SCENE_BATCH_CHUNK_STRING_BYTES, CJGUI_NATIVE_SCENE_BATCH_CHUNK_PAYLOAD_BYTES)
        var interactionBatchFull = false
        var index: Int64 = 0
        while (index < nextNodes.size) {
            let node = nextNodes[index]
            let nativeGeometry = cjguiNativeSceneGeometry(node.nodeId, paintScene, index)
            if (nativeGeometry.status != CJGUI_INTERNAL_RENDERER_OK) {
                diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                return noteInteractionPaintFailure(nativeGeometry.status)
            }
            let nativeInputScope = nextInputScopes.codeFor(node.inputScopeId)
            let previousNativeInputScope = previousInputScopes.codeFor(previousNodes[index].inputScopeId)
            let preservesOwnerStableText = node.nodeId == focusedNodeId && cjguiPreservesOwnerStableText(
                nativeInputScene.nodeForId(node.nodeId), node, lastAcceptedBusinessOwnerRevision,
                candidateBusinessOwnerRevision, focusedNodeId, focusedResourceId, focusedNodeKind)
            // Paint-only native generations must also replace a stale COW hint.
            if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNodes[index], node) || previousNativeInputScope != nativeInputScope ||
                (node.nodeId == focusedNodeId && cjguiEditableTextFocusKind(node.nodeKind))) {
                if (sceneWriteTraceEnabled) {
                    var reason = "focused_editor"
                    if (!CjguiComposableUiProjectionComparison.sameLayoutNode(previousNodes[index], node)) {
                        let previousNode = previousNodes[index]
                        if (CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(previousNode) && CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)) {
                            reason = "identity"
                        } else if (!CjguiComposableUiProjectionComparison.sameRect(previousNode.bounds, node.bounds)) {
                            reason = "rect"
                        } else if (!CjguiComposableUiProjectionComparison.sameRect(previousNode.clip, node.clip)) {
                            reason = "clip"
                        } else if (!CjguiComposableUiProjectionComparison.sameStyle(previousNode.style, node.style)) {
                            reason = "style"
                        } else {
                            reason = "runs"
                        }
                    } else if (previousNativeInputScope != nativeInputScope) {
                        reason = "scope"
                    }
                    let previousNode = previousNodes[index]
                    println("CJGUI_SCENE_WRITE path=interaction index=${index} nodeId=${node.nodeId} " +
                        "kind=${node.nodeKind} layerKind=[${node.layerKind}] reason=${reason} " +
                        "prev=[${previousNode.bounds.x},${previousNode.bounds.y},${previousNode.bounds.width}," +
                        "${previousNode.bounds.height}] cur=[${node.bounds.x},${node.bounds.y},${node.bounds.width}," +
                        "${node.bounds.height}] prev_clip=[${previousNode.clip.x},${previousNode.clip.y}," +
                        "${previousNode.clip.width},${previousNode.clip.height}] cur_clip=[${node.clip.x}," +
                        "${node.clip.y},${node.clip.width},${node.clip.height}] neutral=${CjguiComposableUiProjectionComparison.isVisuallyNeutralGroup(node)} " +
                        "scope=${previousNativeInputScope}->${nativeInputScope}")
                }
                lastNativeStatus = stageComposableSceneNode(node, candidateVersion, index, nativeInputScope,
                    candidateBusinessOwnerRevision, preservesOwnerStableText, nativeBatch, nativeGeometry.value)
                if (lastNativeStatus == CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL) { interactionBatchFull = true; break }
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                    return noteInteractionPaintFailure(lastNativeStatus)
                }
            } else {
                if (nativeBatch.chunkNodeFull()) { interactionBatchFull = true; break }
                lastNativeStatus = nativeBatch.addGeometryOnly(nativeGeometry.value)
                if (lastNativeStatus == CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL) { interactionBatchFull = true; break }
                if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
                    diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(preflightStarted))
                    return noteInteractionPaintFailure(lastNativeStatus)
                }
            }
            index += 1
        }
        if (interactionBatchFull) {
            // The same paint intent continues through the ordinary resumable
            // refresh candidate; deferring does not drop the frame or the
            // animation completion responsibility.
            requestRefresh()
            deferredInteractionPaint = true
            releaseInteractionDrawable()
            return false
        }
        // Keep the same observed interval across a real resource wait. The
        // normal deferred flag retains only replaceable visual work, while
        // the projection-bound slot prevents accepted-A repaint stealing it.
        let readinessBeginNs = if (observePaintCost) {
            unsafe { cjgui_internal_renderer_owner_clock_ns() }
        } else { 0u64 }
        let (drawableStatus, drawableReady) = interactionDrawableReadiness(candidateVersion)
        if (observePaintCost && inputLinkTraceRows < 4096u64) {
            let readinessEndNs = unsafe { cjgui_internal_renderer_owner_clock_ns() }
            this.traceInputLink("interaction_drawable", "turn=${ownerTraceTurnIdentity()} " +
                "base_scene=${nativeInputScene.version} candidate_scene=${candidateVersion} " +
                "begin_ns=${readinessBeginNs} end_ns=${readinessEndNs} " +
                "status=${drawableStatus} ready=${drawableReady}")
        }
        if (drawableStatus != CJGUI_INTERNAL_RENDERER_OK) {
            return noteInteractionPaintFailure(drawableStatus)
        }
        if (!drawableReady) {
            deferredInteractionPaint = true
            return false
        }
        let stageStarted = MonoTime.now()
        lastNativeStatus = internalRendererConfigureComposableScene(sessionToken, UInt64(candidateVersion),
            UInt32(nextNodes.size))
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return noteInteractionPaintFailure(lastNativeStatus)
        }
        // Native commits a scene and its command-menu generation atomically.
        // Interaction paint does not change command declarations, but it still
        // advances the accepted scene version; restage the existing Cangjie
        // declarations under that version without entering the controller.
        let interactionCommands = ArrayList<CjguiComposableUiCommand>()
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            interactionCommands.add(binding.declaration)
        }
        lastNativeStatus = stageNativeCommandMenu(interactionCommands, UInt64(candidateVersion), nextInputScopes,
            paintScene, false, candidateBusinessOwnerRevision)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return noteInteractionPaintFailure(lastNativeStatus)
        }
        lastNativeStatus = nativeBatch.flush(sessionToken, candidateVersion, 0u32, nativeSceneBatchDeadlineNs())
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return noteInteractionPaintFailure(lastNativeStatus)
        }
        lastNativeStatus = dataTransferState.stageNative(sessionToken, interactionDataTransferBindings, candidateVersion)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return noteInteractionPaintFailure(lastNativeStatus)
        }
        lastNativeStatus = internalRendererStageWindowBackground(sessionToken, UInt64(candidateVersion),
            if (acceptedWindowBackgroundToken == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) {
                1u32
            } else {
                0u32
            }, acceptedWindowBackgroundColorScheme)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            diagnostics.recordNativeStageAndSubmitNanoseconds(elapsedNanoseconds(stageStarted))
            return noteInteractionPaintFailure(lastNativeStatus)
        }
        if (testPositionPresentFailuresRemaining > 0 && interactionPaint.hasStagedPositions()) {
            testPositionPresentFailuresRemaining -= 1
            return noteInteractionPaintFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
        }
        let selectionObservation = selectionObservationForInteraction()
        let frame = internalRendererPresentComposableScene(sessionToken)
        let elapsed = MonoTime.now() - stageStarted
        lastNativeStageAndSubmitElapsedMs = elapsed.toMilliseconds()
        diagnostics.recordNativeStageAndSubmitNanoseconds(elapsed.toNanoseconds())
        lastNativeStatus = frame.status
        if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING) {
            deferredInteractionPaint = true
            return false
        }
        if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
            // A1：交互投影同样会产生票据，必须建立自己的事务（它没有 participant /
            // identity / layout 候选，收尾不走完整刷新链，也不调用完整回滚链）。
            return beginPendingInteractionTransaction(paintScene: paintScene,
                dataTransferBindings: interactionDataTransferBindings, ticketId: frame.ticketId,
                consumedRequestEpoch: refreshRequestEpoch, selectionObservation: selectionObservation)
        }
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK && lastNativeStatus != CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            return noteInteractionPaintFailure(lastNativeStatus)
        }
        finalizeWorkloadAttempt("accepted", acceptedScene: paintScene.version, acceptedFrame: Int64(frame.frameIndex))
        nextProjectionVersion = candidateVersion
        renderedScene = paintScene
        publishAcceptedBindingEpochs(paintScene)
        previousNativeInputScene = nativeInputScene
        nativeInputScene = paintScene
        promoteAcceptedSelectionGeometry(selectionObservation)
        commandState.adoptStagedCommandBindingsForCurrentScene()
        if (pointerInput.activeSliderCapture().isSome()) { pointerInput.certifyMacSliderCaptureAfterProjection(pointerContext()) }
        // Interaction-only paints also advance the accepted input projection.
        // A captured divider must certify this boundary, including diagnostic
        // overlay redraws, before a later queued move can cross it.
        pointerInput.reconcilePointerCaptureAfterProjection(pointerContext())
        pointerInput.publishMacTextPointerBeginFrame(pointerContext())
        reconcilePressLeaseAfterProjection()
        reconcilePresentationTextSessionSurface()
        dataTransferState.replaceBindings(interactionDataTransferBindings)
        acceptedSceneVersion = paintScene.version
        submittedSceneVersion = paintScene.version
        // accepted 结构已成功切换：立即清理退役绑定，而不是等下一动画帧。
        reconcileAnimationBindingsAfterAcceptedChange()
        submittedFrameIndex = Int64(frame.frameIndex)
        this.traceViewportCommit("accepted", paintScene, previousNativeInputScene.version, frame: submittedFrameIndex)
        if (inputLinkTraceEnabled && inputLinkTraceRows < 4096u64) {
            this.traceInputLink("accepted", "declared=unknown declared_base=${lastControllerSceneVersion} " +
                "request_consumed=unknown request_current=${refreshRequestEpoch} " +
                "base_scene=${previousNativeInputScene.version} scene=${paintScene.version} " +
                "frame=${frame.frameIndex} kind=interaction")
        }
        nativeSubmissionCount += 1
        if (frame.readbackCompleted != 0u8) {
            observedMetalCompletionFrameIndex = Int64(frame.frameIndex)
        }
        lastNativeFailure = if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            nativeStatusReason(lastNativeStatus)
        } else {
            "none"
        }
        // Synchronous acceptance resolves the earlier interaction refusal.
        // A separately requested refresh still owns its next transaction.
        if (pendingRefreshReason.startsWith("interaction_paint_")) {
            pendingRefreshReason = if (refreshRequested) { "refresh_after_pending_settlement" } else { "none" }
        }
        reconcileContextMenuAfterAcceptedScene()
        return true
    }

    private func result(open: Bool, didApply: Bool): CjguiComposableUiWindowPumpResult {
        if (open && !this.closeStopsNewOwnerWork()) {
            // Automatic restore checks compare against the accepted body.
            // Let this paced candidate reach acceptance before signing another
            // automatic request against its still-old projection. Existing
            // tickets retain their original identity and continue pumping.
            let deferAutomaticRestore = ownerTurnBudget.isSome() &&
                (preparation.nativeCandidate().isSome() || layoutPreparation.staticLayout().isSome())
            if (!deferAutomaticRestore) {
                this.restoreOwnedTextSelectionAfterAcceptedScene(installNow: false)
            }
            this.pumpPendingSelectionRestore()
        }
        return CjguiComposableUiWindowPumpResult(open, didApply, lastNativeStatus, renderedScene.version)
    }
    /// `matchesId` distinguishes a Cangjie menu invocation from a normalized
    /// native shortcut. Both paths still resolve current availability and
    /// scope against `nativeInputScene` before they can produce event 27.
    /// Resolve a declared keyboard command that asks the window to open the
    /// ordinary context-menu request. The declaration still owns the target,
    /// enabled state, scope and shortcut. A declared intent is refused when its
    /// target is stale, disabled, out of scope or is not the current focus; it
    /// never falls through to the target's business action.
    private func contextMenuOpenIntent(command: String): CjguiContextMenuOpenIntent {
        let focused = nativeInputScene.nodeForId(focusedNodeId)
        let focusIsCurrent = focusedNodeId >= 0 && focused.nodeId == focusedNodeId &&
            focused.resourceId == focusedResourceId && focused.nodeKind == focusedNodeKind
        let focusedScope = if (focusIsCurrent) { focused.inputScopeId } else { "" }
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (!declaration.id.startsWith(CJGUI_CONTEXT_MENU_OPEN_PREFIX) ||
                !commandMatches(declaration, command, false)) { continue }
            if ((declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope) ||
                (declaration.focusScopeId.size == 0 && focusedScope.size > 0)) { continue }
            let target = commandTargetForAcceptedScene(nativeInputScene, declaration)
            if (!focusIsCurrent || !commandTargetIsLive(target, declaration, focusedScope) ||
                target.nodeId != focusedNodeId || target.resourceId != focusedResourceId ||
                target.nodeKind != focusedNodeKind) {
                return CjguiContextMenuOpenIntent(true, CjguiComposableUiLayoutNode.missing())
            }
            return CjguiContextMenuOpenIntent(true, target)
        }
        return CjguiContextMenuOpenIntent(false, CjguiComposableUiLayoutNode.missing())
    }

    private func boundCommandTarget(
        command: String,
        matchesId: Bool,
        nativeProjectionVersion: Int64,
        currentOwnerAvailability!: Bool = false
    ): CjguiComposableUiLayoutNode {
        // A native key intent belongs to its captured scene. A visual refresh
        // may retain a similarly named declaration, but it must not turn that
        // old input into a command on an external Cangjie update. Direct menu
        // invocation (`matchesId`) has no native scene to validate.
        if (nativeProjectionVersion >= 0 && Int64(nativeInputScene.version) != nativeProjectionVersion) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let focused = nativeInputScene.nodeForId(focusedNodeId)
        let focusedScope = if (focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
            focused.nodeKind == focusedNodeKind) {
            focused.inputScopeId
        } else {
            ""
        }
        // Exact focused-scope declaration wins. This keeps a top layer or a
        // repeated editor from accidentally invoking a sibling's command.
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (commandMatches(declaration, command, matchesId) && declaration.focusScopeId.size > 0 &&
                declaration.focusScopeId == focusedScope) {
                let node = commandTargetForAcceptedScene(nativeInputScene, declaration)
                if (commandTargetIsLive(node, declaration, focusedScope, currentOwnerAvailability: currentOwnerAvailability)) {
                    return node
                }
            }
        }
        // A global declaration is a fallback only for base focus. It cannot
        // punch through an active component/layer focus scope, except for an
        // explicitly presentation-only declaration (appearance controls).
        if (focusedScope.size > 0) {
            for (commandIndex in 0..commandState.acceptedCount()) {
                let binding = commandState.acceptedAt(commandIndex)

                let declaration = binding.declaration
                if (commandMatches(declaration, command, matchesId) && declaration.focusScopeId.size == 0 &&
                    declaration.presentationOnly) {
                    let node = commandTargetForAcceptedScene(nativeInputScene, declaration)
                    if (commandTargetIsLive(node, declaration, focusedScope, currentOwnerAvailability: currentOwnerAvailability)) {
                        return node
                    }
                }
            }
            return CjguiComposableUiLayoutNode.missing()
        }
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (commandMatches(declaration, command, matchesId) && declaration.focusScopeId.size == 0) {
                let node = commandTargetForAcceptedScene(nativeInputScene, declaration)
                if (commandTargetIsLive(node, declaration, focusedScope, currentOwnerAvailability: currentOwnerAvailability)) {
                    return node
                }
            }
        }
        return CjguiComposableUiLayoutNode.missing()
    }
    private func nativeBoundCommandDispatch(command: String, matchesId: Bool,
        nativeEvent: InternalRendererPumpResult): ?CjguiResolvedNativeCommandDispatch {
        let traceOrigin = getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && nativeEvent.inputSequence <= 16u64
        let expectedOriginKind = nativeEvent.eventKind
        if (expectedOriginKind != 34u32 && expectedOriginKind != 41u32) { return None }
        let source = match (internalRendererOwnerConsumedCommandSource(sessionToken)) {
            case Some(value) => value
            case None =>
                if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_DISPATCH seq=${nativeEvent.inputSequence} prev=${nativeEvent.inputPreviousSequence} reason=source_getter_invalid") }
                return None
        }
        return this.resolveNativeCommandSource(command, matchesId, nativeEvent, source, traceOrigin)
    }
    private func resolveNativeCommandSource(command: String, matchesId: Bool, nativeEvent: InternalRendererPumpResult,
        source: CjguiInternalRendererCommandSource, traceOrigin: Bool): ?CjguiResolvedNativeCommandDispatch {
        let expectedOriginKind = nativeEvent.eventKind
        let focused = nativeInputScene.nodeForId(focusedNodeId)
        let focusIsCurrent = focusedNodeId >= 0 && focused.nodeId == focusedNodeId &&
            focused.resourceId == focusedResourceId &&
            focused.nodeKind == focusedNodeKind
        let focusedScope = if (focusIsCurrent) { focused.inputScopeId } else { "" }
        let sourceFocusNodeId = if (focusIsCurrent) { UInt64(focusedNodeId) } else { 0u64 }
        let sourceFocusResourceId = if (focusIsCurrent) { focusedResourceId } else { -1 }
        let sourceFocusNodeKind = if (focusIsCurrent) { UInt32(focusedNodeKind) } else { 0u32 }
        let currentOwnerRevision = currentBusinessOwnerRevision()
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            let declaration = binding.declaration
            let matchesDeclaration = commandMatches(declaration, command, matchesId)
            if (traceOrigin && matchesDeclaration) { println("CJGUI_COMMAND_ORIGIN_BINDING seq=${nativeEvent.inputSequence} token=${binding.originToken} source_token=${source.declarationToken} identity=${binding.identity.isSome()} scope_match=${declaration.focusScopeId == focusedScope}") }
            if (!matchesDeclaration || binding.originToken == 0u64) { continue }
            if ((declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope) ||
                (declaration.focusScopeId.size == 0 && focusedScope.size > 0)) { continue }
            if (let Some(identity) <- binding.identity) {
                let currentIdentity = commandOriginIdentityFor(declaration, nativeInputScene, false,
                    currentOwnerRevision, textSessionBindingEpoch)
                if (let Some(value) <- currentIdentity) {
                    let receiptPolicy = identity.completionPolicy == 1u32 && source.completionPolicy == 1u32 &&
                        internalRendererOwnerCommandReceiptSupported()
                    if (receiptPolicy) {
                        let sameIdentity = identity.sameAs(value, throughOwnerReceipt: true)
                        if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_IDENTITY seq=${nativeEvent.inputSequence} same=${sameIdentity} target=${identity.targetNodeId}:${identity.targetResourceId}:${identity.targetNodeKind} current_target=${value.targetNodeId}:${value.targetResourceId}:${value.targetNodeKind} binding=${identity.textSessionBindingEpoch}:${textSessionBindingEpoch} policy=${identity.completionPolicy}:${value.completionPolicy} business=${identity.businessOwnerRevision}:${currentOwnerRevision}") }
                        if (!sameIdentity) { continue }
                        let business = this.ownerCommandBusinessConversion(identity.businessOwnerRevision, currentOwnerRevision)
                        if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_BUSINESS seq=${nativeEvent.inputSequence} pass=${business}") }
                        if (!business) { continue }
                        let continuity = cjguiCommandSourceContinuityMatches(source, expectedOriginKind,
                                nativeEvent.inputSessionGeneration, nativeEvent.projectionVersion,
                                source.focusedNodeId, source.focusedResourceId, source.focusedNodeKind,
                                binding.originToken, UInt64(identity.targetNodeId), identity.targetResourceId,
                                UInt32(identity.targetNodeKind), identity.textSessionBindingEpoch,
                                textSessionBindingEpoch, identity.businessOwnerRevision, identity.businessOwnerRevision)
                        if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_CONTINUITY seq=${nativeEvent.inputSequence} pass=${continuity} source_target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} token=${source.declarationToken}:${binding.originToken} event_scene=${nativeEvent.projectionVersion}:${source.capturedScene} generation=${nativeEvent.inputSessionGeneration}:${source.sessionGeneration}") }
                        if (!continuity) { continue }
                    } else if (!identity.sameAs(value) || !identity.matchesSource(source, expectedOriginKind,
                        nativeEvent.inputSessionGeneration, nativeEvent.projectionVersion, sourceFocusNodeId,
                        sourceFocusResourceId, sourceFocusNodeKind, binding.originToken, currentOwnerRevision,
                        textSessionBindingEpoch)) { continue }
                } else { continue }
                let target = commandTargetForAcceptedScene(nativeInputScene, declaration)
                let liveTarget = commandTargetIsLive(target, declaration, focusedScope)
                if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_TARGET seq=${nativeEvent.inputSequence} pass=${liveTarget} target=${target.nodeId}") }
                if (!liveTarget) { continue }
                return Some(CjguiResolvedNativeCommandDispatch(target,
                    CjguiComposableUiCommandDispatchProof(source, UInt64(nativeInputScene.version), declaration.id)))
            }
        }
        return None
    }
    private func admitActivatedTextCommand(nativeEvent: InternalRendererPumpResult,
        continuation: CjguiComposableUiLayoutNode, commandSequence: UInt64): UInt64 {
        // The caller is the ordinary generic ACTIVATE branch, after the real
        // physical lease or the actual AX FOCUS/ACTIVATE terminal has passed.
        // Neither source can borrow the other's scalar identity.
        let traceOrigin = getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && nativeEvent.inputSequence <= 64u64
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=entry seq=${nativeEvent.inputSequence} action=${commandSequence} target=${continuation.nodeId} binding=${textSessionBindingEpoch}") }
        if (nativeEvent.eventKind != 27u32 || commandSequence == 0u64 ||
            continuation.nodeId < 0 || continuation.nodeKind < 0) { return 0u64 }
        let source = match (internalRendererOwnerConsumedCommandSource(sessionToken)) {
            case Some(value) => value
            case None =>
                if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=getter_invalid seq=${nativeEvent.inputSequence}") }
                return 0u64
        }
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=source seq=${nativeEvent.inputSequence} serial=${source.originSerial} token=${source.declarationToken} valid=${source.isValid} kind=${source.originEventKind} scene=${source.capturedScene}:${nativeEvent.projectionVersion} target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} expected_target=${continuation.nodeId}:${continuation.resourceId}:${continuation.nodeKind} binding=${source.bindingEpoch}:${textSessionBindingEpoch} generation=${source.sessionGeneration}:${nativeEvent.inputSessionGeneration} focus=${source.focusedNodeId}:${source.focusedResourceId}:${source.focusedNodeKind} owner=${source.ownerVersion}") }
        if (source.isValid != 1u32 || source.originEventKind != 27u32 || source.originSerial == 0u64 ||
            source.declarationToken == 0u64 || source.capturedScene != nativeEvent.projectionVersion ||
            source.targetNodeId != UInt64(continuation.nodeId) ||
            source.targetResourceId != continuation.resourceId ||
            source.targetNodeKind != UInt32(continuation.nodeKind) ||
            source.bindingEpoch != textSessionBindingEpoch ||
            (nativeEvent.bindingEpoch == 0u64 &&
                (nativeEvent.activationPrefix.nonce != commandSequence ||
                    nativeEvent.activationPrefix.sessionGeneration != source.sessionGeneration)) ||
            (nativeEvent.inputSessionGeneration != 0u64 &&
                nativeEvent.inputSessionGeneration != source.sessionGeneration)) { return 0u64 }

        // A scoped declaration must still be in the scope of the focus that
        // existed before DOWN. The button receiving focus on activation is an
        // expected platform effect and is not substituted for that origin.
        var focusedScope = ""
        if (source.focusedNodeId != 0u64) {
            if (source.focusedNodeId > UInt64(Int64.Max)) { return 0u64 }
            let originFocus = nativeInputScene.nodeForId(Int64(source.focusedNodeId))
            if (originFocus.nodeId != Int64(source.focusedNodeId) ||
                originFocus.resourceId != source.focusedResourceId ||
                originFocus.nodeKind != Int64(source.focusedNodeKind)) { return 0u64 }
            focusedScope = originFocus.inputScopeId
        }
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=focus seq=${nativeEvent.inputSequence} scope=[${focusedScope}] bindings=${commandState.acceptedCount()}") }
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (traceOrigin && binding.originToken == source.declarationToken) {
                println("CJGUI_ACTIVATE_ADMISSION phase=declaration seq=${nativeEvent.inputSequence} token=${binding.originToken} identity=${binding.identity.isSome()} enabled=${declaration.isEnabled} scope=[${declaration.focusScopeId}]:[${focusedScope}]")
                if (let Some(identity) <- binding.identity) {
                    println("CJGUI_ACTIVATE_ADMISSION phase=identity seq=${nativeEvent.inputSequence} binding=${identity.textSessionBindingEpoch}:${textSessionBindingEpoch}:${source.bindingEpoch} business=${identity.businessOwnerRevision}:${currentBusinessOwnerRevision()} target=${identity.targetNodeId}:${identity.targetResourceId}:${identity.targetNodeKind}")
                }
            }
            if (binding.originToken != source.declarationToken || binding.identity.isNone() ||
                !declaration.isEnabled || declaration.focusScopeId != focusedScope) { continue }
            let identity = binding.identity.getOrThrow()
            if (identity.textSessionBindingEpoch != textSessionBindingEpoch) { continue }
            // Re-resolve the complete current target while pinning the owner
            // revision to the declaration. A real owner change is authorized
            // only by the separately validated selection handoff below.
            let currentIdentity = commandOriginIdentityFor(declaration, nativeInputScene, false,
                identity.businessOwnerRevision, textSessionBindingEpoch)
            if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=current_identity seq=${nativeEvent.inputSequence} exists=${currentIdentity.isSome()} same=${currentIdentity.isSome() && identity.sameAs(currentIdentity.getOrThrow())}") }
            if (currentIdentity.isNone() || !identity.sameAs(currentIdentity.getOrThrow())) { continue }
            let target = commandTargetForAcceptedScene(nativeInputScene, declaration)
            if (target.nodeId != continuation.nodeId || target.resourceId != continuation.resourceId ||
                target.nodeKind != continuation.nodeKind ||
                !commandTargetIsLive(target, declaration, focusedScope)) { continue }

            let session = match (ownedTextSession) { case Some(value) => value; case None => return 0u64 }
            var ownerHandoffId = 0u64
            var admittedOwnerVersion = source.ownerVersion
            if (ownerHandoff.current().isSome()) {
                this.validateOwnerSelectionHandoff()
                let handoff = match (ownerHandoff.current()) { case Some(value) => value; case None => return 0u64 }
                let targetSelection = match (handoff.target) { case Some(value) => value; case None => return 0u64 }
                let actualSelection = match (session.sourceSelectionSnapshot()) {
                    case Some(value) => value
                    case None => return 0u64
                }
                if (handoff.identity == 0u64 || handoff.before.version != source.ownerVersion ||
                    handoff.context != session.contextEpochValue() ||
                    targetSelection.documentId != handoff.before.documentId ||
                    targetSelection.sessionEpoch != handoff.before.sessionEpoch ||
                    actualSelection.documentId != targetSelection.documentId ||
                    actualSelection.sessionEpoch != targetSelection.sessionEpoch ||
                    actualSelection.version != targetSelection.version ||
                    actualSelection.revision != targetSelection.revision ||
                    actualSelection.anchorByte != targetSelection.anchorByte ||
                    actualSelection.focusByte != targetSelection.focusByte ||
                    session.contentVersion() != targetSelection.version) { return 0u64 }
                ownerHandoffId = handoff.identity
                admittedOwnerVersion = targetSelection.version
            } else if (identity.businessOwnerRevision != currentBusinessOwnerRevision() ||
                session.contentVersion() != source.ownerVersion) {
                return 0u64
            }
            let status = internalRendererAdmitCommandTextContext(sessionToken, source.originSerial,
                source.declarationToken, commandSequence, source.targetNodeId,
                source.targetResourceId, source.targetNodeKind, textSessionBindingEpoch,
                admittedOwnerVersion, ownerHandoffId)
            if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=native_admit seq=${nativeEvent.inputSequence} serial=${source.originSerial} status=${status} owner=${admittedOwnerVersion} handoff=${ownerHandoffId}") }
            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                return source.originSerial
            }
            return 0u64
        }
        return 0u64
    }
    private func commandTargetIsLive(node: CjguiComposableUiLayoutNode, declaration: CjguiComposableUiCommand,
        focusedScope: String, currentOwnerAvailability!: Bool = false): Bool {
        if (!commandTargetIsDeclared(node, declaration) ||
            (declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope)) { return false }
        if (currentOwnerAvailability && controller.uiSceneVersion() != lastControllerSceneVersion &&
            node.acceptsInput() && !node.isReadOnly) {
            if (let Some(provider) <- (controller as CjguiComposableUiCurrentCommandAvailabilityProvider)) {
                if (let Some(available) <- provider.currentCommandAvailability(declaration.id, node)) {
                    return available
                }
            }
        }
        return declaration.isEnabled && node.canReceiveInput()
    }
    private func commandsValidForAcceptedScene(commands: ArrayList<CjguiComposableUiCommand>): Bool {
        return commandsValidForResolvedScene(commands, nativeInputScene, false)
    }
    private func commandsValidForCandidateScene(commands: ArrayList<CjguiComposableUiCommand>,
        scene: CjguiComposableUiScene): Bool {
        return commandsValidForResolvedScene(commands, scene, true)
    }
    private func commandsValidForResolvedScene(commands: ArrayList<CjguiComposableUiCommand>,
        scene: CjguiComposableUiScene, candidateReferences: Bool): Bool {
        var index: Int64 = 0
        while (index < commands.size) {
            let command = commands[index]
            if (!command.isValid()) {
                return false
            }
            let target = if (candidateReferences) {
                commandTargetForCandidateScene(scene, command)
            } else {
                commandTargetForAcceptedScene(scene, command)
            }
            // A disabled command remains a valid declaration so a menu can
            // project its disabled state.  Invocation still checks current
            // availability in `commandTargetIsLive`.
            if (!commandTargetIsDeclared(target, command)) {
                return false
            }
            var prior: Int64 = 0
            while (prior < index) {
                if (commands[prior].id == command.id || (commands[prior].hasShortcut() && command.hasShortcut() &&
                    commands[prior].shortcut.encoded() == command.shortcut.encoded() && commands[prior].focusScopeId == command
                    .focusScopeId)) {
                    return false
                }
                prior += 1
            }
            index += 1
        }
        return true
    }
    private func commandMatches(declaration: CjguiComposableUiCommand, command: String, matchesId: Bool): Bool {
        if (matchesId) {
            return declaration.id == command
        }
        return declaration.hasShortcut() && declaration.shortcut.encoded() == command
    }
    private func commandTargetForCandidateScene(scene: CjguiComposableUiScene, declaration: CjguiComposableUiCommand): CjguiComposableUiLayoutNode {
        return scene.nodeForId(identityRegistry.candidateNodeIdForReference(declaration.targetReference))
    }
    private func commandTargetForAcceptedScene(scene: CjguiComposableUiScene, declaration: CjguiComposableUiCommand): CjguiComposableUiLayoutNode {
        return scene.nodeForId(identityRegistry.acceptedNodeIdForReference(declaration.targetReference))
    }
    private func commandTargetIsDeclared(node: CjguiComposableUiLayoutNode, declaration: CjguiComposableUiCommand): Bool {
        return node.nodeId >= 0 && node.actionName.size > 0 && node.inputScopeId == declaration.focusScopeId
    }
    /// Stage only scalar menu projection data. Native copies every string,
    /// owns no action callback, and promotes the staged values with the scene
    /// transaction (or by this explicit state-only commit).
    private func nativeInputScopesFor(scene: CjguiComposableUiScene): CjguiComposableUiNativeInputScopeTable {
        // Scope values are opaque within a scene. Assign compact IDs rather
        // than hashing arbitrary layer names into checked UInt64 arithmetic.
        let scopes = CjguiComposableUiNativeInputScopeTable()
        for (node in scene.nodes()) {
            let _ = scopes.codeFor(node.inputScopeId)
        }
        return scopes
    }
    private func dataTransferProvider(): ?CjguiComposableUiDataTransferProvider {
        return controller as CjguiComposableUiDataTransferProvider
    }
    func dataTransferBindingsFor(scene: CjguiComposableUiScene): ?ArrayList<CjguiComposableUiDataTransferBinding> {
        return dataTransferState.bindingsFor(scene, controller)
    }

    public func transferReceipt(sessionIdentity: String, eventId: UInt64): CjguiComposableUiTransferReceiptLookup {
        return transferLedger.transferReceipt(sessionIdentity, eventId)
    }

    public func transferReceiptChanges(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiComposableUiTransferReceiptChanges {
        return transferLedger.transferReceiptChanges(sessionIdentity, afterRevision, maximum)
    }

    public func transferReceiptPage(sessionIdentity: String, eventId: UInt64):
        CjguiSharedOperationTransferReceiptPage {
        return transferLedger.transferReceiptPage(sessionIdentity, eventId)
    }

    public func transferReceiptChangesPage(sessionIdentity: String, afterRevision: Int64,
        maximum: Int64): CjguiSharedOperationTransferReceiptPage {
        return transferLedger.transferReceiptChangesPage(sessionIdentity, afterRevision, maximum)
    }

    func beginTransferReceipt(sessionIdentity: String, eventId: UInt64,
        deliveryOrdinal: UInt64, eventKind: Int64,
        node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64, sourceKind: String,
        expectedOwnerVersion: Int64, state: String, format!: String = "image/png"): String {
        return transferLedger.beginTransferReceipt(windowSessionIdentity, sessionIdentity, eventId, deliveryOrdinal,
            eventKind, node, bindingEpoch, sourceKind, expectedOwnerVersion, state, format: format)
    }

    func settleTransferReceipt(sessionIdentity: String, eventId: UInt64,
        state: String, reason: String,
        digest: String, ownerResult: ?CjguiSharedOperationTransferResult): Unit {
        transferLedger.settleTransferReceipt(windowSessionIdentity, isWindowOpen, sessionIdentity, eventId,
            state, reason, digest, ownerResult)
    }

    func settleTransferSceneReceipts(bindings: ArrayList<CjguiComposableUiDataTransferBinding>,
        sceneVersion: Int64, frameIndex: Int64): Unit {
        transferLedger.settleTransferSceneReceipts(windowSessionIdentity, bindings, sceneVersion, frameIndex)
    }

    private func commandTargetReferenceKey(command: CjguiComposableUiCommand): String {
        if (let Some(identity) <- command.targetReference.scopedIdentity()) {
            return "scoped:${identity.canonicalKey()}"
        }
        return "manual:${command.targetReference.manualNodeId()}"
    }
    private func commandOriginIdentityFor(command: CjguiComposableUiCommand,
        scene: CjguiComposableUiScene, candidateReferences: Bool, ownerRevision: Int64,
        bindingEpoch: UInt64): ?CjguiComposableUiCommandOriginIdentity {
        let target = if (candidateReferences) {
            commandTargetForCandidateScene(scene, command)
        } else {
            commandTargetForAcceptedScene(scene, command)
        }
        if (!commandTargetIsDeclared(target, command)) {
            if (getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome()) {
                println("CJGUI_COMMAND_ORIGIN_INVALID id=${command.id} " +
                    "target=${target.nodeId}:${target.resourceId}:${target.nodeKind} " +
                    "action=[${target.actionName}] scope=[${target.inputScopeId}] " +
                    "declared_scope=[${command.focusScopeId}] candidate=${candidateReferences}")
            }
            return None
        }
        return Some(CjguiComposableUiCommandOriginIdentity(command.id, commandTargetReferenceKey(command),
            command.focusScopeId, if (command.hasShortcut()) { command.shortcut.encoded() } else { "" },
            command.hasShortcut(), target, command.isEnabled, ownerRevision, bindingEpoch,
            completionPolicy: cjguiCommandCompletionPolicyCode(command.completionPolicy)))
    }
    private func stageNativeCommandMenu(commands: ArrayList<CjguiComposableUiCommand>, projectionVersion: UInt64,
        inputScopes: CjguiComposableUiNativeInputScopeTable, scene: CjguiComposableUiScene,
        candidateReferences: Bool, ownerRevision: Int64, selectionBinding!: ?UInt64 = None): Int32 {
        // The scene transfer has already reserved its B binding from the frozen
        // candidate A. Stage commands for that same B; native publishes both
        // atomically, and rejected candidates never promote these bindings.
        let commandBinding = match (selectionBinding) { case Some(value) => value; case None => textSessionBindingEpoch }
        return commandState.stageNativeMenu(sessionToken, commands, projectionVersion, inputScopes,
            { command => commandOriginIdentityFor(command, scene, candidateReferences, ownerRevision, commandBinding) },
            { before, after => this.ownerCommandBusinessConversion(before, after) })
    }
    private func replaceNativeCommandMenu(commands: ArrayList<CjguiComposableUiCommand>, projectionVersion: UInt64,
        inputScopes: CjguiComposableUiNativeInputScopeTable, scene: CjguiComposableUiScene,
        candidateReferences: Bool, ownerRevision: Int64): Bool {
        lastNativeStatus = stageNativeCommandMenu(commands, projectionVersion, inputScopes, scene,
            candidateReferences, ownerRevision)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            return false
        }
        lastNativeStatus = internalRendererCommitComposableCommandMenu(sessionToken)
        return lastNativeStatus == CJGUI_INTERNAL_RENDERER_OK
    }

    /// Accepted command publication revision. Diagnostic readers compare this
    /// against a snapshot's recorded value; window identity and scene version
    /// alone cannot see a replace/revoke that kept the same scene.
    public func commandPublicationRevision(): Int64 {
        return commandState.publicationRevision()
    }
    // ---- context-menu request lifecycle ----
    private func routeContextMenuRequest(event: InternalRendererPumpResult): Bool {
        let target = nativeInputScene.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId < 0) { return false }
        let handler = controller as CjguiComposableUiContextMenuRequestHandler
        let consumer = match (handler) { case Some(value) => value; case None => return false }
        return this.beginContextMenuRequest(consumer, target, Int64(event.projectionVersion),
            Int64(event.pointerX) - nativeInputScene.viewport.x,
            Int64(event.pointerY) - nativeInputScene.viewport.y, "pointer")
    }

    /// Shared by pointer and keyboard entry. Both callers pass an accepted
    /// target and placement anchor; this function alone freezes the selection
    /// ticket, allocates the request id and hands the declarative projection to
    /// the consumer. A keyboard anchor is derived from accepted bounds for
    /// placement only, never from a synthetic pointer event.
    private func beginContextMenuRequest(consumer: CjguiComposableUiContextMenuRequestHandler,
        target: CjguiComposableUiLayoutNode, projectionVersion: Int64, hostLocalX: Int64, hostLocalY: Int64,
        origin: String): Bool {
        if (let Some(previous) <- contextMenu.currentRequest()) {
            withdrawContextMenuGuard(previous)
            consumer.contextMenuRequestEnded(previous.requestId, "superseded")
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${previous.requestId} reason=superseded")
            getStdOut().flush()
        }
        contextMenu.startRequest()
        let binding = textSessionBindingEpoch
        var ticket: ?CjguiTextSelectionTicket = None
        var contextEpoch: Int64 = -1
        var sourceVersion: Int64 = -1
        var selectionRevision: Int64 = -1
        var anchor: Int64 = 0
        var focus: Int64 = 0
        var proxyStart: Int64 = -1
        var proxyEnd: Int64 = -1
        if (let Some(session) <- ownedTextSession) {
            let ownsTarget = target.nodeId == ownedTextSessionNodeId ||
                (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && target.nodeId == presentationTextSessionNodeId)
            if (ownsTarget && session.isBound()) {
                let semantic = session.freezeSelectionTicket()
                let range = session.selection16()
                ticket = Some(semantic)
                contextEpoch = semantic.contextEpoch
                sourceVersion = semantic.sourceVersion
                selectionRevision = semantic.selectionRevision
                anchor = range[0]
                focus = range[1]
                // An owned INPUT uses exactly the source mirror's coordinates.
                // A presentation TEXT range must be read in its own value.
                if (target.nodeId == ownedTextSessionNodeId && target.value == session.mirrorText()) {
                    proxyStart = range[0]
                    proxyEnd = range[1]
                }
            }
        }
        let nativeSelection = internalRendererReadComposableSelection(sessionToken, target.nodeId,
            target.resourceId, target.nodeKind, nativeInputScene.version, target.value)
        if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK) {
            proxyStart = nativeSelection[1]
            proxyEnd = nativeSelection[2]
        }
        if (ticket.isNone() && focusedNodeId == target.nodeId && focusedResourceId == target.resourceId &&
            focusedNodeKind == target.nodeKind) {
            anchor = focusedSelectionStart
            focus = focusedSelectionEnd
        }
        let request = CjguiComposableUiContextMenuRequest(contextMenu.requestSequence(), target,
            projectionVersion, hostLocalX, hostLocalY, binding, ticket, contextEpoch,
            sourceVersion, selectionRevision, anchor, focus, proxyStart, proxyEnd)
        contextMenu.publishRequest(request)
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=request request_id=${request.requestId} origin=${origin} " +
            "node=${request.nodeId} resource=${request.resourceId} kind=${request.nodeKind} " +
            "identity=${request.identityKey} host=${request.hostLocalX},${request.hostLocalY} " +
            "scene=${nativeInputScene.version}")
        getStdOut().flush()
        if (consumer.requestContextMenu(request)) { return true }
        withdrawContextMenuGuard(request)
        contextMenu.retireRequest()
        consumer.contextMenuRequestEnded(request.requestId, "request_refused")
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=request_refused")
        getStdOut().flush()
        return false
    }

    /// Keyboard entry: open the ordinary context-menu request for the current
    /// accepted focus. The anchor is the control's accepted bounds (placement
    /// only); request id, selection ticket, guard, accepted target and command
    /// dispatch remain the same ones a secondary click produces. A disabled or
    /// non-input focus target, stale focus identity or missing handler refuses
    /// instead of synthesizing a request.
    public func requestContextMenuForFocusedNode(): Bool {
        if (!isWindowOpen || focusedNodeId < 0) {
            lastNativeFailure = "context_menu_focus_unavailable"
            return false
        }
        let target = nativeInputScene.nodeForId(focusedNodeId)
        if (target.nodeId != focusedNodeId || target.resourceId != focusedResourceId ||
            target.nodeKind != focusedNodeKind || !target.canReceiveInput()) {
            lastNativeFailure = "context_menu_focus_unavailable"
            return false
        }
        let geometry = match (nativeInputScene.visualGeometryForId(target.nodeId)) {
            case Some(value) => value
            case None =>
                lastNativeFailure = "context_menu_focus_geometry_unavailable"
                return false
        }
        let handler = controller as CjguiComposableUiContextMenuRequestHandler
        let consumer = match (handler) { case Some(value) => value; case None => return false }
        let bounds = geometry.visualBounds(target.bounds)
        return this.beginContextMenuRequest(consumer, target, Int64(nativeInputScene.version),
            Int64(bounds.x), Int64(bounds.y + bounds.height), "keyboard")
    }

    private func routeContextMenuOutsideFocus(event: InternalRendererPumpResult): Bool {
        let request = match (contextMenu.currentRequest()) { case Some(value) => value; case None => return false }
        if (contextMenu.acceptedVersion() < 0 || contextMenu.acceptedVersion() != nativeInputScene.version ||
            Int64(event.projectionVersion) != nativeInputScene.version ||
            !contextMenuRequestMatches(request, nativeInputScene) ||
            !cjguiContextMenuSceneHasLayer(nativeInputScene, request.layerId)) { return false }
        let target = nativeInputScene.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId < 0 || target.inputScopeId == request.layerId || !event.pointerGeometryAccepted) { return false }
        var layerNode = CjguiComposableUiLayoutNode.missing()
        for (candidate in nativeInputScene.nodes()) {
            if (candidate.layerId == request.layerId) { layerNode = candidate; break }
        }
        if (layerNode.nodeId < 0) { return false }
        if (layerNode.bounds.contains(Int64(event.pointerX), Int64(event.pointerY))) { return false }
        rememberInteraction(layerNode, 36, 0, 0)
        contextMenu.setDismissReason("outside")
        let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(layerNode, 36,
            "outside:${request.requestId}", 0, 0, nativeInputScene.version))
        if (!dispatch.didApply && !dispatch.shouldClose) { return false }
        contextMenu.suppressOutsideActivation(target, nativeInputScene.version)
        if (dispatch.shouldClose) { close() }
        return true
    }

    private func routeContextMenuDismiss(event: InternalRendererPumpResult): Bool {
        let request = match (contextMenu.currentRequest()) { case Some(value) => value; case None => return false }
        let eventText = internalRendererFormEventText(sessionToken)
        let outside = eventText == "outside:${request.requestId}"
        let escape = eventText == "escape:${request.requestId}"
        if ((!outside && !escape) ||
            contextMenu.acceptedVersion() < 0 || contextMenu.acceptedVersion() != nativeInputScene.version ||
            Int64(event.projectionVersion) != nativeInputScene.version ||
            !contextMenuRequestMatches(request, nativeInputScene) ||
            (outside && !event.pointerGeometryAccepted)) { return false }
        var layer = CjguiComposableUiLayoutNode.missing()
        for (candidate in nativeInputScene.nodes()) {
            if (candidate.layerId == request.layerId) { layer = candidate; break }
        }
        if (layer.nodeId < 0 || Int64(event.nodeId) != layer.nodeId || event.resourceId != layer.resourceId ||
            Int64(event.nodeKind) != layer.nodeKind ||
            (outside && layer.bounds.contains(Int64(event.pointerX), Int64(event.pointerY)))) { return false }
        rememberInteraction(layer, 36, 0, 0)
        contextMenu.setDismissReason(if (escape) { "escape" } else { "outside" })
        let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(layer, 36, eventText, 0, 0,
            nativeInputScene.version, pointerX: Int64(event.pointerX), pointerY: Int64(event.pointerY)))
        if (dispatch.shouldClose) { close() }
        return dispatch.didApply || dispatch.shouldClose
    }

    private func contextMenuRequestMatches(request: CjguiComposableUiContextMenuRequest,
        scene: CjguiComposableUiScene): Bool {
        if (textSessionBindingEpoch != request.bindingEpoch) { return false }
        let node = scene.nodeForId(request.nodeId)
        if (node.nodeId != request.nodeId || node.resourceId != request.resourceId ||
            node.nodeKind != request.nodeKind || node.identityKey != request.identityKey || node.value != request.value) {
            return false
        }
        if (let Some(ticket) <- request.selectionTicket) {
            let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
            return session.isBound() && session.selectionTicketMatches(ticket) &&
                ticket.contextEpoch == request.contextEpoch && ticket.sourceVersion == request.sourceVersion &&
                ticket.selectionRevision == request.selectionRevision
        }
        return true
    }

    private func installContextMenuGuard(request: CjguiComposableUiContextMenuRequest): Bool {
        var layer = CjguiComposableUiLayoutNode.missing()
        for (node in nativeInputScene.nodes()) {
            if (node.layerId == request.layerId) { layer = node; break }
        }
        if (layer.nodeId < 0 || layer.inputScopeId != request.layerId) { return false }
        let scope = nativeInputScopesFor(nativeInputScene).codeFor(request.layerId)
        if (scope == 0u64) { return false }
        lastNativeStatus = internalRendererSetComposableContextMenuGuard(sessionToken,
            UInt64(nativeInputScene.version), scope, UInt64(request.requestId), UInt64(layer.nodeId),
            layer.resourceId, UInt32(layer.nodeKind), layer.bounds.x, layer.bounds.y,
            layer.bounds.width, layer.bounds.height, true)
        return lastNativeStatus == CJGUI_INTERNAL_RENDERER_OK
    }

    private func withdrawContextMenuGuard(request: CjguiComposableUiContextMenuRequest): Unit {
        let _ = internalRendererSetComposableContextMenuGuard(sessionToken, 0u64, 0u64,
            UInt64(request.requestId), 0u64, -1, 0u32, 0, 0, 0, 0, false)
    }

    private func reconcileContextMenuAfterAcceptedScene(): Unit {
        if (contextMenu.currentRequest().isNone()) { return }
        contextMenu.reconcile(nativeInputScene, controller as CjguiComposableUiContextMenuRequestHandler,
            { request => contextMenuRequestMatches(request, nativeInputScene) },
            { request => withdrawContextMenuGuard(request) },
            { request => installContextMenuGuard(request) },
            { request => requestTextSelectionRestore(request.nodeId, request.resourceId, request.nodeKind,
                request.value, request.proxySelectionStart16, request.proxySelectionEnd16) })
    }

    private func applyBoundCommand(target: CjguiComposableUiLayoutNode, projectionVersion: Int64,
        commandId!: String = "",
        commandProof!: ?CjguiComposableUiCommandDispatchProof = None): CjguiComposableUiDispatchResult {
        // A command's business target is not a new keyboard focus target.
        // Physical pointer activation has its own actual focus event.
        interactionVersion += 1
        return controller.applyUiEvent(CjguiComposableUiEvent(target, 27, commandId, 0, 0, projectionVersion,
            commandProof: commandProof))
    }
    private func pointerContext(): CjguiWindowPointerContext {
        return CjguiWindowPointerContext({ => sessionToken }, instanceToken, controller, pointerCapture, scrollState,
            selectionRestore, layerFocus, { => nativeInputScene }, { => previousNativeInputScene }, { => renderedRoot },
            { => isWindowOpen }, { => ownedTextSession }, { => presentSettlement.hasPending() },
            { => candidateFailureTraceEnabled }, { => candidateFailureTraceLatched },
            { node => this.pointerCaptureVersionFor(node) }, { node => this.currentAcceptedBindingEpoch(node) },
            { => this.installedSelectionCompletion() }, { => this.requestRefresh() }, { id => this.nodeRect(id) },
            { node, kind, start, end => this.rememberInteraction(node, kind, start, end) },
            { stage, reason, failure => this.recordCandidateLifecycle(stage, reason, failure: failure) })
    }

    private func pointerCaptureVersionFor(node: CjguiComposableUiLayoutNode): Int64 {
        if (let Some(state) <- cjguiWindowSplitStateForDivider(node)) { return state.captureRevision() }
        let provider = controller as CjguiComposableUiPointerCaptureVersionProvider
        if (let Some(value) <- provider) {
            return value.pointerCaptureVersion(node)
        }
        return controller.uiSceneVersion()
    }

    // Package-local production-path probe: tests feed a frozen native POD
    // through the same capture/controller dispatch used by pumpEvent.
    func dispatchPointerEventForTest(event: InternalRendererPumpResult): CjguiComposableUiDispatchResult {
        return pointerInput.dispatchPointerEvent(pointerContext(), event)
    }
    func macTextCoordinateLifetimeForTest(): (UInt64, UInt64) {
        return internalRendererCoordinateLifetime(sessionToken)
    }
    func dispatchPointerEventWithCoordinateForTest(event: InternalRendererPumpResult,
        generation: UInt64, coordinate: UInt64): CjguiComposableUiDispatchResult {
        return pointerInput.dispatchTestCoordinate(pointerContext(), event, generation, coordinate)
    }
    func dispatchSliderPointerWithProvenanceForTest(event: InternalRendererPumpResult,
        generation: UInt64, coordinate: UInt64, first: UInt64, last: UInt64,
        previous: UInt64): CjguiComposableUiDispatchResult {
        return pointerInput.dispatchTestSlider(pointerContext(), event, generation, coordinate, first: first, last: last, previous: previous)
    }
    func acceptedBindingEpochForTest(nodeId: Int64): UInt64 {
        return currentAcceptedBindingEpoch(nativeInputScene.nodeForId(nodeId))
    }
    func acceptedWheelBindingBirthForTest(nodeId: Int64): Int64 {
        return scrollState.bindingBirth(nodeId)
    }
    func acceptedWheelSceneVersionForTest(): Int64 { return nativeInputScene.version }
    /// Whether an accepted selection is guaranteed to reach the screen on this
    /// platform, so a consumer may publish decoration only and skip its own scene
    /// publication. True where the native renderer paints the accepted selection on
    /// the text proxy (Darwin), and true where this framework stages the accepted
    /// range against the accepted layout on the platform's behalf (Windows). Those
    /// stay two separate internal facts: the native-proxy predicate decides whether
    /// the framework has to compensate at all, this one only answers the consumer.
    public func supportsProxySelectionPaint(): Bool {
        return internalRendererSupportsProxySelectionPaint() ||
            internalRendererSupportsStagedPreviewSelectionPaint()
    }
    /// Whether the renderer can stage one bounded selection batch over its
    /// accepted text layout. Consumers may use this for cross-node ranges; a
    /// refusal still falls back to a normal scene projection.
    public func supportsStagedPreviewSelectionPaint(): Bool {
        return internalRendererSupportsStagedPreviewSelectionPaint()
    }
    func setFocusNativeStatusesForTest(statuses: ArrayList<Int32>): Unit {
        focusRequests.setNativeTestStatuses(statuses)
    }
    func focusNativeCallsForTest(): Int64 {
        return focusRequests.nativeTestCalls()
    }
    func hasPendingSemanticFocusForTest(): Bool {
        return focusRequests.hasPendingSemanticFocus()
    }
    func focusedNodeIdForTest(): Int64 {
        return focusedNodeId
    }
    func pointerCaptureActiveForTest(): Bool { return pointerCapture.isActive() }
    func macTextCaptureSerialForTest(): UInt64 {
        return match (pointerInput.activeTextCapture()) { case Some(value) => value.serial; case None => 0u64 }
    }
    func pointerCaptureSplitStartVersionForTest(): Int64 { return pointerCapture.splitStartVersion() }
    func pointerCaptureSplitContinuousVersionForTest(): Int64 { return pointerCapture.splitContinuousVersion() }

    /// Admit only the single-generation continuation that was produced by
    /// the live focused text adapter while its accepted successor scene was
    /// being assembled.  The current owner value must still be exactly the
    /// preceding local value; an external write, disable, delete or resource
    /// replacement fails one of these checks and remains rejectable.
    private func resolveLocalTextContinuation(eventKind: Int64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        eventText: String, projectionVersion: Int64): CjguiComposableUiLayoutNode {
        return localText.resolveContinuation(eventKind, nodeId, resourceId, nodeKind, eventText, projectionVersion,
            nativeInputScene, focusedNodeId, focusedResourceId, focusedNodeKind, { => controller.uiSceneVersion() })
    }
    private func scheduleRefusedRangeTextRecovery(nodeId: Int64, resourceId: Int64, nodeKind: Int64): Unit {
        proxyRecovery.schedule(nodeId, resourceId, nodeKind, textSessionBindingEpoch)
    }

    private func traceRefusedProxyRecovery(phase: String, receiptEpoch!: Int64 = -1,
        receiptMirror!: Int64 = -1, sourceVersion!: Int64 = -1): Unit {
        if (!proxyRecovery.beginTrace()) { return }
        let candidate = match (preparation.nativeCandidate()) { case Some(value) => value.preparationId; case None => 0u64 }
        println("CJGUI_REFUSED_PROXY_RECOVERY phase=${phase} attempt=${proxyRecovery.attemptCount()} " +
            "scene=${nativeInputScene.version} ui=${lastControllerSceneVersion}:${controller.uiSceneVersion()} " +
            "owner=${lastAcceptedBusinessOwnerRevision}:${currentBusinessOwnerRevision()} " +
            "node=${proxyRecovery.targetIdentity()[0]}:${proxyRecovery.targetIdentity()[1]}:${proxyRecovery.targetIdentity()[2]} " +
            "binding=${proxyRecovery.bindingEpoch()}:${textSessionBindingEpoch} request=${refreshRequestEpoch} " +
            "candidate=${candidate} static=${layoutPreparation.staticLayout().isSome()} pending_present=${presentSettlement.hasPending()} " +
            "receipt=${receiptEpoch}:${receiptMirror} source=${sourceVersion}")
        getStdOut().flush()
    }

    private func requestRefreshForRefusedProxyRecovery(): Unit {
        let declared = controller.uiSceneVersion()
        if (let Some(candidate) <- layoutPreparation.staticLayout()) {
            if (staticLayoutBasisMatches(candidate, candidate.viewport, declared)) {
                traceRefusedProxyRecovery("wait_static_layout")
                return
            }
        }
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            if (candidate.session == sessionToken && candidate.previousScene.version == nativeInputScene.version &&
                this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declared) &&
                candidate.businessOwnerRevision == currentBusinessOwnerRevision() &&
                (candidate.requestEpoch == refreshRequestEpoch || candidate.viewportDemandEpoch == refreshRequestEpoch) &&
                candidate.bindingEpoch == textSessionBindingEpoch &&
                candidate.focus == (focusedNodeId, focusedResourceId, focusedNodeKind) &&
                preparedSelectionAndViewportBasisMatches(candidate)) {
                traceRefusedProxyRecovery("wait_prepared_candidate")
                return
            }
        }
        if (refreshRequested && layoutPreparation.staticLayout().isNone() && preparation.nativeCandidate().isNone()) {
            traceRefusedProxyRecovery("wait_requested_refresh")
            return
        }
        traceRefusedProxyRecovery("request_refresh")
        requestRefresh()
    }

    /// Roll back the speculative proxy to the committed node value and adopt
    /// the exact selection native confirms for that scene.
    private func recoverRefusedRangeTextProxy(): Unit {
        if (!proxyRecovery.isPending() || !isWindowOpen) { return }
        let attempt = proxyRecovery.beginAttempt(isWindowOpen, textSessionBindingEpoch, ownedTextSession,
            (ownedTextSessionNodeId, ownedTextSessionResourceId, ownedTextSessionNodeKind),
            (presentationTextSessionNodeId, presentationTextSessionResourceId), presentSettlement.hasPending(),
            { => lastControllerSceneVersion == controller.uiSceneVersion() &&
                lastAcceptedBusinessOwnerRevision == currentBusinessOwnerRevision() },
            { phase => traceRefusedProxyRecovery(phase) }, { => noteOwnedTextSessionRestoreFailure() })
        let (visualTarget, ownedTarget, ownedSingleLine) = match (attempt) {
            case CjguiWindowProxyRecoveryAttempt.Restore(visual, owned, singleLine) => (visual, owned, singleLine)
            case CjguiWindowProxyRecoveryAttempt.Refresh => this.requestRefreshForRefusedProxyRecovery(); return
            case CjguiWindowProxyRecoveryAttempt.Wait => return
        }
        if (visualTarget) {
            // The visual fragment, rather than the source mirror, is this proxy's accepted body.
            requestRefresh()
            let _ = refreshIfNeeded()
        }
        let calibration = match (proxyRecovery.calibrate(ownedTextSession, visualTarget, ownedTarget, ownedSingleLine)) {
            case Some(value) => value
            case None => noteOwnedTextSessionRestoreFailure(); return
        }
        let restoredSession = calibration.session
        if (calibration.refreshProjection) {
            requestRefresh()
            let _ = refreshIfNeeded()
        }
        // Refresh can settle a different scene or return with no new frame.
        // Use the live target, binding and focus at their existing read points.
        let target = match (proxyRecovery.resolveTarget(nativeInputScene, visualTarget)) {
            case Some(value) => value
            case None =>
                proxyRecovery.retireUnlessFocused(focusedNodeId, focusedResourceId, focusedNodeKind)
                return
        }
        if (restoredSession.isSome() && !visualTarget && target.value != calibration.mirrorText) {
            textSessionRestoreFailures += 1
            if (ownedSingleLine) {
                requestRefreshForRefusedProxyRecovery()
            } else {
                requestRefresh()
            }
            return
        }
        let (restoreStart, restoreEnd) = proxyRecovery.selectionFor(visualTarget, ownedTarget, restoredSession,
            ownedTextSession, ownedTextSessionNodeId, focusedSelectionStart, focusedSelectionEnd)
        let acceptedUnits = cjguiUtf16Length(target.value)
        if (restoreStart < 0 || restoreEnd < restoreStart || restoreEnd > acceptedUnits) {
            textSessionRestoreFailures += 1
            return
        }
        var recoveredBasis: ?CjguiInstalledRangeBasis = None
        if (target.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
            internalRendererSourceRangeSupported() && textRangeEditDeltaDeliveryEnabled) {
            if (let Some(session) <- restoredSession) {
                let basisNonce = installedSource.nextNonce()
                recoveredBasis = session.freezeInstalledRangeBasis(basisNonce,
                    UInt64(instanceToken), textSessionBindingEpoch)
                let basis = match (recoveredBasis) { case Some(b) => b; case None => return }
                if (basis.text != target.value || internalRendererArmInstalledRange(sessionToken, basis,
                    UInt64(nativeInputScene.version), UInt64(target.nodeId), target.resourceId) != CJGUI_INTERNAL_RENDERER_OK) { return }
            }
        }
        let (restored, selectedStart, selectedEnd) = proxyRecovery.restoreProxy(target.value, visualTarget,
            restoreStart, restoreEnd, acceptedUnits, { => (sessionToken, nativeInputScene.version) },
            { => (focusedSelectionStart, focusedSelectionEnd) })
        if (restored) {
            if (let Some(session) <- restoredSession) {
                // A visual proxy's restored selection is fragment-local UTF-16, not
                // mirror coordinates; the session keeps its own rebased selection.
                let confirmStart = if (visualTarget) { -1 } else { selectedStart }
                let confirmEnd = if (visualTarget) { -1 } else { selectedEnd }
                if (!session.confirmProxyRestored(calibration.receiptEpoch, calibration.receiptMirror,
                    selectionStart16: confirmStart, selectionEnd16: confirmEnd)) {
                    traceRefusedProxyRecovery("receipt_refused", receiptEpoch: calibration.receiptEpoch,
                        receiptMirror: calibration.receiptMirror, sourceVersion: calibration.sourceVersion)
                    textSessionRestoreFailures += 1
                    if (ownedSingleLine) {
                        requestRefreshForRefusedProxyRecovery()
                    } else {
                        requestRefresh()
                    }
                    return
                }
                if (let Some(basis) <- recoveredBasis) {
                    if (!this.finishInstalledRangeBasis(session, basis, nativeInputScene.version,
                        target.nodeId, target.resourceId)) {
                        internalRendererCancelInstalledRange(sessionToken, basis.nonce)
                        textSessionRestoreFailures += 1
                        requestRefresh()
                        return
                    }
                }
                traceRefusedProxyRecovery("receipt_accepted", receiptEpoch: calibration.receiptEpoch,
                    receiptMirror: calibration.receiptMirror, sourceVersion: calibration.sourceVersion)
                textSessionRestores += 1
            }
            proxyRecovery.complete()
            focusedSelectionStart = selectedStart
            focusedSelectionEnd = selectedEnd
            interactionVersion += 1
            return
        }
        // Still focused on the same identity: keep the intent for the next
        // bounded attempt. Otherwise the dirty proxy no longer belongs to this
        // target and the normal staging path is authoritative.
        if (let Some(basis) <- recoveredBasis) { internalRendererCancelInstalledRange(sessionToken, basis.nonce) }
        proxyRecovery.retireUnlessFocused(focusedNodeId, focusedResourceId, focusedNodeKind)
    }

    /// Number of successful proxy rollbacks after refused range edits.
    public func refusedRangeTextRecoveryCount(): Int64 {
        return proxyRecovery.recoveryCount()
    }

    /// Number of refused range edits whose bounded rollback retries were spent
    /// without restoring the proxy. A non-zero value means the platform adapter
    /// stayed dirty, which must be reported rather than called recovered.
    public func refusedRangeTextFailureCount(): Int64 {
        return proxyRecovery.failureCount()
    }

    /// True while a refused range edit still needs its proxy rolled back.
    public func isRefusedRangeTextRecoveryPending(): Bool {
        return proxyRecovery.isPending()
    }

    // ---- 1b：窗口拥有的正文会话 ----

    /// 让窗口拥有 `nodeId` 这个正文表面的会话：框架自己建立有界镜像并 `bind()`，
    /// 消费方只交出 owner 的读/写接缝。`nodeKind` 是该节点声明的种类（组字相位
    /// 的事件身份要与 native 场景里的活动节点同源）。返回会话仅供消费方查询选区
    /// 与组合状态。
    ///
    /// `compositionArbitration=true` 时该绑定声明使用 owner 组合仲裁：sink 必须同时实现
    /// `CjguiRangeTextCompositionSink`，会话在组合开始时登记 owner claim、终态出示凭据；
    /// 声明了却没有该能力时组合在 begin 具名拒绝，绝不静默退回普通写入。默认 false 保持
    /// 普通消费者的既有行为。
    ///
    /// 换绑清理在这一处发生：上一个会话先 `invalidate()`，代次推进后它迟到的回执、
    /// 组合草稿与坐标全部具名拒绝，即使新绑定复用了同一个 nodeId。
    public func bindRangeTextSession(nodeId: Int64, semanticId: String, source: CjguiRangeTextSource,
        sink: CjguiRangeTextEditSink, resourceId: Int64, nodeKind: Int64,
        materializeLimit!: Int64 = 65536, compositionArbitration!: Bool = false,
        materializeUtf16Limit!: Int64 = 0): CjguiTextSession {
        releaseTextSession()
        if (let Some(previous) <- ownedTextSession) { return previous }
        let mirror = CjguiRangeTextWindow(nodeId, semanticId, source, sink, materializeLimit: materializeLimit,
            materializeUtf16Limit: materializeUtf16Limit)
        let compositionSink: ?CjguiRangeTextCompositionSink = match (sink as CjguiRangeTextCompositionSink) {
            case Some(wired) => Some(wired)
            case None => None
        }
        let session = CjguiTextSession(mirror, compositionSink: compositionSink,
            compositionArbitration: compositionArbitration)
        session.bind()
        ownedTextSession = Some(session)
        ownedRangeSourceEpoch += 1u64
        ownedTextSessionNodeId = nodeId
        ownedTextSessionResourceId = resourceId
        ownedTextSessionNodeKind = nodeKind
        this.declareOwnedTextSession()
        return session
    }

    /// Adopt one focused presentation TEXT node as an input surface of the
    /// existing source session. A visible selection is installed only against
    /// this exact accepted node/value and read back before ownership changes.
    public func usePresentationTextSessionSurface(nodeId: Int64, resourceId: Int64,
        sceneVersion: Int64, value: String, start16: Int64, end16: Int64): Bool {
        if (ownedTextSession.isNone() || !isWindowOpen || sceneVersion != nativeInputScene.version ||
            start16 < 0 || end16 < start16) {
            return false
        }
        let node = nativeInputScene.resolvePointerTarget(nodeId, resourceId,
            CJGUI_COMPOSABLE_UI_TEXT, sceneVersion)
        if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            node.value != value || !node.style.pointerInteractive) {
            return false
        }
        cancelPreparedCandidate("presentation_selection")
        if (composition.hasActivePresentation()) {
            // 换焦点面即按精确 token 结束呈现面组合的 owner claim;窗口侧状态随后清零。
            if (let Some(session) <- ownedTextSession) {
                session.cancelPresentationComposition()
            }
            let _ = this.cancelOwnedComposition()
            composition.retirePresentation()
        }
        let restored = internalRendererRestoreComposableSelection(sessionToken, nodeId, resourceId,
            CJGUI_COMPOSABLE_UI_TEXT, sceneVersion, value, start16, end16)
        if (restored[0] != CJGUI_INTERNAL_RENDERER_OK || restored[1] != start16 ||
            restored[2] != end16) {
            return false
        }
        // The native proxy and the window's accepted focus shadow must name
        // the same selection. A pointer move can put the proxy at UTF-16 zero
        // while recordProjectedFocus still remembers the focus-default end;
        // refusal recovery uses this shadow and would otherwise jump there.
        if (focusedNodeId == nodeId && focusedResourceId == resourceId &&
            focusedNodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            focusedSelectionStart = restored[1]
            focusedSelectionEnd = restored[2]
            refreshPageFocusBookmark(node)
            interactionVersion += 1
        }
        if (presentationTextSessionNodeId != nodeId ||
            presentationTextSessionResourceId != resourceId) {
            presentationTextSessionNodeId = nodeId
            presentationTextSessionResourceId = resourceId
            textSessionBindingEpoch += 1
            if (this.declareOwnedTextSession() != CJGUI_INTERNAL_RENDERER_OK) {
                presentationTextSessionNodeId = -1
                presentationTextSessionResourceId = -1
                textSessionBindingEpoch += 1
                this.declareOwnedTextSession()
                return false
            }
        }
        presentationTextSessionSceneVersion = sceneVersion
        if (internalRendererInstalledRangeSupported() && textRangeEditDeltaDeliveryEnabled) {
            this.preparePendingSourceHandoff()
        }
        return true
    }

    public func releasePresentationTextSessionSurface(): Unit {
        if (presentationTextSessionNodeId < 0) {
            return
        }
        composition.retirePointerPresentationCommit()
        if (dispatchAdmittedTextCommandSerial != 0u64) {
            // The actual DOWN source has already been admitted by native and
            // the paired activation. Release the logical presentation binding
            // while retaining its source and finite owner prefix until this
            // command's real B installation signs the successor binding.
            presentationTextSessionNodeId = -1
            presentationTextSessionResourceId = -1
            presentationTextSessionSceneVersion = -1
            this.clearPendingSourceHandoff()
            return
        }
        this.retireOwnerSelectionHandoff("presentation_surface_released")
        if (caretInput.prefix().isSome()) { let _ = this.finishMacCaretInput(3u32) }
        // 解绑呈现面:组合按精确 token 结束(claim 不跨表面存活),native 同步取消。
        if (composition.hasActivePresentation()) {
            if (let Some(session) <- ownedTextSession) {
                session.cancelPresentationComposition()
            }
            composition.retirePresentation()
        }
        let _ = this.cancelOwnedComposition()
        composition.retirePresentation()
        presentationTextSessionNodeId = -1
        presentationTextSessionResourceId = -1
        presentationTextSessionSceneVersion = -1
        this.clearPendingSourceHandoff()
        textSessionBindingEpoch += 1
        this.declareOwnedTextSession()
    }

    private var presentationRetireObservationCount: Int64 = 0
    private func reconcilePresentationTextSessionSurface(): Unit {
        if (presentationTextSessionNodeId < 0) {
            return
        }
        let node = nativeInputScene.nodeForId(presentationTextSessionNodeId)
        if (node.nodeId != presentationTextSessionNodeId ||
            node.resourceId != presentationTextSessionResourceId ||
            node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !node.isEnabled || !node.style.pointerInteractive) {
            if (node.nodeId != presentationTextSessionNodeId && this.hasParkedOwnerTextFocus()) { return }
            if (presentationRetireObservationCount < 8 && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                presentationRetireObservationCount += 1
                getStdOut().writeln("CJGUI_PRESENTATION_RETIRE mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                    "session=${sessionToken} scene=${nativeInputScene.version} binding=${textSessionBindingEpoch} " +
                    "expected_node=${presentationTextSessionNodeId} node=${node.nodeId} " +
                    "expected_resource=${presentationTextSessionResourceId} resource=${node.resourceId} " +
                    "kind=${node.nodeKind} enabled=${node.isEnabled} pointer=${node.style.pointerInteractive} readonly=${node.isReadOnly} " +
                    "reason=${if (node.nodeId != presentationTextSessionNodeId) { "node" } else if (node.resourceId != presentationTextSessionResourceId) { "resource" } else if (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) { "kind" } else if (!node.isEnabled) { "disabled" } else { "pointer" }}")
                getStdOut().flush()
            }
            this.releasePresentationTextSessionSurface()
        } else {
            presentationTextSessionSceneVersion = nativeInputScene.version
            // A scene swap changes the source installation lease even when
            // the preview text is identical. Arm the existing handoff against
            // this accepted scene before a native source click can arrive.
            let _ = this.preparePendingSourceHandoff()
        }
    }

    /// 交回会话所有权：解绑并清空身份，之后该节点的范围意图重新由 owner 判决。
    public func releaseTextSession(): Unit {
        residentInstalledSelectionSource = None
        lastPublishedOwnedSourceSelectionCompletion = None
        composition.retirePointerPresentationCommit()
        this.retireOwnerSelectionHandoff("text_binding_retired")
        if (!this.prepareTextSessionUnbind()) { return }
        // A pre-scene focus ticket belongs to the retiring session. The new
        // owner can reuse the same local mirror and selection revisions.
        this.clearInitialTextFocusIntent()
        selectionCompletionPublication.clear()
        ownerSelectionInstallationSeen = false
        selectionPaintPublication = None
        activationPrefixGate.cancel()
        deferredPairRevealNode = -1
        cancelPreparedCandidate("text_binding_changed")
        this.clearPendingSourceHandoff()
        internalRendererReleaseInstalledRange(sessionToken, UInt64(instanceToken), textSessionBindingEpoch)
        installedSource.resetBinding()
        // 释放前终局快照：最后已结算事件后的完整计数，带绑定身份；活计数随后
        // 照常清零（换绑/关窗语义不变）。
        if (ownedTextSessionNodeId >= 0) {
            textSessionTerminal = Some(CjguiTextSessionTerminalCounters(
                ownedTextSessionNodeId, UInt32(ownedTextSessionResourceId), ownedTextSessionNodeKind,
                textSessionBindingEpoch, textSessionRangeDecisions, textSessionAcceptedEdits,
                textSessionRefusedEdits, textSessionZeroWriteSelections, textSessionRestores,
                textSessionRestoreFailures, composition.decisions(),
                composition.refusals()))
        }
        if (let Some(previous) <- ownedTextSession) {
            // 旧平台组合先显式取消：否则它的 preedit 会在代理里活着，以旧代次
            // 走普通路径落到新会话的镜像上。取消产生的事件带旧代次，被路由具名吞掉。
            this.cancelOwnedComposition()
            caretInput.rememberRetiredRecovery(previous)
            previous.invalidate()
        }
        ownedTextSession = None
        ownedRangeSourceEpoch += 1u64
        acceptedSelectionGeometry = None
        windowsSelectionGestureRequest = None
        windowsSelectionGestureIdentity = []
        ownedTextSessionNodeId = -1
        ownedTextSessionResourceId = -1
        ownedTextSessionNodeKind = -1
        presentationTextSessionNodeId = -1
        presentationTextSessionResourceId = -1
        presentationTextSessionSceneVersion = -1
        composition.retirePresentation()
        textSessionRangeDecisions = 0
        textSessionAcceptedEdits = 0
        textSessionRefusedEdits = 0
        textSessionZeroWriteSelections = 0
        lastTextSessionDecision = None
        textSessionRestores = 0
        textSessionRestoreFailures = 0
        composition.resetBindingCounters()
        staleOwnedSelectionEvents = 0
        textSessionBindingEpoch += 1
        this.declareOwnedTextSession()
    }

    /// 把当前所有权（或撤回）声明给 native。事件身份取自同一个声明，所以这里的
    /// 失败必须留痕：声明没生效时该节点退回 ordinary 路径，组字不会以 kind 52 到达。
    private func declareOwnedTextSession(): Int32 {
        if (sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION
        }
        let enabled = ownedTextSession.isSome() && ownedTextSessionNodeId != 0 && ownedTextSessionNodeKind >= 0
        let presentation = enabled && presentationTextSessionNodeId >= 0
        let status = internalRendererSetComposableOwnedTextSession(sessionToken,
            if (enabled) {
                UInt64(if (presentation) { presentationTextSessionNodeId } else { ownedTextSessionNodeId })
            } else {
                0
            },
            if (enabled) {
                if (presentation) { presentationTextSessionResourceId } else { ownedTextSessionResourceId }
            } else {
                -1
            },
            if (enabled) {
                UInt32(if (presentation) { CJGUI_COMPOSABLE_UI_TEXT } else { ownedTextSessionNodeKind })
            } else {
                0
            },
            textSessionBindingEpoch, enabled)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            lastNativeStatus = status
        }
        return status
    }

    /// 显式结束平台侧进行中的组合（换绑/释放前调用）。返回 native 状态；
    /// 未开启窗口或无组合时是安全的 no-op。
    private func cancelOwnedComposition(): Int32 {
        if (sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return CJGUI_INTERNAL_RENDERER_INVALID_SESSION
        }
        var hadMarked: Int32 = 0
        var returned: Int32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_cancel_composition(sessionToken, inout hadMarked, inout returned)
        }
        return status
    }

    /// 组合重锚意图：owner 投影在本窗口**已声明仲裁**的组合期间前进时，在场景发布前
    /// 给 native 记下一次请求——若这次变化本会取消活动组合，先在新区间上尝试保留
    /// 同一转换会话。真正的安装、读回与"保留还是取消"的判定都在 native 的接受点完成；
    /// 这里只判定资格并携带新代理基文，不改变任何代理或 owner 状态。
    ///
    /// **默认关闭。** 真实系统 IME(Apple 拼音, macOS)判别实验的结论是：存储改写一旦
    /// 让客户端 marked 状态消失，输入源自身的转换会话同时结束——重锚装不出"续接"，
    /// 只会把用户已打的词变成垃圾终态。因此正常路径继续走既有的取消 + 校准恢复；
    /// 本入口只作显式实验开关（`setCompositionReanchorExperiment`），其证据见
    /// `Pharos Mark/artifacts/e2-interleave-20260928/`。
    /// 场景刷新是否在**活动仲裁 claim 之上**改变了组合面的正文：外部写与本窗口组字
    /// 相交的唯一形态，也是「重锚实验」与「重锚不可用具名」两条路径的共同判据。
    private func ownedCompositionSurfaceChanged(node: CjguiComposableUiLayoutNode,
        accepted: CjguiComposableUiScene): Bool {
        if (sessionToken == CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return false
        }
        let session = match (ownedTextSession) {
            case Some(owned) => owned
            case None => return false
        }
        if (!session.hasComposition() || !session.compositionArbitrationDeclared() ||
            session.compositionClaimTokenValue() < 0) {
            return false
        }
        let sourceSurface = node.nodeId == ownedTextSessionNodeId &&
            node.resourceId == ownedTextSessionResourceId && node.nodeKind == ownedTextSessionNodeKind
        let presentationSurface = node.nodeId == presentationTextSessionNodeId &&
            node.resourceId == presentationTextSessionResourceId && node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        if (!sourceSurface && !presentationSurface) {
            return false
        }
        if (!cjguiEditableTextFocusKind(node.nodeKind) || node.isReadOnly || !node.isEnabled) {
            return false
        }
        let previous = accepted.nodeForId(node.nodeId)
        return previous.nodeId == node.nodeId && previous.value != node.value
    }

    private func armOwnedCompositionReanchor(node: CjguiComposableUiLayoutNode, accepted: CjguiComposableUiScene): Unit {
        composition.armReanchor(sessionToken, node, accepted, { => ownedCompositionSurfaceChanged(node, accepted) })
    }

    /// 生产路径下同一判据的记账：真实 IME 判别实验已证存储级改写会终止输入源自身的
    /// 转换会话（两种安装机制都无法续接，见 artifacts/e2-interleave-20260928），
    /// 所以这里不再尝试安装，只把事实留给组字取消相位具名为
    /// `composition_reanchor_unavailable`（cause=native_context_lost），恢复仍是结束
    /// 组字 + 校准，正文与历史零变化。
    private func noteOwnedCompositionExternalDisruption(node: CjguiComposableUiLayoutNode,
        accepted: CjguiComposableUiScene): Unit {
        composition.noteExternalDisruption({ => ownedCompositionSurfaceChanged(node, accepted) })
    }

    /// 组合重锚的**显式实验开关**（默认 0=关闭）。`-1` 安装后重装客户端 marked 状态，
    /// `-2` 安装后保持未标记。仅用于复现真实 IME 判别实验；正常输入路径不得打开。
    public func setCompositionReanchorExperiment(mode: Int64): Unit {
        composition.setReanchorMode(mode)
    }

    public func textSession(): Option<CjguiTextSession> {
        return ownedTextSession
    }

    /// 绑定节点的镜像正文。消费方在 `buildUi` 里原样发布它，投影与判决才同源：
    /// native 代理不会再拿到会话没见过的长度。未绑定会话时为空串。
    public func textSessionMirrorText(): String {
        return match (ownedTextSession) {
            case Some(session) => session.mirrorText()
            case None => ""
        }
    }

    /// 窗口自己判决过的范围意图数（一意图一票据一判决）。守恒等式为
    /// decisions == accepted + refused + zeroWriteSelections：普通文字意图的
    /// 成功移动/扩选是**零写入**第三类（无正文事务），不计入 accepted/refused。
    public func textSessionRangeDecisionCount(): Int64 {
        return textSessionRangeDecisions
    }

    /// 成功的零写入选区意图（移动/扩选）数。
    public func textSessionZeroWriteSelectionCount(): Int64 {
        return textSessionZeroWriteSelections
    }

    /// 会话释放前的终局计数快照（带绑定身份）；从未绑定过为 None。窗口关闭后
    /// 活计数为 0，汇总读这份终局。
    public func textSessionTerminalCounters(): ?CjguiTextSessionTerminalCounters {
        return textSessionTerminal
    }

    /// 范围意图中被 owner 接受、真正写过正文的次数。只数 kind 51 意图，
    /// 所以恒有 `textSessionRangeDecisionCount == textSessionAcceptedCount + textSessionRefusedCount`；
    /// 组字相位另有 `textSessionCompositionDecisionCount`/`textSessionCompositionRefusalCount` 记账。
    public func textSessionAcceptedCount(): Int64 {
        return textSessionAcceptedEdits
    }

    /// 范围意图中被具名拒绝的次数：owner 冲突、校准锁、越界或组字占位。组字相位的
    /// 拒绝不计入这里，见 `textSessionCompositionRefusalCount`。
    public func textSessionRefusedCount(): Int64 {
        return textSessionRefusedEdits
    }

    /// 最近一次判决的完整身份（seq/ticket/accepted/reason/镜像修订/上下文代次），
    /// 供消费方在界面上报告"这笔输入为什么没进正文"。
    public func textSessionLastDecision(): Option<CjguiTextSessionEdit> {
        return lastTextSessionDecision
    }

    /// 窗口把恢复回执交回会话并成功解锁的次数。
    public func textSessionRestoreCount(): Int64 {
        return textSessionRestores
    }

    /// 代理已回滚但会话仍锁着的次数：回执身份不符、镜像未准备或重试耗尽。
    /// 非零必须报告，不能当作已恢复。
    public func textSessionRestoreFailureCount(): Int64 {
        return textSessionRestoreFailures
    }

    /// 窗口判决过的组字相位数（update/commit/cancel 各计一次）。
    public func textSessionCompositionDecisionCount(): Int64 {
        return composition.decisions()
    }

    /// 组字相位里被会话具名拒绝的次数（基版本失效/换段/内部选区越界/组合未激活）。
    public func textSessionCompositionRefusalCount(): Int64 {
        return composition.refusals()
    }

    /// 代次或身份不符而被窗口消费掉的旧组字事件数。它们从不进入会话或 owner：
    /// 非零是换绑/销毁清理真实发生过的证据，不是待处理队列。
    public func textSessionCompositionStaleRefusalCount(): Int64 {
        return composition.staleRefusals()
    }

    public func textSessionStaleSelectionEventCount(): Int64 {
        return staleOwnedSelectionEvents
    }

    /// 最近一次组字相位的具名原因（`accepted` 或拒绝原因）。
    public func textSessionLastCompositionReason(): String {
        return composition.reason()
    }

    /// 最近一次组字判决失败的底层原因（当前仅 `composition_reanchor_unavailable`
    /// 路径填充 `native_context_lost`）；与 reason 一起构成消费方可判别的失败分类。
    public func textSessionLastCompositionCause(): String {
        return composition.cause()
    }

    /// 当前会话持有的**独立恢复草稿**（外部扰乱取消后保留的 preedit 证据+可取回
    /// 内容）。消费方据此在反馈区告知组字中断并保留可取回草稿;取回走会话的
    /// `consumeRecoveryDraft(draftId)`(明确用户动作),放弃走 `discardRecoveryDraft(draftId)`。
    public func textSessionRecoveryDraft(): ?CjguiTextSessionRecoveryDraft {
        return match (ownedTextSession) {
            case Some(session) => session.recoveryDraftValue()
            case None => None
        }
    }

    /// 全部未处理恢复草稿(新→旧)与防御性挤出计数:多份并存时消费方按身份显示、
    /// 按身份取回/放弃,不把 A 的通知错配到 B 的动作上。
    public func textSessionRecoveryDrafts(): Array<CjguiTextSessionRecoveryDraft> {
        return match (ownedTextSession) {
            case Some(session) => session.recoveryDraftsValue()
            case None => Array<CjguiTextSessionRecoveryDraft>()
        }
    }

    public func textSessionRecoveryDraftsDisplaced(): Int64 {
        return match (ownedTextSession) {
            case Some(session) => session.recoveryDraftsDisplacedCount()
            case None => 0
        }
    }

    /// Opt in only for the exact installed receiver while its owner is temporarily unavailable.
    public func beginDeferredTextInput(): ?CjguiDeferredTextInputDraft {
        if (this.installedSelectionCompletion().isNone()) { return None }
        return internalRendererDeferredTextDraft(sessionToken, textSessionBindingEpoch, 0u32, 0u64, Array<UInt8>())[1]
    }

    /// Detaching freezes the draft. It then belongs to the consumer until explicitly cleared.
    public func deferredTextInput(identity: UInt64, detach!: Bool = false): ?CjguiDeferredTextInputDraft {
        return internalRendererDeferredTextDraft(sessionToken, textSessionBindingEpoch,
            if (detach) { 3u32 } else { 1u32 }, identity, Array<UInt8>(8192, repeat: 0u8))[1]
    }

    /// Submit once through the ordinary native edit boundary of the same receiver.
    /// After verifying recovered content, pass the actual selection transfer
    /// of the same handoff associated by performTextOwnerSelectionChange.
    public func submitDeferredTextInput(identity: UInt64, successorTransfer!: UInt64 = 0u64): Bool {
        if (this.textOwnerSelectionInstallationPending() || this.closeStopsNewOwnerWork()) { return false }
        if (successorTransfer != 0u64) {
            let current = match (this.installedSelectionCompletion()) { case Some(value) => value; case None => return false }
            if (current.transferId != successorTransfer) { return false }
        }
        return internalRendererDeferredTextDraft(sessionToken, textSessionBindingEpoch,
            2u32, identity, Array<UInt8>(), successorTransfer: successorTransfer)[0] == CJGUI_INTERNAL_RENDERER_OK
    }

    public func clearDetachedTextInput(identity: UInt64): Bool {
        return internalRendererDeferredTextDraft(sessionToken, textSessionBindingEpoch,
            4u32, identity, Array<UInt8>())[0] == CJGUI_INTERNAL_RENDERER_OK
    }

    /// 该意图是否属于窗口拥有的会话；是则就地判决并返回结果，否则 None 交回 owner。
    private func routeOwnedTextSessionRangeEdit(nativeEvent: InternalRendererPumpResult,
        continuation: CjguiComposableUiLayoutNode, eventText: String): Option<CjguiComposableUiDispatchResult> {
        let rangeTrace = getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()
        if (rangeTrace && nativeEvent.eventKind == 51u32) {
            println("CJGUI_RANGE_ENTER epoch=${nativeEvent.bindingEpoch}/${textSessionBindingEpoch} " +
                "node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                "owned=${ownedTextSessionNodeId}:${ownedTextSessionResourceId}:${ownedTextSessionNodeKind} " +
                "bound=${ownedTextSession.isSome()} cont=${continuation.nodeId}:${continuation.resourceId}")
        }
        if (nativeEvent.eventKind != 51u32) {
            return None
        }
        if (modalReturns.traceEnabled()) { this.traceModalReturn("range_enter",
            "event_scene=${nativeEvent.projectionVersion} captured_binding=${nativeEvent.bindingEpoch} " +
            "node=${nativeEvent.nodeId} text_hex=${CjguiSharedOperationFrame.encodeUtf8Hex(eventText)}") }
        if (nativeEvent.bindingEpoch != 0u64 && nativeEvent.bindingEpoch != textSessionBindingEpoch) {
            return Some(CjguiComposableUiDispatchResult(false))
        }
        let session = match (ownedTextSession) {
            case Some(owned) => owned
            case None =>
                if (nativeEvent.bindingEpoch != 0u64) {
                    return Some(CjguiComposableUiDispatchResult(false))
                }
                return None
        }
        if (nativeEvent.bindingEpoch != 0u64 &&
            (Int64(nativeEvent.nodeId) != ownedTextSessionNodeId ||
            nativeEvent.resourceId != ownedTextSessionResourceId ||
            Int64(nativeEvent.nodeKind) != ownedTextSessionNodeKind)) {
            return Some(CjguiComposableUiDispatchResult(false))
        }
        let presentationSurface = continuation.nodeId == presentationTextSessionNodeId &&
            continuation.resourceId == presentationTextSessionResourceId &&
            continuation.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        if (!presentationSurface &&
            (continuation.nodeId != ownedTextSessionNodeId ||
            continuation.resourceId != ownedTextSessionResourceId)) {
            return None
        }
        if (rangeTrace) {
            println("CJGUI_RANGE_ROUTE event=${nativeEvent.eventKind} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
                "owned=${ownedTextSessionNodeId}:${ownedTextSessionResourceId}:${ownedTextSessionNodeKind} " +
                "epoch=${nativeEvent.bindingEpoch}/${textSessionBindingEpoch} sel=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} " +
                "text=${eventText} presentation=${presentationSurface} pending_native=${session.needsNativeSelectionRestore()}")
        }
        // 组字期间直接输入让位给 marked 提交路径：会话返回具名 `composition_busy`，
        // 不产生第二个正文写入者，也不吞掉用户已经看到的 preedit。
        let decision = if (presentationSurface) {
            if (composition.hasActivePresentation()) {
                let snapshot = session.mirrorSnapshot()
                CjguiTextSessionEdit(-1, -1, false, snapshot.contentVersion,
                    snapshot.mirrorRevision, snapshot.contextEpoch, "composition_busy")
            } else {
                let mapped = match (controller as CjguiComposableUiCompositionRangeProvider) {
                    case Some(provider) => provider.prepareCompositionSourceRange(continuation,
                        Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd),
                        Int64(nativeEvent.projectionVersion))
                    case None => CjguiMappedCompositionRange(None, reason: "visual_mapper_missing")
                }
                match (mapped.prepared) {
                    case Some(prepared) => prepared.replace(eventText, sourceProxyChanged: false)
                    case None =>
                        let snapshot = session.mirrorSnapshot()
                        CjguiTextSessionEdit(-1, -1, false, snapshot.contentVersion,
                            snapshot.mirrorRevision, snapshot.contextEpoch,
                            if (mapped.reason == "") { "visual_range_refused" } else { mapped.reason })
                }
            }
        } else if (internalRendererInstalledRangeSupported() && textRangeEditDeltaDeliveryEnabled &&
            continuation.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            // Every macOS owned source range must be captured before mutation.
            // An unclaimed legacy callback cannot borrow the current mirror's
            // coordinates, even if it arrived while the scene still matches.
            // Text equality is NOT a source proof: a pending restore that happens to carry the same
            // body still has no captured input identity, so this must keep refusing. Retention, when
            // needed, belongs to the capture/bounded-retention mechanism with the original input id,
            // proxy/binding generation, content version, coordinate basis and FIFO predecessor.
            session.refuseCapturedInstalledRange()
        } else {
            let legacy = session.replaceRange16(Int64(nativeEvent.selectionStart),
                Int64(nativeEvent.selectionEnd), eventText)
            // Direct range delivery has no installed-range claim: this decision
            // is the only proof that the native proxy moved without an accepted
            // owner write. Schedule the same bounded rollback used by claimed
            // inputs; otherwise the session stays locked after an owner refusal
            // (including a concurrent external write) and every later key is
            // refused with recalibration_required.
            if (!legacy.accepted && legacy.proxyRecoveryRequired &&
                legacy.reason != "composition_busy") {
                scheduleRefusedRangeTextRecovery(ownedTextSessionNodeId, ownedTextSessionResourceId,
                    ownedTextSessionNodeKind)
            }
            legacy
        }
        if (decision.ticket >= 0) {
            let _ = session.acknowledge(decision.ticket, decision.contextEpoch)
        }
        textSessionRangeDecisions += 1
        if (decision.accepted) {
            textSessionAcceptedEdits += 1
        } else {
            textSessionRefusedEdits += 1
        }
        if (rangeTrace) {
            println("CJGUI_RANGE_DECISION accepted=${decision.accepted} reason=${decision.reason} " +
                "version=${decision.versionAfter}")
        }
        lastTextSessionDecision = Some(decision)
        if (modalReturns.traceEnabled()) { this.traceModalReturn("range_decision",
            "applied=${decision.accepted} reason=[${decision.reason}] version=${decision.versionAfter}") }
        return Some(CjguiComposableUiDispatchResult(decision.accepted))
    }

    private func holdCapturedSelectionDecision(claim: InternalRendererInstalledRangeClaim,
        decision: CjguiTextSessionEdit, session: CjguiTextSession,
        context: CjguiSelectionTransferProofContext, transferId: UInt64, inputId: UInt64,
        needsMemoRetirement: Bool): Bool {
        if (decision.ticket >= 0) { let _ = session.acknowledge(decision.ticket, decision.contextEpoch) }
        textSessionRangeDecisions += 1
        if (decision.accepted) { textSessionAcceptedEdits += 1 } else { textSessionRefusedEdits += 1 }
        lastTextSessionDecision = Some(decision)
        let _ = this.beginHeldInstalledRangeSettlement(claim, decision, session,
            transferId, inputId, needsMemoRetirement, Some(context))
        // Owner acceptance is final even when native ACK remains held. The
        // next pump is gated and retries only this claim's ACK.
        return decision.accepted
    }

    private func routeCapturedSelectionTransferInput(claim: InternalRendererInstalledRangeClaim,
        context: CjguiSelectionTransferProofContext): Bool {
        let session = match (ownedTextSession) { case Some(s) => s; case None => return false }
        if (selectionInputIdSequence == UInt64.Max) {
            let reject = session.refuseCapturedInstalledRange()
            return this.holdCapturedSelectionDecision(claim, reject, session, context,
                context.candidate.transferId, 0u64, false)
        }
        selectionInputIdSequence += 1u64
        let inputId = selectionInputIdSequence
        let proof = context.proof(claim, inputId)
        let provider: ?CjguiComposableUiInstalledSelectionInputProvider =
            match (controller as CjguiComposableUiInstalledSelectionInputProvider) {
            case Some(value) => value
            case None => None
        }
        if (proof.isNone()) {
            let rejected = session.refuseCapturedInstalledRange()
            return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                context.candidate.transferId, inputId, false)
        }
        let captured = proof.getOrThrow()
        let snapshot = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None =>
                let rejected = session.refuseCapturedInstalledRange()
                return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                    captured.transferId, captured.inputId, false)
        }
        if (snapshot.documentId.size == 0 || snapshot.sessionEpoch <= 0 || snapshot.version < 0 ||
            snapshot.revision < 0 || snapshot.anchorByte < 0 || snapshot.focusByte < 0) {
            let rejected = session.refuseCapturedInstalledRange()
            return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                captured.transferId, captured.inputId, false)
        }
        let ownerChoice = match (provider) {
            case Some(owner) =>
                match (owner.authorizeInstalledSelectionInput(captured)) {
                    case Some(value) => value
                    case None =>
                        getStdOut().writeln("CJGUI_SELECTION_INPUT_REFUSED stage=owner_authorization " +
                            "transfer=${captured.transferId} source_version=${captured.sourceOwnerVersion} " +
                            "owner_version=${snapshot.version} node=${captured.targetNodeId}")
                        let rejected = session.refuseCapturedInstalledRange()
                        return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                            captured.transferId, captured.inputId, false)
            }
            case None => CjguiOwnerSelectionChoice(snapshot.documentId, snapshot.sessionEpoch,
                snapshot.version, captured.targetProjectionVersion, session.contextEpochValue(), snapshot.revision,
                Int64(captured.inputId), snapshot.anchorByte, snapshot.focusByte)
        }
        let liveTicket = session.freezeSelectionTicket()
        if (ownerChoice.documentId != snapshot.documentId || ownerChoice.sessionEpoch != snapshot.sessionEpoch ||
            ownerChoice.contentVersion != snapshot.version ||
            ownerChoice.choiceId == 0 || ownerChoice.contextEpoch != session.contextEpochValue() ||
            ownerChoice.selectionRevision != snapshot.revision || ownerChoice.anchorByte != snapshot.anchorByte ||
            ownerChoice.focusByte != snapshot.focusByte || ownerChoice.contentVersion != liveTicket.sourceVersion ||
            ownerChoice.contextEpoch != session.contextEpochValue() ||
            ownerChoice.selectionRevision != liveTicket.selectionRevision ||
            ownerChoice.anchorByte < 0 || ownerChoice.focusByte < 0) {
            let rejected = session.refuseCapturedInstalledRange()
            return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                captured.transferId, captured.inputId, false)
        }
        let isCurrent = { =>
            let now = session.sourceSelectionSnapshot()
            let snapshotMatches = match (now) {
                case Some(value) => value.documentId == ownerChoice.documentId &&
                    value.sessionEpoch == ownerChoice.sessionEpoch && value.version == ownerChoice.contentVersion &&
                    value.revision == ownerChoice.selectionRevision && value.anchorByte == ownerChoice.anchorByte &&
                    value.focusByte == ownerChoice.focusByte && session.contextEpochValue() == ownerChoice.contextEpoch
                case None => false
            }
            let providerMatches = match (provider) {
                case Some(owner) => owner.installedSelectionChoiceIsCurrent(ownerChoice)
                case None => true
            }
            return snapshotMatches && providerMatches
        }
        // Presentation SourceMap publication is a separate input boundary from
        // the actual native range ACK. Close it before the genuine Sink call.
        if (internalRendererOwnerHandoffSupported() &&
            (context.candidate.targetNodeKind == UInt32(CJGUI_COMPOSABLE_UI_TEXT) ||
             context.candidate.targetNodeKind == UInt32(CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)) &&
            !this.beginOwnerSelectionHandoff(snapshot, claim.raw.nonce, claim.raw.seq)) {
            let rejected = session.refuseCapturedInstalledRange()
            return this.holdCapturedSelectionDecision(claim, rejected, session, context,
                captured.transferId, captured.inputId, false)
        }
        let decision = session.submitAuthorizedSelectionRange(
            captured.transferId, captured.inputId, captured.inputSequence, captured.previousInputSequence,
            ownerChoice.contentVersion, ownerChoice.selectionRevision,
            ownerChoice.anchorByte, ownerChoice.focusByte, captured.replacement, isCurrent,
            frozenSourceChoice: Some(snapshot))
        let hasMemo = session.hasAuthorizedSelectionInputMemo(captured.transferId, captured.inputId)
        return this.holdCapturedSelectionDecision(claim, decision, session, context,
            captured.transferId, captured.inputId, decision.accepted || hasMemo)
    }

    private func routeCapturedInstalledRange(nativeEvent: InternalRendererPumpResult): Bool {
        let session = match (ownedTextSession) { case Some(s) => s; case None => return false }
        let claim = match (nativeEvent.installedRangeClaim) {
            case Some(c) => c
            case None =>
                // Invalid/released sidebands remain owned events and are
                // consumed here. No coordinates are interpreted or replayed.
                if (nativeEvent.bindingEpoch == textSessionBindingEpoch &&
                    Int64(nativeEvent.nodeId) == ownedTextSessionNodeId &&
                    nativeEvent.resourceId == ownedTextSessionResourceId) {
                    let decision = session.refuseCapturedInstalledRange()
                    let _ = session.acknowledge(decision.ticket, decision.contextEpoch)
                    lastTextSessionDecision = Some(decision)
                    textSessionRangeDecisions += 1
                    textSessionRefusedEdits += 1
                    scheduleRefusedRangeTextRecovery(ownedTextSessionNodeId, ownedTextSessionResourceId,
                        ownedTextSessionNodeKind)
                }
                return false
        }
        if (let Some(context) <- textSelectionTransfer.active()) {
            if (claim.raw.nodeId == context.candidate.targetNodeId) {
                return this.routeCapturedSelectionTransferInput(claim, context)
            }
        }
        let current = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        let sameBinding = claim.raw.rendererSessionGeneration == installedSource.generation() &&
            claim.raw.windowInstanceToken == UInt64(instanceToken) &&
            claim.raw.bindingEpoch == textSessionBindingEpoch &&
            claim.raw.nodeId == UInt64(ownedTextSessionNodeId) &&
            claim.raw.resourceId == ownedTextSessionResourceId &&
            current.nodeId == ownedTextSessionNodeId && current.resourceId == ownedTextSessionResourceId &&
            current.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && current.isEnabled
        if (!sameBinding) {
            let _ = internalRendererAckInstalledRange(sessionToken, claim, false, session.contentVersion())
            return false
        }
        let expectedOwnerVersion = session.installedRangeExpectedVersion()
        let decision = if (claim.raw.flags != 0u32) { session.refuseCapturedInstalledRange() } else {
            session.submitInstalledRange16(claim.input, claim.replacement, actualPostBody: Some(claim.postBody))
        }
        // Preserve the exact accepted/rejected owner decision until native ACK
        // succeeds. Retrying this settlement never submits the edit again.
        if (decision.ticket >= 0) { let _ = session.acknowledge(decision.ticket, decision.contextEpoch) }
        textSessionRangeDecisions += 1
        if (decision.accepted) { textSessionAcceptedEdits += 1 } else { textSessionRefusedEdits += 1 }
        lastTextSessionDecision = Some(decision)
        let ack = this.beginHeldInstalledRangeSettlement(claim, decision, session,
            0u64, 0u64, false, None)
        if (!decision.accepted && decision.proxyRecoveryRequired) {
            clearPendingLocalTextValue()
            scheduleRefusedRangeTextRecovery(ownedTextSessionNodeId, ownedTextSessionResourceId,
                ownedTextSessionNodeKind)
        }
        if (match (getVariable("CJGUI_TRACE_IME_PUMP")) { case Some(v) => v == "1" case None => false }) {
            let localStart = cjguiUtf16OffsetToUtf8(claim.input.preBody, claim.input.start16)
            let localEnd = cjguiUtf16OffsetToUtf8(claim.input.preBody, claim.input.end16)
            let start = if (let Some(b) <- localStart) { claim.input.basis.sourceStart + b } else { -1 }
            let end = if (let Some(b) <- localEnd) { claim.input.basis.sourceStart + b } else { -1 }
            let writeSpan = this.beginOwnerTracePhase(7u32, request: claim.raw.seq)
            getStdOut().writeln("CJGUI_INSTALLED_RANGE seq=${claim.raw.seq} previous=${claim.raw.previousSeq} nonce=${claim.raw.nonce} binding=${claim.raw.bindingEpoch} proxy=${claim.raw.proxyGeneration} base=${claim.raw.ownerVersion} owner_before=${expectedOwnerVersion} source=[${start},${end}) insert_bytes=${cjguiUtf8Length(claim.replacement)} accepted=${decision.accepted} version=${decision.versionAfter} ticket=${decision.ticket} ack=${ack} reason=${decision.reason}")
            this.endOwnerTracePhase(7u32, writeSpan, request: claim.raw.seq)
        }
        return decision.accepted
    }

    private func finishInstalledRangeBasis(session: CjguiTextSession, basis: CjguiInstalledRangeBasis,
        scene: Int64, node: Int64, resource: Int64): Bool {
        return installedSource.finishInstallation(sessionToken, session, basis, scene, node, resource)
    }

    /// kind 52 组字相位（update/commit/cancel）的路由。只有**声明过的**节点会产生
    /// 这类事件；代次或身份不符的事件在这里具名消费，绝不落到 owner dispatcher。
    /// 返回 true 表示这一笔相位产生了正文写入（commit 被接受），供刷新门使用。
    /// Package-local regression seam: a terminal from an already-ended A can
    /// arrive after B owns this accepted binding. It enters the same route and
    /// recovery scheduler as a pumped native phase; no owner write is faked.
    func testRouteLateOwnedCompositionPhase(phase: UInt32, compositionId: Int64): Bool {
        if (this.ownedTextSessionNodeId < 0 || this.ownedTextSessionNodeKind < 0 ||
            compositionId < 0) { return false }
        let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
            52u32, 0u32, 0u32, 0u32, UInt64(this.ownedTextSessionNodeId), 0u64,
            this.ownedTextSessionResourceId, UInt32(this.ownedTextSessionNodeKind),
            0, 0, 0.0, 0.0, 0.0, 0.0, false, 0,
            phase, -1, 0, -1, 0, UInt64(compositionId), this.textSessionBindingEpoch,
            0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
        return this.routeOwnedTextCompositionPhase(event)
    }

    /// Package-local counterpart for the presentation TEXT route. The probe
    /// supplies B's active visual identity while its real text session owns B's
    /// marked draft; A's delayed phase must be rejected before scene lookup or
    /// recovery can touch that draft. Restore the test-only visual shadow after
    /// dispatch so the source surface remains the probe's normal consumer.
    func testRouteLatePresentationCompositionPhase(phase: UInt32, compositionId: Int64,
        activeCompositionId: Int64): Bool {
        if (this.ownedTextSessionNodeId < 0 || compositionId < 0 || activeCompositionId < 0) {
            return false
        }
        let savedNodeId = presentationTextSessionNodeId
        let savedResourceId = presentationTextSessionResourceId
        let savedSceneVersion = presentationTextSessionSceneVersion
        presentationTextSessionNodeId = ownedTextSessionNodeId
        presentationTextSessionResourceId = ownedTextSessionResourceId
        presentationTextSessionSceneVersion = nativeInputScene.version
        let savedCompositionId = composition.swapPresentationIdentityForTest(activeCompositionId)
        let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
            52u32, 0u32, 0u32, 0u32, UInt64(presentationTextSessionNodeId), 0u64,
            presentationTextSessionResourceId, UInt32(CJGUI_COMPOSABLE_UI_TEXT),
            0, 0, 0.0, 0.0, 0.0, 0.0, false, 0,
            phase, -1, 0, -1, 0, UInt64(compositionId), this.textSessionBindingEpoch,
            0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
        let routed = this.routeOwnedTextCompositionPhase(event)
        presentationTextSessionNodeId = savedNodeId
        presentationTextSessionResourceId = savedResourceId
        presentationTextSessionSceneVersion = savedSceneVersion
        let _ = composition.swapPresentationIdentityForTest(savedCompositionId)
        return routed
    }

    @When[os == "macOS"]
    private func isPaintedNativeSourcePreedit(nativeEvent: InternalRendererPumpResult, accepted: Bool): Bool {
        // The active bounded source adapter has already changed its marked
        // text. Keep owner decisions and wakeups, without rebuilding the scene
        // for each letter. Commits, cancellation and recovery still refresh.
        return accepted && nativeEvent.compositionPhase == 1u32 && nativeEvent.markedStart16 >= 0 &&
            ownerTurnBudget.isSome() && textSelectionTransfer.active().isSome() &&
            nativeEvent.bindingEpoch == textSessionBindingEpoch &&
            Int64(nativeEvent.nodeId) == ownedTextSessionNodeId &&
            nativeEvent.resourceId == ownedTextSessionResourceId &&
            Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
            focusedNodeId == ownedTextSessionNodeId && focusedResourceId == ownedTextSessionResourceId &&
            focusedNodeKind == ownedTextSessionNodeKind && !composition.hasPendingDisruption()
    }

    @When[os != "macOS"]
    private func isPaintedNativeSourcePreedit(_: InternalRendererPumpResult, _: Bool): Bool { false }

    @When[os == "macOS"]
    private func finishSourceCompositionWithoutInstall(event: InternalRendererPumpResult, unchanged: Bool): Unit {
        if (event.compositionPhase == 2u32 &&
            Int64(event.nodeKind) == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && event.compositionId > 0u64) {
            let _ = unsafe { cjgui_internal_renderer_finish_source_composition_without_install(
                sessionToken, event.compositionId, event.bindingEpoch, if (unchanged) { 1u8 } else { 0u8 }) }
        }
    }

    @When[os != "macOS"]
    private func finishSourceCompositionWithoutInstall(_: InternalRendererPumpResult, _: Bool): Unit {}

    @When[os == "macOS"]
    private func sourceCompositionHandoffBefore(session: CjguiTextSession, event: InternalRendererPumpResult):
        ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion) {
        if (Int64(event.nodeKind) != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || !isWindowOpen ||
            this.closeStopsNewOwnerWork() || ownerHandoff.current().isSome() ||
            focusedNodeId != ownedTextSessionNodeId || focusedResourceId != ownedTextSessionResourceId ||
            focusedNodeKind != ownedTextSessionNodeKind ||
            session.compositionIdValue() != Int64(event.compositionId)) { return None }
        let before = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return None }
        // A drag can advance the source choice without reinstalling its proxy.
        // The private installation is still only a lease for that actual A.
        // Native independently checks this terminal's frozen body and choice.
        let completion = this.installedSelectionCompletion()
        let a = match (if (completion.isSome()) { completion } else { lastPublishedOwnedSourceSelectionCompletion }) {
            case Some(value) => value
            case None => return None
        }
        let installed = a.sourceSelection
        let context = session.contextEpochValue()
        let mirror = session.mirrorSnapshot()
        if (before.documentId.isEmpty() || before.sessionEpoch <= 0 || context <= 0 ||
            before.version != session.compositionBaseVersionValue() || before.version != session.contentVersion() ||
            before.anchorByte < 0 || before.focusByte < 0 || !mirror.prepared ||
            mirror.contentVersion != before.version || mirror.sourceVersion != before.version ||
            installed.documentId != before.documentId || installed.sessionEpoch != before.sessionEpoch ||
            installed.viewGeneration != before.viewGeneration || installed.version != before.version ||
            installed.revision > before.revision || a.semantic.contextEpoch != context ||
            a.semantic.mirrorRevision != mirror.mirrorRevision || a.targetBody != mirror.text ||
            a.windowSession != sessionToken || a.windowInstanceToken != UInt64(instanceToken) ||
            a.targetBindingEpoch != event.bindingEpoch || a.targetNodeId != Int64(event.nodeId) ||
            a.targetResourceId != event.resourceId || a.targetNodeKind != Int64(event.nodeKind) ||
            this.acceptedSelectionTransferId(a.targetNodeId, a.targetResourceId) != a.transferId) { return None }
        return Some((before, a))
    }

    @When[os != "macOS"]
    private func sourceCompositionHandoffBefore(_: CjguiTextSession, _: InternalRendererPumpResult):
        ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion) { None }

    @When[os == "macOS"]
    private func settleSourceCompositionSuccessor(session: CjguiTextSession, event: InternalRendererPumpResult,
        receipt: CjguiTextSessionEdit, acknowledged: Bool, beforeVersion: Int64,
        source: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion)): Unit {
        if (Int64(event.nodeKind) != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || event.compositionId == 0u64) { return }
        if (!receipt.accepted || (receipt.ticket >= 0 && !acknowledged) || event.bindingEpoch != textSessionBindingEpoch ||
            receipt.contextEpoch != session.contextEpochValue() || receipt.versionAfter != session.contentVersion() ||
            !isWindowOpen || this.closeStopsNewOwnerWork()) {
            this.finishSourceCompositionWithoutInstall(event, false)
            return
        }
        if (receipt.versionAfter == beforeVersion) {
            this.finishSourceCompositionWithoutInstall(event, true)
            return
        }
        let (before, installation) = match (source) {
            case Some(value) => value
            case None =>
                this.traceOwnerBoundaryDecision("source_composition_before_install_unavailable", false)
                this.finishSourceCompositionWithoutInstall(event, false)
                return
        }
        let target = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None =>
                this.finishSourceCompositionWithoutInstall(event, false)
                return
        }
        if (ownerHandoff.current().isSome() || beforeVersion == Int64.Max || receipt.versionAfter != beforeVersion + 1 ||
            receipt.ticket < 0 || receipt.mirrorRevision != session.mirrorRevisionValue() ||
            session.awaitingCalibration() || target.documentId != before.documentId ||
            target.sessionEpoch != before.sessionEpoch || target.viewGeneration != before.viewGeneration ||
            target.version != receipt.versionAfter || target.anchorByte < 0 || target.focusByte < 0) {
            this.traceOwnerBoundaryDecision("source_composition_accepted_result_superseded", false)
            this.finishSourceCompositionWithoutInstall(event, false)
            return
        }
        let identity = ownerHandoff.beginSourceComposition(sessionToken, instanceToken, event,
            receipt, before, installation)
        if (ownerHandoff.beginStatus() != CJGUI_INTERNAL_RENDERER_OK || identity == 0u64) {
            this.traceOwnerBoundaryDecision("source_composition_native_begin_refused", false)
            this.finishSourceCompositionWithoutInstall(event, false)
            return
        }
        this.sealOwnerSelectionHandoff(identity, Some(target), receipt.ticket)
    }

    @When[os != "macOS"]
    private func settleSourceCompositionSuccessor(_: CjguiTextSession, _: InternalRendererPumpResult,
        _: CjguiTextSessionEdit, _: Bool, _: Int64,
        _: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion)): Unit {}

    private func routeOwnedTextCompositionPhase(nativeEvent: InternalRendererPumpResult): Bool {
        let origin = CjguiPointerPresentationCommitOrigin(sessionToken, UInt64(instanceToken),
            nativeEvent.compositionId, nativeEvent.bindingEpoch, nativeEvent.projectionVersion, nativeEvent.nodeId,
            nativeEvent.resourceId, nativeEvent.nodeKind)
        let presentationTerminal = origin.kind == UInt32(CJGUI_COMPOSABLE_UI_TEXT) &&
            (nativeEvent.compositionPhase == 2u32 || nativeEvent.compositionPhase == 3u32)
        let session = match (ownedTextSession) {
            case Some(owned) => owned
            case None =>
                this.finishSourceCompositionWithoutInstall(nativeEvent, false)
                if (presentationTerminal) { composition.refusePointerPresentationTerminal(origin) }
                return false
        }
        if (nativeEvent.bindingEpoch != textSessionBindingEpoch) {
            // 换绑/销毁前入队的旧组合相位：新会话不能继承旧代次的坐标与草稿。
            composition.recordStale("composition_stale_binding")
            this.finishSourceCompositionWithoutInstall(nativeEvent, false)
            if (presentationTerminal) { composition.refusePointerPresentationTerminal(origin) }
            return false
        }
        let sourceSurface = Int64(nativeEvent.nodeId) == ownedTextSessionNodeId &&
            nativeEvent.resourceId == ownedTextSessionResourceId &&
            Int64(nativeEvent.nodeKind) == ownedTextSessionNodeKind
        let presentationSurface = Int64(nativeEvent.nodeId) == presentationTextSessionNodeId &&
            nativeEvent.resourceId == presentationTextSessionResourceId &&
            Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_TEXT
        if (!sourceSurface && !presentationSurface) {
            composition.recordStale("composition_node_mismatch")
            this.finishSourceCompositionWithoutInstall(nativeEvent, false)
            if (presentationTerminal) { composition.refusePointerPresentationTerminal(origin) }
            return false
        }
        if (presentationSurface) {
            let sourceEpoch = ownedRangeSourceEpoch
            let sourceContext = session.contextEpochValue()
            let before: ?CjguiInstalledSelectionCompletion = if (nativeEvent.compositionPhase == 2u32) {
                this.installedSelectionCompletion()
            } else { None }
            return composition.routePresentation(session, nativeEvent, sessionToken, nativeInputScene,
                { => CjguiWindowCompositionSurfaceFacts(presentationTextSessionSceneVersion, textSessionBindingEpoch,
                    focusedSelectionStart, focusedSelectionEnd) },
                { node, start, end, version => this.mapPresentationCompositionRange(node, start, end, version) },
                { decision => lastTextSessionDecision = Some(decision) },
                { decision, acknowledged, beforeVersion, selected, semantic =>
                    if (origin.session == sessionToken && ownedRangeSourceEpoch == sourceEpoch &&
                        sourceContext == semantic.contextEpoch && ownedTextSession.isSome() &&
                        refEq(ownedTextSession.getOrThrow(), session)) {
                        let accepted = composition.acceptPointerPresentationCommit(origin, decision, acknowledged, beforeVersion,
                            selected, semantic)
                        if (accepted && decision.reason == CJGUI_RANGE_TEXT_REASON_COMPOSITION_NO_CHANGE) {
                            if (let Some(prior) <- before) {
                                if (let Some(current) <- this.installedSelectionCompletion()) {
                                    composition.completeUnchangedPointerPresentation(prior, current)
                                }
                            }
                        }
                    } else { composition.refusePointerPresentationTerminal(origin) } },
                { => composition.refusePointerPresentationTerminal(origin) },
                { => let _ = this.cancelOwnedComposition() },
                { => scheduleRefusedRangeTextRecovery(presentationTextSessionNodeId, presentationTextSessionResourceId,
                    CJGUI_COMPOSABLE_UI_TEXT) })
        }
        return composition.routeSource(session, nativeEvent, sessionToken,
            { => this.sourceCompositionHandoffBefore(session, nativeEvent) },
            { => this.finishSourceCompositionWithoutInstall(nativeEvent, false) },
            { decision, accepted, acknowledged, beforeVersion, source, canRetain =>
                this.finishSourceCompositionTerminal(session, nativeEvent, decision, accepted,
                    acknowledged, beforeVersion, source, canRetain) },
            { decision => lastTextSessionDecision = Some(decision) },
            { => let _ = this.cancelOwnedComposition() },
            { => this.scheduleCompositionProxyRecovery()
                clearPendingLocalTextValue() })
    }

    private func mapPresentationCompositionRange(node: CjguiComposableUiLayoutNode, start: Int64, end: Int64,
        version: Int64): CjguiMappedCompositionRange {
        return match (controller as CjguiComposableUiCompositionRangeProvider) {
            case Some(provider) => provider.prepareCompositionSourceRange(node, start, end, version)
            case None => CjguiMappedCompositionRange(None, reason: "visual_mapper_missing")
        }
    }

    private func finishSourceCompositionTerminal(session: CjguiTextSession, nativeEvent: InternalRendererPumpResult,
        decision: CjguiTextSessionEdit, accepted: Bool, acknowledged: Bool, beforeVersion: Int64,
        source: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion), canRetainSourceTerminal: Bool): Unit {
        if (accepted && nativeEvent.bindingEpoch == textSessionBindingEpoch &&
            focusedNodeId == ownedTextSessionNodeId && focusedResourceId == ownedTextSessionResourceId &&
            focusedNodeKind == ownedTextSessionNodeKind && nativeEvent.selectionStart <= nativeEvent.selectionEnd &&
            nativeEvent.selectionEnd != UInt32.Max) {
            // The terminal carries the native UTF-16 selection after insertion.
            // Marked updates carry preedit-relative coordinates and leave this projection alone.
            let focused = nativeInputScene.nodeForId(focusedNodeId)
            if (focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
                focused.nodeKind == focusedNodeKind) {
                rememberInteraction(focused, 33, Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd))
            }
        }
        if (canRetainSourceTerminal) {
            this.settleSourceCompositionSuccessor(session, nativeEvent, decision, acknowledged, beforeVersion, source)
        } else {
            this.finishSourceCompositionWithoutInstall(nativeEvent, false)
        }
    }

    /// 组字拒绝后的代理恢复意图：复用范围编辑的同一槽位与同一条恢复路径
    /// （`recoverRefusedRangeTextProxy`），目标是声明节点在最近场景里的 accepted 值。
    private func scheduleCompositionProxyRecovery(): Unit {
        scheduleRefusedRangeTextRecovery(ownedTextSessionNodeId, ownedTextSessionResourceId,
            ownedTextSessionNodeKind)
    }

    private func noteOwnedTextSessionRestoreFailure(): Unit {
        let session = match (ownedTextSession) {
            case Some(owned) => owned
            case None => return
        }
        if (session.boundNode() == ownedTextSessionNodeId && session.awaitingCalibration()) {
            textSessionRestoreFailures += 1
        }
    }

    /// Forget the "the hidden proxy already holds this value" handoff. It must
    /// be dropped whenever the owner refuses a text edit: the proxy still holds
    /// the refused local text, so the next projection has to re-assert the
    /// accepted value (and caret) through a real Cangjie-to-NSString round trip.
    private func clearPendingLocalTextValue(): Unit {
        localText.clearPending()
    }
    private func clearLocalTextContinuation(): Unit {
        localText.clearContinuation()
    }
    @When[os == "macOS"]
    private func nativeSourceDragIsReversed(event: InternalRendererPumpResult): Bool {
        return event.selectionStart < event.selectionEnd &&
            internalRendererFormEventText(sessionToken) == "native_source_drag_reverse"
    }

    @When[os != "macOS"]
    private func nativeSourceDragIsReversed(_: InternalRendererPumpResult): Bool { false }

    private func rememberInteraction(node: CjguiComposableUiLayoutNode, eventKind: Int64, selectionStart: Int64,
        selectionEnd: Int64) {
        if (eventKind == 27 || eventKind == 28 || eventKind == 29 || eventKind == 31 || eventKind == 33) {
            focusedNodeId = node.nodeId
            focusedResourceId = node.resourceId
            focusedNodeKind = node.nodeKind
        }
        if (eventKind == 28 || eventKind == 31 || eventKind == 33) {
            focusedSelectionStart = if (selectionStart < 0) {
                0
            } else {
                selectionStart
            }
            focusedSelectionEnd = if (selectionEnd < focusedSelectionStart) {
                focusedSelectionStart
            } else {
                selectionEnd
            }
        }
        // A selection the person moved inside a page updates that page's bookmark,
        // so switching away and back presents the place they last had.
        refreshPageFocusBookmark(node)
        interactionVersion += 1
    }
    /// Rejects the candidate and keeps the accepted scene live. A concrete
    /// rejection reason (for example `duplicate_node_id` from an invalid
    /// candidate scene) is published through window progress instead of
    /// collapsing into the generic renderer status text: an external operator
    /// driving this window must be able to tell *why* the visible scene did not
    /// follow its change, without a diagnostic build.
    /// A1：完整刷新的接受链收尾。同步成功与「票据结算为 Accepted」共用同一段
    /// 代码，避免两条路径分叉。所有事实来自本次提交的原事务，不读最新 owner。
    ///
    /// Astra：收到 native Accepted 后，必须在任何焦点恢复或 participant 调用
    /// 之前进入不可回滚状态——因此调用方负责在进入本函数前设置 acceptedCandidate。
    /// External owner edits rebase the session's absolute source selection
    /// before projection. Native text services must receive that same caret
    /// only after this exact scene has been accepted and focus is reconciled.
    /// 共同垂直导航核心（Astra Q3，M1 具名化 2026-09-30）：在同一 **accepted 持留
    /// 排版**上按首选列位把一个显示字节 caret 移到相邻视觉行，命中按平台字素对齐
    /// 到簇起点。整个意图消费**同一张 scene 票据**：caret 矩形与命中两次 native
    /// 查询都带同一 `nativeInputScene.version`，中途换景由 native 具名拒绝，不混用
    /// 两帧事实。`expectedText` 是调用方解析 caretByte 的那份文字（会话表面=镜像，
    /// presentation TEXT=片段显示文字）；命中节点值与之不符 ⇒ `text_binding_stale`
    /// 具名拒绝，不得拿旧偏移套新文字。字素服务失败同样具名拒绝——**不再放行**。
    /// 会话拥有表面与 presentation TEXT 共用本核心，坐标域（镜像/片段显示）由
    /// 调用方解释。返回命名结果：`Ready`（新本地字节+首选列位）/ `AtLineBoundary`
    /// （已证实的本排版内无相邻落点）/ `NeedPrepare`（排版未就绪，caret 保持）/
    /// `Rejected`（具名拒绝，caret 保持）。
    public func verticalMoveOnAcceptedLayout(nodeId: Int64, caretDisplayByte: Int64, down: Bool,
        preferredX!: Float64 = -1.0, expectedText!: String = "",
        caretAffinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiVerticalMoveResult {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || (expectedText != "" && node.value != expectedText)) {
            return CjguiVerticalMoveResult.Rejected("text_binding_stale")
        }
        let start = this.acceptedPosition(nodeId, caretDisplayByte, caretAffinity)
        if (start.status != CJGUI_INTERNAL_RENDERER_OK) {
            let reason = cjguiTextGeometryReasonForStatus(start.status)
            return if (start.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
                CjguiVerticalMoveResult.NeedPrepare(reason)
            } else { CjguiVerticalMoveResult.Rejected(reason) }
        }
        let column = if (preferredX < 0.0) { start.x } else { preferredX }
        let target = cjguiQueryAcceptedPosition(sessionToken, nodeId, start.sceneVersion, 3u32,
            start.displayByte, start.affinity, start.layoutLease, start.stopId, down, column, start.y)
        if (target.status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiVerticalMoveResult.Rejected(cjguiTextGeometryReasonForStatus(target.status))
        }
        if (target.atBoundary) { return CjguiVerticalMoveResult.AtLineBoundary }
        this.recordPositionCandidate(target)
        return CjguiVerticalMoveResult.Ready(target.displayByte, column, target.affinity)
    }

    /// Hit the first or last visual row of an accepted TEXT node at a retained
    /// preferred X. Cross-node movement cannot use `verticalMoveOnAcceptedLayout`
    /// because that operation correctly stops at this node's own row boundary.
    /// Resolve the node edge first, use its row center for op=1, then re-resolve
    /// the hit under the same accepted scene, layout lease, and concrete stop.
    /// op=1 does not consume its lease/stop arguments in native code, so the
    /// lineId and second op=0 validation below are required before returning a
    /// candidate. A mismatch is rejected instead of guessing a nearby row.
    public func landingOnAcceptedNodeEdge(nodeId: Int64, lastVisualLine: Bool,
        preferredX: Float64, expectedText: String): CjguiNodeEdgeLandingResult {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || node.value != expectedText) {
            return CjguiNodeEdgeLandingResult.Rejected("text_binding_stale")
        }
        let edgeByte = if (lastVisualLine) { cjguiUtf8Length(expectedText) } else { 0 }
        let edge = this.acceptedPosition(nodeId, edgeByte, CJGUI_TEXT_AFFINITY_AUTO)
        if (edge.status != CJGUI_INTERNAL_RENDERER_OK) {
            let reason = cjguiTextGeometryReasonForStatus(edge.status)
            return if (edge.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
                CjguiNodeEdgeLandingResult.NeedPrepare(reason)
            } else { CjguiNodeEdgeLandingResult.Rejected(reason) }
        }
        if (edge.nodeId != nodeId || edge.sceneVersion != UInt64(nativeInputScene.version) ||
            edge.layoutLease == 0u64 || edge.stopId == 0u64) {
            return CjguiNodeEdgeLandingResult.Rejected("edge_position_stale")
        }
        let edgeY = edge.y + edge.height / 2.0
        let hit = cjguiQueryAcceptedPosition(sessionToken, nodeId, edge.sceneVersion, 1u32,
            edge.displayByte, edge.affinity, edge.layoutLease, edge.stopId, false, preferredX, edgeY)
        if (hit.status != CJGUI_INTERNAL_RENDERER_OK) {
            let reason = cjguiTextGeometryReasonForStatus(hit.status)
            return if (hit.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
                CjguiNodeEdgeLandingResult.NeedPrepare(reason)
            } else { CjguiNodeEdgeLandingResult.Rejected(reason) }
        }
        if (hit.nodeId != nodeId || hit.sceneVersion != edge.sceneVersion ||
            hit.layoutLease != edge.layoutLease || hit.lineId != edge.lineId || hit.stopId == 0u64) {
            return CjguiNodeEdgeLandingResult.Rejected("target_line_mismatch")
        }
        let checked = cjguiQueryAcceptedPosition(sessionToken, nodeId, edge.sceneVersion, 0u32,
            hit.displayByte, hit.affinity, hit.layoutLease, hit.stopId, false, 0.0, 0.0)
        if (checked.status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiNodeEdgeLandingResult.Rejected(cjguiTextGeometryReasonForStatus(checked.status))
        }
        if (checked.nodeId != nodeId || checked.sceneVersion != edge.sceneVersion ||
            checked.layoutLease != edge.layoutLease || checked.stopId != hit.stopId ||
            checked.lineId != edge.lineId || checked.displayByte != hit.displayByte ||
            checked.affinity != hit.affinity) {
            return CjguiNodeEdgeLandingResult.Rejected("target_stop_mismatch")
        }
        this.recordPositionCandidate(checked)
        return CjguiNodeEdgeLandingResult.Ready(checked.displayByte, preferredX, checked.affinity)
    }

    private var plainPreferredX: Float64 = -1.0
    private let ownerHandoff = CjguiWindowOwnerHandoff()
    private let installedSource = CjguiWindowInstalledSource()
    private let localText = CjguiWindowLocalTextState()
    private let caretInput = CjguiWindowCaretInput()
    private let textSelectionTransfer = CjguiWindowSelectionTransfer()

    private func residentInstalledSelectionSourceIsCurrent(): Bool {
        let resident = match (residentInstalledSelectionSource) { case Some(value) => value; case None => return false }
        let current = match (this.installedSelectionCompletion()) { case Some(value) => value; case None => return false }
        return current.transferId == resident.completed.transferId &&
            current.targetProxyGeneration == resident.completed.targetProxyGeneration &&
            current.targetBindingEpoch == textSessionBindingEpoch &&
            current.targetSelectionRevision == resident.completed.targetSelectionRevision &&
            current.semantic.contextEpoch == resident.completed.semantic.contextEpoch &&
            focusedNodeId == current.targetNodeId && focusedResourceId == current.targetResourceId &&
            focusedNodeKind == current.targetNodeKind && resident.viewport.ownerWindowToken() == instanceToken
    }

    private func residentSourceForCandidate(candidate: CjguiComposableUiPreparedCandidate):
        ?CjguiResidentInstalledSelectionSource {
        if (!internalRendererResidentTextSourceSupported() ||
            candidate.bindingEpoch != textSessionBindingEpoch || ownerHandoff.current().isSome() || caretInput.editApplied()) {
            return None
        }
        let completed = match (this.installedSelectionCompletion()) { case Some(value) => value; case None => return None }
        let proof = match (textSelectionTransfer.active()) { case Some(value) => value; case None => return None }
        if (!proof.active || completed.transferId != proof.candidate.transferId ||
            completed.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            completed.targetNodeId != focusedNodeId || completed.targetResourceId != focusedResourceId ||
            completed.targetNodeKind != focusedNodeKind || completed.targetBindingEpoch != candidate.bindingEpoch ||
            completed.targetProxyGeneration != proof.receipt.proxyGeneration ||
            completed.targetSelectionRevision != proof.receipt.selectionRevision ||
            candidate.paintScene.nodeForId(completed.targetNodeId).nodeId >= 0) { return None }
        let oldResident: ?CjguiResidentInstalledSelectionSource = if (this.residentInstalledSelectionSourceIsCurrent()) {
            residentInstalledSelectionSource
        } else { None }
        let oldSource = candidate.previousScene.nodeForId(completed.targetNodeId)
        if (oldResident.isNone() && (oldSource.nodeId != completed.targetNodeId ||
            oldSource.resourceId != completed.targetResourceId || oldSource.nodeKind != completed.targetNodeKind ||
            oldSource.value != completed.targetBody || !oldSource.isEnabled || oldSource.isReadOnly ||
            !oldSource.style.pointerInteractive)) { return None }
        let previousNodes = candidate.previousScene.nodes()
        for (bindingIndex in 0..scrollState.acceptedScrollBindingCount()) {
            let binding = scrollState.acceptedBindingAt(bindingIndex)
            let viewport = binding.viewport
            if (viewport.ownerWindowToken() != instanceToken ||
                (oldResident.isSome() && oldResident.getOrThrow().viewport.viewStateIdentity() !=
                    viewport.viewStateIdentity())) { continue }
            let previous = candidate.previousScene.nodeForId(binding.nodeId)
            let container = candidate.paintScene.nodeForId(binding.nodeId)
            if (previous.nodeId != binding.nodeId || container.nodeId != binding.nodeId ||
                previous.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA || container.nodeKind != previous.nodeKind ||
                container.resourceId != previous.resourceId || container.identityKey != previous.identityKey ||
                container.semanticIncarnation != previous.semanticIncarnation ||
                container.inputScopeId != previous.inputScopeId || !container.isEnabled || container.isReadOnly ||
                container.scrollViewport.isNone() ||
                container.scrollViewport.getOrThrow().viewStateIdentity() != viewport.viewStateIdentity()) { continue }
            if (oldResident.isNone()) {
                var ownerIndex: Int64 = -1
                var sourceIndex: Int64 = -1
                var index: Int64 = 0
                for (node in previousNodes) {
                    if (node.nodeId == previous.nodeId) { ownerIndex = index }
                    if (node.nodeId == completed.targetNodeId) { sourceIndex = index }
                    index += 1
                }
                if (ownerIndex < 0 || sourceIndex <= ownerIndex ||
                    sourceIndex >= ownerIndex + previous.subtreeNodeCount) { continue }
            }
            let accepted = match (viewport.acceptedCoordinateOrigin()) { case Some(value) => value; case None => continue }
            let next = match (viewport.layoutCoordinateOriginBinding()) { case Some(value) => value; case None => continue }
            if (accepted.ownerIdentity != next.ownerIdentity || accepted.ownerVersion != completed.sourceSelection.version ||
                next.ownerVersion != accepted.ownerVersion || !viewport.canCommitCoordinateOrigin()) { continue }
            if (oldResident.isNone() || accepted.layoutOrigin != next.layoutOrigin) {
                let anchor = match (viewport.pendingOriginAnchor()) { case Some(value) => value; case None => continue }
                if (anchor.windowToken != instanceToken || anchor.viewportIdentity != viewport.viewStateIdentity() ||
                    !anchor.acceptedBinding.matches(accepted) || anchor.requestGeneration != viewport.requestGeneration() ||
                    anchor.acceptedSolve != viewport.acceptedSolveCount()) { continue }
            }
            return if (let Some(value) <- oldResident) { Some(value) }
                else { Some(CjguiResidentInstalledSelectionSource(completed, viewport, previous)) }
        }
        return None
    }

    private func stageResidentSourceForCandidate(candidate: CjguiComposableUiPreparedCandidate): Int32 {
        candidate.residentSource = this.residentSourceForCandidate(candidate)
        let resident = match (candidate.residentSource) { case Some(value) => value; case None => return CJGUI_INTERNAL_RENDERER_OK }
        candidate.residentSourceGeneration = resident.viewport.requestGeneration()
        return internalRendererStageResidentTextSource(candidate.session, candidate.preparationId,
            resident.completed, resident.container.nodeId, resident.container.resourceId)
    }

    private func residentSourceCandidateStillCurrent(candidate: CjguiComposableUiPreparedCandidate): Bool {
        let resident = match (candidate.residentSource) { case Some(value) => value; case None => return true }
        let completed = match (this.installedSelectionCompletion()) { case Some(value) => value; case None => return false }
        return completed.transferId == resident.completed.transferId &&
            completed.targetProxyGeneration == resident.completed.targetProxyGeneration &&
            completed.targetBindingEpoch == candidate.bindingEpoch &&
            completed.targetSelectionRevision == resident.completed.targetSelectionRevision &&
            focusedNodeId == completed.targetNodeId && focusedResourceId == completed.targetResourceId &&
            focusedNodeKind == completed.targetNodeKind &&
            resident.viewport.requestGeneration() == candidate.residentSourceGeneration &&
            resident.viewport.canCommitCoordinateOrigin()
    }

    private func hasParkedOwnerTextFocus(): Bool {
        // Presentation fragments legitimately carry resourceId=-1. The native
        // query checks the exact installed identity and actual first responder;
        // a numeric resource sign is not an input ownership test.
        if (focusedNodeId <= 0 || focusedNodeKind < 0 ||
            (!caretInput.editApplied() && ownerHandoff.current().isNone() &&
                !this.residentInstalledSelectionSourceIsCurrent())) { return false }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
        if (!session.isBound() || session.boundNode() != ownedTextSessionNodeId) { return false }
        return internalRendererHasParkedTextFocus(sessionToken, instanceToken, session.contextEpochValue(),
            focusedNodeId, focusedResourceId, focusedNodeKind)
    }

    // Product SourceMap callbacks and the plain-text consumer settle through
    // the same genuine session receipt. Exactly one edit must have happened
    // during this physical command; no mirror inference or replay is allowed.
    private func recordMacCaretOwnerEditIfApplied(): Bool {
        return caretInput.recordAppliedEdit(sessionToken, instanceToken, ownedTextSession,
            { reason => lastNativeFailure = reason }, { edit, source, handoff =>
                lastTextSessionDecision = Some(edit)
                if (handoff != 0u64) {
                    this.sealOwnerSelectionHandoff(handoff, source.sourceSelectionSnapshot(), edit.ticket)
                }
            })
    }

    private func collectCaretInputRecovery(): Bool {
        return caretInput.collectRecovery(sessionToken, ownedTextSession, { reason => lastNativeFailure = reason })
    }

    /// Freeze the original input prefix and retain its complete refused drafts
    /// before a consumer changes document ownership. No old coordinate is replayed.
    public func prepareTextSessionUnbind(): Bool {
        if (sessionToken == 0u64) {
            return true
        }
        this.clearDetachedSourceReading()
        if (!this.retryHeldCaretOwnerReceipt()) { return false }
        let settled = this.finishMacCaretInput(3u32)
        let status = internalRendererCancelCaretPrefix(sessionToken, UInt64(instanceToken), textSessionBindingEpoch)
        let retained = this.collectCaretInputRecovery()
        return settled && status == CJGUI_INTERNAL_RENDERER_OK && retained
    }

    /// A consumer has copied this complete input draft into a holder under its
    /// original document identity. Release native's reservation without writing.
    public func acknowledgeTextSessionRecoveryDraftOwnership(draftId: Int64): Bool {
        return caretInput.acknowledgeRecovery(ownedTextSession, draftId)
    }

    /// Retired inputs retain their original binding identity. They are not
    /// candidates for automatic insertion into the current document.
    public func retiredTextSessionRecoveryDrafts(): Array<CjguiTextSessionRecoveryDraft> {
        return caretInput.retiredRecoveryDrafts()
    }

    private func hasUnclaimedCaretRecovery(): Bool {
        return caretInput.hasUnclaimedRecovery(ownedTextSession)
    }

    private func finishMacCaretInput(outcome: UInt32): Bool {
        return caretInput.finish(outcome, sessionToken, instanceToken, ownedTextSession, textSessionBindingEpoch,
            { => match (textSelectionTransfer.active()) {
                case Some(context) => if (context.active) { context.candidate.transferId } else { 0u64 }
                case None => 0u64
            } },
            { reason => lastNativeFailure = reason }, { reason => this.retireOwnerSelectionHandoff(reason) },
            { => this.collectCaretInputRecovery() })
    }

    private func captureResidentTextIntent(event: InternalRendererPumpResult): ?CjguiInstalledTextIntentProof {
        if (!this.residentInstalledSelectionSourceIsCurrent()) { return None }
        let completed = residentInstalledSelectionSource.getOrThrow().completed
        let input = match (caretInput.prefix()) { case Some(v) => v; case None => return None }
        let owner = match (ownedTextSession) { case Some(v) => v; case None => return None }
        let selected = match (owner.sourceSelectionSnapshot()) { case Some(v) => v; case None => return None }
        let context = match (textSelectionTransfer.active()) { case Some(v) => v; case None => return None }
        let (status, meta, body) = internalRendererResidentCaretSource(sessionToken, input, completed.targetBody.size)
        if (status != CJGUI_INTERNAL_RENDERER_OK || !context.active ||
            !cjguiSameSourceChoice(selected, completed.sourceSelection) ||
            completed.targetBindingEpoch != textSessionBindingEpoch ||
            !owner.selectionTicketMatches(completed.semantic) ||
            context.candidate.transferId != completed.transferId ||
            context.receipt.proxyGeneration != completed.targetProxyGeneration ||
            context.receipt.selectionRevision != completed.targetSelectionRevision ||
            body != completed.targetBody || body != context.currentTargetBody ||
            UInt64(meta[0]) != input.sessionGeneration || UInt64(meta[1]) != input.sequence ||
            UInt64(meta[2]) != input.previousSequence || UInt64(meta[3]) != completed.transferId ||
            UInt64(meta[4]) != completed.targetProxyGeneration ||
            UInt64(meta[5]) != completed.windowInstanceToken || meta[6] != completed.semantic.contextEpoch ||
            UInt64(meta[7]) != completed.targetBindingEpoch || UInt64(meta[8]) != completed.targetSelectionRevision ||
            meta[9] != selected.version || meta[11] != completed.targetSceneVersion ||
            meta[12] != completed.targetNodeId || meta[13] != completed.targetResourceId ||
            meta[14] != completed.targetNodeKind || meta[15] != completed.targetSelectionStart16 ||
            meta[16] != completed.targetSelectionEnd16 ||
            Int64(event.nodeId) != completed.targetNodeId || event.resourceId != completed.targetResourceId ||
            Int64(event.nodeKind) != completed.targetNodeKind || Int64(event.projectionVersion) != completed.targetSceneVersion) {
            return None
        }
        return Some(CjguiInstalledTextIntentProof(completed, input,
            internalRendererFormEventText(sessionToken), Int64(event.modifierFlags), meta))
    }

    private func residentTextIntentIsCurrent(proof: CjguiInstalledTextIntentProof): Bool {
        let input = match (caretInput.prefix()) { case Some(v) => v; case None => return false }
        let owner = match (ownedTextSession) { case Some(v) => v; case None => return false }
        let selected = match (owner.sourceSelectionSnapshot()) { case Some(v) => v; case None => return false }
        if (input.sequence != proof.sequence || input.previousSequence != proof.previousSequence ||
            input.sessionGeneration != proof.rendererSessionGeneration || input.eventKind != 35u32 ||
            !owner.selectionTicketMatches(proof.completed.semantic) ||
            !cjguiSameSourceChoice(selected, proof.completed.sourceSelection)) { return false }
        let (status, meta, body) = internalRendererResidentCaretSource(sessionToken, input, proof.completed.targetBody.size)
        if (status != CJGUI_INTERNAL_RENDERER_OK || body != proof.completed.targetBody) { return false }
        for (index in 0..20) { if (meta[index] != proof.nativeSource[index]) { return false } }
        return true
    }

    /// Retain this exact current source proof in the existing visual-input FIFO.
    /// The historical installed source never becomes an accepted paint ticket.
    public func retainInstalledTextIntent(proof: CjguiInstalledTextIntentProof,
        preferredX!: Float64 = -1.0): Bool {
        if (!isWindowOpen || !this.residentTextIntentIsCurrent(proof)) { return false }
        return caretInput.retainInstalledIntent(proof, preferredX)
    }

    /// Execute the original retained delete through the existing owner receipt
    /// seam. Only an actual new edit receipt can release the retained record;
    /// native installation/ACK still owns completion and successor admission.
    public func performRetainedTextMutation(sequence: UInt64, mutation: () -> Unit): Bool {
        return caretInput.performRetainedMutation(sequence, mutation, { => this.visualInputIntentHeadIsCurrent() },
            { => this.recordMacCaretOwnerEditIfApplied() }, { => this.requestRefresh() },
            { seq => this.settleVisualInputIntent(seq, CjguiVisualInputIntentOutcome.AtBoundary) })
    }

    /// Retain one actual native arrow event before the product starts a
    /// deferred cross-node move. Consecutive items must preserve the native
    /// predecessor chain. The fixed bound matches the native interaction FIFO.
    public func retainVisualInputIntent(inputSequence: UInt64, previousInputSequence: UInt64,
        rendererSessionGeneration: UInt64, sourceTicket: CjguiAcceptedSelectionTicket,
        direction: String, shift: Bool, preferredX: Float64, transferId: UInt64): Bool {
        return caretInput.retainVisualIntent(inputSequence, previousInputSequence, rendererSessionGeneration,
            sourceTicket, direction, shift, preferredX, transferId, isWindowOpen, sessionToken,
            { ticket => this.acceptedSelectionTicketMatches(ticket) },
            { => match (ownedTextSession) { case Some(owner) => owner.sourceSelectionSnapshot(); case None => None } })
    }

    /// Read the oldest retained intent. The caller must revalidate its source
    /// ticket and owner descriptor before performing the requested movement.
    public func pendingVisualInputIntent(): ?CjguiVisualInputIntent {
        return caretInput.pendingVisualIntent()
    }

    /// Validate the retained FIFO head immediately before the product applies
    /// another movement. A click, agent edit, accepted-scene change, or renderer
    /// replacement makes the captured source ticket stale; in that case close
    /// the whole suffix so no later key can move from an obsolete selection.
    public func visualInputIntentHeadIsCurrent(): Bool {
        return caretInput.visualHeadIsCurrent(isWindowOpen, sessionToken,
            { proof => this.residentTextIntentIsCurrent(proof) },
            { ticket => this.acceptedSelectionTicketMatches(ticket) }, { outcome => this.finishMacCaretInput(outcome) })
    }

    private func retainedVisualSourceRequestMatches(sequence: UInt64, ticket: CjguiAcceptedSelectionTicket): Bool {
        return caretInput.retainedVisualRequestMatches(sequence, ticket, ownedTextSession, sessionToken,
            { proof => this.residentTextIntentIsCurrent(proof) })
    }

    /// Experimental: false settlement can mean this same installed B only owes
    /// its native confirmation. It must not be submitted or aborted again.
    public func visualInputIntentConfirmationPending(sequence: UInt64): Bool {
        return caretInput.visualConfirmationPending(sequence)
    }

    private func holdVisualInputConfirmation(sequence: UInt64, ticket: CjguiAcceptedSelectionTicket,
        preferred: Float64): Bool {
        return caretInput.holdVisualConfirmation(sequence, ticket, preferred,
            { => this.installedSelectionCompletion() }, { value => this.acceptedSelectionTicketMatches(value) },
            { reason => lastNativeFailure = reason })
    }

    /// Attach the transfer cell that the product created for the current FIFO
    /// head. Each retained key gets its own transfer identity; a predecessor's
    /// committed cell is never reused for its successor.
    public func bindVisualInputTransfer(sequence: UInt64, transferId: UInt64): Bool {
        return caretInput.bindVisualTransfer(sequence, transferId)
    }

    /// Settle only the FIFO head. A committed predecessor can rebase its
    /// immediate successor to the newly accepted selection ticket; a boundary
    /// preserves the source ticket; abort closes the retained suffix.
    public func settleVisualInputIntent(sequence: UInt64, outcome: CjguiVisualInputIntentOutcome,
        acceptedSource!: ?CjguiAcceptedSelectionTicket = None,
        acceptedPreferredX!: Float64 = -1.0): Bool {
        return caretInput.settleVisual(sequence, outcome, acceptedSource, acceptedPreferredX,
            { ticket => this.acceptedSelectionTicketMatches(ticket) }, { nativeOutcome => this.finishMacCaretInput(nativeOutcome) },
            { seq, ticket, preferred => this.holdVisualInputConfirmation(seq, ticket, preferred) },
            { => match (ownedTextSession) { case Some(owner) => owner.sourceSelectionSnapshot(); case None => None } })
    }

    public func handlePlainVerticalIntent(down: Bool, shift: Bool): CjguiPlainIntentDisposition {
        return this.handlePlainPositionIntent(false, down, shift)
    }

    private func handlePlainPositionIntent(horizontal: Bool, forward: Bool, shift: Bool): CjguiPlainIntentDisposition {
        let session = match (ownedTextSession) { case Some(s) => s; case None => return CjguiPlainIntentDisposition.NotApplicable }
        if (!session.isBound() || session.boundNode() != ownedTextSessionNodeId) { return CjguiPlainIntentDisposition.NotApplicable }
        let semantic = session.freezeSelectionTicket()
        let text = session.mirrorText()
        let (lo, hi) = session.selection16()
        // A new click/edit/binding retires the old concrete stop even when the
        // new byte happens to equal the old byte. Own navigation publications
        // explicitly carry the new revision below.
        if (plainPositionRevision != semantic.selectionRevision || plainPositionBinding != textSessionBindingEpoch) {
            this.invalidatePlainPositionBranch()
            plainPreferredX = -1.0
            let _ = committedTextPositions.remove(ownedTextSessionNodeId)
        }
        let binding = textSessionBindingEpoch
        let current = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        if (current.nodeId != ownedTextSessionNodeId || current.value != text) {
            this.requestRefresh()
            if (!this.refreshIfNeeded()) { return CjguiPlainIntentDisposition.NeedPrepare("refresh_failed") }
        }
        if (binding != textSessionBindingEpoch || !session.selectionTicketMatches(semantic)) {
            return CjguiPlainIntentDisposition.Refused("selection_ticket_stale")
        }
        let ticket = match (this.freezeAcceptedSelection(ownedTextSessionNodeId)) {
            case Some(t) => t
            case None => return CjguiPlainIntentDisposition.Refused("binding_stale")
        }
        let focus = if (shift) { session.plainSelectionFocusValue() } else { lo }
        let byte = match (cjguiUtf16OffsetToUtf8(text, focus)) {
            case Some(b) => b
            case None => return CjguiPlainIntentDisposition.Refused("focus_not_utf8_boundary")
        }
        var targetByte = byte
        var targetAffinity = plainCaretAffinity
        var preferred = plainPreferredX
        if (!shift && hi > lo) {
            let collapsed = if (forward) { hi } else { lo }
            targetByte = match (cjguiUtf16OffsetToUtf8(text, collapsed)) {
                case Some(b) => b
                case None => return CjguiPlainIntentDisposition.Refused("collapse_not_utf8_boundary")
            }
            let point = this.acceptedPosition(ownedTextSessionNodeId, targetByte, CJGUI_TEXT_AFFINITY_AUTO)
            if (point.status != CJGUI_INTERNAL_RENDERER_OK) { return CjguiPlainIntentDisposition.NeedPrepare("collapse_geometry") }
            this.recordPositionCandidate(point)
            targetAffinity = point.affinity
        } else if (horizontal) {
            match (this.visualHorizontalNeighborOnAcceptedLayout(ownedTextSessionNodeId, byte, !forward,
                expectedText: text, caretAffinity: plainCaretAffinity)) {
                case Ready(b, a) => targetByte = b; targetAffinity = a
                case AtBoundary => return CjguiPlainIntentDisposition.AtBoundary
                case NeedPrepare(r) => return CjguiPlainIntentDisposition.NeedPrepare(r)
                case Rejected(r) => return CjguiPlainIntentDisposition.Refused(r)
            }
        } else {
            match (this.verticalMoveOnAcceptedLayout(ownedTextSessionNodeId, byte, forward,
                preferredX: preferred, expectedText: text, caretAffinity: plainCaretAffinity)) {
                case Ready(b, p, a) => targetByte = b; preferred = p; targetAffinity = a
                case AtLineBoundary => return CjguiPlainIntentDisposition.AtBoundary
                case NeedPrepare(r) => return CjguiPlainIntentDisposition.NeedPrepare(r)
                case Rejected(r) => return CjguiPlainIntentDisposition.Refused(r)
            }
        }
        let target16 = match (cjguiUtf8OffsetToUtf16(text, targetByte)) {
            case Some(f) => f
            case None => return CjguiPlainIntentDisposition.Refused("target_not_utf8_boundary")
        }
        let anchor = if (shift) { session.plainSelectionAnchorValue() } else { target16 }
        let start = if (anchor < target16) { anchor } else { target16 }
        let end = if (anchor < target16) { target16 } else { anchor }
        let acceptedPreferred = preferred
        let acceptedAffinity = targetAffinity
        let submission = this.submitAcceptedSelection(ticket, anchor, target16, start, end, { =>
            plainPreferredX = if (horizontal) { -1.0 } else { acceptedPreferred }
            plainCaretAffinity = acceptedAffinity
            plainPositionRevision = session.selectionRevisionValue()
            plainPositionBinding = textSessionBindingEpoch
            textSessionRangeDecisions += 1
            textSessionZeroWriteSelections += 1
            composition.noteReason("plain_intent")
        })
        let name = if (horizontal) { if (forward) { "right" } else { "left" } } else { if (forward) { "down" } else { "up" } }
        let disposition = match (submission) {
            case CjguiSelectionSubmission.Committed => CjguiPlainIntentDisposition.Success
            case CjguiSelectionSubmission.Retained(id) => CjguiPlainIntentDisposition.Retained(id)
            case CjguiSelectionSubmission.NotAdmitted(reason) => CjguiPlainIntentDisposition.Refused(reason)
        }
        getStdOut().writeln("CJGUI_PLAIN_INTENT text=${name} wrote_owner=false sel=${session.selection16()[0]}:${session.selection16()[1]}")
        getStdOut().flush()
        return disposition
    }

    /// Astra 冻结身份（2026-09-30）：接管时冻结 (会话对象, 绑定代次)；此后任一
    /// 时点窗口当前拥有的会话不再是同一对象、或绑定代次已推进（同 node/同文字
    /// 换文档/重绑/呈现面切换都推进代次）⇒ 旧意图身份失效，具名拒绝。
    private func frozenBindingStillOwned(frozen: CjguiTextSession, epochFrozen!: UInt64): Bool {
        // 绑定代次（每次重绑/释放/呈现面切换推进）+ 窗口当前拥有的会话仍绑定在
        // 冻结时的节点上——对象替换必然推进代次，代次相等即同一绑定代。
        if (textSessionBindingEpoch != epochFrozen) {
            return false
        }
        match (ownedTextSession) {
            case Some(current) =>
                return current.isBound() && current.boundNode() == frozen.boundNode()
            case None => return false
        }
    }

    /// 重置垂直意图的首选列位（水平意图/点击/编辑后由产品或窗口调用）。
    public func resetPlainVerticalPreferredX(): Unit {
        this.plainPreferredX = -1.0
    }

    /// Astra：点击/外部选区安装/换绑等使旧位置分支明确失效——下次普通意图从
    /// 当前选择经停靠点解析器重解析（产品在 INPUT 点击与模式切换处调用）。
    public func invalidatePlainPositionBranch(): Unit {
        this.plainCaretAffinity = CJGUI_TEXT_AFFINITY_AUTO
    }

    private var positionQueryCandidate: ?CjguiAcceptedTextPosition = None
    private var positionQuerySemantic: ?CjguiTextSelectionTicket = None
    private var positionQueryBinding: UInt64 = 0

    private func recordPositionCandidate(position: CjguiAcceptedTextPosition): Unit {
        positionQueryCandidate = Some(position)
        positionQueryBinding = textSessionBindingEpoch
        positionQuerySemantic = match (ownedTextSession) {
            case Some(session) => Some(session.freezeSelectionTicket())
            case None => None
        }
    }

    private func positionCandidateForSelection(ticket: CjguiAcceptedSelectionTicket,
        proxyFocus16: Int64): ?CjguiAcceptedTextPosition {
        let position = match (positionQueryCandidate) { case Some(value) => value; case None => return None }
        let semantic = match (positionQuerySemantic) { case Some(value) => value; case None => return None }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        if (positionQueryBinding != ticket.bindingEpoch || !session.selectionTicketMatches(semantic) ||
            position.nodeId != ticket.nodeId || position.status != CJGUI_INTERNAL_RENDERER_OK ||
            position.sceneVersion != UInt64(ticket.sceneVersion)) { return None }
        let offset16 = cjguiUtf8OffsetToUtf16(ticket.value, position.displayByte)
        return if (offset16.isSome() && offset16.getOrThrow() == proxyFocus16) { Some(position) } else { None }
    }
    private var committedTextPositions = HashMap<Int64, CjguiAcceptedTextPosition>()
    private var plainPositionRevision: Int64 = -1
    private var plainPositionBinding: UInt64 = 0
    private var residentInstalledSelectionSource: ?CjguiResidentInstalledSelectionSource = None
    private var selectionInputIdSequence: UInt64 = 0u64
    private var dispatchAdmittedTextCommandSerial: UInt64 = 0u64

    private func traceOwnerBoundaryDecision(stage: String, changeCalled: Bool): Unit {
        ownerHandoff.traceBoundary(stage, changeCalled, sessionToken, textSessionBindingEpoch,
            ownedTextSession, textSelectionTransfer, selectionRestore)
    }

    private func validateOwnerSelectionHandoff(): Unit {
        ownerHandoff.validate(sessionToken, textSessionBindingEpoch, ownedTextSession,
            { reason => this.retireOwnerSelectionHandoff(reason) },
            { completed, requested => this.completeOwnerSelectionHandoff(completed, requested) })
    }

    private func retireOwnerSelectionHandoff(reason: String): Unit {
        ownerHandoff.retire(reason, sessionToken, caretInput, { => this.finishMacCaretInput(3u32) },
            { => this.collectCaretInputRecovery() }, { failure => lastNativeFailure = failure })
    }

    private func beginOwnerSelectionHandoff(before: CjguiSourceSelectionSnapshot, nonce: UInt64, sequence: UInt64,
        purpose!: CjguiOwnerHandoffPurpose = CjguiOwnerHandoffPurpose.BodyMutation): Bool {
        return ownerHandoff.begin(before, nonce, sequence, purpose, sessionToken, instanceToken,
            textSessionBindingEpoch, ownedTextSession, textSelectionTransfer.active().isSome(),
            { => this.installedSelectionCompletion() }, { reason => lastNativeFailure = reason },
            { stage, called => this.traceOwnerBoundaryDecision(stage, called) })
    }

    private func sealOwnerSelectionHandoff(identity: UInt64, selected: ?CjguiSourceSelectionSnapshot, receipt: Int64): Unit {
        ownerHandoff.seal(identity, selected, receipt, sessionToken, ownedTextSession,
            { reason => this.retireOwnerSelectionHandoff(reason) },
            { handoff, target => this.armOwnerCandidateFailureTrace(handoff, target) })
    }

    /// Experimental owner transaction boundary for an existing bound text
    /// consumer. Invoke its real owner operation once, returning the actual
    /// (applied, versionBefore, versionAfter) receipt. The framework protects
    /// prospective relative input until the same choice installs and publishes.
    /// The callback must not pump events or replace this window's text session.
    /// Experimental pre-claim admission. This observes the real predecessor;
    /// it never retires it, changes selection, or claims an external request.
    public func admitTextOwnerWrite(previous: ?CjguiSharedOperationOwnerWriteAdmission):
        CjguiSharedOperationOwnerWriteAdmission {
        return ownerHandoff.admitOwnerWrite(previous, sessionToken, this.closeStopsNewOwnerWork() || !isWindowOpen,
            ownedTextSession, { => this.textOwnerSelectionInstallationPending() },
            ownerSelectionInstallationSeen || textSelectionTransfer.active().isSome(), { => this.installedSelectionCompletion() })
    }

    private func textOwnerSelectionInstallationPending(): Bool {
        return textSelectionTransfer.installInProgress() || initialTextFocusIntentTicket.isSome() ||
            selectionRestore.pending().isSome() || textSelectionTransfer.prepared().isSome() ||
            textSelectionTransfer.installedRangeSettlement().isSome() || caretInput.prefix().isSome() || ownerHandoff.current().isSome()
    }

    /// Experimental macOS pure-selection boundary. Capture actual A before
    /// moving its bounded source mirror/choice. Registration is not B install.
    /// The callback runs once, without pumping events or replacing the session.
    public func performTextOwnerSelectionMove(change: () -> Bool): Bool {
        return this.performSourceSelectionMove(change)
    }

    private func macCaretHasSelectionOnlyHandoff(): Bool {
        return ownerHandoff.isSelectionOnlyFor(caretInput.handoffIdentity())
    }

    private func performSourceSelectionMove(change: () -> Bool, clickSequence!: UInt64 = 0u64): Bool {
        if (!internalRendererOwnerHandoffSupported() || !isWindowOpen ||
            ownedTextSession.isNone() || this.closeStopsNewOwnerWork() ||
            (if (clickSequence == 0u64) { this.textOwnerSelectionInstallationPending() }
             else { textSelectionTransfer.installInProgress() || initialTextFocusIntentTicket.isSome() ||
                 selectionRestore.pending().isSome() || textSelectionTransfer.prepared().isSome() ||
                 textSelectionTransfer.installedRangeSettlement().isSome() || ownerHandoff.current().isSome() })) { return false }
        let session = ownedTextSession.getOrThrow()
        let before = match (session.sourceSelectionSnapshot()) { case Some(v) => v; case None => return false }
        let context = session.contextEpochValue()
        if (!this.beginOwnerSelectionHandoff(before, 0u64, clickSequence,
            purpose: CjguiOwnerHandoffPurpose.SelectionOnly)) { return false }
        let identity = ownerHandoff.current().getOrThrow().identity
        var sealed = false
        try {
            if (!change()) { this.retireOwnerSelectionHandoff("selection_only_not_applied"); return false }
            let selected = match (session.sourceSelectionSnapshot()) {
                case Some(v) => v
                case None => this.retireOwnerSelectionHandoff("selection_only_target_missing"); return false
            }
            if (session.contextEpochValue() != context || session.contentVersion() != before.version ||
                !CjguiOwnerHandoffPurpose.SelectionOnly.acceptsTarget(before, selected)) {
                this.retireOwnerSelectionHandoff("selection_only_result_mismatch")
                return false
            }
            this.sealOwnerSelectionHandoff(identity, Some(selected), -1)
            sealed = ownerHandoff.current().isSome() && ownerHandoff.current().getOrThrow().identity == identity &&
                ownerHandoff.current().getOrThrow().target.isSome()
            if (sealed) {
                if (clickSequence != 0u64) { caretInput.associateHandoff(identity) }
                this.requestRefresh()
            }
            return sealed
        } finally {
            if (!sealed && ownerHandoff.current().isSome() && ownerHandoff.current().getOrThrow().identity == identity) {
                this.retireOwnerSelectionHandoff("selection_only_operation_failed")
            }
        }
    }

    /// The recovery draft is optional and must still belong to this operation's
    /// original selection. The owner separately verifies the recovery before submitting.
    public func performTextOwnerSelectionChange(change: () -> (Bool, Int64, Int64),
        openingRecoveryDraft!: UInt64 = 0u64): Bool {
        if (!internalRendererOwnerHandoffSupported() || ownedTextSession.isNone()) {
            this.traceOwnerBoundaryDecision("unbound_direct", true)
            return change()[0]
        }
        if (textSelectionTransfer.installInProgress()) { this.traceOwnerBoundaryDecision("selection_commit_active", false); return false }
        if (this.closeStopsNewOwnerWork()) { this.traceOwnerBoundaryDecision("window_closing", false); return false }
                    if (caretInput.isDispatching() && caretInput.prefix().isSome() && internalRendererOwnerHandoffSupported() &&
            caretInput.prefix().getOrThrow().eventKind == 34u32) {
            return this.performCaretOwnerSelectionChange(change)
        }
        // Preserve an admitted original installation and its captured input/FIFO.
        // A completed recovery worker waits here; it cannot supersede startup focus.
        if (this.textOwnerSelectionInstallationPending()) {
            this.traceOwnerBoundaryDecision("original_install_or_input_pending", false)
            return false
        }
        if (!this.supersedePendingSelectionRestore()) {
            this.traceOwnerBoundaryDecision("pending_restore_retirement", false)
            return false
        }
        this.retireOwnerSelectionHandoff("new_owner_operation")
        if (caretInput.prefix().isSome()) { let _ = this.finishMacCaretInput(3u32) }
        let session = ownedTextSession.getOrThrow()
        let before = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value;
            case None => this.traceOwnerBoundaryDecision("source_selection_unavailable", false); return false
        }
        if (!this.beginOwnerSelectionHandoff(before, 0u64, 0u64)) {
            // With no installed A there is no old admitted text stream. The
            // normal first-focus path still establishes its actual source.
            return if (ownerHandoff.beginStatus() == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED &&
                !ownerSelectionInstallationSeen && textSelectionTransfer.active().isNone()) {
                this.traceOwnerBoundaryDecision("never_installed_bootstrap", true)
                change()[0]
            } else {
                this.traceOwnerBoundaryDecision(if (textSelectionTransfer.active().isSome()) {
                    "installed_source_or_native_begin_unavailable" } else { "native_begin_unavailable" }, false)
                false
            }
        }
        let identity = ownerHandoff.current().getOrThrow().identity
        var returned = false
        try {
            this.traceOwnerBoundaryDecision("handoff_change", true)
            let outcome = change()
            returned = true
            if (!outcome[0]) {
                this.retireOwnerSelectionHandoff("owner_no_change")
                return false
            }
            if (outcome[1] != before.version || outcome[2] <= outcome[1]) {
                this.retireOwnerSelectionHandoff("owner_receipt_mismatch")
                return true
            }
            let _ = session.refreshMirror()
            let selected = session.sourceSelectionSnapshot()
            if (selected.isNone() || selected.getOrThrow().version != outcome[2]) {
                this.retireOwnerSelectionHandoff("owner_result_superseded")
            } else {
                if (openingRecoveryDraft != 0u64) {
                    let target = selected.getOrThrow()
                    if (target.documentId == before.documentId && target.sessionEpoch == before.sessionEpoch &&
                        target.viewGeneration == before.viewGeneration && target.revision == before.revision &&
                        target.anchorByte == before.anchorByte && target.focusByte == before.focusByte) {
                        let _ = internalRendererAssociateOpeningTextDraft(sessionToken, openingRecoveryDraft, identity,
                            before.anchorByte, before.focusByte)
                    }
                }
                this.sealOwnerSelectionHandoff(identity, selected, -1)
                if (ownedTextSessionNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                    presentationTextSessionNodeId < 0) {
                    let _ = this.requestOwnedSelectionRestore()
                }
            }
            return true
        } finally {
            if (!returned) {
                this.retireOwnerSelectionHandoff("owner_operation_failed")
            }
        }
    }

    /// Experimental: currently the macOS keyboard FIFO; other platforms keep their strict default.
    public func supportsDocumentHistoryOwnerReceiptCommands(): Bool {
        return internalRendererOwnerCommandReceiptSupported()
    }

    private func ownerCommandBusinessConversion(declared: Int64, actual: Int64): Bool {
        return ownerHandoff.ownerCommandBusinessConversion(declared, actual, ownedTextSession, textSessionBindingEpoch)
    }

    private func performCaretOwnerSelectionChange(change: () -> (Bool, Int64, Int64)): Bool {
        let input = caretInput.prefix().getOrThrow()
        let before = match (caretInput.sourceTicket()) { case Some(value) => value; case None => return false }
        let session = ownedTextSession.getOrThrow()
        let receiptPolicy = caretInput.requiresOwnerCommandReceipt() && internalRendererOwnerCommandReceiptSupported()
        if (!input.isValidFor(34u32) || !session.selectionTicketMatches(before)) { return false }
        let source = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        if (receiptPolicy) {
            if (let Some(previous) <- ownerHandoff.current()) {
                if (!previous.ownerReceiptAccepted || previous.ownerCommandReceipt.isNone() ||
                    !previous.ownerCommandReceipt.getOrThrow().isTailFor(input.previousSequence, source,
                        session.contextEpochValue(), textSessionBindingEpoch) ||
                    internalRendererRetireOwnerCommandPresentation(sessionToken, previous.identity) != CJGUI_INTERNAL_RENDERER_OK) {
                    return false
                }
            }
            if (!this.supersedePendingSelectionRestore(preserveOwnerHandoff: true, preserveCaretInput: true)) { return false }
            this.cancelPreparedCandidate("owner_command_supersedes_presentation")
        } else if (!this.supersedePendingSelectionRestore()) { return false }
        if (!this.beginOwnerSelectionHandoff(source, 0u64, input.sequence)) {
            lastNativeFailure = "caret_history_actual_A_unavailable_before_write"
            let _ = this.finishMacCaretInput(3u32)
            return false
        }
        let handoff = ownerHandoff.current().getOrThrow()
        let handoffIdentity = handoff.identity
        caretInput.associateHandoff(handoffIdentity)
        var returned = false
        try {
            let outcome = change()
            returned = true
            if (!outcome[0] && !receiptPolicy) {
                if (this.finishMacCaretInput(2u32)) { ownerHandoff.clearAfterBoundaryAcknowledgement() }
                else { this.retireOwnerSelectionHandoff("caret_history_no_change_unconfirmed") }
                return false
            }
            let receiptMatches = outcome[1] == before.contentVersion &&
                (if (outcome[0]) { before.contentVersion != Int64.Max && outcome[2] == before.contentVersion + 1 }
                 else { outcome[2] == before.contentVersion })
            if (!receiptMatches) {
                lastNativeFailure = "caret_history_owner_receipt_mismatch"
                this.retireOwnerSelectionHandoff("caret_history_owner_receipt_mismatch")
                let _ = this.finishMacCaretInput(3u32)
                this.requestRefresh()
                return outcome[0]
            }
            let _ = session.refreshMirror()
            let selected = session.sourceSelectionSnapshot()
            if (!session.isBound() || session.contextEpochValue() != before.contextEpoch || selected.isNone() ||
                selected.getOrThrow().version != outcome[2] || session.contentVersion() != outcome[2]) {
                lastNativeFailure = "caret_history_owner_result_superseded"
                this.retireOwnerSelectionHandoff("caret_history_owner_result_superseded")
                let _ = this.finishMacCaretInput(3u32)
                this.requestRefresh()
                return outcome[0]
            }
            this.sealOwnerSelectionHandoff(handoffIdentity, selected, -1)
            var commandReceipt: ?CjguiOwnerCommandReceipt = None
            if (receiptPolicy) {
                let receipt = CjguiOwnerCommandReceipt(handoffIdentity, input, source, selected.getOrThrow(),
                    session.contextEpochValue(), textSessionBindingEpoch, caretInput.declaredBusinessRevision(),
                    currentBusinessOwnerRevision(), outcome[0], handoff.precedingOwnerReceipt)
                if (!receipt.isValid() || ownerHandoff.current().isNone() ||
                    ownerHandoff.current().getOrThrow().identity != handoffIdentity) {
                    this.retireOwnerSelectionHandoff("owner_command_invalid_sealed_receipt")
                    let _ = this.finishMacCaretInput(3u32)
                    this.requestRefresh()
                    return outcome[0]
                }
                ownerHandoff.recordCommandReceipt(handoffIdentity, receipt)
                commandReceipt = Some(receipt)
            }
            caretInput.holdOwnerReceipt(CjguiHeldCaretOwnerReceipt(input, before,
                session.freezeSelectionTicket(), outcome[2], ownerCommandReceipt: commandReceipt), outcome[0])
            let _ = this.retryHeldCaretOwnerReceipt()
            return outcome[0]
        } finally {
            if (!returned) {
                this.retireOwnerSelectionHandoff("owner_command_callback_exception")
                let _ = this.finishMacCaretInput(3u32)
                this.requestRefresh()
            }
        }
    }

    private func retryHeldCaretOwnerReceipt(): Bool {
        if (!this.retryMacCaretCandidateCompletion()) { return false }
        return caretInput.retryOwnerReceipt(sessionToken, instanceToken, ownedTextSession,
            { outcome => this.finishMacCaretInput(outcome) }, { reason => lastNativeFailure = reason },
            { identity =>
                ownerHandoff.acknowledgeCommandReceipt(identity)
            }, { target =>
                if (let Some(unchanged) <- this.installedSelectionCompletion()) {
                    this.completeOwnerSelectionHandoff(unchanged, target)
                }
            }, { =>
                if (ownedTextSessionNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                    presentationTextSessionNodeId < 0) {
                    let _ = (this.enqueueOwnedSelectionRestore(false, traceOrigin: "owner_receipt") >= 0)
                }
                this.requestRefresh()
            })
    }

    private func completeOwnerSelectionHandoff(completed: CjguiInstalledSelectionCompletion,
        requested: CjguiTextSelectionTicket): Unit {
        ownerHandoff.complete(completed, requested, sessionToken, caretInput, { nodeId, focusByte, transferId =>
            // Returning to source releases the reader only after this exact B is active.
            this.clearDetachedSourceReading()
            let revealed = this.measureOwnedMultilineSourceViewport(nodeId, focusByte, None)
            if (getVariable("CJGUI_SOURCE_VIEWPORT_TRACE").isSome()) {
                println("CJGUI_SOURCE_READING_CLICK_REVEAL byte=${focusByte} transfer=${transferId} applied=${revealed.isSome()}")
            }
        }, { reason => lastNativeFailure = reason }, { reason => this.retireOwnerSelectionHandoff(reason) })
    }

    private func retryMacCaretCandidateCompletion(): Bool {
        return caretInput.retryCandidateCompletion(ownerHandoff.current().isSome(),
            { => this.installedSelectionCompletion() }, { nativeOutcome => this.finishMacCaretInput(nativeOutcome) },
            { seq, outcome, source, preferred => this.settleVisualInputIntent(seq, outcome,
                acceptedSource: source, acceptedPreferredX: preferred) }, { reason => lastNativeFailure = reason })
    }

    /// Retry only the captured native ACK and its managed ledger retirement.
    /// The owner decision is immutable here and is never submitted again.
    private func retryHeldInstalledRangeSettlement(): Bool {
        return textSelectionTransfer.retryInstalledRangeSettlement(sessionToken,
            { identity, target, receipt => this.sealOwnerSelectionHandoff(identity, target, receipt) },
            { reason => this.retireOwnerSelectionHandoff(reason) })
    }

    /// Retain an exact claim before attempting its first ACK so failure cannot
    /// permit another pump to overwrite the native sideband.
    private func beginHeldInstalledRangeSettlement(claim: InternalRendererInstalledRangeClaim,
        decision: CjguiTextSessionEdit, session: CjguiTextSession,
        transferId: UInt64, inputId: UInt64, needsMemoRetirement: Bool,
        proofContext: ?CjguiSelectionTransferProofContext): Int32 {
        let handoff = match (ownerHandoff.current()) { case Some(value) => value.identity; case None => 0u64 }
        return textSelectionTransfer.holdInstalledRangeSettlement(claim, decision, session, transferId, inputId,
            needsMemoRetirement, proofContext, handoff, { => this.retryHeldInstalledRangeSettlement() })
    }

    /// Freeze the current actual installed source A and bind the accepted
    /// target B's local TextKit intersection before selection installation.
    /// The returned id is the native decision-cell identity; no proxy or body
    /// equality can substitute for the active installed receipt.

    public func prepareSelectionTransferFromInstalledSource(ticket: CjguiAcceptedSelectionTicket, targetAnchor16: Int64,
        targetFocus16: Int64): ?UInt64 {
        lastNativeStatus = CJGUI_INTERNAL_RENDERER_SCENE_STALE
        lastNativeFailure = "selection_transfer_entry"
        this.validateOwnerSelectionHandoff()
        if (ownerHandoff.current().isSome() && ownerHandoff.current().getOrThrow().target.isNone()) {
            return textSelectionTransfer.refusePreparation("owner_handoff_unsealed", CJGUI_INTERNAL_RENDERER_SCENE_STALE,
                textSessionBindingEpoch, caretInput)
        }
        if (selectionRestore.pending().isSome() && !this.supersedePendingSelectionRestore()) {
            return textSelectionTransfer.refusePreparation("pending_restore_retirement", CJGUI_INTERNAL_RENDERER_PRESENT_PENDING,
                textSessionBindingEpoch, caretInput)
        }
        return textSelectionTransfer.prepare(ticket, targetAnchor16, targetFocus16, sessionToken, instanceToken,
            isWindowOpen, textRangeEditDeltaDeliveryEnabled, ownedTextSession, textSessionBindingEpoch,
            selectionRestore, caretInput, { accepted => this.acceptedSelectionTicketMatches(accepted) },
            { candidate, source => pointerInput.macTextRestoreSourceReceiptMatches(pointerContext(), candidate, source) },
            { => pointerInput.selectionDispatch() },
            { => match (ownerHandoff.current()) { case Some(value) => value.identity; case None => 0u64 } },
            { reason => lastNativeFailure = reason }, { status, reason =>
                lastNativeStatus = status
                lastNativeFailure = reason
            })
    }

    private func finishSelectionTransferAbort(transferId: UInt64): Bool {
        return textSelectionTransfer.abort(transferId, sessionToken, caretInput)
    }

    private func retrySelectionTransferRecovery(): Bool {
        return textSelectionTransfer.retryRecovery(sessionToken, ownedTextSession, selectionRestore, caretInput)
    }

    private var acceptedSelectionGeometry: ?CjguiAcceptedSelectionGeometry = None
    private var windowsSelectionGestureRequest: ?CjguiSelectionGeometryRequest = None
    private var windowsSelectionGestureIdentity: Array<UInt64> = []

    @When[os == "Windows"]
    private func finishWindowsSelectionGestureDecision(event: InternalRendererPumpResult,
        acceptedSourceChoice: Bool): Unit {
        // Generated single-line field edits can arrive with an unavailable
        // selection (-1). The gesture decision speaks in UInt64 native facts;
        // converting a negative selection would overflow before any owner is
        // consulted. Such an event has no source-gesture choice to settle.
        if (event.selectionStart < 0 || event.selectionEnd < 0) { return }
        let fact = cjguiWindowsSelectionGestureNative(sessionToken, 1u32)
        if (fact.size != 19 || fact[3] != 3u64 || fact[15] != 2u64 ||
            fact[4] != event.nodeId || fact[5] != UInt64(event.resourceId) ||
            fact[6] != UInt64(event.nodeKind) || fact[8] != event.projectionVersion ||
            fact[11] != UInt64(event.selectionStart) || fact[12] != UInt64(event.selectionEnd)) { return }
        let choice = this.freezeSelectionGeometryRequest()
        let accepted = acceptedSourceChoice && choice.isSome() &&
            choice.getOrThrow().nodeId == Int64(event.nodeId) &&
            choice.getOrThrow().resourceId == event.resourceId &&
            choice.getOrThrow().nodeKind == Int64(event.nodeKind) &&
            choice.getOrThrow().anchor16 == Int64(event.selectionStart) &&
            choice.getOrThrow().focus16 == Int64(event.selectionEnd)
        // Native signs only this popped original UP, never the latest MOVE.
        let done = cjguiWindowsSelectionGestureNative(sessionToken, 2u32,
            identity: fact, accepted: accepted)
        if (done.size != 19) { return }
        windowsSelectionGestureIdentity = done
        windowsSelectionGestureRequest = if (accepted) { choice } else { None }
    }
    @When[os != "Windows"]
    private func finishWindowsSelectionGestureDecision(event: InternalRendererPumpResult,
        acceptedSourceChoice: Bool): Unit {}

    /// Experimental read-only original gesture completion, not input authority.
    /// A caller freezes the original gesture once; it never replaces a refused
    /// choice with another live choice or treats a native UP as owner completion.
    public func readSelectionGestureCompletion(): (String, ?CjguiSelectionGeometryRequest, Array<UInt64>) {
        let fact = cjguiWindowsSelectionGestureNative(sessionToken, 0u32)
        if (!isWindowOpen || fact.size != 19) { return ("gesture_unavailable", None, fact) }
        if (fact[1] == 0u64) { return ("gesture_none", None, fact) }
        if (fact[15] == 1u64 || fact[15] == 2u64) { return ("pending_gesture_owner", None, fact) }
        if (fact[15] == 5u64) { return ("gesture_cancelled", None, fact) }
        if (fact[15] == 6u64) { return ("gesture_enqueue_failed", None, fact) }
        if (fact[15] != 3u64) { return ("gesture_owner_refused", None, fact) }
        var sameFact = windowsSelectionGestureIdentity.size == fact.size
        if (sameFact) {
            for (i in 0..fact.size) { if (windowsSelectionGestureIdentity[i] != fact[i]) { sameFact = false } }
        }
        if (!sameFact || windowsSelectionGestureRequest.isNone()) {
            return ("gesture_completion_unavailable", None, fact)
        }
        let original = windowsSelectionGestureRequest.getOrThrow()
        let current = this.freezeSelectionGeometryRequest()
        if (current.isNone() || !cjguiSameSelectionGeometryRequest(original, current.getOrThrow())) {
            return ("gesture_selection_superseded", None, fact)
        }
        return ("gesture_owner_complete", Some(original), fact)
    }

    /// Experimental read-only expectation; no setter, owner lock or UI call.
    public func freezeSelectionGeometryRequest(): ?CjguiSelectionGeometryRequest {
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        if (!isWindowOpen || !session.isBound() || session.hasComposition() ||
            session.awaitingCalibration() || ownedTextSessionNodeId < 0) { return None }
        let ticket = session.freezeSelectionTicket()
        let mirror = session.mirrorSnapshot()
        if (!mirror.prepared || mirror.sourceVersion != ticket.contentVersion ||
            mirror.contentVersion != ticket.contentVersion || mirror.text.size > 65536) { return None }
        let source = session.sourceSelectionSnapshot()
        let (a16, f16) = session.directedSelection16()
        let local = match (session.sourceBytesForSelection16(a16, f16)) {
            case Some(value) => value; case None => return None
        }
        if (let Some(choice) <- source) {
            if (choice.version != ticket.contentVersion || choice.revision != ticket.selectionRevision ||
                choice.anchorByte != local[0] || choice.focusByte != local[1]) { return None }
        }
        if (!session.selectionTicketMatches(ticket)) { return None }
        return Some(CjguiSelectionGeometryRequest(instanceToken, textSessionBindingEpoch,
            ownedTextSessionNodeId, ownedTextSessionResourceId, ownedTextSessionNodeKind,
            ticket, source, mirror, local[0], local[1], a16, f16))
    }

    private func findSelectionObservationNode(root: CjguiComposableUiNode,
        node: Int64): ?CjguiComposableUiNode {
        if (root.nodeId == node) { return Some(root) }
        for (child in root.children()) {
            let found = findSelectionObservationNode(child, node)
            if (found.isSome()) { return found }
        }
        return None
    }

    @When[os == "Windows"]
    private func freezeCandidateSelectionObservation(root: CjguiComposableUiNode): ?CjguiSelectionGeometryRequest {
        let request = match (freezeSelectionGeometryRequest()) { case Some(value) => value; case None => return None }
        let node = match (findSelectionObservationNode(root, request.nodeId)) {
            case Some(value) => value; case None => return None
        }
        // This is the common source/range mapping. A visual SourceMap needs
        // its own supplied mapping, and cannot borrow this mirror by equality.
        if (node.nodeKind != request.nodeKind || node.resourceId != request.resourceId ||
            node.value != request.mirror.text) { return None }
        return Some(request)
    }
    @When[os != "Windows"]
    private func freezeCandidateSelectionObservation(root: CjguiComposableUiNode): ?CjguiSelectionGeometryRequest { return None }

    private func promoteAcceptedSelectionGeometry(observation: ?CjguiSelectionGeometryRequest): Unit {
        // This function runs only after successful acceptance. Absence or loss
        // of source eligibility retires the old observation; cancellation never
        // calls it. Do not fill a missing candidate from the live session.
        let previous = acceptedSelectionGeometry
        acceptedSelectionGeometry = None
        let request = match (observation) { case Some(value) => value; case None => return }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return }
        let node = nativeInputScene.nodeForId(request.nodeId)
        if (!isWindowOpen || !session.isBound() || session.hasComposition() || session.awaitingCalibration() ||
            request.window != instanceToken || request.binding != textSessionBindingEpoch ||
            request.nodeId != ownedTextSessionNodeId || request.resourceId != ownedTextSessionResourceId ||
            request.nodeKind != ownedTextSessionNodeKind || node.nodeId != request.nodeId ||
            node.resourceId != request.resourceId || node.nodeKind != request.nodeKind ||
            node.value != request.mirror.text) { return }
        // Only the candidate's immutable request is promoted. A newer live
        // choice makes this observation pending/refused for that new caller.
        let basis = CjguiAcceptedSelectionGeometry(request, nativeInputScene.version,
            lastViewportResizeVersion, geometryTransformVersion, currentAcceptedBindingEpoch(node))
        // A completed identical choice stays complete through paint/wheel turns.
        // Navigation transports the new directed active end through this actual
        // acceptance seam; queries never initiate scrolling or refresh.
        let alreadyRevealed = match (previous) {
            case Some(value) => value.scene == nativeInputScene.version && value.resize == lastViewportResizeVersion &&
                cjguiSameSelectionGeometryRequest(value.request, request)
            case None => false
        }
        var revealLease = match (previous) { case Some(value) => value.nativeLayoutLease; case None => 0u64 }
        if (!alreadyRevealed) {
            let current = this.freezeSelectionGeometryRequest()
            if (current.isNone() || !cjguiSameSelectionGeometryRequest(request, current.getOrThrow())) { return }
            let retainedLease = match (previous) {
                case Some(value) => if (cjguiSameSelectionGeometryRequest(value.request, request)) { value.nativeLayoutLease } else { 0u64 }
                case None => 0u64
            }
            let (status, changed, lease) = cjguiRevealAcceptedSelectionNative(sessionToken, basis, retainedLease)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                // The existing refresh epoch owns this bounded pending work.
                // Its original choice remains unready; no input is replayed.
                requestRefresh()
                return
            }
            if (changed) { geometryTransformVersion += 1 }
            revealLease = lease
        }
        acceptedSelectionGeometry = Some(CjguiAcceptedSelectionGeometry(request,
            nativeInputScene.version, lastViewportResizeVersion, geometryTransformVersion,
            currentAcceptedBindingEpoch(node), nativeLayoutLease: revealLease))
    }

    private func selectionObservationForInteraction(): ?CjguiSelectionGeometryRequest {
        let old = match (acceptedSelectionGeometry) { case Some(value) => value; case None => return None }
        let node = nativeInputScene.nodeForId(old.request.nodeId)
        if (old.scene != nativeInputScene.version || old.resize != lastViewportResizeVersion ||
            old.transform != geometryTransformVersion || old.nativeBinding != currentAcceptedBindingEpoch(node) ||
            old.request.binding != textSessionBindingEpoch || node.nodeId != old.request.nodeId ||
            node.resourceId != old.request.resourceId || node.nodeKind != old.request.nodeKind ||
            node.value != old.request.mirror.text) { return None }
        return Some(old.request)
    }

    @When[os == "Windows"]
    private func semanticSelectionGeometryVersion(candidate: Int64): Int64 { return nativeInputScene.version }
    @When[os != "Windows"]
    private func semanticSelectionGeometryVersion(candidate: Int64): Int64 { return candidate }

    /// One original expectation, one protected UI query, then an owner-side
    /// recheck. No owner lock is held across the dispatcher. This observation
    /// cannot acknowledge native installation or authorize input.
    public func readAcceptedSelectionGeometry(expected: CjguiSelectionGeometryRequest,
        localByte: Int64): CjguiSelectionGeometryObservation {
        let current = match (freezeSelectionGeometryRequest()) {
            case Some(value) => value
            case None => return CjguiSelectionGeometryObservation("selection_unavailable", expected)
        }
        if (!cjguiSameSelectionGeometryRequest(expected, current)) {
            return CjguiSelectionGeometryObservation("selection_superseded", expected)
        }
        let accepted = match (acceptedSelectionGeometry) {
            case Some(value) => value
            case None => return CjguiSelectionGeometryObservation("pending_selection_publication", expected)
        }
        if (!cjguiSameSelectionGeometryRequest(expected, accepted.request)) {
            return CjguiSelectionGeometryObservation("pending_selection_publication", expected)
        }
        let node = nativeInputScene.nodeForId(expected.nodeId)
        if (accepted.scene != nativeInputScene.version || accepted.resize != lastViewportResizeVersion ||
            accepted.transform != geometryTransformVersion ||
            accepted.nativeBinding != currentAcceptedBindingEpoch(node) || node.nodeId != expected.nodeId ||
            node.resourceId != expected.resourceId || node.nodeKind != expected.nodeKind ||
            node.value != expected.mirror.text) {
            return CjguiSelectionGeometryObservation("accepted_selection_basis_changed", expected)
        }
        if (localByte < 0 || localByte > expected.mirror.text.size ||
            cjguiUtf8OffsetToUtf16(expected.mirror.text, localByte).isNone()) {
            return CjguiSelectionGeometryObservation("invalid_utf8_boundary", expected)
        }
        let (position, rect, dpi, bodyHash, nativeRange) = cjguiReadSelectionGeometryNative(sessionToken, accepted,
            currentAcceptedBindingEpoch(node), localByte)
        let after = freezeSelectionGeometryRequest()
        if (after.isNone() || !cjguiSameSelectionGeometryRequest(expected, after.getOrThrow()) ||
            nativeInputScene.version != accepted.scene || geometryTransformVersion != accepted.transform) {
            return CjguiSelectionGeometryObservation("selection_superseded_during_query", expected)
        }
        if (position.status != CJGUI_INTERNAL_RENDERER_OK || position.sceneVersion != UInt64(accepted.scene) ||
            position.nodeId != expected.nodeId || position.layoutLease == 0u64 || dpi == 0u64) {
            return CjguiSelectionGeometryObservation(cjguiTextGeometryReasonForStatus(position.status), expected)
        }
        return CjguiSelectionGeometryObservation("ready", expected, position: Some(position),
            screenX: rect[4], screenY: rect[5], dpi: dpi, bodyHash: bodyHash, nativeRange: nativeRange, visibleBounds: rect[6..10])
    }

    private func acceptedPosition(nodeId: Int64, byte: Int64, affinity: UInt32): CjguiAcceptedTextPosition {
        var lease = 0u64
        var stop = 0u64
        if (let Some(old) <- committedTextPositions.get(nodeId)) {
            if (old.displayByte == byte && old.affinity == affinity && affinity != CJGUI_TEXT_AFFINITY_AUTO) {
                lease = old.layoutLease
                stop = old.stopId
            }
        }
        var position = cjguiQueryAcceptedPosition(sessionToken, nodeId, UInt64(nativeInputScene.version),
            0u32, byte, affinity, lease, stop, false, 0.0, 0.0)
        // Persistent source selection survives relayout; its old stop does not.
        // This is fresh resolution before freezing a geometry query, never an
        // in-flight candidate being moved to another semantic identity.
        if (position.status == CJGUI_INTERNAL_RENDERER_SCENE_STALE && stop != 0u64) {
            position = cjguiQueryAcceptedPosition(sessionToken, nodeId, UInt64(nativeInputScene.version),
                0u32, byte, affinity, 0u64, 0u64, false, 0.0, 0.0)
        }
        return position
    }

    public func acceptedTextPosition(nodeId: Int64, byte: Int64,
        affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiAcceptedTextPosition {
        let position = this.acceptedPosition(nodeId, byte, affinity)
        if (position.status == CJGUI_INTERNAL_RENDERER_OK) { this.recordPositionCandidate(position) }
        return position
    }

    /// Freeze a passive source-window anchor from this window's real accepted
    /// text layout. The product supplies its source identity and mapping; the
    /// framework supplies all coordinate facts and owns their later promotion.
    public func freezeScrollOriginAnchor(viewport: CjguiComposableUiScrollViewport, nodeId: Int64,
        localByte: Int64, sourceAnchor: String,
        binding: CjguiComposableUiScrollOriginBinding): ?CjguiComposableUiScrollOriginAnchor {
        if (!isWindowOpen || presentSettlement.hasPending() || viewport.ownerWindowToken() != instanceToken ||
            sourceAnchor.size == 0 || viewport.acceptedSolveCount() <= 0) { return None }
        let acceptedBinding = match (viewport.acceptedCoordinateOrigin()) {
            case Some(value) => value
            case None => return None
        }
        if (!acceptedBinding.matches(binding)) { return None }
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || node.value.size == 0 || localByte < 0 ||
            localByte > node.value.toArray().size || node.bounds.width <= 0 || node.bounds.height <= 0) { return None }
        var innerTop: Int64 = 0
        var hasViewport = false
        for (scroll in nativeInputScene.nodes()) {
            if (let Some(state) <- scroll.scrollViewport) {
                if (state.viewStateIdentity() == viewport.viewStateIdentity()) {
                    innerTop = scroll.bounds.y + scroll.style.padding
                    hasViewport = true
                    break
                }
            }
        }
        if (!hasViewport) { return None }
        let position = this.acceptedPosition(nodeId, localByte, CJGUI_TEXT_AFFINITY_AUTO)
        if (position.status != CJGUI_INTERNAL_RENDERER_OK || position.layoutLease == 0u64 ||
            position.sceneVersion != UInt64(nativeInputScene.version) || position.height <= 0.0 ||
            node.clip.width <= 0 || node.clip.height <= 0 ||
            position.y + position.height <= Float64(node.clip.y) ||
            position.y >= Float64(node.clip.y + node.clip.height)) { return None }
        return Some(CjguiComposableUiScrollOriginAnchor(viewport.viewStateIdentity(), instanceToken,
            viewport.acceptedSolveCount(), viewport.requestGeneration(), acceptedBinding, sourceAnchor,
            localByte, nodeId, node.value, "accepted_layout:${position.layoutLease}:${position.stopId}",
            node.bounds.width, node.bounds.y - innerTop, position.y - Float64(innerTop),
            position.y - Float64(node.bounds.y), node,
            acceptedOffset: viewport.acceptedOffset(), requestedOffset: viewport.offset()))
    }

    /// Rebase a reading glyph through the actual bound range owner. Old
    /// geometry and new source coordinates remain separate immutable facts.
    public func rebaseScrollOriginAnchor(viewport: CjguiComposableUiScrollViewport,
        anchor: CjguiComposableUiScrollOriginAnchor, sourceByte: Int64,
        target: CjguiComposableUiScrollOriginBinding): ?CjguiComposableUiScrollOriginOwnerRebase {
        if (!isWindowOpen || presentSettlement.hasPending() || anchor.windowToken != instanceToken) { return None }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        let binding = ownedRangeSourceEpoch
        let context = session.contextEpochValue()
        let focus = (focusedNodeId, focusedResourceId, focusedNodeKind)
        let current = { => isWindowOpen && !this.closeStopsNewOwnerWork() && ownedTextSession.isSome() &&
            ownedRangeSourceEpoch == binding && session.contextEpochValue() == context &&
            focusedNodeId == focus[0] && focusedResourceId == focus[1] && focusedNodeKind == focus[2] }
        return cjguiRebaseScrollOriginFromSource(viewport, anchor, target, sourceByte, session, binding, current)
    }

    /// Freeze the product's candidate SourceMap resolution before canonical
    /// solve; the proof cannot later be attached to a different target/map.
    public func stageRebasedScrollOrigin(viewport: CjguiComposableUiScrollViewport,
        proof: CjguiComposableUiScrollOriginOwnerRebase, targetNodeId: Int64, targetLocalByte: Int64): String {
        if (!isWindowOpen || presentSettlement.hasPending() || proof.anchor.windowToken != instanceToken ||
            viewport.ownerWindowToken() != instanceToken || !proof.isCurrent()) { return "scroll_origin_anchor_stale" }
        let target = proof.forTarget(targetNodeId, targetLocalByte)
        return viewport.stageCoordinateOrigin(proof.targetBinding, anchor: Some(proof.anchor),
            targetNodeId: targetNodeId, targetLocalByte: targetLocalByte, ownerRebase: Some(target))
    }

    private func recordInstalledScrollOriginSource(session: CjguiTextSession, targetNodeId: Int64): Unit {
        let nodes = nativeInputScene.nodes()
        var targetIndex: Int64 = -1
        var index: Int64 = 0
        for (node in nodes) {
            if (node.nodeId == targetNodeId) { targetIndex = index; break }
            index += 1
        }
        if (targetIndex < 0) { return }
        for (bindingIndex in 0..scrollState.acceptedScrollBindingCount()) {
            let binding = scrollState.acceptedBindingAt(bindingIndex)
            var scrollIndex: Int64 = -1
            index = 0
            for (node in nodes) {
                if (node.nodeId == binding.nodeId) { scrollIndex = index; break }
                index += 1
            }
            if (scrollIndex >= 0 && targetIndex > scrollIndex &&
                targetIndex < scrollIndex + nodes[scrollIndex].subtreeNodeCount) {
                binding.viewport.recordAcceptedOriginSource(session, ownedRangeSourceEpoch)
            }
        }
    }

    public func positionWorkCounts(): Array<UInt64> { return cjguiAcceptedPositionWorkCounts(sessionToken) }

    public func freezeAcceptedSelection(nodeId: Int64): ?CjguiAcceptedSelectionTicket {
        // Read-only certificate: an accepted publication callback can freeze
        // its terminal choice for FIFO rebasing. Mutating entries still reject
        // reentry while textSelectionTransfer.installInProgress().
        let session = match (ownedTextSession) { case Some(s) => s; case None => return None }
        let node = nativeInputScene.nodeForId(nodeId)
        if (!session.isBound() || node.nodeId != nodeId) { return None }
        return Some(CjguiAcceptedSelectionTicket(textSessionBindingEpoch, session.freezeSelectionTicket(),
            nativeInputScene.version, node.nodeId, node.resourceId, node.nodeKind, node.value))
    }

    private func acceptedSelectionTicketMatches(ticket: CjguiAcceptedSelectionTicket): Bool {
        return this.acceptedSelectionTicketRefusal(ticket).size == 0
    }
    private func acceptedSelectionTicketRefusal(ticket: CjguiAcceptedSelectionTicket): String {
        let session = match (ownedTextSession) { case Some(s) => s; case None => return "session_missing" }
        let node = nativeInputScene.nodeForId(ticket.nodeId)
        // Preserve the original short-circuit order and single semantic
        // observation. A negative admission now names the actual first guard.
        if (textSessionBindingEpoch != ticket.bindingEpoch) { return "binding_epoch" }
        if (!session.selectionTicketMatches(ticket.semantic)) { return "semantic_ticket" }
        if (nativeInputScene.version != ticket.sceneVersion) { return "accepted_scene" }
        if (node.nodeId != ticket.nodeId) { return "target_node" }
        if (node.resourceId != ticket.resourceId) { return "target_resource" }
        if (node.nodeKind != ticket.nodeKind) { return "target_kind" }
        if (node.value != ticket.value) { return "target_body" }
        return ""
    }

    // Stage the native declaration without publishing window ownership. The
    // setter validates the session before any mutation and cannot fail after
    // applying a nonzero accepted node. The semantic ticket remains unchanged.
    private func stageSelectionSurface(nodeId: Int64, resourceId: Int64, kind: Int64): Bool {
        let phaseStarted = this.ownerPhaseStarted()
        try {
        if (kind != CJGUI_COMPOSABLE_UI_TEXT ||
            (presentationTextSessionNodeId == nodeId && presentationTextSessionResourceId == resourceId)) { return true }
        return internalRendererSetComposableOwnedTextSession(sessionToken, UInt64(nodeId), resourceId,
            UInt32(kind), textSessionBindingEpoch + 1u64, true) == CJGUI_INTERNAL_RENDERER_OK
        } finally {
            this.traceOwnerPhase("selection_surface_stage", phaseStarted)
        }
    }

    private func publishSelectionSurface(nodeId: Int64, resourceId: Int64, kind: Int64): Unit {
        if (kind != CJGUI_COMPOSABLE_UI_TEXT) { return }
        if (presentationTextSessionNodeId != nodeId || presentationTextSessionResourceId != resourceId) {
            presentationTextSessionNodeId = nodeId
            presentationTextSessionResourceId = resourceId
            textSessionBindingEpoch += 1
        }
        presentationTextSessionSceneVersion = nativeInputScene.version
        if (internalRendererInstalledRangeSupported() && textRangeEditDeltaDeliveryEnabled) {
            this.preparePendingSourceHandoff()
        }
    }

    /// Read-only input provenance for the just-published accepted surface.
    /// The opaque identity does not confer a source range or authorize an edit;
    /// the owner choice and captured native range still have to pass both checks.
    /// Restore callbacks use it just like pointer-selection callbacks, so they
    /// never keep an older transfer's version/body as the input origin proof.
    public func acceptedSelectionTransferId(nodeId: Int64, resourceId: Int64): UInt64 {
        if (nodeId <= 0) { return 0u64 }
        let context = match (textSelectionTransfer.active()) {
            case Some(value) => value
            case None => return 0u64
        }
        let receipt = context.receipt
        if (!context.active || receipt.nodeId != UInt64(nodeId) || receipt.resourceId != resourceId ||
            receipt.bindingEpoch != textSessionBindingEpoch || receipt.firstResponder != 1u8 ||
            receipt.proxyGeneration == 0u64) { return 0u64 }
        return context.candidate.transferId
    }

    /// All SourceMap conversion happens before entry. A native rejection leaves
    /// the complete old selection untouched. The callback publishes only an
    /// already validated product projection and cannot return failure.
    public func commitAcceptedSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64): Bool {
        return this.commitAcceptedSelectionAttempt(ticket, sourceAnchor16, sourceFocus16,
            proxyStart16, proxyEnd16, publish, selectionTransferId: selectionTransferId).committed
    }

    private func commitAcceptedSelectionAttempt(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64, restoreRequestId!: Int64 = -1,
        proxyOnlyPaint!: Bool = false): CjguiAcceptedSelectionAttempt {
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, false)
        }
        let bytes = match (session.sourceBytesForSelection16(sourceAnchor16, sourceFocus16)) {
            case Some(value) => value
            case None =>
                let restored = if (selectionTransferId != 0u64) {
                    this.finishSelectionTransferAbort(selectionTransferId)
                } else { false }
                return CjguiAcceptedSelectionAttempt(false, CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID, restored)
        }
        return this.commitAcceptedSourceSelectionAttempt(ticket, bytes[0], bytes[1], proxyStart16, proxyEnd16,
            publish, selectionTransferId: selectionTransferId, restoreRequestId: restoreRequestId,
            proxyOnlyPaint: proxyOnlyPaint)
    }

    /// Experimental admission result for ordinary consumers. Long input
    /// surfaces keep the original source ticket in the existing restore slot
    /// while their private TextKit graph is prepared. Retained is not committed;
    /// only publish observes the owner/native terminal and may change the UI.
    public func submitAcceptedSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, proxyOnlyPaint!: Bool = false): CjguiSelectionSubmission {
        let id = this.requestAcceptedSelectionRestore(ticket, sourceAnchor16, sourceFocus16,
            proxyStart16, proxyEnd16, publish, proxyOnlyPaint: proxyOnlyPaint)
        return this.advanceSelectionSubmission(id, ticket, "selection_ticket_or_restore_admission")
    }

    // Both short and long submissions own the same original restore slot.
    // Prepare B under the common round before reserving an owner revision;
    // an unfinished graph keeps A and this request's original caret FIFO.
    private func advanceSelectionSubmission(id: Int64, ticket: CjguiAcceptedSelectionTicket,
        refusal: String): CjguiSelectionSubmission {
        if (id < 0) { return CjguiSelectionSubmission.NotAdmitted(refusal) }
        if (cjguiUtf16Length(ticket.value) < 1024 && internalRendererSelectionTransferSupported()) {
            this.pumpPendingSelectionRestore()
            let state = this.selectionRestoreState(id)
            if (state == "installed") { return CjguiSelectionSubmission.Committed }
            if (this.pendingSelectionRestoreId() != id) {
                return CjguiSelectionSubmission.NotAdmitted(state)
            }
        }
        return CjguiSelectionSubmission.Retained(id)
    }

    // Reuse an unchanged choice inside the same capture. A physical END can
    // also settle the last installed drag choice when the original END and
    // that receiver are still exact. It must still release its own input FIFO.
    private func unchangedCapturedSourceSelection(ticket: CjguiAcceptedSelectionTicket,
        anchor: Int64, focus: Int64, proxyStart16: Int64, proxyEnd16: Int64, allowUnchangedEnd: Bool):
        ?CjguiInstalledSelectionCompletion {
        let origin = match (pointerInput.selectionDispatch()) { case Some(value) => value; case None => return None }
        let end = origin.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END
        if ((!end && origin.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) ||
            (end && (!allowUnchangedEnd || anchor == focus || origin.nativeIdentity == 0u64)) || !pointerCapture.isActive() ||
            !isWindowOpen || this.closeStopsNewOwnerWork() || textSelectionTransfer.installInProgress() ||
            selectionRestore.pending().isSome() || textSelectionTransfer.prepared().isSome() ||
            ownerHandoff.current().isSome() || caretInput.prefix().isSome() || initialTextFocusIntentTicket.isSome() ||
            ticket.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !this.acceptedSelectionTicketMatches(ticket)) { return None }
        let live = match (pointerInput.activeTextCapture()) { case Some(value) => value; case None => return None }
        let prior = match (pointerInput.textContinuation()) { case Some(value) => value; case None => return None }
        let expected = match (pointerInput.sourceChoice()) { case Some(value) => value; case None => return None }
        let completed = match (this.installedSelectionCompletion()) { case Some(value) => value; case None => return None }
        let (generation, coordinate) = internalRendererCoordinateLifetime(sessionToken)
        if (live.revokedReason.size != 0 || origin.capture.serial != live.serial ||
            prior.capture.serial != live.serial || live.gestureEpoch != pointerCapture.gestureEpoch() ||
            origin.capture.gestureEpoch != prior.capture.gestureEpoch ||
            prior.dispatch.sequence == UInt64.Max || origin.sequence != prior.dispatch.sequence + 1u64 ||
            origin.sequence != pointerInput.dispatchSequence() || layerFocus.modalLayerId() != live.modalLayer ||
            generation != live.nativeGeneration || coordinate != live.coordinateGeneration ||
            !cjguiSameSourceChoice(origin.previousChoice, expected) ||
            !cjguiSameSourceChoice(expected, prior.completed.sourceSelection) ||
            !cjguiSameSourceChoice(expected, completed.sourceSelection) ||
            prior.completed.transferId != completed.transferId || anchor != expected.anchorByte ||
            focus != expected.focusByte ||
            !live.containsScene(completed.targetSceneVersion) || !live.containsScene(ticket.sceneVersion) ||
            pointerInput.macTextCaptureMismatch(pointerContext(), live).size != 0 ||
            ticket.nodeId != completed.targetNodeId || ticket.resourceId != completed.targetResourceId ||
            ticket.nodeKind != completed.targetNodeKind || ticket.value != completed.targetBody ||
            proxyStart16 != completed.targetSelectionStart16 || proxyEnd16 != completed.targetSelectionEnd16) { return None }
        // General capture continuity permits scroll compensation. This fast
        // path does not: all accepted geometry must remain at the frozen origin.
        let node = nativeInputScene.nodeForId(ticket.nodeId)
        if (!CjguiComposableUiProjectionComparison.sameRect(node.bounds, live.node.bounds) || !CjguiComposableUiProjectionComparison.sameRect(node.clip, live.node.clip) ||
            (if (let Some(scroll) <- live.scroll) {
                scroll.binding.viewport.acceptedOffset() != scroll.offset ||
                scroll.binding.viewport.contentExtent() != scroll.contentExtent ||
                scroll.binding.viewport.viewportExtent() != scroll.viewportExtent
             } else { false })) { return None }
        if (end) {
            if (prior.dispatch.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE ||
                ticket.sceneVersion != completed.targetSceneVersion) { return None }
            // AppKit has already released its capture. Confirm this original
            // END against current B, then publish the identical owner choice.
            // A refusal keeps the ordinary END installation path available.
            if (internalRendererCompletePointerSelectionDispatch(origin.nativeIdentity, completed, 2u8) !=
                CJGUI_INTERNAL_RENDERER_OK) { return None }
            pointerInput.completeDispatch(origin.nativeIdentity)
            return Some(completed)
        }
        // This existing native read rejects pending local input, composition,
        // parked proxies and any changed actual body/selection/binding. Cached
        // managed completion metadata alone cannot authorize the reuse.
        let actual = match (internalRendererUnchangedCaptureReceipt(sessionToken, completed.transferId, UInt64(ticket.sceneVersion),
            live.gestureEpoch, UInt64(ticket.nodeId), ticket.resourceId, live.bindingEpoch)) {
            case Some(value) => value; case None => return None
        }
        if (actual.rendererSessionGeneration != completed.rendererSessionGeneration ||
            actual.windowInstanceToken != completed.windowInstanceToken ||
            actual.bindingEpoch != completed.targetBindingEpoch ||
            actual.contextEpoch != UInt64(completed.sourceContextEpoch) ||
            actual.acceptedVersion != expected.version || actual.ownerVersion != expected.version ||
            actual.mirrorRevision != UInt64(completed.semantic.mirrorRevision) ||
            actual.sourceStartByte != UInt64(completed.sourceStartByte) ||
            actual.sourceEndByte != UInt64(completed.sourceEndByte) ||
            actual.installedSceneVersion != UInt64(completed.targetSceneVersion) ||
            actual.nodeId != UInt64(completed.targetNodeId) || actual.resourceId != completed.targetResourceId ||
            actual.proxyGeneration != completed.targetProxyGeneration ||
            actual.selectionRevision != completed.targetSelectionRevision ||
            Int64(actual.actualSelectionStart16) != proxyStart16 || Int64(actual.actualSelectionEnd16) != proxyEnd16 ||
            !pointerInput.macTextSourceChoiceIsCurrent(pointerContext()) || !this.acceptedSelectionTicketMatches(ticket)) { return None }
        return Some(completed)
    }

    /// Global UTF-8 counterpart: retaining the focus proxy does not materialize
    /// or shorten the directed source range (including a whole-document choice).
    public func submitAcceptedSourceSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, proxyOnlyPaint!: Bool = false, retainedInputSequence!: UInt64 = 0u64): CjguiSelectionSubmission {
        if (let Some(completed) <- this.unchangedCapturedSourceSelection(ticket,
            sourceAnchorByte, sourceFocusByte, proxyStart16, proxyEnd16, proxyOnlyPaint && retainedInputSequence == 0u64)) {
            let original = pointerInput.selectionDispatch().getOrThrow()
            let unchangedEnd = original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END
            if (!unchangedEnd) {
                pointerInput.rememberMacTextPointerSelection(pointerContext(), pointerInput.selectionDispatch(), completed)
                pointerInput.selectionPaintHandled()
            }
            publish()
            if (!unchangedEnd && original.nativeIdentity != 0u64) {
                let current = this.installedSelectionCompletion()
                let same = match (current) {
                    case Some(value) => value.transferId == completed.transferId &&
                        cjguiSameSourceChoice(value.sourceSelection, completed.sourceSelection)
                    case None => false
                }
                let status = if (same) {
                    internalRendererCompletePointerSelectionDispatch(original.nativeIdentity, completed, 0u8)
                } else { CJGUI_INTERNAL_RENDERER_SCENE_STALE }
                if (status == CJGUI_INTERNAL_RENDERER_OK) {
                    pointerInput.completeDispatch(original.nativeIdentity)
                } else {
                    let _ = internalRendererRefusePointerSelectionDispatch(sessionToken, original.nativeIdentity)
                }
            }
            pointerInput.traceMacTextContinuation(pointerContext(), "reused", if (unchangedEnd) { "unchanged_pointer_end" } else {
                "unchanged_pointer_update" }, completed.transferId)
            return CjguiSelectionSubmission.Committed
        }
        // A new accepted presenter can map the already accepted history
        // choice while its original caret prefix still awaits installation.
        // Carry that exact captured prefix through the existing restore path;
        // the immediate-transfer path would cancel it as a competing choice.
        if (this.pendingCaretSourceChoiceMatches(ticket, sourceAnchorByte, sourceFocusByte)) {
            let id = this.requestAcceptedSelectionRestore(ticket, sourceAnchorByte, sourceFocusByte,
                proxyStart16, proxyEnd16, publish, sourceCoordinatesAreBytes: true,
                proxyOnlyPaint: proxyOnlyPaint, retainedInputSequence: retainedInputSequence)
            return if (id >= 0) { CjguiSelectionSubmission.Retained(id) }
                else { CjguiSelectionSubmission.NotAdmitted("source_caret_restore_remap") }
        }
        let id = this.requestAcceptedSelectionRestore(ticket, sourceAnchorByte, sourceFocusByte,
            proxyStart16, proxyEnd16, publish, sourceCoordinatesAreBytes: true, proxyOnlyPaint: proxyOnlyPaint, retainedInputSequence: retainedInputSequence)
        return this.advanceSelectionSubmission(id, ticket, "source_selection_ticket_or_restore_admission")
    }

    /// Experimental global UTF-8 source selection, sharing the exact owner /
    /// native decision used by bounded UTF-16 selection. The input surface is
    /// only the local focus intersection; it cannot shorten these endpoints.
    /// The owner proves boundary, version and revision before reservation.
    public func commitAcceptedSourceSelection(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64): Bool {
        return this.commitAcceptedSourceSelectionAttempt(ticket, sourceAnchorByte, sourceFocusByte,
            proxyStart16, proxyEnd16, publish, selectionTransferId: selectionTransferId).committed
    }

    private func retireCommittedSelectionTransfer(context: CjguiSelectionTransferProofContext): Bool {
        return textSelectionTransfer.retireCommitted(context, sessionToken, { reason => lastNativeFailure = reason })
    }

    // An explicit B install can advance the text binding without presenting
    // another scene. Publish new declarations for that actual completion;
    // never rewrite an old identity at command admission.
    @When[os == "macOS"]
    private func stageInstalledHistoryContinuity(value: CjguiInstalledSelectionCompletion): Unit {
        if (commandState.acceptedCount() != commandState.stagedCount()) { return }
        var index: Int64 = 0
        while (index < commandState.stagedCount()) {
            let previous = commandState.acceptedAt(index)
            let replacement = commandState.stagedAt(index)
            if (previous.originToken != 0u64 && previous.originToken != replacement.originToken &&
                previous.identity.isSome() && replacement.identity.isSome()) {
                let before = previous.identity.getOrThrow()
                let after = replacement.identity.getOrThrow()
                // The real B installation may have changed the binding while
                // an already-produced key still holds the prior token. All
                // of the managed command's business identity stays exact.
                if (after.completionPolicy == 1u32 && after.isEnabled &&
                    after.textSessionBindingEpoch == value.targetBindingEpoch &&
                    before.textSessionBindingEpoch != after.textSessionBindingEpoch &&
                    before.sameAs(after, throughSelectionBinding: true)) {
                    let _ = internalRendererStageInstalledHistoryContinuity(sessionToken, UInt32(index),
                        value.transferId, previous.originToken, replacement.originToken)
                }
            }
            index += 1
        }
    }
    @When[os != "macOS"]
    private func stageInstalledHistoryContinuity(value: CjguiInstalledSelectionCompletion): Unit {}

    private func republishInstalledSelectionCommands(value: CjguiInstalledSelectionCompletion): Bool {
        if (!this.selectionCompletionStillCurrent(value)) { return false }
        var stale = false
        let declarations = ArrayList<CjguiComposableUiCommand>()
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            declarations.add(binding.declaration)
            if (binding.identity.isNone() ||
                binding.identity.getOrThrow().textSessionBindingEpoch != value.targetBindingEpoch) {
                stale = true
            }
        }
        if (!stale) { return true }
        lastNativeStatus = stageNativeCommandMenu(declarations, UInt64(nativeInputScene.version),
            nativeInputScopesFor(nativeInputScene), nativeInputScene, false, currentBusinessOwnerRevision())
        if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_OK) {
            this.stageInstalledHistoryContinuity(value)
            lastNativeStatus = internalRendererCommitInstalledSelectionCommands(value)
        }
        if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_OK) {
            commandState.replaceCommandBindings(declarations)
        } else {
            // The selection already committed. Keep old declarations fail
            // closed and let the existing refresh obligation republish them.
            lastNativeFailure = "selection_command_publication:${lastNativeStatus}"
            this.requestRefresh()
            return false
        }
        return true
    }

    // Provider callbacks may install a successor or close the window.
    // A returning old completion cannot replace its pending paint.
    private func stageCommittedSelectionPaint(value: CjguiInstalledSelectionCompletion,
        ticket: CjguiAcceptedSelectionTicket, session: CjguiTextSession, proxyOnlyPaint: Bool): Unit {
        if (!this.selectionCompletionStillCurrent(value)) {
            return
        }
        let result = internalRendererFinishSelectionPaint(value,
            proxyOnlyPaint || ticket.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        if (!this.selectionCompletionStillCurrent(value)) {
            return
        }
        if (result[0] == CJGUI_INTERNAL_RENDERER_OK) {
            let decorated = publishAcceptedSelectionDecoration(value)
            if (!this.selectionCompletionStillCurrent(value)) {
                return
            }
            if (decorated) {
                if (let Some(origin) <- pointerInput.selectionDispatch()) {
                    if (origin.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) {
                        pointerInput.selectionPaintHandled()
                    }
                }
                selectionPaintPublication = cjguiPreviewPaintTransfer(
                    selectionPaintPublicationForAcceptedPreview(value,
                        internalRendererSupportsStagedPreviewSelectionPaint()))
            } else {
                selectionPaintPublication = if (result[1] || internalRendererSupportsStagedPreviewSelectionPaint()) {
                    Some(CjguiPreviewSelectionPaintPublication.Transfer(value))
                } else {
                    None
                }
                var refreshForCommit = result[1]
                if (!result[1] && !internalRendererSupportsProxySelectionPaint()) {
                    // Text preview selections are mapped by the application from
                    // the accepted source owner across every accepted display
                    // fragment. The framework validates those bodies against its
                    // accepted scene before staging one atomic numeric batch.
                    var stagedPaint = Int32(-1)
                    if (ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
                        if (let Some(provider) <- (controller as CjguiComposableUiSelectionDecorationProvider)) {
                            if (let Some(decoration) <- provider.acceptedSelectionDecoration(value)) {
                                if (!this.selectionCompletionStillCurrent(value)) {
                                    return
                                }
                                let scene = this.windowProjection().acceptedSceneVersion
                                if (let Some(selected) <- session.sourceSelectionSnapshot()) {
                                    stagedPaint = internalRendererStagePreviewSelectionDecorationForCurrentOwner(
                                        sessionToken, value, selected, decoration, scene, this.acceptedSceneNodes())
                                }
                            }
                        }
                    }
                    refreshForCommit = stagedPaint != CJGUI_INTERNAL_RENDERER_OK
                }
                if (refreshForCommit) {
                    this.requestRefresh()
                }
            }
        } else {
            selectionPaintPublication = Some(CjguiPreviewSelectionPaintPublication.Transfer(value))
            lastNativeFailure = "selection_paint_publication:${result[0]}"
            this.traceSelectionDecoration(value, "native_finish", result[0])
            this.requestRefresh()
        }
    }

    private func commitAcceptedSourceSelectionAttempt(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, selectionTransferId!: UInt64 = 0u64, restoreRequestId!: Int64 = -1,
        proxyOnlyPaint!: Bool = false): CjguiAcceptedSelectionAttempt {
        let cancelSpan = this.beginOwnerTracePhase(339u32, request: selectionTransferId)
        cancelPreparedCandidate("accepted_selection")
        this.endOwnerTracePhase(339u32, cancelSpan, request: selectionTransferId)
        return textSelectionTransfer.commit(ticket, sourceAnchorByte, sourceFocusByte, proxyStart16, proxyEnd16,
            selectionTransferId, restoreRequestId, sessionToken, caretInput, { => ownedTextSession },
            { => this.acceptedSelectionTicketMatches(ticket) },
            { anchor, focus => this.prepareSelectionTransferFromInstalledSource(ticket, anchor, focus) },
            { focus => this.positionCandidateForSelection(ticket, focus) },
            { receipt, generation => this.adoptExplicitSelectionBinding(ticket, receipt, generation) },
            { session, candidate => this.publishExplicitSelection(ticket, proxyStart16, proxyEnd16, restoreRequestId,
                session, candidate, publish, proxyOnlyPaint) },
            { => this.requestRefresh() }, { => this.preparePendingSourceHandoff() }, { reason => lastNativeFailure = reason },
            { phase, transfer => this.beginOwnerTracePhase(phase, request: transfer) },
            { phase, started, transfer => this.endOwnerTracePhase(phase, started, request: transfer) })
    }

    private func adoptExplicitSelectionBinding(ticket: CjguiAcceptedSelectionTicket,
        receipt: CjguiInternalSelectionTransferReceipt, rendererGeneration: UInt64): Unit {
        textSessionBindingEpoch = receipt.bindingEpoch
        // A source proxy is still the owned MULTILINE surface.
        // Treating it as a TEXT presentation would release and
        // redeclare its freshly installed identity on refresh.
        if (ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            presentationTextSessionNodeId = ticket.nodeId
            presentationTextSessionResourceId = ticket.resourceId
            presentationTextSessionSceneVersion = ticket.sceneVersion
        } else {
            presentationTextSessionNodeId = -1
            presentationTextSessionResourceId = -1
            presentationTextSessionSceneVersion = -1
        }
        installedSource.adoptGeneration(rendererGeneration)
    }

    private func publishExplicitSelection(ticket: CjguiAcceptedSelectionTicket, proxyStart16: Int64,
        proxyEnd16: Int64, restoreRequestId: Int64, session: CjguiTextSession,
        candidate: ?CjguiAcceptedTextPosition, publish: () -> Unit, proxyOnlyPaint: Bool): Unit {
        // The receipt includes actual native focus. Publish that same
        // target to the window before the next scene: a restore may
        // have started from a toolbar button, whose old focus would
        // otherwise clear the just-installed source caret on refresh.
        this.recordProjectedFocus(nativeInputScene.nodeForId(ticket.nodeId),
            rememberBookmark: false, installedRange: Some((proxyStart16, proxyEnd16)))
        focusedSelectionStart = proxyStart16; focusedSelectionEnd = proxyEnd16
        refreshPageFocusBookmark(nativeInputScene.nodeForId(ticket.nodeId))
        interactionVersion += 1
        committedTextPositions.remove(ticket.nodeId)
        if (let Some(position) <- candidate) { committedTextPositions[ticket.nodeId] = position }
        positionQueryCandidate = None; positionQuerySemantic = None
        // Capture the actual installed receipt and adopted owner choice
        // while they still belong to this commit. Pending lifetime is
        // unrelated: AUTO may clear it before the consumer's next turn.
        let completed = this.recordInstalledSelectionCompletion(restoreRequestId, session)
        let canPaintAcceptedText = ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            internalRendererSupportsProxySelectionPaint()
        if (canPaintAcceptedText) {
            if (let Some(value) <- completed) {
                // This paint uses the already adopted source and the
                // current layout. Give it a frame opportunity while
                // the new command declarations are being republished.
                this.stageCommittedSelectionPaint(value, ticket, session, proxyOnlyPaint)
            }
        }
        let commandDeclarationsReady = match (completed) {
            case Some(value) => this.republishInstalledSelectionCommands(value)
            case None => false
        }
        publish()
        this.notifyInstalledSelectionCompletion(completed)
        if (let Some(value) <- completed) {
            this.finishInlineDismissalReturnFromReceipt(value, commandDeclarationsReady)
        }
        // Only this actual common terminal publishes paint. Pending
        // lifetime and later mirror/scene readback are irrelevant.
        if (let Some(value) <- completed) {
            if (!canPaintAcceptedText) {
                this.stageCommittedSelectionPaint(value, ticket, session, proxyOnlyPaint)
            }
            // Complete owner handoff after commands and callbacks as
            // before. The painted choice does not settle input.
            if (this.selectionCompletionStillCurrent(value)) {
                this.completeOwnerSelectionHandoff(value, ticket.semantic)
            }
        } else { this.requestRefresh() }
        if (caretInput.isDispatching() || caretInput.editApplied()) {
            let _ = this.finishMacCaretInput(1u32)
        }
    }

    private let selectionRestore = CjguiWindowSelectionRestoreState()
    private let selectionCompletionPublication = CjguiSelectionCompletionPublication()
    // Last actual source lease, independent of the current-selection readback.
    private var lastPublishedOwnedSourceSelectionCompletion: ?CjguiInstalledSelectionCompletion = None
    // Classification only: an expired actual installation can never become bootstrap A.
    private var ownerSelectionInstallationSeen = false
    // Retain the same bounded paint obligation even when subsequent legal
    // owner edits expire the completion's input-authority observation.
    private var selectionPaintPublication: ?CjguiPreviewSelectionPaintPublication = None
    private var selectionPaintPublicationSequence: UInt64 = 0u64
    private var acceptedCandidateSelection: ?CjguiCandidateSelectionDeclaration = None
    // A product's one-time opening intent is retained independently of a
    // concrete scene restore until the exact owner target is installable.
    private var initialTextFocusIntentIssued = false
    private var initialTextFocusIntentTicket: ?CjguiTextSelectionTicket = None
    private var initialTextFocusRestoreId: Int64 = -1
    // Tests can vary native window facts without activating or showing a window.
    private var testInitialTextFocusWindowState: ?(Bool, Bool, Bool, Bool, Bool) = None
    private var automaticSelectionRestoreTicket: ?CjguiTextSelectionTicket = None
    private var automaticSelectionRestoreBinding: UInt64 = 0

    private func pendingCaretSourceChoiceMatches(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchorByte: Int64, sourceFocusByte: Int64): Bool {
        if (!caretInput.editApplied() || caretInput.prefix().isNone() || selectionRestore.pending().isNone()) { return false }
        let prior = selectionRestore.pending().getOrThrow()
        let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
        return caretInput.restoreRequestId() == prior.id && session.selectionTicketMatches(prior.semantic) &&
            session.selectionTicketMatches(ticket.semantic) &&
            prior.matchesCaretSourceRemap(ticket.semantic, ticket.bindingEpoch,
                caretInput.prefix().getOrThrow().sequence, sourceAnchorByte, sourceFocusByte)
    }

    private var selectionRestoreTraceSerial: UInt64 = 0u64
    private func traceSelectionRestoreRequest(phase: String, origin: String, node: Int64,
        resource: Int64, kind: Int64, a: Int64, b: Int64): Unit {
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isNone() || selectionRestoreTraceSerial >= 96u64) { return }
        selectionRestoreTraceSerial += 1u64
        let pending = this.pendingSelectionRestoreId()
        let handoff = match (ownerHandoff.current()) { case Some(value) => value.identity; case None => 0u64 }
        let associated = match (ownerHandoff.current()) { case Some(value) => value.requestId; case None => -1 }
        getStdOut().writeln("CJGUI_RESTORE_REQUEST serial=${selectionRestoreTraceSerial} phase=${phase} caller=${origin} window=${sessionToken} binding=${textSessionBindingEpoch} pending=${pending} handoff=${handoff} associated=${associated} transfer=${selectionRestore.transferId()} target=${node}:${resource}:${kind} proxy=${a}:${b}")
        if (let Some(prior) <- selectionRestore.pending()) {
            let t = prior.semantic
            getStdOut().writeln("CJGUI_RESTORE_FROZEN serial=${selectionRestoreTraceSerial} id=${prior.id} context=${t.contextEpoch} mirror=${t.mirrorRevision} version=${t.contentVersion}:${t.sourceVersion} revision=${t.selectionRevision} mapped=${prior.commitSourceSelection} source=${prior.sourceAnchor16}:${prior.sourceFocus16} bytes=${prior.sourceCoordinatesAreBytes} foreground=${prior.foregroundOnly} paint=${prior.proxyOnlyPaint} caret=${prior.caretInputSequence}")
            if (let Some(choice) <- prior.frozenSourceChoice) {
                getStdOut().writeln("CJGUI_RESTORE_CHOICE serial=${selectionRestoreTraceSerial} document=[${choice.documentId}] epoch=${choice.sessionEpoch} view=${choice.viewGeneration} version=${choice.version} revision=${choice.revision} source=${choice.anchorByte}:${choice.focusByte}")
            }
        }
        getStdOut().flush()
    }

    private func supersedePendingSelectionRestore(preserveOwnerHandoff!: Bool = false,
        preserveCaretInput!: Bool = false, preserveInitialTextFocusIntent!: Bool = false,
        preservePointerIdentity!: UInt64 = 0u64, preservePresentationCommit!: Bool = false): Bool {
        if (let Some(request) <- selectionRestore.pending()) {
            this.finishSelectionRestore(request.id, "superseded", preserveOwnerHandoff: preserveOwnerHandoff,
                preserveCaretInput: preserveCaretInput, preservePointerIdentity: preservePointerIdentity,
                preservePresentationCommit: preservePresentationCommit)
        } else if (!preserveInitialTextFocusIntent && initialTextFocusIntentTicket.isSome()) {
            this.clearInitialTextFocusIntent()
        }
        return selectionRestore.pending().isNone()
    }

    public func requestTextSelectionRestore(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64): Int64 {
        return this.requestTextSelectionRestoreInternal(nodeId, resourceId, nodeKind, value, start16, end16,
            preserveInitialIntent: false)
    }

    private func requestTextSelectionRestoreInternal(nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        value: String, start16: Int64, end16: Int64, preserveInitialIntent!: Bool,
        traceOrigin!: String = "text_public"): Int64 {
        if (textSelectionTransfer.installInProgress() || this.closeStopsNewOwnerWork()) { return -1 }
        let session = match (ownedTextSession) { case Some(s) => s; case None => return -1 }
        if (!session.isBound() || start16 < 0 || end16 < start16 || end16 > cjguiUtf16Length(value)) { return -1 }
        this.traceSelectionRestoreRequest("request", traceOrigin, nodeId, resourceId, nodeKind, start16, end16)
        // A menu can close before an already mapped selection reaches native.
        // Its captured proxy range may still be the old installed range. The
        // unchanged semantic ticket is not a new selection: retain the mapped
        // installation and its publish callback instead of replacing them.
        if (let Some(request) <- selectionRestore.pending()) {
            let reuseRefusal = request.reassertionRefusal(textSessionBindingEpoch,
                session.selectionTicketMatches(request.semantic), session.sourceSelectionSnapshot(),
                nodeId, resourceId, nodeKind, value, start16, end16,
                session.plainSelectionAnchorValue(), session.plainSelectionFocusValue(),
                preserveInitialIntent == (initialTextFocusRestoreId == request.id))
            this.traceSelectionRestoreRequest("decision", reuseRefusal, nodeId, resourceId, nodeKind, start16, end16)
            if (reuseRefusal.size == 0) {
                this.traceSelectionRestoreRequest("reuse", traceOrigin, nodeId, resourceId, nodeKind, start16, end16)
                getStdOut().writeln("CJGUI_SEL_RESTORE_RETAIN id=${request.id} reason=${if (request.commitSourceSelection) { "mapped_restore_pending" } else { "same_restore_pending" }} " +
                    "requested_proxy=${start16}:${end16} retained_proxy=${request.anchor16}:${request.focus16}")
                getStdOut().flush()
                return request.id
            }
        }
        this.traceSelectionRestoreRequest("supersede", traceOrigin, nodeId, resourceId, nodeKind, start16, end16)
        if (!this.supersedePendingSelectionRestore(preserveInitialTextFocusIntent: preserveInitialIntent)) { return -1 }
        let restoreId = selectionRestore.allocateRequestId()
        selectionRestore.start(CjguiPendingSelectionRestore(restoreId,
            textSessionBindingEpoch, session.freezeSelectionTicket(), nodeId, resourceId, nodeKind,
            value, start16, end16, session.plainSelectionAnchorValue(), session.plainSelectionFocusValue(),
            false, { => }, frozenSourceChoice: session.sourceSelectionSnapshot(),
            foregroundOnly: false,
            caretInputSequence: if (caretInput.editApplied() && caretInput.prefix().isSome()) {
                caretInput.prefix().getOrThrow().sequence
            } else { 0u64 }))
        if (caretInput.editApplied() && caretInput.prefix().isSome()) { caretInput.associateRestore(selectionRestore.latestRequestId()) }
        if (ownerHandoff.current().isSome()) {
            ownerHandoff.associateRestore(selectionRestore.pending().getOrThrow().semantic, selectionRestore.latestRequestId())
        }
        getStdOut().writeln("CJGUI_SEL_RESTORE_REQ id=${selectionRestore.latestRequestId()} epoch=${textSessionBindingEpoch} node=${nodeId} sel=${start16}:${end16}")
        getStdOut().flush()
        this.armSourceSelectionInstallGate()
        return selectionRestore.latestRequestId()
    }

    /// Queue one fully mapped candidate. Geometry can be prepared again; the
    /// original source/selection ticket cannot be replaced while it is pending.
    /// Only the framework installs focus, selection and presentation ownership.
    /// Stability: experimental. `foregroundOnly` is for one-shot opening focus;
    /// it holds an admitted restore until this window is visible, unminimized,
    /// key/main and its application is active.
    public func requestAcceptedSelectionRestore(ticket: CjguiAcceptedSelectionTicket,
        sourceAnchor16: Int64, sourceFocus16: Int64, proxyStart16: Int64, proxyEnd16: Int64,
        publish: () -> Unit, sourceCoordinatesAreBytes!: Bool = false, proxyOnlyPaint!: Bool = false,
        foregroundOnly!: Bool = false, retainedInputSequence!: UInt64 = 0u64,
        completesInlineDismissal!: Bool = false): Int64 {
        var refusal = ""
        if (textSelectionTransfer.installInProgress()) { refusal = "selection_commit_active" }
        else if (this.closeStopsNewOwnerWork()) { refusal = "owner_closing" }
        else { refusal = this.acceptedSelectionTicketRefusal(ticket) }
        if (refusal.size == 0 && (proxyStart16 < 0 || proxyEnd16 < proxyStart16 ||
            proxyEnd16 > cjguiUtf16Length(ticket.value))) { refusal = "proxy_range" }
        if (refusal.size > 0) {
            this.recordCandidateLifecycle("selection_restore_admission", refusal, failure: true)
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REFUSED reason=${refusal} " +
                "node=${ticket.nodeId} scene=${ticket.sceneVersion}:${nativeInputScene.version} " +
                "binding=${ticket.bindingEpoch}:${textSessionBindingEpoch} " +
                "context=${ticket.semantic.contextEpoch} mirror=${ticket.semantic.mirrorRevision} " +
                "version=${ticket.semantic.contentVersion} selection=${ticket.semantic.selectionRevision}")
            return -1
        }
        let retainedCaret = retainedInputSequence != 0u64
        if (retainedCaret && !this.retainedVisualSourceRequestMatches(retainedInputSequence, ticket)) {
            this.recordCandidateLifecycle("selection_restore_admission", "retained_caret_identity", failure: true)
            return -1
        }
        if (completesInlineDismissal && sourceCoordinatesAreBytes) {
            if (let Some(returning) <- this.matchingInlineDismissalRestore(ticket, sourceAnchor16, sourceFocus16)) {
                // Installing against the still-open scene would cancel the
                // closing candidate. The caller retains its source choice and
                // maps it again after the native closing receipt.
                if (this.inlineDismissalAwaitingClose(returning)) {
                    if (modalReturns.traceEnabled()) {
                        this.traceModalReturn("inline_owned_restore_waits_for_close",
                            "interaction=${returning.interaction} carrier=${returning.carrier} " +
                            "source=${sourceAnchor16}:${sourceFocus16}")
                    }
                    return -1
                }
            }
        }
        this.validateOwnerSelectionHandoff()
        let session = ownedTextSession.getOrThrow()
        let _ = this.recordMacCaretOwnerEditIfApplied()
        if (sourceAnchor16 < 0 || sourceFocus16 < 0 || (!sourceCoordinatesAreBytes &&
            (sourceAnchor16 > cjguiUtf16Length(session.mirrorText()) ||
             sourceFocus16 > cjguiUtf16Length(session.mirrorText())))) {
            this.recordCandidateLifecycle("selection_restore_admission", "source_range", failure: true)
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REFUSED reason=source_range node=${ticket.nodeId}")
            return -1
        }
        // An unmapped source restore and its accepted SourceMap restore may
        // describe the very same sealed owner choice. Retire only the former
        // geometry request, carrying the original producer barrier forward.
        let sameChoice = if (sourceCoordinatesAreBytes && ownerHandoff.current().isSome() &&
            selectionRestore.pending().isSome()) {
            let handoff = ownerHandoff.current().getOrThrow()
            let prior = selectionRestore.pending().getOrThrow()
            handoff.requestId == prior.id && session.selectionTicketMatches(prior.semantic) &&
                handoff.matchesRequestedChoice(ticket.semantic, sourceAnchor16, sourceFocus16)
        } else { false }
        let sameCaretChoice = sourceCoordinatesAreBytes &&
            this.pendingCaretSourceChoiceMatches(ticket, sourceAnchor16, sourceFocus16)
        let frozenChoice = if (sameCaretChoice) {
            selectionRestore.pending().getOrThrow().frozenSourceChoice
        } else { session.sourceSelectionSnapshot() }
        let presentationRestore: ?CjguiPointerPresentationCommit = if (sourceCoordinatesAreBytes) {
            composition.pointerPresentationRestoreFor(ticket, frozenChoice, sourceAnchor16, sourceFocus16)
        } else { None }
        let pointerDispatch = pointerInput.freezeMacTextRestoreDispatch(pointerContext(), ticket, frozenChoice,
            sourceAnchor16, sourceFocus16, sourceCoordinatesAreBytes)
        let preservedPointerIdentity = match (pointerDispatch) {
            case Some(value) => value.nativeIdentity
            case None => 0u64
        }
        let priorId = this.pendingSelectionRestoreId()
        if (!this.supersedePendingSelectionRestore(preserveOwnerHandoff: sameChoice,
            preserveCaretInput: sameCaretChoice || retainedCaret, preservePointerIdentity: preservedPointerIdentity,
            preservePresentationCommit: presentationRestore.isSome())) {
            this.recordCandidateLifecycle("selection_restore_admission", "predecessor_settlement", failure: true)
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REFUSED reason=predecessor_settlement " +
                "node=${ticket.nodeId} request=${priorId}")
            return -1
        }
        let restoreId = selectionRestore.allocateRequestId()
        selectionRestore.start(CjguiPendingSelectionRestore(restoreId,
            ticket.bindingEpoch, ticket.semantic, ticket.nodeId, ticket.resourceId, ticket.nodeKind,
            ticket.value, proxyStart16, proxyEnd16, sourceAnchor16, sourceFocus16, true, publish,
            sourceCoordinatesAreBytes: sourceCoordinatesAreBytes,
            targetCaptureRevision: this.pointerCaptureVersionFor(nativeInputScene.nodeForId(ticket.nodeId)),
            proxyOnlyPaint: proxyOnlyPaint, frozenSourceChoice: frozenChoice, foregroundOnly: foregroundOnly,
            pointerDispatch: pointerDispatch, caretInputSequence: if ((caretInput.isDispatching() || caretInput.editApplied() || retainedCaret) && caretInput.prefix().isSome()) {
                caretInput.prefix().getOrThrow().sequence
            } else { 0u64 }))
        if (let Some(commit) <- presentationRestore) {
            composition.bindPointerPresentationRestore(commit, restoreId, ticket)
            // An already published install must carry this same request id.
            if (let Some(current) <- this.installedSelectionCompletion()) {
                composition.completePointerPresentationRestore(current)
            }
        }
        if (completesInlineDismissal && sourceCoordinatesAreBytes) {
            modalReturns.bindClosedInlineRestore(ticket, sourceAnchor16, sourceFocus16, installedSourceFacts(),
                selectionRestore.latestRequestId())
        }
        if ((caretInput.isDispatching() || caretInput.editApplied() || retainedCaret) && caretInput.prefix().isSome()) {
            caretInput.associateRestore(selectionRestore.latestRequestId())
        }
        if (sameCaretChoice) {
            cjguiTraceCaretInputSettlement("CJGUI_SEL_RESTORE_REMAP before=${priorId} " +
                "after=${selectionRestore.latestRequestId()} sequence=${caretInput.prefix().getOrThrow().sequence} " +
                "owner_reapplied=false source=${sourceAnchor16}:${sourceFocus16}")
        }
        ownerHandoff.associateRestore(ticket.semantic, selectionRestore.latestRequestId())
        getStdOut().writeln("CJGUI_SEL_RESTORE_REQ id=${selectionRestore.latestRequestId()} epoch=${ticket.bindingEpoch} node=${ticket.nodeId} sel=${proxyStart16}:${proxyEnd16} mapped=true")
        getStdOut().flush()
        this.armSourceSelectionInstallGate()
        return selectionRestore.latestRequestId()
    }

    private func armSourceSelectionInstallGate(): Unit {
        if (ownerTurnBudget.isNone() &&
            !(internalRendererSourceRangeSupported() && textRangeEditDeltaDeliveryEnabled)) { return }
        if (let Some(request) <- selectionRestore.pending()) {
            if ((!request.commitSourceSelection && request.nodeId == ownedTextSessionNodeId &&
                request.resourceId == ownedTextSessionResourceId &&
                request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) || ownerHandoff.current().isSome()) {
                let _ = unsafe { cjgui_internal_renderer_set_source_install_gate(sessionToken,
                    request.bindingEpoch, UInt64(request.id), 1u8) }
            }
        }
    }

    public func requestOwnedSelectionRestore(): Bool {
        return this.enqueueOwnedSelectionRestore(false) >= 0
    }

    /// Experimental normal-opening intent. It records the owner's exact
    /// selection ticket before the first scene exists; the common restore pump
    /// waits for a matching accepted node and an already-active, visible window.
    /// It never activates the application or fabricates an installation receipt.
    public func requestInitialOwnedTextFocusRestore(): Bool {
        if (initialTextFocusIntentIssued) { return initialTextFocusIntentTicket.isSome() }
        let session = match (ownedTextSession) { case Some(s) => s; case None => return false }
        if (!session.isBound()) { return false }
        initialTextFocusIntentIssued = true
        let ticket = session.freezeSelectionTicket()
        initialTextFocusIntentTicket = Some(ticket)
        initialTextFocusRestoreId = -1
        getStdOut().writeln("CJGUI_FIRST_FOCUS_INTENT phase=retained before_scene=true")
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
            println("CJGUI_FIRST_FOCUS_TICKET phase=frozen context=${ticket.contextEpoch} mirror=${ticket.mirrorRevision} " +
                "content=${ticket.contentVersion} source=${ticket.sourceVersion} selection=${ticket.selectionRevision}")
        }
        getStdOut().flush()
        return true
    }

    private func enqueueOwnedSelectionRestore(preserveInitialIntent: Bool, traceOrigin!: String = "owned_public"): Int64 {
        let session = match (ownedTextSession) { case Some(s) => s; case None => return -1 }
        if (!session.isBound() || session.hasComposition() || session.awaitingCalibration()) { return -1 }
        // A session that still mirrors an older owner version cannot sign a
        // restore for the current scene. Only the accepted-scene refresh may
        // adopt newer bytes; until then this is a named failure, not a pass.
        let snapshot = session.mirrorSnapshot()
        if (!snapshot.prepared || snapshot.contentVersion != snapshot.sourceVersion) { return -1 }
        // Pull the owner's current source choice before checking its bounded
        // projection. The coordinate proof remains required for this mirror.
        let (a, b) = session.selection16()
        if (!session.selectionCoordinatesMatchMirror()) { return -1 }
        return this.requestTextSelectionRestoreInternal(ownedTextSessionNodeId, ownedTextSessionResourceId,
            ownedTextSessionNodeKind, session.mirrorText(), a, b,
            preserveInitialIntent: preserveInitialIntent, traceOrigin: traceOrigin)
    }

    private func initialTextFocusWindowIsEligible(): Bool {
        if (let Some(state) <- testInitialTextFocusWindowState) {
            return state[0] && state[1] && state[2] && state[3] && !state[4]
        }
        let number = this.windowNumber()
        if (number <= 0 || !CjguiComposableUiPlatformFacts.windowVisible(number) ||
            CjguiComposableUiPlatformFacts.windowMinimized(number)) { return false }
        let activation = match (this.windowActivationState()) { case Some(value) => value; case None => return false }
        return activation[0] && activation[1] && activation[2]
    }

    private func clearInitialTextFocusIntent(): Unit {
        initialTextFocusIntentTicket = None
        initialTextFocusRestoreId = -1
    }

    private func pumpInitialTextFocusIntent(): Unit {
        if (initialTextFocusIntentTicket.isNone() || initialTextFocusRestoreId >= 0 ||
            !isWindowOpen || this.closeStopsNewOwnerWork()) { return }
        let ticket = initialTextFocusIntentTicket.getOrThrow()
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => this.clearInitialTextFocusIntent(); return
        }
        let _ = session.refreshMirror()
        if (!session.isBound() || !session.selectionTicketMatches(ticket)) {
            if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
                let current = session.freezeSelectionTicket()
                println("CJGUI_FIRST_FOCUS_TICKET phase=retired context=${ticket.contextEpoch}:${current.contextEpoch} " +
                    "mirror=${ticket.mirrorRevision}:${current.mirrorRevision} " +
                    "content=${ticket.contentVersion}:${current.contentVersion} " +
                    "source=${ticket.sourceVersion}:${current.sourceVersion} " +
                    "selection=${ticket.selectionRevision}:${current.selectionRevision}")
            }
            this.clearInitialTextFocusIntent()
            return
        }
        if (focusedNodeId > 0 && (focusedNodeId != ownedTextSessionNodeId ||
            focusedResourceId != ownedTextSessionResourceId || focusedNodeKind != ownedTextSessionNodeKind)) {
            this.clearInitialTextFocusIntent()
            return
        }
        if (nativeInputScene.version <= 0 || !this.initialTextFocusWindowIsEligible()) { return }
        let node = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        if (node.nodeId != ownedTextSessionNodeId || node.resourceId != ownedTextSessionResourceId ||
            node.nodeKind != ownedTextSessionNodeKind || node.value != session.mirrorText() ||
            !session.selectionCoordinatesMatchMirror()) { return }
        let requestId = this.enqueueOwnedSelectionRestore(true)
        if (requestId >= 0) {
            initialTextFocusRestoreId = requestId
            getStdOut().writeln("CJGUI_FIRST_FOCUS_INTENT phase=restore_queued id=${requestId} scene=${nativeInputScene.version}")
            getStdOut().flush()
        }
    }

    func testSetInitialTextFocusWindowState(key: Bool, isMainWindow: Bool, appActive: Bool,
        visible: Bool, minimized: Bool): Unit {
        testInitialTextFocusWindowState = Some((key, isMainWindow, appActive, visible, minimized))
    }

    func testInitialTextFocusIntentPending(): Bool {
        return initialTextFocusIntentTicket.isSome()
    }

    /// The id of the restore request the window currently holds, or -1 when none is pending.
    ///
    /// `requestOwnedSelectionRestore` reports only success, but a consumer that must publish its own
    /// state AFTER the install needs the id to ask `selectionRestoreState`. Without it the source-surface
    /// restore is fire-and-forget: the product kept the transfer of the surface it left, and the next
    /// keystroke's proof named the new surface, so owner authorization refused it by name.
    public func pendingSelectionRestoreId(): Int64 {
        return match (selectionRestore.pending()) {
            case Some(request) => request.id
            case None => -1
        }
    }

    /// Retire one pending restore after a consumer observes a newer author
    /// focus choice. The request id prevents cancelling another focus move.
    public func cancelSelectionRestoreForAuthorFocus(requestId: Int64): Bool {
        if (requestId < 0 || this.pendingSelectionRestoreId() != requestId) { return false }
        this.finishSelectionRestore(requestId, "human_selection_superseded")
        return this.pendingSelectionRestoreId() != requestId
    }

    /// Experimental observation of the last actual installed selection. The
    /// value expires with owner selection/version, binding or close; reading it
    /// cannot revive a ticket or authorize input. Notification runs synchronously
    /// at the common commit, before another captured input can be dequeued.
    public func installedSelectionCompletion(): ?CjguiInstalledSelectionCompletion {
        if (!isWindowOpen || this.closeStopsNewOwnerWork()) { return None }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return None }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value; case None => return None
        }
        let completion = selectionCompletionPublication.current(selected, session.freezeSelectionTicket(),
            textSessionBindingEpoch, sessionToken)
        if (let Some(value) <- completion) {
            if (this.acceptedSelectionTransferId(value.targetNodeId, value.targetResourceId) != value.transferId) {
                selectionCompletionPublication.clear()
                return None
            }
        }
        return completion
    }

    private func recordInstalledSelectionCompletion(requestId: Int64, session: CjguiTextSession):
        ?CjguiInstalledSelectionCompletion {
        let context = match (textSelectionTransfer.active()) {
            case Some(value) => value; case None => return None
        }
        if (!context.active) { return None }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value; case None => return None
        }
        let semantic = session.freezeSelectionTicket()
        let completed = CjguiInstalledSelectionCompletion(requestId, sessionToken, selected, semantic,
            context.candidate, context.receipt, context.sourceBody, context.currentTargetBody,
            sourceSemantic: context.sourceSemantic)
        if (!selectionCompletionPublication.record(completed, selected, semantic,
            textSessionBindingEpoch, sessionToken)) { return None }
        lastNativeStatus = internalRendererPublishInstalledSelectionOwner(completed)
        if (lastNativeStatus != CJGUI_INTERNAL_RENDERER_OK) {
            lastNativeFailure = "installed_owner_publication:${lastNativeStatus}"
            return None
        }
        lastPublishedOwnedSourceSelectionCompletion =
            if (completed.targetNodeId == ownedTextSessionNodeId &&
                completed.targetResourceId == ownedTextSessionResourceId &&
                completed.targetNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                ownedTextSessionNodeKind == completed.targetNodeKind) { Some(completed) } else { None }
        // Diagnostic arming consumes only this actual common completion. It
        // never requests a choice or supplies authority to the input path.
        if (preparationCorrelationEnabled && preparationCorrelationSelection &&
            !preparationCorrelationArmed && pointerInput.activeTextCapture().isSome() &&
            selected.anchorByte != selected.focusByte) {
            preparationCorrelationArmed = true
            preparationCorrelationTransfer = completed.transferId
            preparationCorrelationTarget = completed.targetNodeId
            recordPreparationCorrelation("selection:${completed.transferId}",
                "turn=${ownerTraceTurnIdentity()} phase=selection_installed transfer=${completed.transferId} " +
                    "owner_version=${selected.version} owner_revision=${selected.revision} " +
                    "source=${selected.anchorByte}:${selected.focusByte} target=${completed.targetNodeId} " +
                    "scene=${completed.targetSceneVersion} binding=${completed.targetBindingEpoch}")
        }
        this.recordInstalledScrollOriginSource(session, completed.targetNodeId)
        ownerSelectionInstallationSeen = true
        if (completed.targetNodeId == ownedTextSessionNodeId &&
            completed.targetResourceId == ownedTextSessionResourceId &&
            completed.targetNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
            ownedTextSessionNodeKind == completed.targetNodeKind && session.needsNativeSelectionRestore()) {
            let mirror = session.mirrorSnapshot()
            if (mirror.prepared && mirror.contentVersion == selected.version && mirror.sourceVersion == selected.version &&
                mirror.contextEpoch == completed.sourceContextEpoch && mirror.text == completed.targetBody &&
                !session.confirmNativeSelectionRestored(selected.version, completed.targetSelectionStart16,
                    completed.targetSelectionEnd16)) {
                lastNativeFailure = "installed_source_selection_confirmation_failed"
                return None
            }
        }
        // Both explicit/AUTO installs and candidate successor installs expose
        // the same immutable actual receipt. Never read current geometry here.
        // Optional fixed-slot projection of the same actual completion. This
        // replaces formatted input logs in the light return-wait experiment;
        // it never requests or modifies a selection, source or native state.
        if (getVariable("CJGUI_OWNER_RETURN_SOURCE_TRACE") == Some("1")) {
            let turn = this.ownerTraceTurnIdentity()
            let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
                UInt64(selected.version), completed.rendererSessionGeneration, 465u32, UInt64(completed.targetSceneVersion))
            let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
                UInt64(selected.anchorByte), completed.rendererSessionGeneration, 466u32, UInt64(completed.targetSceneVersion))
            let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
                UInt64(selected.focusByte), completed.rendererSessionGeneration, 467u32, UInt64(completed.targetSceneVersion))
        }
        if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
            getStdOut().writeln("CJGUI_SELECTION_OWNER_RECEIPT mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                "session=${completed.windowSession} renderer_session=${completed.rendererSessionGeneration} window_instance=${completed.windowInstanceToken} " +
                "transfer=${completed.transferId} session_epoch=${selected.sessionEpoch} owner_version=${selected.version} owner_revision=${selected.revision} " +
                "source_anchor=${selected.anchorByte} source_focus=${selected.focusByte} context_epoch=${completed.sourceContextEpoch} " +
                "scene=${completed.targetSceneVersion} projection=${completed.targetProjectionVersion} binding=${completed.targetBindingEpoch} " +
                "node=${completed.targetNodeId} resource=${completed.targetResourceId} kind=${completed.targetNodeKind} " +
                "proxy_generation=${completed.targetProxyGeneration} native_selection_revision=${completed.targetSelectionRevision} " +
                "proxy_start16=${completed.targetSelectionStart16} proxy_end16=${completed.targetSelectionEnd16}")
        }
        if (let Some(original) <- context.pointerDispatch) {
            if (original.nativeIdentity != 0u64) {
                let pointerStatus = internalRendererCompletePointerSelectionDispatch(original.nativeIdentity,
                    completed, if (original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) { 1u8 } else { 0u8 })
                if (pointerStatus == CJGUI_INTERNAL_RENDERER_OK) {
                    pointerInput.completeDispatch(original.nativeIdentity)
                } else {
                    lastNativeFailure = "pointer_completion:${pointerStatus}"
                    let _ = internalRendererRefusePointerSelectionDispatch(sessionToken, original.nativeIdentity)
                }
            }
        }
        pointerInput.rememberMacTextPointerSelection(pointerContext(), context.pointerDispatch, completed)
        return Some(completed)
    }

    private func notifyInstalledSelectionCompletion(completed: ?CjguiInstalledSelectionCompletion): Unit {
        let value = match (completed) { case Some(result) => result; case None => return }
        // The existing product publication can change the choice. Revalidate
        // before notifying, so a late completion cannot overwrite that authority.
        let current = this.installedSelectionCompletion()
        if (current.isNone() || current.getOrThrow().transferId != value.transferId ||
            current.getOrThrow().targetProxyGeneration != value.targetProxyGeneration) { return }
        if (let Some(reading) <- detachedSourceReading) {
            if (reading.transfer != value.transferId) { this.clearDetachedSourceReading() }
        }
        if (let Some(provider) <- (controller as CjguiComposableUiSelectionCompletionProvider)) {
            provider.selectionInstallationCompleted(value)
        }
        if (this.selectionCompletionStillCurrent(value)) { composition.completePointerPresentationRestore(value) }
    }

    public func selectionRestoreState(requestId: Int64): String {
        return selectionRestore.state(requestId)
    }

    /// Deliver complete records to the actual consumer, then acknowledge removal.
    /// The historical method name remains compatible; logging alone never ACKs.
    public func drainSourceInstallRecoveryLog(): Int64 {
        if (!internalRendererWindowsSourceSettlementSupported()) { return 0 }
        let receiver = match (controller as CjguiComposableUiSourceRecoveryProvider) {
            case Some(value) => value
            case None => return 0
        }
        var accepted: Int64 = 0
        while (accepted < 64) {
            let (status, pending) = internalRendererPeekSourceInstallRecovery(sessionToken)
            if (status != CJGUI_INTERNAL_RENDERER_OK || pending.isNone()) { break }
            let record = pending.getOrThrow()
            try {
                if (!receiver.receiveSourceInstallRecovery(record)) { break }
            } catch (error: Exception) { break }
            if (internalRendererAckSourceInstallRecovery(sessionToken, record.recordId) !=
                CJGUI_INTERNAL_RENDERER_OK) { break }
            accepted += 1
        }
        return accepted
    }

    private func sourceInstallRecoverySettled(): Bool {
        let _ = this.drainSourceInstallRecoveryLog()
        let (status, pending) = internalRendererPeekSourceInstallRecovery(sessionToken)
        return status == CJGUI_INTERNAL_RENDERER_OK && pending.isNone()
    }

    private func finishInlineDismissalReturnFromReceipt(value: CjguiInstalledSelectionCompletion,
        commandDeclarationsReady: Bool): Unit {
        modalReturns.finishInlineRestore(value, commandDeclarationsReady, sessionToken,
            { completion => this.selectionCompletionStillCurrent(completion) }, { stage, detail => this.traceModalReturn(stage, detail) })
    }

    private func finishSelectionRestore(id: Int64, reason: String, preserveOwnerHandoff!: Bool = false,
        preserveCaretInput!: Bool = false, preservePointerIdentity!: UInt64 = 0u64,
        preservePresentationCommit!: Bool = false): Unit {
        if (modalReturns.traceEnabled() && (id == modalReturns.restoreId() || layerFocus.modalLayerId().size > 0)) {
            this.traceModalReturn("restore_ticket_finished", "request=${id} reason=${reason}")
        }
        this.traceSelectionRestoreRequest("finish", reason, -1, -1, -1, id, if (preserveOwnerHandoff) { 1 } else { 0 })
        if (!preserveOwnerHandoff && reason != "installed" && ownerHandoff.current().isSome() &&
            ownerHandoff.current().getOrThrow().requestId == id) {
            this.retireOwnerSelectionHandoff("restore:${reason}")
        }
        if (let Some(request) <- selectionRestore.pending()) {
            if (request.id == id) {
                if (reason != "installed") {
                    if (let Some(original) <- request.pointerDispatch) {
                        if ((original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE &&
                                original.nativeIdentity != 0u64 && original.nativeIdentity != preservePointerIdentity) ||
                            (original.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE &&
                                reason != "superseded" && reason != "human_selection_superseded")) {
                            let _ = internalRendererRefusePointerSelectionDispatch(sessionToken, original.nativeIdentity)
                        }
                    }
                }
                if (selectionRestore.transferId() != 0u64) {
                    if (reason != "installed" &&
                        !this.finishSelectionTransferAbort(selectionRestore.transferId())) {
                        this.traceSelectionRestoreWait(id, "resource_retirement_retained")
                        return
                    }
                    selectionRestore.clearTransfer()
                    textSelectionTransfer.clearPrepared()
                }
                if (let Some(budget) <- ownerTurnBudget) {
                    budget.releasePreparedOwner(sessionToken + 0x8000000000000000u64)
                }
                if (!selectionRestore.settleNativeRequest(sessionToken, request, reason,
                    { => this.drainSourceInstallRecoveryLog() }, { => this.sourceInstallRecoverySettled() })) { return }
                selectionRestore.removeSettledRequest()
            }
        }
        selectionRestore.recordTerminal(id, reason)
        if (!preservePresentationCommit) { composition.finishPointerPresentationRestore(id) }
        modalReturns.selectionRestoreSettled(id, reason, sessionToken, selectionRestore)
        if (initialTextFocusRestoreId == id) { this.clearInitialTextFocusIntent() }
        let originalSequence = match (caretInput.prefix()) { case Some(v) => v.sequence; case None => 0u64 }
        // The publication may have retained this exact B's confirmation. Leave
        // that ACK and FIFO retirement together in the existing retry entry.
        if (caretInput.restoreRequestId() == id && !preserveCaretInput &&
            !this.visualInputIntentConfirmationPending(originalSequence)) {
            if (!this.finishMacCaretInput(if (reason == "installed") {
                1u32
            } else {
                3u32
            })) {
                let sequence = match (caretInput.prefix()) { case Some(v) => v.sequence; case None => 0u64 }
                let completed = this.installedSelectionCompletion()
                let ticket: ?CjguiAcceptedSelectionTicket = if (completed.isSome()) {
                    this.freezeAcceptedSelection(completed.getOrThrow().targetNodeId)
                } else { None }
                let pendingAck = reason == "installed" && ticket.isSome() &&
                    this.holdVisualInputConfirmation(sequence, ticket.getOrThrow(), -1.0)
                if (!pendingAck) { let _ = this.finishMacCaretInput(3u32) }
            }
        }
        // A previous candidate may have retained this carrier while native
        // acknowledgement/recovery was unresolved. Retire only its matching
        // identity after that exact request actually reaches this terminal.
        if (modalReturns.outcome() != "pending") {
            if (let Some(intent) <- modalReturns.carrier()) {
                if (intent.request == id) { this.retireTerminalModalReturnCarrier(intent) }
            }
        }
        getStdOut().writeln("CJGUI_SEL_RESTORE_END id=${id} reason=${reason}")
        getStdOut().flush()
    }

    /// The host drives this after draining events and at accepted boundaries.
    /// Focus is part of installation, never inferred from the cached triple.
    private func traceSelectionRestoreWait(id: Int64, reason: String): Unit {
        let enabled = match (getVariable("CJGUI_TRACE_IME_PUMP")) {
            case Some(value) => value == "1"
            case None => false
        }
        if (enabled) {
            getStdOut().writeln("CJGUI_SEL_RESTORE_WAIT id=${id} attempts=${selectionRestore.attemptCount()} scene=${nativeInputScene.version} reason=${reason} native_status=${lastNativeStatus}")
            getStdOut().flush()
        }
    }
    private var selectionRestoreGateTrace = ""
    private var selectionRestoreGateTraceCount: Int64 = 0

    private func traceSelectionRestoreGate(reason: String): Unit {
        if (getVariable("CJGUI_TRACE_RESTORE_DEFER") != Some("1") || selectionRestoreGateTraceCount >= 48) { return }
        if (let Some(request) <- selectionRestore.pending()) {
            let key = "${request.id}:${reason}"
            if (key == selectionRestoreGateTrace) { return }
            selectionRestoreGateTrace = key
            selectionRestoreGateTraceCount++
            let remaining = if (let Some(budget) <- ownerTurnBudget) { budget.remainingMicroseconds() } else { -1 }
            println("CJGUI_SELECTION_RESTORE_GATE id=${request.id} reason=${reason} scene=${nativeInputScene.version} " +
                "budget_us=${remaining} transfer=${selectionRestore.transferId()}")
        }
    }

    private func associateInlineSelectionRestore(request: Int64, transfer: UInt64): Bool {
        return modalReturns.associateInlineRestore(request, transfer, sessionToken)
    }

    public func pumpPendingSelectionRestore(): Unit {
        this.validateOwnerSelectionHandoff()
        let phaseStarted = this.ownerPhaseStarted()
        try {
        if (textSelectionTransfer.installInProgress() || this.closeStopsNewOwnerWork()) {
            this.traceSelectionRestoreGate("selection_commit_or_close"); return
        }
        // A prefix may already be checked out of the native pump. Keep its
        // binding until the original activation or cancellation runs here.
        if (this.activationPrefixPending()) { this.traceSelectionRestoreGate("activation_prefix"); return }
        if (let Some(returning) <- modalReturns.inlineRestore()) {
            if (returning.closedScene >= 0 && (!this.inlineDismissalSourceCurrent(returning) ||
                nativeInputScene.version != returning.closedScene)) {
                this.retireInlineDismissalReturn(returning, "inline_owned_return_source_changed")
            }
        }
        if (let Some(lease) <- pressLease) {
            if (lease.valid && this.pressLeaseIsContinuous(lease)) {
                this.traceSelectionRestoreGate("press_lease"); return
            }
        }
        this.pumpInitialTextFocusIntent()
        let request = match (selectionRestore.pending()) { case Some(r) => r; case None => return }
        let session = match (ownedTextSession) {
            case Some(s) => s
            case None => this.finishSelectionRestore(request.id, "binding_changed"); return
        }
        if (request.bindingEpoch != textSessionBindingEpoch || !session.selectionTicketMatches(request.semantic)) {
            this.finishSelectionRestore(request.id, "identity_superseded")
            return
        }
        let isInitialTextFocus = initialTextFocusRestoreId == request.id
        if (isInitialTextFocus) {
            if (focusedNodeId > 0 && (focusedNodeId != ownedTextSessionNodeId ||
                focusedResourceId != ownedTextSessionResourceId || focusedNodeKind != ownedTextSessionNodeKind)) {
                this.finishSelectionRestore(request.id, "human_selection_superseded")
                return
            }
            if (!this.initialTextFocusWindowIsEligible()) { this.traceSelectionRestoreGate("initial_window"); return }
        }
        if (request.foregroundOnly) {
            if (focusedNodeId > 0 && (focusedNodeId != request.nodeId ||
                focusedResourceId != request.resourceId || focusedNodeKind != request.nodeKind)) {
                this.finishSelectionRestore(request.id, "human_selection_superseded")
                return
            }
            if (!this.initialTextFocusWindowIsEligible()) { this.traceSelectionRestoreGate("foreground_window"); return }
        }
        let node = nativeInputScene.nodeForId(request.nodeId)
        if (node.nodeId != request.nodeId || node.resourceId != request.resourceId ||
            node.nodeKind != request.nodeKind || node.value != request.value) {
            this.traceProjectionGate("restore_wait_body")
            if (request.commitSourceSelection) {
                this.traceSelectionRestoreRequest("mapping", "accepted_node_changed", node.nodeId, node.resourceId,
                    node.nodeKind, Int64(request.value.size), Int64(node.value.size))
                this.finishSelectionRestore(request.id, "source_mapping_superseded")
            }
            return
        }
        // Equal text does not prove an equal source range. Reuse the existing
        // capture revision, whose consumer contract includes the accepted map,
        // before allowing this already admitted request onto a newer scene.
        if (request.commitSourceSelection) {
            let currentCaptureRevision = this.pointerCaptureVersionFor(node)
            if (currentCaptureRevision != request.targetCaptureRevision) {
                this.traceSelectionRestoreRequest("mapping", "capture_revision_changed", node.nodeId, node.resourceId,
                    node.nodeKind, request.targetCaptureRevision, currentCaptureRevision)
                this.finishSelectionRestore(request.id, "source_mapping_superseded")
                return
            }
        }
        if (selectionRestore.waitsForViewport(request.id) && selectionRestore.transferId() == 0u64) {
            let viewport = internalRendererComposableViewport(sessionToken)
            if (viewport.status != CJGUI_INTERNAL_RENDERER_OK || viewport.resizeVersion != lastViewportResizeVersion) {
                this.traceSelectionRestoreGate("accepted_viewport"); return
            }
            selectionRestore.clearViewportRetry()
        }
        // An owned-source restore can follow Undo or a public selection while
        // native still owns a presentation proxy. It needs the same A -> B
        // decision as a pointer choice; legacy arm requires B already active.
        // The frozen owner ticket, not this request's local proxy intersection,
        // supplies the directed global source range. This settles selection
        // and input ownership only; it never replays the accepted body edit.
        let ownerSelection = session.sourceSelectionSnapshot()
        if (selectionRestore.advanceMapped(request, session, ownerSelection, installedSourceFacts(), ownerTurnBudget, caretInput,
            textSelectionTransfer, { => nativeInputScene.version }, { => textSessionBindingEpoch },
            { => (lastNativeStatus, lastNativeFailure) }, { ticket => this.acceptedSelectionTicketMatches(ticket) },
            { => this.ownerBudgetAdmits(8000, "selection_install") }, { => this.traceSelectionRestoreGate("selection_budget") },
            { reason => this.traceSelectionRestoreWait(request.id, reason) }, { reason => this.finishSelectionRestore(request.id, reason) },
            { ticket, anchor, focus => pointerInput.withSelectionRestorePointer(request.pointerDispatch,
                { => this.prepareSelectionTransferFromInstalledSource(ticket, anchor, focus) }) },
            { ticket, anchor, focus, sourceBytes, transfer => pointerInput.withSelectionRestorePointer(request.pointerDispatch, { =>
                if (sourceBytes) {
                    this.commitAcceptedSourceSelectionAttempt(ticket, anchor, focus, request.anchor16, request.focus16,
                        request.publish, selectionTransferId: transfer, restoreRequestId: request.id,
                        proxyOnlyPaint: request.proxyOnlyPaint)
                } else {
                    this.commitAcceptedSelectionAttempt(ticket, request.sourceAnchor16, request.sourceFocus16,
                        request.anchor16, request.focus16, request.publish, selectionTransferId: transfer,
                        restoreRequestId: request.id, proxyOnlyPaint: request.proxyOnlyPaint)
                }
            }) }, { transfer => this.associateInlineSelectionRestore(request.id, transfer) }, { sequence =>
                let _ = this.settleVisualInputIntent(sequence, CjguiVisualInputIntentOutcome.Aborted)
                let _ = this.collectCaretInputRecovery()
            }, { selectionStart, selectionEnd =>
                this.registerInstalledRangeForNativeFocus(node, acceptedSourceSelection: true,
                    selectionStart16: selectionStart, selectionEnd16: selectionEnd, traceOrigin: "restore_success")
            })) { return }
        selectionRestore.observeAttemptScene(nativeInputScene.version)
        if (selectionRestore.attemptLimitReached()) {
            // 与 owned-source 路径一致：预算耗尽不静默停车。具名终结一次，
            // 结算分支按 native 真值决定保留（门仍持留）或清除（门已无本请求），
            // 不在预算上清仍被持留的共享 pending。
            this.finishSelectionRestore(request.id, "attempt_limit_exhausted")
            return
        }
        // Deferral keeps the request, semantic ticket and attempts unchanged.
        if (!this.ownerBudgetAdmits(8000, "selection_install")) { return }
        // This path installs an ordinary source-range basis. Cross-selection
        // transfer support is a separate capability; Windows also needs this
        // receipt after IME/Undo/public writes replace the owner version.
        let carriesInstalledSource = internalRendererSourceRangeSupported() && textRangeEditDeltaDeliveryEnabled &&
            request.nodeId == ownedTextSessionNodeId && request.resourceId == ownedTextSessionResourceId &&
            request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        // A ranged source restore needs the actual installation receipt even
        // when its caller has not attached a shared owner budget. Keep the
        // same ticket on the prepared-proxy path; the legacy focus-then-arm
        // path cannot establish this candidate's input provenance.
        let sourceInstall = (ownerTurnBudget.isSome() || carriesInstalledSource) && request.nodeId == ownedTextSessionNodeId &&
            request.resourceId == ownedTextSessionResourceId &&
            request.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && request.value.size <= 65536
        if (sourceInstall && revealAcceptedNodeIfNeeded(request.nodeId)) {
            this.requestRefresh()
            return
        }
        cancelPreparedCandidate("selection_install")
        selectionRestore.recordAttempt()
        if (!sourceInstall && !this.focusAcceptedNodeById(request.nodeId)) {
            this.traceSelectionRestoreWait(request.id, "focus:${lastNativeFailure}")
            return
        }
        if (request.bindingEpoch != textSessionBindingEpoch || !session.selectionTicketMatches(request.semantic)) {
            this.finishSelectionRestore(request.id, "identity_superseded")
            return
        }
        let installScene = nativeInputScene.version
        let ordinaryPaintNative = CjguiSelectionPaintNativeRestoreBox()
        var sourceBasis: ?CjguiInstalledRangeBasis = None
        if (carriesInstalledSource) {
            sourceBasis = installedSource.basisForRestore(sessionToken, session, request.id, installScene,
                instanceToken, textSessionBindingEpoch)
            let basis = match (sourceBasis) {
                case Some(b) => b
                case None => this.traceSelectionRestoreWait(request.id, "source_basis_unavailable"); return
            }
            if (basis.text != request.value) {
                this.traceSelectionRestoreWait(request.id, "source_basis_text_changed")
                return
            }
            let armed = internalRendererArmInstalledRange(sessionToken, basis,
                UInt64(installScene), UInt64(request.nodeId), request.resourceId)
            if (armed != CJGUI_INTERNAL_RENDERER_OK) {
                this.traceSelectionRestoreWait(request.id, "source_basis_arm:${armed}")
                return
            }
        }
        let install = { =>
            if (request.bindingEpoch != textSessionBindingEpoch ||
                !session.selectionTicketMatches(request.semantic)) { return false }
            let installStarted = this.ownerPhaseStarted()
            let result = if (sourceInstall) {
                let sharedDeadline = match (ownerTurnBudget) {
                    case Some(budget) => budget.deadlineNs()
                    case None => 0u64
                }
                let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
                // No active shared turn still gets a bounded preparation
                // unit, rather than deadline=0's synchronous legacy tail.
                let deadline = if (sharedDeadline != 0u64) { sharedDeadline } else {
                    if (now <= UInt64.Max - 8000000u64) { now + 8000000u64 } else { UInt64.Max }
                }
                internalRendererInstallOwnedSourceSelection(sessionToken, request.nodeId, request.resourceId,
                    installScene, request.bindingEpoch, request.id, deadline,
                    request.value, request.anchor16, request.focus16)
            } else {
                let legacy = internalRendererRestoreComposableSelectionForPaint(sessionToken, request.nodeId, request.resourceId,
                    request.nodeKind, installScene, request.value, request.anchor16, request.focus16,
                    request.bindingEpoch, request.id)
                ordinaryPaintNative.value = legacy[3]
                (legacy[0], legacy[1], legacy[2], false)
            }
            this.traceOwnerPhase("selection_native_install", installStarted)
            if (result[3]) {
                if (let Some(budget) <- ownerTurnBudget) {
                    let _ = budget.retainPreparedOwner(sessionToken + 0x8000000000000000u64)
                }
                selectionRestore.deferAttempt()
                this.traceSelectionRestoreWait(request.id, "owner_budget_deferred")
                return false
            }
            if (result[0] != CJGUI_INTERNAL_RENDERER_OK) {
                this.traceSelectionRestoreWait(request.id, "selection_install:${result[0]}")
            }
            return result[0] == CJGUI_INTERNAL_RENDERER_OK && result[1] == request.anchor16 &&
                result[2] == request.focus16 && request.bindingEpoch == textSessionBindingEpoch &&
                session.selectionTicketMatches(request.semantic) &&
                this.stageSelectionSurface(request.nodeId, request.resourceId, request.nodeKind)
        }
        textSelectionTransfer.beginInstall()
        let installed = if (request.commitSourceSelection) {
            if (request.sourceCoordinatesAreBytes) {
                session.commitSourceSelectionInMirrorTicket(request.semantic,
                    request.sourceAnchor16, request.sourceFocus16, install)
            } else {
                session.commitSelectionTicket(request.semantic, request.sourceAnchor16, request.sourceFocus16, install)
            }
        } else { install() }
        if (!installed) {
            let _ = this.declareOwnedTextSession()
            textSelectionTransfer.endInstall()
            return
        }
        if (let Some(basis) <- sourceBasis) {
            if (!this.finishInstalledRangeBasis(session, basis, installScene, request.nodeId, request.resourceId)) {
                internalRendererCancelInstalledRange(sessionToken, basis.nonce)
                installedSource.discardRestoreBasis()
                textSelectionTransfer.endInstall()
                this.traceSelectionRestoreWait(request.id, "installed_source_receipt_stale")
                return
            }
            installedSource.clearRestoreCandidate()
        }
        if (!request.commitSourceSelection && session.needsNativeSelectionRestore() &&
            !session.confirmNativeSelectionRestored(request.semantic.contentVersion,
                if (request.sourceAnchor16 < request.sourceFocus16) { request.sourceAnchor16 } else { request.sourceFocus16 },
                if (request.sourceAnchor16 > request.sourceFocus16) { request.sourceAnchor16 } else { request.sourceFocus16 })) {
            this.traceSelectionRestoreWait(request.id, "session_confirm:${session.lastRejectReason()}")
            let _ = this.declareOwnedTextSession()
            textSelectionTransfer.endInstall()
            return
        }
        let publishStarted = this.ownerPhaseStarted()
        if (sourceInstall) {
            this.recordProjectedFocus(node, rememberBookmark: false,
                installedRange: Some((request.anchor16, request.focus16)))
            if (request.bindingEpoch != textSessionBindingEpoch) {
                textSelectionTransfer.endInstall()
                this.finishSelectionRestore(request.id, "binding_changed")
                return
            }
        }
        this.publishSelectionSurface(request.nodeId, request.resourceId, request.nodeKind)
        if (!this.freezeOrdinaryRestoreSelectionPaint(request, session, ordinaryPaintNative.value, ownerSelection) &&
            internalRendererSupportsStagedPreviewSelectionPaint() && request.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            this.invalidateOrdinaryRestoreSelectionPaint()
        }
        let result = (Int64(CJGUI_INTERNAL_RENDERER_OK), request.anchor16, request.focus16)
        focusedSelectionStart = result[1]
        focusedSelectionEnd = result[2]
        refreshPageFocusBookmark(node)
        interactionVersion += 1
        this.invalidatePlainPositionBranch()
        request.publish()
        this.traceOwnerPhase("selection_publish", publishStarted)
        textSelectionTransfer.endInstall()
        this.restageAcceptedPreviewSelectionDecoration()
        getStdOut().writeln("CJGUI_SEL_RESTORE_DONE id=${request.id} attempts=${selectionRestore.attemptCount()} sel=${result[1]}:${result[2]}")
        getStdOut().flush()
        this.finishSelectionRestore(request.id, "installed")
        } finally {
            this.traceOwnerPhase("selection_restore", phaseStarted)
        }
    }

    /// M2（2026-09-30）：视觉左/右邻位的**共同查询核心**——会话拥有表面
    /// （`handlePlainHorizontalIntent`）与 presentation TEXT（产品片段水平移动）
    /// 共用。同一 scene 票据 + 文字票；邻位来自平台插入点几何（视觉顺序、簇
    /// 对齐），`AtBoundary` 表示邻位=原字节（已证实的可视边界，调用方接片段
    /// 邻接语义或具名拒绝）。
    public func visualHorizontalNeighborOnAcceptedLayout(nodeId: Int64, caretDisplayByte: Int64,
        left: Bool, expectedText!: String = "", caretAffinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiVisualNeighborResult {
        let node = nativeInputScene.nodeForId(nodeId)
        if (node.nodeId != nodeId || (expectedText != "" && node.value != expectedText)) {
            return CjguiVisualNeighborResult.Rejected("text_binding_stale")
        }
        let start = this.acceptedPosition(nodeId, caretDisplayByte, caretAffinity)
        if (start.status != CJGUI_INTERNAL_RENDERER_OK) {
            let reason = cjguiTextGeometryReasonForStatus(start.status)
            return if (start.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
                CjguiVisualNeighborResult.NeedPrepare(reason)
            } else { CjguiVisualNeighborResult.Rejected(reason) }
        }
        let target = cjguiQueryAcceptedPosition(sessionToken, nodeId, start.sceneVersion, 2u32,
            start.displayByte, start.affinity, start.layoutLease, start.stopId, !left, start.x, start.y)
        if (target.status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiVisualNeighborResult.Rejected(cjguiTextGeometryReasonForStatus(target.status))
        }
        if (target.atBoundary) { return CjguiVisualNeighborResult.AtBoundary }
        this.recordPositionCandidate(target)
        return CjguiVisualNeighborResult.Ready(target.displayByte, target.affinity)
    }

    /// M2（2026-09-30）：会话拥有表面（source/第二消费者）的**水平视觉**意图。
    /// 邻位来自平台插入点几何（视觉顺序、簇对齐；bidi 行内即视觉左右），同一
    /// scene 票据 + 镜像文字票，具名结果与垂直同一契约：`Ready` 移动/扩选（零
    /// 正文事务），`AtBoundary` 已证实的可视边界——镜像边缘与文档边缘具名区分
    /// （复用水平逻辑意图的拒绝词表），`NeedPrepare`/`Rejected` 保持选区零写入。
    /// 非空选区先折叠（与水平逻辑意图同一规则）。返回是否由本处理器判决。
    /// R2：会话表面最近一次位置的渲染侧分支（0=Upstream/1=Downstream/2=AUTO）。
    /// 点击/键入重置 AUTO；水平/垂直意图按结果更新——软折行边界的连续导航从
    /// 真实分支行出发，不退回 AUTO。
    private var plainCaretAffinity: UInt32 = CJGUI_TEXT_AFFINITY_AUTO

    public func handlePlainHorizontalIntent(left: Bool, shift: Bool): CjguiPlainIntentDisposition {
        let outcome = this.handlePlainPositionIntent(true, !left, shift)
        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
            let reason = match (outcome) {
                case Refused(value) => value
                case NeedPrepare(value) => value
                case NotApplicable => "not_applicable"
                case _ => "settled_or_retained"
            }
            println("CJGUI_PLAIN_HORIZONTAL left=${left} shift=${shift} reason=${reason} " +
                "node=${ownedTextSessionNodeId} scene=${nativeInputScene.version}")
        }
        return outcome
    }

    /// 纯选区普通意图（移动/扩选）后的代理推送：场景与值未变，直接按同一
    /// accepted 身份恢复代理选区；不满足恢复前提时交给既有 accepted 边界链。
    // Only a newly accepted choice in this original binding invalidates the
    // selection projection. Endpoint equality does not erase its new revision;
    // rejected/no-change intents and a different owner/mirror do not create one.
    private func plainSelectionChangedInBinding(session: CjguiTextSession,
        binding: UInt64, before: CjguiTextSelectionTicket,
        beforeSource: ?CjguiSourceSelectionSnapshot): Bool {
        if (binding != textSessionBindingEpoch || !session.isBound() ||
            session.boundNode() != ownedTextSessionNodeId) { return false }
        let after = session.freezeSelectionTicket()
        if (after.contextEpoch != before.contextEpoch || after.mirrorRevision != before.mirrorRevision ||
            after.contentVersion != before.contentVersion || after.sourceVersion != before.sourceVersion ||
            after.selectionRevision == before.selectionRevision) { return false }
        let afterSource = session.sourceSelectionSnapshot()
        return match ((beforeSource, afterSource)) {
            case (Some(a), Some(b)) =>
                a.documentId == b.documentId && a.sessionEpoch == b.sessionEpoch &&
                a.viewGeneration == b.viewGeneration && a.version == b.version &&
                a.revision == before.selectionRevision && b.revision == after.selectionRevision
            case (None, None) => true
            case _ => false
        }
    }

    private func pushOwnedPlainSelectionToProxy(session: CjguiTextSession): Unit {
        if (!session.needsNativeSelectionRestore() || session.boundNode() != ownedTextSessionNodeId ||
            focusedNodeId != ownedTextSessionNodeId || focusedResourceId != ownedTextSessionResourceId ||
            focusedNodeKind != ownedTextSessionNodeKind) {
            return
        }
        let node = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        let mirror = session.mirrorSnapshot()
        if (node.nodeId != ownedTextSessionNodeId || node.resourceId != ownedTextSessionResourceId ||
            node.nodeKind != ownedTextSessionNodeKind || node.value != mirror.text || !mirror.prepared) {
            requestRefresh()
            return
        }
        let selected = session.selection16()
        let nativeSelection = internalRendererRestoreComposableSelection(sessionToken, node.nodeId,
            node.resourceId, node.nodeKind, nativeInputScene.version, node.value,
            selected[0], selected[1])
        if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK &&
            session.confirmNativeSelectionRestored(mirror.contentVersion,
                nativeSelection[1], nativeSelection[2])) {
            focusedSelectionStart = nativeSelection[1]
            focusedSelectionEnd = nativeSelection[2]
            refreshPageFocusBookmark(node)
            interactionVersion += 1
        } else {
            requestRefresh()
        }
    }

    /// 焦点是否已实际落在 owned 输入节点（产品在模式切换后等待它再重装选区——
    /// pending 语义焦点的 makeFirstResponder 会把代理选区重置为折叠，恢复必须
    /// 在其后）。
    public func ownedInputFocusInstalled(): Bool {
        return focusedNodeId == ownedTextSessionNodeId &&
            focusedResourceId == ownedTextSessionResourceId &&
            focusedNodeKind == ownedTextSessionNodeKind
    }

    /// 无条件把会话当前选区重装到 owned 输入代理（模式切换焦点落定后由产品
    /// 调用）。与 `restoreOwnedTextSelectionNow` 的区别：不依赖会话的
    /// needsNativeSelectionRestore 标志——该标志可能在切换前已被置 false，
    /// 而代理选区在模式切换/pending 焦点 makeFirstResponder 中被平台重置为
    /// 折叠（RED：restore=true 后键入仍成插入）。带绑定身份校验；返回安装
    /// 是否成功且与请求一致。
    public func reinstallOwnedSelectionToProxyNow(): Bool {
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => return false
        }
        if (!session.isBound() || session.boundNode() != ownedTextSessionNodeId ||
            focusedNodeId != ownedTextSessionNodeId || focusedResourceId != ownedTextSessionResourceId ||
            focusedNodeKind != ownedTextSessionNodeKind) {
            return false
        }
        let node = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        let mirror = session.mirrorSnapshot()
        if (node.nodeId != ownedTextSessionNodeId || node.resourceId != ownedTextSessionResourceId ||
            node.nodeKind != ownedTextSessionNodeKind || node.value != mirror.text || !mirror.prepared) {
            return false
        }
        if (!this.requestOwnedSelectionRestore()) { return false }
        let requestId = selectionRestore.latestRequestId()
        this.pumpPendingSelectionRestore()
        return this.selectionRestoreState(requestId) == "installed"
    }

    /// 显式请求把会话当前选区重装到 owned 输入代理（模式切换等焦点重建后由
    /// 产品调用；正常 accept 路径自动执行，此处覆盖场景未再变化、恢复被早先
    /// 焦点不匹配跳过的窗口）。返回会话是否已无未恢复选区。
    public func restoreOwnedTextSelectionNow(): Bool {
        this.restoreOwnedTextSelectionAfterAcceptedScene(installNow: false)
        this.pumpPendingSelectionRestore()
        match (ownedTextSession) {
            case Some(session) => return !session.needsNativeSelectionRestore()
            case None => return true
        }
    }

    /// The accepted scene is the only trigger for an owner write this window
    /// did not submit itself (external client, Undo, another editor). The
    /// session mirror is read lazily today, which leaves a stale base/version
    /// for the next keystroke. Re-read it here before deciding on a selection
    /// restore; the source's own rebase policy still decides the new range.
    private func refreshOwnedTextMirrorFromAcceptedScene(session: CjguiTextSession): Unit {
        if (!session.isBound() || session.boundNode() != ownedTextSessionNodeId ||
            session.hasComposition() || session.awaitingCalibration()) {
            return
        }
        let node = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        if (node.nodeId != ownedTextSessionNodeId || node.resourceId != ownedTextSessionResourceId ||
            node.nodeKind != ownedTextSessionNodeKind) {
            return
        }
        let _ = session.refreshMirrorForAcceptedScene(node.value)
    }

    private func restoreOwnedTextSelectionAfterAcceptedScene(installNow!: Bool = true): Unit {
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => return
        }
        this.refreshOwnedTextMirrorFromAcceptedScene(session)
        let mirror = session.mirrorSnapshot()
        let focusedSource = focusedNodeId == ownedTextSessionNodeId &&
            focusedResourceId == ownedTextSessionResourceId && focusedNodeKind == ownedTextSessionNodeKind
        // An empty source is a real [0,0] target even when its previous TEXT
        // fragment disappeared. The frozen actual responder proves eligibility;
        // only the same installed B receipt will publish the new logical focus.
        let parkedEmptySource = mirror.sourceByteLength == 0 && this.hasParkedOwnerTextFocus()
        if (textSelectionTransfer.installInProgress() || session.hasComposition() || session.awaitingCalibration() ||
            !session.needsNativeSelectionRestore() || session.boundNode() != ownedTextSessionNodeId ||
            (!focusedSource && !parkedEmptySource)) {
            return
        }
        let node = nativeInputScene.nodeForId(ownedTextSessionNodeId)
        if (node.nodeId != ownedTextSessionNodeId || node.resourceId != ownedTextSessionResourceId ||
            node.nodeKind != ownedTextSessionNodeKind || node.value != mirror.text ||
            !mirror.prepared || mirror.contentVersion != mirror.sourceVersion) {
            // This is an observation of the old accepted body, not another
            // owner edit. A requested candidate must finish before its exact
            // restore can install. Re-marking it here cancels that candidate
            // every owner turn and makes acceptance depend on another input.
            if (!refreshRequested) { requestRefresh() }
            return
        }
        // Do not replace an in-flight mapped request or re-sign a failed
        // request each turn: its identity and attempt budget must survive.
        if (selectionRestore.pending().isNone()) {
            if (automaticSelectionRestoreBinding == textSessionBindingEpoch) {
                if (let Some(previous) <- automaticSelectionRestoreTicket) {
                    if (session.selectionTicketMatches(previous)) { return }
                }
            }
            let frozen = session.freezeSelectionTicket()
            if (this.requestOwnedSelectionRestore()) {
                automaticSelectionRestoreTicket = Some(frozen)
                automaticSelectionRestoreBinding = textSessionBindingEpoch
                getStdOut().writeln("CJGUI_SEL_RESTORE_AUTO id=${selectionRestore.latestRequestId()} binding=${textSessionBindingEpoch} content_version=${frozen.contentVersion} selection_revision=${frozen.selectionRevision}")
                getStdOut().flush()
            }
        }
        // Preserve synchronous accepted-boundary installation before any
        // later queued selection. Idle pumping only signs the missing ticket.
        if (installNow) { this.pumpPendingSelectionRestore() }
    }

    @When[os == "Windows"]
    private func certifySliderBeforeParticipantCommit(): Unit {}
    @When[os != "Windows"]
    private func certifySliderBeforeParticipantCommit(): Unit {
        if (pointerInput.activeSliderCapture().isSome()) { pointerInput.certifyMacSliderCaptureAfterProjection(pointerContext()) }
    }
    @When[os == "Windows"]
    private func certifySliderAfterParticipantCommit(): Unit {
        if (pointerInput.activeSliderCapture().isSome()) { pointerInput.certifyMacSliderCaptureAfterProjection(pointerContext()) }
    }
    @When[os != "Windows"]
    private func certifySliderAfterParticipantCommit(): Unit {}

    private func finishAcceptedScene(root!: CjguiComposableUiNode, paintScene!: CjguiComposableUiScene,
        previouslySubmittedScene!: CjguiComposableUiScene, participant!: ?CjguiComposableUiSceneRefreshParticipant,
        candidateCommands!: ArrayList<CjguiComposableUiCommand>,
        candidateDataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, declaredVersion!: Int64,
        candidateBusinessOwnerRevision!: Int64,
        viewportResizeVersion!: UInt64, viewportResourceCompletionVersion!: UInt64, frameIndex!: Int64,
        readbackCompleted!: UInt8, windowBackgroundToken!: String,
        windowBackgroundColorScheme!: UInt32,
        consumedRequestEpoch!: Int64,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None): Bool {
        traceFallbackAccepted(paintScene.version, previouslySubmittedScene.version, consumedRequestEpoch, selectionTransfer)
        let traceModalAcceptance = modalReturns.traceEnabled() &&
            (layerFocus.modalLayerId().size > 0 || cjguiTopModalFocusLayer(root).isSome())
        if (traceModalAcceptance) { this.traceModalCandidate("accept_before", root, paintScene) }
        let phaseStarted = this.beginOwnerTracePhase(106u32)
        try {
        if (focusScrollTraceEnabled && focusScrollTraceRaw != 0u64 && focusScrollTraceRows < 128) {
            this.traceFocusScrollLine("accept", "base_scene=${previouslySubmittedScene.version} scene=${paintScene.version} " +
                "frame=${frameIndex} consumed_epoch=${consumedRequestEpoch}")
            this.traceFocusScrollScene("accepted_before", previouslySubmittedScene, renderedRoot)
        }
        let focusScrollOffsets = freezeFocusedScrollOffsets(previouslySubmittedScene, paintScene)
        this.traceViewportCommit("before", paintScene, previouslySubmittedScene.version)
        finalizeWorkloadAttempt("accepted", acceptedScene: paintScene.version, acceptedFrame: frameIndex)
        renderedRoot = root
        renderedScene = paintScene
        let bindingSpan = this.beginOwnerTracePhase(102u32)
        try {
            publishAcceptedBindingEpochs(paintScene)
        } finally {
            this.endOwnerTracePhase(102u32, bindingSpan)
        }
        previousNativeInputScene = nativeInputScene
        nativeInputScene = paintScene
        residentInstalledSelectionSource = residentSource
        let (successor, authorFocusSuperseded) = adoptCandidateSelectionCompletion(selectionTransfer)
        acceptedCandidateSelection = if (authorFocusSuperseded) { None } else { candidateSelection }
        this.certifySliderBeforeParticipantCommit()
        // Publish these three versions at the same accepted native boundary as
        // the visual sidecar. Interaction-paint-only frames leave them alone;
        // rejected candidates cannot advance any of them.
        geometryContentVersion = declaredVersion
        geometryLayoutVersion = paintScene.version
        geometryTransformVersion = geometryTransformVersion + 1
        var partStarted = this.ownerPhaseStarted()
        reconcilePresentationTextSessionSurface()
        this.traceOwnerPhase("accepted_text_surface", partStarted)
        let viewSpan = this.beginOwnerTracePhase(107u32)
        try {
        reconcileAnimationBindingsAfterAcceptedChange()
        viewState.publishAcceptedLayout(root, { => pointerInput.retireAcceptedDragViewport() })
        reconcileScrollActivitiesAfterAcceptance()
        this.traceViewportCommit("accepted", paintScene, previouslySubmittedScene.version, frame: frameIndex)
        if (let Some(session) <- ownedTextSession) {
            this.recordInstalledScrollOriginSource(session, focusedNodeId)
        }
        // B2: a tab switch is presented by THIS scene, so the page the person
        // switched to restores its own valid focus/selection now. It runs only
        // here, where `nativeInputScene` is the scene just accepted.
        restorePageFocusAfterAcceptedScene(allowRestore: !authorFocusSuperseded)
        acceptedSceneVersion = paintScene.version
        promoteAcceptedAccent()
        acceptedWindowBackgroundToken = windowBackgroundToken
        acceptedWindowBackgroundColorScheme = windowBackgroundColorScheme
        windowBackgroundRecoveryRequested = false
        submittedSceneVersion = paintScene.version
        submittedFrameIndex = frameIndex
        nativeSubmissionCount += 1
        lastNativeSubmissionSnapshotValue = Some(
            CjguiComposableUiNativeSubmissionSnapshot(MonoTime.now(), acceptedSceneVersion, submittedSceneVersion,
                nativeSubmissionCount))
        if (readbackCompleted != 0u8) {
            observedMetalCompletionFrameIndex = frameIndex
        }
        lastControllerSceneVersion = declaredVersion
        lastAcceptedBusinessOwnerRevision = candidateBusinessOwnerRevision
        if (ownerTraceChosenRaw != 0u64 && sessionToken == ownerTraceTargetSession &&
            cjguiInputLinkTraceGeneration(sessionToken) == ownerTraceTargetGeneration &&
            consumedRequestEpoch > 0 && paintScene.version > 0 && frameIndex >= 0) {
            cjguiOwnerTraceTargetAccepted(sessionToken, ownerTraceTargetGeneration,
                UInt64(consumedRequestEpoch), UInt64(paintScene.version), UInt64(frameIndex))
        }
        if (inputLinkTraceEnabled && inputLinkTraceRows < 4096u64) {
            this.traceInputLink("accepted", "declared=${declaredVersion} request_consumed=${consumedRequestEpoch} request_current=${refreshRequestEpoch} " +
                "scene=${paintScene.version} frame=${frameIndex}")
        }
        lastViewportResizeVersion = viewportResizeVersion
        lastResourceCompletionVersion = viewportResourceCompletionVersion
        // A1：只消费原事务记录的那个 epoch。等待期间若有更新的刷新请求，必须
        // 保留 refreshRequested，让下一轮重新提交，而不是静默吞掉那些修改。
        if (refreshRequestEpoch > consumedRequestEpoch) {
            pendingRefreshReason = "refresh_after_pending_settlement"
        } else {
            refreshRequested = false
            pendingRefreshReason = "none"
        }
        identityRegistry.commitCandidate()
        } finally {
            this.endOwnerTracePhase(107u32, viewSpan)
        }
        partStarted = this.beginOwnerTracePhase(103u32)
        if (authorFocusSuperseded) {
            focusRequests.clearScopedFocus()
            focusRequests.resetSemanticFocus()
        } else {
            flushPendingScopedFocus()
            flushPendingSemanticFocus()
        }
        this.endOwnerTracePhase(103u32, partStarted)
        // A participant's commit is only the Cangjie-side candidate swap;
        // it runs after, never instead of, native acceptance. Implementors
        // must keep it total. If an application callback nevertheless throws
        // here (or during focus restoration), the window is terminally
        // closed below rather than falsely rolling the accepted scene back.
            partStarted = this.beginOwnerTracePhase(104u32)
            if (let Some(value) <- participant) {
                value.commitSceneRefresh()
            }
            this.certifySliderAfterParticipantCommit()
            promoteAcceptedSelectionGeometry(selectionObservation)
            commandState.replaceCommandBindings(candidateCommands)
            // Participant mapping and accepted binding belong to this same B.
            // Complete with its original request, before the next input dequeue.
            if (let Some(transfer) <- selectionTransfer) {
                if (let Some(completed) <- successor) {
                    if (ownerHandoff.current().isSome() && transfer.ownerHandoffIdentity == ownerHandoff.current()
                        .getOrThrow()
                        .identity) {
                        if (caretInput.editApplied() && caretInput.prefix().isSome() &&
                            (caretInput.prefix().getOrThrow().eventKind == 35u32 ||
                             caretInput.prefix().getOrThrow().eventKind == 34u32) &&
                            caretInput.handoffIdentity() == transfer.ownerHandoffIdentity) {
                            caretInput.retainCompletionTransfer(completed.transferId)
                        }
                        this.completeOwnerSelectionHandoff(completed, transfer.projection.semantic)
                        let _ = this.retryMacCaretCandidateCompletion()
                    }
                }
            }
            adoptCandidatePointerContinuation(selectionTransfer, successor)
            this.notifyInstalledSelectionCompletion(successor)
            this.restageAcceptedPreviewSelectionDecoration()
            finishPreparationCorrelation(paintScene, frameIndex)
            this.endOwnerTracePhase(104u32, partStarted)
            dataTransferState.replaceBindings(candidateDataTransferBindings)
            settleTransferSceneReceipts(candidateDataTransferBindings, paintScene.version, frameIndex)
        // Native staging/present accepted this exact scene. Failed native
        // candidates return through `rejectParticipantCandidate`, which
        // discards the pending derived entries instead of caching failure.
        layoutPreparation.commitPass()
        updateModalFocus(root, modalReturn: modalReturn, focusAlreadyChosen: authorFocusSuperseded)
        if (traceModalAcceptance) { this.traceModalReturn("accept_modal_updated",
            "candidate=${paintScene.version} atomic=${modalReturn.isSome()}") }
        // A1：关闭意图挂起时不再恢复焦点（关闭态不得绑定交互状态）。
        partStarted = this.beginOwnerTracePhase(105u32)
        if (!closeIntentPending && modalReturn.isNone() && !authorFocusSuperseded) {
            if (focusScrollTraceEnabled) { this.traceFocusScrollScene("restore_before", paintScene, root) }
            restoreFocusAfterProjectionChange(previouslySubmittedScene, focusScrollOffsets,
                consumeReadingLayoutFocus(declaredVersion))
            this.traceViewportCommit("after_focus", paintScene, previouslySubmittedScene.version)
            if (focusScrollTraceEnabled) { this.traceFocusScrollScene("restore_after", paintScene, root) }
            restoreOwnedTextSelectionAfterAcceptedScene()
        }
        if (traceModalAcceptance) { this.traceModalReturn("accept_fallback_after",
            "candidate=${paintScene.version} atomic=${modalReturn.isSome()}") }
        this.endOwnerTracePhase(105u32, partStarted)
        pointerInput.reconcilePointerCaptureAfterProjection(pointerContext())
        pointerInput.publishMacTextPointerBeginFrame(pointerContext())
        reconcilePressLeaseAfterProjection()
        syncDiagnosticOverlayAfterAcceptance()
        traceTabsCandidateScene("native_accepted", nativeInputScene)
        // Both complete scene swaps and interaction-only paints advance the
        // native input lease. Menu guards follow that accepted boundary even
        // when the application host deferred this window's publication.
        reconcileContextMenuAfterAcceptedScene()
        if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            lastNativeFailure = nativeStatusReason(lastNativeStatus)
            return true
        }
        lastNativeFailure = if (modalReturn.isSome() && modalReturns.outcome() != "installed") { modalReturns.outcome() } else { "none" }
        lastReportedSceneRejection = ""
        localText.clearPending()
        return true
        } finally {
            this.endOwnerTracePhase(106u32, phaseStarted)
        }
    }

    /// A1：交互投影的接受收尾。交互投影没有 participant/identity/layout 候选，
    /// 因此不得调用完整刷新的回滚链，只晋升自己的场景与绑定（Astra 第 1 点）。
    private func finishAcceptedInteractionPaint(paintScene!: CjguiComposableUiScene,
        dataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, frameIndex!: Int64,
        readbackCompleted!: UInt8, consumedRequestEpoch!: Int64,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None): Bool {
        finalizeWorkloadAttempt("accepted", acceptedScene: paintScene.version, acceptedFrame: frameIndex)
        nextProjectionVersion = paintScene.version
        renderedScene = paintScene
        publishAcceptedBindingEpochs(paintScene)
        previousNativeInputScene = nativeInputScene
        nativeInputScene = paintScene
        promoteAcceptedSelectionGeometry(selectionObservation)
        commandState.adoptStagedCommandBindingsForCurrentScene()
        if (pointerInput.activeSliderCapture().isSome()) { pointerInput.certifyMacSliderCaptureAfterProjection(pointerContext()) }
        pointerInput.reconcilePointerCaptureAfterProjection(pointerContext())
        pointerInput.publishMacTextPointerBeginFrame(pointerContext())
        reconcilePressLeaseAfterProjection()
        reconcilePresentationTextSessionSurface()
        dataTransferState.replaceBindings(dataTransferBindings)
        settleTransferSceneReceipts(dataTransferBindings, paintScene.version, frameIndex)
        acceptedSceneVersion = paintScene.version
        submittedSceneVersion = paintScene.version
        this.restageAcceptedPreviewSelectionDecoration()
        // accepted 结构已成功切换：立即清理退役绑定，而不是等下一动画帧。
        reconcileAnimationBindingsAfterAcceptedChange()
        submittedFrameIndex = frameIndex
        this.traceViewportCommit("accepted", paintScene, previousNativeInputScene.version, frame: frameIndex)
        if (inputLinkTraceEnabled && inputLinkTraceRows < 4096u64) {
            this.traceInputLink("accepted", "declared=unknown declared_base=${lastControllerSceneVersion} " +
                "request_consumed=${consumedRequestEpoch} request_current=${refreshRequestEpoch} " +
                "base_scene=${previousNativeInputScene.version} scene=${paintScene.version} " +
                "frame=${frameIndex} kind=interaction")
        }
        nativeSubmissionCount += 1
        if (readbackCompleted != 0u8) {
            observedMetalCompletionFrameIndex = frameIndex
        }
        lastNativeFailure = if (lastNativeStatus == CJGUI_INTERNAL_RENDERER_READBACK_FAILED) {
            nativeStatusReason(lastNativeStatus)
        } else {
            "none"
        }
        if (refreshRequestEpoch > consumedRequestEpoch) {
            pendingRefreshReason = "refresh_after_pending_settlement"
        } else {
            refreshRequested = false
            pendingRefreshReason = "none"
        }
        syncDiagnosticOverlayAfterAcceptance()
        reconcileContextMenuAfterAcceptedScene()
        return true
    }

    /// A1：把一次 PENDING 的完整刷新收进事务，并请求下一轮结算。候选与 staged
    /// 事实全部保留（不回滚、不丢弃视口/所有权）；native 的一次性 commit/rollback
    /// 仍是唯一的 accepted 裁决点。
    private func beginPendingTransaction(participant!: ?CjguiComposableUiSceneRefreshParticipant,
        root!: CjguiComposableUiNode, paintScene!: CjguiComposableUiScene,
        previouslySubmittedScene!: CjguiComposableUiScene, declaredVersion!: Int64,
        candidateBusinessOwnerRevision!: Int64,
        viewport!: InternalRendererViewportResult, candidateCommands!: ArrayList<CjguiComposableUiCommand>,
        candidateDataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, ticketId!: UInt64,
        windowBackgroundToken!: String, windowBackgroundColorScheme!: UInt32,
        consumedRequestEpoch!: Int64,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None): Bool {
        return recordPendingTransaction(0, ticketId, consumedRequestEpoch, paintScene, root: root,
            previouslySubmittedScene: previouslySubmittedScene, participant: participant,
            candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
            declaredVersion: declaredVersion, candidateBusinessOwnerRevision: candidateBusinessOwnerRevision,
            viewportResizeVersion: viewport.resizeVersion,
            viewportResourceCompletionVersion: viewport.resourceCompletionVersion,
            windowBackgroundToken: windowBackgroundToken,
            windowBackgroundColorScheme: windowBackgroundColorScheme,
            selectionTransfer: selectionTransfer, candidateSelection: candidateSelection, selectionObservation: selectionObservation, residentSource: residentSource, modalReturn: modalReturn)
    }

    /// A1：把一次 PENDING 的交互投影收进事务。
    private func beginPendingInteractionTransaction(paintScene!: CjguiComposableUiScene,
        dataTransferBindings!: ArrayList<CjguiComposableUiDataTransferBinding>, ticketId!: UInt64,
        consumedRequestEpoch!: Int64,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None): Bool {
        return recordPendingTransaction(1, ticketId, consumedRequestEpoch, paintScene,
            interactionDataTransferBindings: dataTransferBindings, selectionObservation: selectionObservation)
    }

    /// A1：事务登记的唯一实现点。ticketId == 0 说明 native 声称“未定”却没有给出
    /// 票据编号——核心无从查询，这是协议缺口，不得伪造成事务无限重试。
    private func recordPendingTransaction(kind: Int64, ticketId: UInt64, consumedRequestEpoch: Int64,
        paintScene: CjguiComposableUiScene, root!: ?CjguiComposableUiNode = None,
        previouslySubmittedScene!: ?CjguiComposableUiScene = None,
        participant!: ?CjguiComposableUiSceneRefreshParticipant = None,
        candidateCommands!: ?ArrayList<CjguiComposableUiCommand> = None,
        candidateDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        declaredVersion!: Int64 = 0, candidateBusinessOwnerRevision!: Int64 = -1,
        viewportResizeVersion!: UInt64 = 0u64,
        viewportResourceCompletionVersion!: UInt64 = 0u64,
        windowBackgroundToken!: String = CjguiWindowBackgroundPolicy.OPAQUE,
        windowBackgroundColorScheme!: UInt32 = 2u32,
        interactionDataTransferBindings!: ?ArrayList<CjguiComposableUiDataTransferBinding> = None,
        selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        candidateSelection!: ?CjguiCandidateSelectionDeclaration = None,
        selectionObservation!: ?CjguiSelectionGeometryRequest = None,
        residentSource!: ?CjguiResidentInstalledSelectionSource = None,
        modalReturn!: ?CjguiCandidateModalReturn = None): Bool {
        lastNativeStatus = CJGUI_INTERNAL_RENDERER_PRESENT_PENDING
        pendingRefreshReason = "refresh_present_pending"
        refreshRequested = true
        let attempt = presentSettlement.nextAttempt()
        if (ticketId == 0) {
            lastNativeFailure = "present_pending_without_ticket"
            startupPhase = "pending_without_ticket"
            recordStartupFailure("present_pending_without_ticket")
            refreshRequested = false
            pendingRefreshReason = "refresh_present_pending_without_ticket"
            return false
        }
        lastNativeFailure = "present_pending"
        presentSettlement.retain(
            CjguiComposableUiPendingPresentTransaction(kind, attempt, ticketId, consumedRequestEpoch,
                paintScene, root: root, previouslySubmittedScene: previouslySubmittedScene, participant: participant,
                candidateCommands: candidateCommands, candidateDataTransferBindings: candidateDataTransferBindings,
                declaredVersion: declaredVersion, candidateBusinessOwnerRevision: candidateBusinessOwnerRevision,
                viewportResizeVersion: viewportResizeVersion,
                viewportResourceCompletionVersion: viewportResourceCompletionVersion,
                windowBackgroundToken: windowBackgroundToken,
                windowBackgroundColorScheme: windowBackgroundColorScheme,
                interactionDataTransferBindings: interactionDataTransferBindings,
                selectionTransfer: selectionTransfer, candidateSelection: candidateSelection, selectionObservation: selectionObservation, residentSource: residentSource, modalReturn: modalReturn))
        return false
    }

    /// A1：前置结算门。所有可能刷新或分发交互的入口都必须先经过它。
    ///
    /// 返回 true 表示本轮**不得**提交新候选：仍有未决票据，或刚完成一次结算而需要
    /// 重新评估刷新条件。返回 false 表示没有未决票据，可以正常继续。
    func settlePendingPresent(): Bool {
        let tx = match (presentSettlement.pending()) {
            case Some(value) => value
            case None => return false
        }
        let result = tx.advance(sessionToken, { frameIndex =>
            lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
            applyPendingAcceptance(tx, frameIndex)
        }, { receipt =>
            let _ = rollbackPendingTransaction(tx, receipt)
        })
        match (result) {
            case CjguiWindowPresentAdvance.QueryFailed(status) =>
                lastNativeStatus = status
                lastNativeFailure = "present_query_${nativeStatusReason(status)}"
                pendingRefreshReason = "refresh_present_query_failed"
            case CjguiWindowPresentAdvance.Pending =>
                lastNativeStatus = CJGUI_INTERNAL_RENDERER_PRESENT_PENDING
                lastNativeFailure = "present_pending"
            case CjguiWindowPresentAdvance.AckFailed(status, retry) =>
                lastNativeStatus = status
                lastNativeFailure = if (retry) { "present_ack_retry" } else { "present_ack_failed" }
                pendingRefreshReason = "present_ack_retry"
            case CjguiWindowPresentAdvance.CoreIncomplete(fault, acknowledged) =>
                if (acknowledged) {
                    lastNativeStatus = CJGUI_INTERNAL_RENDERER_OK
                    lastSettlementFault = fault
                }
                lastNativeFailure = fault
                pendingRefreshReason = "refresh_settlement_incomplete"
            case CjguiWindowPresentAdvance.TicketLost =>
                lastNativeStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
                lastNativeFailure = "present_ticket_lost"
                pendingRefreshReason = "refresh_present_ticket_lost"
            case CjguiWindowPresentAdvance.Drained =>
                presentSettlement.retire()
                resumeDiscardAfterPresent()
                return false
            case CjguiWindowPresentAdvance.Accepted =>
                if (startingPending) { startingPending = false }
                presentSettlement.retire()
                resumeDiscardAfterPresent()
            case CjguiWindowPresentAdvance.Rejected =>
                presentSettlement.retire()
                refreshRequested = true
                pendingRefreshReason = "refresh_after_present_rejected"
                resumeDiscardAfterPresent()
        }
        return true
    }

    private func resumeDiscardAfterPresent(): Unit {
        if (discardRetryReason == "") { return }
        let reason = discardRetryReason
        discardRetryReason = ""
        discardSession(reason)
    }

    /// A1：按原提交类型执行原接受链一次。
    private func applyPendingAcceptance(tx: CjguiComposableUiPendingPresentTransaction, settledFrameIndex: UInt64): Bool {
        if (CJGUI_WINDOW_GATE_ACCEPTANCE_THROW) {
            CJGUI_WINDOW_GATE_ACCEPTANCE_THROW = false
            throw Exception("gate_injected_acceptance_exception")
        }
        if (tx.kind == 1) {
            match (tx.interactionDataTransferBindings) {
                case Some(bindings) => return finishAcceptedInteractionPaint(paintScene: tx.paintScene,
                    dataTransferBindings: bindings, frameIndex: Int64(settledFrameIndex), readbackCompleted: 0u8,
                    consumedRequestEpoch: tx.consumedRequestEpoch, selectionObservation: tx.selectionObservation)
                case None => return false
            }
        }
        let rootValue = match (tx.root) {
            case Some(value) => value
            case None => return false
        }
        let commands = match (tx.candidateCommands) {
            case Some(value) => value
            case None => return false
        }
        let bindings = match (tx.candidateDataTransferBindings) {
            case Some(value) => value
            case None => return false
        }
        let previous = match (tx.previouslySubmittedScene) {
            case Some(value) => value
            case None => tx.paintScene
        }
        return finishAcceptedScene(root: rootValue, paintScene: tx.paintScene, previouslySubmittedScene: previous,
            participant: tx.participant, candidateCommands: commands, candidateDataTransferBindings: bindings,
            declaredVersion: tx.declaredVersion, candidateBusinessOwnerRevision: tx.candidateBusinessOwnerRevision,
            viewportResizeVersion: tx.viewportResizeVersion,
            viewportResourceCompletionVersion: tx.viewportResourceCompletionVersion,
            frameIndex: Int64(settledFrameIndex), readbackCompleted: 0u8,
            windowBackgroundToken: tx.windowBackgroundToken,
            windowBackgroundColorScheme: tx.windowBackgroundColorScheme,
            consumedRequestEpoch: tx.consumedRequestEpoch,
            selectionTransfer: tx.selectionTransfer, candidateSelection: tx.candidateSelection, selectionObservation: tx.selectionObservation, residentSource: tx.residentSource, modalReturn: tx.modalReturn)
    }

    /// A1：按原提交类型回滚原候选一次。完整刷新走 participant/registry 回滚链；
    /// 交互投影只丢弃自己的 staged 事实。
    private func rollbackPendingTransaction(tx: CjguiComposableUiPendingPresentTransaction,
        receipt: InternalRendererPresentReceipt): Bool {
        if (let Some(intent) <- tx.modalReturn) {
            this.terminateCandidateModalReturn(intent, "present_settlement_rejected")
        }
        let selectionTransferAbortOutcome: ?Bool = match (tx.selectionTransfer) {
            case Some(value) => Some(this.finishSelectionTransferAbort(value.context.candidate.transferId))
            case None => None
        }
        if (CJGUI_WINDOW_GATE_ROLLBACK_THROW) {
            CJGUI_WINDOW_GATE_ROLLBACK_THROW = false
            throw Exception("gate_injected_rollback_exception")
        }
        if (tx.kind == 1) {
            return noteInteractionPaintFailure(receipt.terminalStatus)
        }
        return rejectParticipantCandidate(tx.participant, receipt.terminalStatus,
            selectionTransfer: tx.selectionTransfer, reason: "present_settlement_rejected",
            terminalPresentRejected: true, selectionTransferAbortOutcome: selectionTransferAbortOutcome)
    }

    // A terminal Present rejection can retire only the exact owner handoff
    // carried by the rejected candidate. The native transfer is already
    // aborted by the caller; this method never replays an abort or changes the
    // owner body/selection. Successor handoffs and unresolved restore work stay
    // live when any identity or settlement check differs.
    private func retireTerminalPresentSelectionHandoff(transfer: CjguiCandidateSelectionTransfer, reason: String): Unit {
        let transferId = transfer.context.candidate.transferId
        let handoff = match (ownerHandoff.current()) {
            case Some(value) => value
            case None => return
        }
        let projection = transfer.projection
        if (transferId == 0u64 || transfer.ownerHandoffIdentity == 0u64 || handoff.identity != transfer
            .ownerHandoffIdentity) {
            return
        }
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => return
        }
        let currentChoice = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None => return
        }
        let handoffTarget = match (handoff.target) {
            case Some(value) => value
            case None => return
        }
        if (session.contextEpochValue() != handoff.context || !session.selectionTicketMatches(projection.semantic) ||
            !cjguiSameSourceChoice(currentChoice, projection.selection) ||
            !cjguiSameSourceChoice(handoffTarget, projection.selection) ||
            handoff.sourceForCandidate(projection.selection, projection.semantic, sessionToken).isNone()) {
            return
        }
        if (let Some(proof) <- textSelectionTransfer.prepared()) {
            if (proof.candidate.transferId != transferId) {
                return
            }
        }
        if (selectionRestore.transferId() != 0u64 && selectionRestore.transferId() != transferId) {
            return
        }

        let restore = selectionRestore.pending()
        if (handoff.requestId >= 0) {
            let request = match (restore) {
                case Some(value) => value
                case None => return
            }
            let sourceChoice = match (request.frozenSourceChoice) {
                case Some(value) => value
                case None => return
            }
            let requestSemantic = request.semantic
            let projectedSemantic = projection.semantic
            if (request.id != handoff.requestId || request.bindingEpoch != textSessionBindingEpoch ||
                !session.selectionTicketMatches(requestSemantic) || requestSemantic.contextEpoch != projectedSemantic
                .contextEpoch || requestSemantic.mirrorRevision != projectedSemantic.mirrorRevision ||
                requestSemantic.contentVersion != projectedSemantic.contentVersion || requestSemantic.sourceVersion != projectedSemantic
                .sourceVersion || requestSemantic.selectionRevision != projectedSemantic.selectionRevision ||
                !cjguiSameSourceChoice(sourceChoice, projection.selection) ||
                !handoff.matchesRequestedChoice(requestSemantic, sourceChoice.anchorByte, sourceChoice.focusByte) ||
                request.nodeId != projection.targetNodeId || request.resourceId != projection.targetResourceId ||
                request.nodeKind != projection.targetNodeKind || request.value != projection.targetBody || (request
                .sourceCoordinatesAreBytes && (request.sourceAnchor16 != projection.selection.anchorByte ||
                request.sourceFocus16 != projection.selection.focusByte))) {
                return
            }
        } else {
            // A requestless handoff is terminal only when the exact candidate,
            // owner choice, and non-foreign transfer guards above all match.
            if (restore.isSome()) {
                return
            }
        }

        if (let Some(proof) <- textSelectionTransfer.prepared()) {
            if (proof.candidate.transferId != transferId) {
                return
            }
            session.settleReservedSelectionRevision(textSelectionTransfer.reservationRevision())
            textSelectionTransfer.clearReservationRevision()
            textSelectionTransfer.clearPrepared()
        }
        if (selectionRestore.transferId() == transferId) {
            selectionRestore.clearTransfer()
        }

        if (let Some(request) <- restore) {
            this.finishSelectionRestore(request.id, reason)
        } else {
            this.retireOwnerSelectionHandoff(reason)
        }
    }

    private func traceFirstSourceStale(status: Int32, stage: String, reason: String): Unit {
        if (!sourceStaleTraceEnabled || status != CJGUI_INTERNAL_RENDERER_SCENE_STALE) { return }
        if (let Some(request) <- selectionRestore.pending()) {
            if (request.id == tracedSourceStaleRequest) { return }
            tracedSourceStaleRequest = request.id
            let preparation = match (preparation.nativeCandidate()) {
                case Some(candidate) => "${candidate.preparationId}:${candidate.paintScene.version}"
                case None => "none"
            }
            println("CJGUI_SOURCE_FIRST_MANAGED_STALE session=${sessionToken} request=${request.id} " +
                "stage=${stage} reason=${reason} scene=${nativeInputScene.version} prepared=${preparation} " +
                "target=${request.nodeId}:${request.resourceId}:${request.nodeKind} " +
                "binding=${request.bindingEpoch}:${textSessionBindingEpoch} transfer=${selectionRestore.transferId()}")
        }
    }

    private func rejectParticipantCandidate(participant: ?CjguiComposableUiSceneRefreshParticipant, status: Int32,
        reason!: String = "", selectionTransfer!: ?CjguiCandidateSelectionTransfer = None,
        terminalPresentRejected!: Bool = false, selectionTransferAbortOutcome!: ?Bool = None): Bool {
        this.traceFirstSourceStale(status, "reject_participant", reason)
        traceFallbackReject(status, reason, selectionTransfer)
        if (let Some(intent) <- modalReturns.carrier()) {
            this.terminateCandidateModalReturn(intent,
                if (reason.size > 0) { reason } else { nativeStatusReason(status) })
        }
        // Synchronous rejection owns the same published transfer as PENDING
        // settlement. Retire its native capsule and original-input references
        // before discarding the candidate; otherwise ABORTED occupies the one
        // transfer slot and blocks the next real navigation event.
        let transferAbortOutcome: ?Bool = match (selectionTransferAbortOutcome) {
            case Some(value) => Some(value)
            case None => match (selectionTransfer) {
                case Some(value) => Some(this.finishSelectionTransferAbort(value.context.candidate.transferId))
                case None => None
            }
        }
        let transferAbortSucceeded = match (transferAbortOutcome) {
            case Some(value) => value
            case None => false
        }
        if (let Some(value) <- selectionTransfer) {
            if (terminalPresentRejected && transferAbortSucceeded && reason == "present_settlement_rejected") {
                this.retireTerminalPresentSelectionHandoff(value, reason)
            }
        }
        recordCandidateLifecycle("reject", if (reason.size > 0) { reason } else { nativeStatusReason(status) },
            failure: true)
        pointerInput.terminateFailedDragEdgeRequest(pointerContext())
        pointerInput.discardMacTextCaptureContinuation(pointerContext())
        if (sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && isWindowOpen) {
            let _ = internalRendererDiscardComposableSceneCandidate(sessionToken)
        }
        interactionPaint.discardStagedAnimationPaint()
        layoutPreparation.discardPass()
        // Every early return and rejection path drops the candidate viewport
        // facts; the previous accepted scene keeps publishing its own.
        viewState.discardCandidateLayout()
        if (let Some(value) <- participant) {
            value.rollbackSceneRefresh(if (reason.size > 0) { reason } else { nativeStatusReason(status) })
        }
        identityRegistry.rollbackCandidate()
        if (inputLinkTraceEnabled) {
            this.traceInputLink("failure", "kind=candidate status=${status}")
        }
        finalizeWorkloadAttempt("rejected")
        if (reason.size > 0) {
            lastNativeStatus = status
            lastNativeFailure = reason
            pendingRefreshReason = "refresh_${reason}"
            recordStartupFailure(reason)
            reportSceneRejection(reason)
            refreshRequested = false
            return false
        }
        return noteRefreshFailure(status)
    }

    // ---- H2：窗口拥有的滚动活动 ----

    /// 声明本窗口的滚动物理策略。`None` 恢复平台默认（共同核心不合成额外惯性），
    /// 同时终结本窗口的滚动活动，使旧推进票据失效；已经产生的请求保留，由普通
    /// 接受事务提交，不被伪装成“已撤销”。
    /// 返回是否被接受：未知/非法声明具名拒绝且**保持原配置与活动不变**。
    public func configureScrollPhysics(policy: ?CjguiComposableUiScrollPhysicsPolicy): Bool {
        let refusal = scrollState.configureScrollPhysics(policy)
        if (refusal.size > 0) { lastReportedSceneRejection = refusal; return false }
        return true
    }

    /// 可发现/可校验的策略 token 入口：手写与公开生成走**同一个** token、
    /// 同一套校验与公布。未知 token 具名拒绝，原配置保持不变。
    public func configureScrollPhysicsToken(token: String): Bool {
        if (token == "platform_default") {
            return this.configureScrollPhysics(CjguiComposableUiScrollPhysicsPolicy.PlatformDefault)
        }
        if (token == "experimental_exponential") {
            return this.configureScrollPhysics(CjguiComposableUiScrollPhysicsPolicy.ExperimentalExponential)
        }
        lastReportedSceneRejection = "scroll_physics_unknown_token_${token}"
        return false
    }

    /// 已声明/实际生效/支持状态/规范（单位与参数）。不把“声明过”当“已生效”。
    public func scrollPhysicsInfo(): CjguiComposableUiScrollPhysicsInfo {
        return scrollState.scrollPhysicsInfo()
    }

    /// 绑定代次更换（换绑/ABA）也必须让活动失效：同一对象留在树里不代表
    /// 它仍然是同一个滚动绑定。
    public func acceptedScrollBindingCount(): Int64 {
        return scrollState.acceptedScrollBindingCount()
    }

    public func hasActiveWindowActivities(): Bool {
        return scrollState.hasActiveWindowActivities()
    }

    /// 推进本窗口所有**已被接受**的滚动活动。宿主只调这一个入口：不在样例里
    /// 逐个枚举视口，也不由平台常驻计时器推进。
    /// `changed` 只表示这一次真的改变了 requested 位置；`active` 表示之后仍需
    /// 要下一次有界唤醒。停止但仍有位置变化的末帧必须交付（changed=true）。
    public func stepWindowActivities(now: MonoTime): CjguiComposableUiActivityStep {
        return scrollState.stepWindowActivities(now)
    }

    /// 立即终结本窗口的全部滚动活动（close/停机/策略清除）。所有权与
    /// native 销毁仍按既有规则释放，不在这里发明新的生命周期。
    public func stopWindowActivities(): Unit {
        scrollState.stopWindowActivities()
    }

    /// 显式定位/显式 reveal 的接管入口：活动在**接受后**由新请求接管，
    /// 旧推进票据立即失效；这里只终结活动，不替调用方写位置。
    public func takeOverScrollActivity(viewport: CjguiComposableUiScrollViewport): Unit {
        scrollState.takeOverScrollActivity(viewport)
    }

    private func reconcileScrollActivitiesAfterAcceptance(): Unit {
        scrollState.reconcileScrollActivitiesAfterAcceptance(nativeInputScene, instanceToken,
            { node => currentAcceptedBindingEpoch(node) },
            { reason => lastReportedSceneRejection = reason })
    }

    private func recordStartupFailure(reason: String): Unit {
        if (acceptedSceneVersion <= 0 && firstStartupFailure == "none") {
            firstStartupFailure = "${startupPhase}_${reason}"
        }
    }

    /// 接受 scene 前拒绝含非法效果的候选：回滚 participant 与身份事务后，用既有
    /// lastNativeFailure（windowProgress 可读）报告具名 reason，并单独暴露声明
    /// 路径。此时尚未发生任何不可逆写入，旧场景/身份/样式/action 全部保持。
    private func noteEffectCandidateFailure(rejection: CjguiComposableUiEffectRejection,
        participant: ?CjguiComposableUiSceneRefreshParticipant): Bool {
        lastRefusedEffectPathValue = rejection.path
        if (let Some(value) <- participant) {
            value.rollbackSceneRefresh(rejection.reason)
        }
        identityRegistry.rollbackCandidate()
        return noteIdentityRefreshFailure(rejection.reason)
    }

    /// 最近一次因非法效果被拒的声明路径（`/shadow` 或 `/gradient`）；空串 = 无。
    public func lastRefusedEffectPath(): String {
        return lastRefusedEffectPathValue
    }

    /// Records a named candidate/paint rejection both in the progress fact and
    /// in the process log. Deduped per reason and reset on acceptance, so a
    /// persistent defect is visible without a consumer polling windowProgress,
    /// while a healthy steady state prints nothing.
    private func reportSceneRejection(reason: String): Unit {
        if (reason.size == 0 || reason == "none" || reason == lastReportedSceneRejection) {
            return
        }
        lastReportedSceneRejection = reason
        println("CJGUI_SCENE_REJECTED reason=${reason}")
    }

    private func noteIdentityRefreshFailure(issue: String): Bool {
        this.terminatePendingModalExit("modal_exit_candidate_${issue}")
        recordCandidateLifecycle("reject", issue, failure: true)
        pointerInput.terminateFailedDragEdgeRequest(pointerContext())
        interactionPaint.discardStagedAnimationPaint()
        layoutPreparation.discardPass()
        viewState.discardCandidateLayout()
        lastNativeStatus = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        let resolvedIssue = if (issue.size > 0) {
            issue
        } else {
            "identity_candidate_invalid"
        }
        lastNativeFailure = resolvedIssue
        pendingRefreshReason = "refresh_${resolvedIssue}"
        recordStartupFailure(resolvedIssue)
        reportSceneRejection(resolvedIssue)
        refreshRequested = false
        return false
    }
    /// Interaction paint stages against an already accepted Cangjie scene, so
    /// a native rejection must retain that scene and wait for a caller's
    /// explicit retry. Unlike a full projection candidate, it owns no pending
    /// layout-cache pass to discard.
    private func noteInteractionPaintFailure(status: Int32): Bool {
        this.traceFirstSourceStale(status, "interaction_paint", "")
        interactionPaint.recordRejectedPosition(nativeInputScene, nativeStatusReason(status))
        if (sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && isWindowOpen) {
            let _ = internalRendererDiscardComposableSceneCandidate(sessionToken)
        }
        interactionPaint.discardStagedAnimationPaint()
        if (inputLinkTraceEnabled) {
            this.traceInputLink("failure", "kind=candidate status=${status}")
        }
        finalizeWorkloadAttempt("rejected")
        lastNativeStatus = status
        let reason = nativeStatusReason(status)
        lastNativeFailure = reason
        pendingRefreshReason = "interaction_paint_${reason}"
        reportSceneRejection(reason)
        refreshRequested = false
        return false
    }
    private func noteRefreshFailure(status: Int32): Bool {
        this.traceFirstSourceStale(status, "refresh", "")
        this.terminatePendingModalExit("modal_exit_native_${status}")
        recordCandidateLifecycle("reject", nativeStatusReason(status), failure: true)
        pointerInput.terminateFailedDragEdgeRequest(pointerContext())
        if (status == CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR) {
            getStdOut().writeln("CJGUI_REFRESH_INTERNAL_ERROR startup_phase=${startupPhase} " +
                "prepared=${preparation.nativeCandidate().isSome()} static=${layoutPreparation.staticLayout().isSome()}")
        }
        if (sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && isWindowOpen) {
            let _ = internalRendererDiscardComposableSceneCandidate(sessionToken)
        }
        interactionPaint.discardStagedAnimationPaint()
        layoutPreparation.discardPass()
        if (inputLinkTraceEnabled) {
            this.traceInputLink("failure", "kind=candidate status=${lastNativeStatus}")
        }
        finalizeWorkloadAttempt("rejected")
        lastNativeStatus = status
        let reason = nativeStatusReason(status)
        lastNativeFailure = reason
        pendingRefreshReason = "refresh_${reason}"
        recordStartupFailure(reason)
        reportSceneRejection(reason)
        // Do not turn a temporarily unavailable drawable into a 60 Hz retry
        // loop. The retained scene stays live until an explicit retry, a new
        // external mutation, resize, or human event marks refresh again.
        refreshRequested = false
        return false
    }
    private func discardSession(reason: String) {
        if (let Some(intent) <- modalReturns.carrier()) {
            this.terminateCandidateModalReturn(intent, "window_closed")
        }
        modalReturns.clearBookmarks()
        cancelPreparedCandidate("window_close")
        if (let Some(request) <- selectionRestore.pending()) {
            this.finishSelectionRestore(request.id, "window_closed")
            if (selectionRestore.pending().isSome()) {
                discardRetryReason = reason
                closeIntentPending = true
                return
            }
        }
        // Destroy is the commit boundary for closing. A rejected destroy still
        // owns its accepted scene, mutable views, participant resources and
        // native session; no other window may claim them until it succeeds.
        if (sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            let _ = this.drainSourceInstallRecoveryLog()
            let status = internalRendererDestroy(sessionToken)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                let _ = this.drainSourceInstallRecoveryLog()
                // A1：destroy 被拒绝（结算槽有未确认票据）。保留 session token
                // 与窗口状态，记录重试原因；结算 + ACK 完成后重试本 discard。
                // 不能无视拒绝清 token——那会让 native 会话变成不可寻址的孤儿。
                lastNativeStatus = status
                discardRetryReason = reason
                closeIntentPending = true
                return
            }
        }
        retireAfterNativeDestroy(reason)
    }

    private func retireAfterNativeDestroy(reason: String): Unit {
        fileChoice.retire()
        deferredSafeClose = false
        deferredSafeCloseDecision = None
        hostCloseDecisionRequested = false
        discardRetryReason = ""
        closeIntentPending = false
        if (testCloseReason.size == 0) {
            testCloseReason = reason
        }
        sessionToken = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        isWindowOpen = false
        if (let Some(lifecycle) <- (controller as CjguiComposableUiWindowCloseLifecycle)) {
            try {
                lifecycle.windowCloseDidCommit()
            } catch (error: Exception) {
                lastNativeFailure = "window_close_lifecycle_exception"
                windowCloseLifecycleFailure = "window_close_lifecycle_exception"
                getStdOut().writeln("CJGUI_WINDOW_CLOSE_LIFECYCLE_ERROR reason=window_close_lifecycle_exception")
                getStdOut().flush()
            }
        }
        pointerInput.retireBeginFrames()
        viewState.discardStagedLayoutFacts()
        // H2：窗口的滚动活动随窗口终结（Surface 退役 / 停机 / 正常关闭同一条
        // 出口）。所有权与 native 销毁仍按既有规则释放。
        stopWindowActivities()
        scrollState.clearAcceptedActivities()
        // The native session is gone: accepted view and participant holds may
        // now be released exactly once, including the no-token startup path.
        viewState.releaseOwnedViewStateOwnership()
        let disposeParticipant = controller as CjguiComposableUiSceneRefreshParticipant
        if (let Some(value) <- disposeParticipant) {
            try {
                value.disposeSceneRefreshResources()
            } catch (error: Exception) {
                lastNativeFailure = "participant_dispose_exception"
            }
        }
        transferLedger.closeSession(windowSessionIdentity, isWindowOpen)
        // 窗口的 native 会话已经销毁：正文会话随窗口失效（保留引用的一方之后
        // 具名拒绝），声明与代次一并作废，不留任何对新会话有效的旧身份。
        releaseTextSession()
        // P2：窗口实例不再存在，所有动效绑定与帧请求在此终止；旧完成不会落
        // 到任何后续实例。
        animationDriver.cancelAll()
        motionTickHandler = None
        interactionPaint.retireSession()
        windowSessionIdentity = ""
        nativeInputScene = CjguiComposableUiScene(0, CjguiComposableUiRect(0, 0, 0, 0),
            ArrayList<CjguiComposableUiLayoutNode>())
        previousNativeInputScene = nativeInputScene
        acceptedSemanticBindings.clear()
        scrollState.clearWheelBindings()
        focusedNodeId = -1
        focusedResourceId = -1
        focusedNodeKind = -1
        focusedSelectionStart = 0
        focusedSelectionEnd = 0
        localText.clearPending()
        localText.clearContinuation()
        pointerInput.clearPointerCapture(pointerContext())
        hoveredInteractionNode = CjguiComposableUiLayoutNode.missing()
        pressedInteractionNode = CjguiComposableUiLayoutNode.missing()
        suppressedPressActivationNode = CjguiComposableUiLayoutNode.missing()
        pressLease = None
        lastAdmittedPressSequence = 0u64
        interactionVersion = 0
        layerFocus.resetAcceptedLayers()
        // The window's accepted pages end here, so their focus/selection bookmarks
        // are released with the rest of its per-session view state.
        pageFocus.clear()
        refreshRequested = false
        pendingRefreshReason = "none"
        acceptedSceneVersion = 0
        submittedSceneVersion = -1
        lastRefusedEffectPathValue = ""
        submittedFrameIndex = -1
        observedMetalCompletionFrameIndex = -1
        observedMetalFailureFrameIndex = -1
        observedMetalGpuDurationMicros = -1
        overlayDrawnSceneVersion = -1
        effectSubmittedSceneVersion = -1
        effectSubmittedFrameIndex = -1
        effectSubmittedRadiusPoints = 0
        effectModeCode = 0u32
        effectFallbackReasonCode = 0u32
        effectCompletionCode = 0u32
        textMeasurer = CjguiInternalRendererTextMeasurer(CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        layoutPreparation.resetCache()
        identityRegistry.clear()
    }
}

/// Map a style weight onto the value the native renderer expects. The native
/// side accepts the legacy boolean (0/1) and the numeric scale, so the value is
/// passed through unchanged except for clamping.
func composableNativeFontWeight(fontWeight: Int64): UInt32 {
    if (fontWeight <= 0) {
        return 0
    }
    if (fontWeight > 1000) {
        return 1000
    }
    return UInt32(fontWeight)
}
