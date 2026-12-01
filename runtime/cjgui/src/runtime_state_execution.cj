package cjgui

struct CjguiInternalRuntimeExecutionAdmissionRequest {
    let outcome: CjguiInternalRuntimeReplayOutcomeReport

    init(
        outcome: CjguiInternalRuntimeReplayOutcomeReport
    ) {
        this.outcome = outcome
    }
}

// 内部 runtime execution admission report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 future execution boundary 的 value-style admission summary。
// - cycleRequestCandidate 只是 trace value, 不会被本层执行。

struct CjguiInternalRuntimeExecutionAdmissionReport {
    let cycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let didAdmitExecution: Bool
    let shouldDeferExecution: Bool
    let shouldReportExecutionBlocked: Bool

    init(
        cycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        didAdmitExecution: Bool,
        shouldDeferExecution: Bool,
        shouldReportExecutionBlocked: Bool
    ) {
        this.cycleRequestCandidate = cycleRequestCandidate
        this.didAdmitExecution = didAdmitExecution
        this.shouldDeferExecution = shouldDeferExecution
        this.shouldReportExecutionBlocked = shouldReportExecutionBlocked
    }
}

// 内部 runtime dry-run execution plan request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime execution admission report。
// - 它不执行 cycle request candidate, 不执行 runtime cycle / step。

struct CjguiInternalRuntimeDryRunExecutionPlanRequest {
    let admission: CjguiInternalRuntimeExecutionAdmissionReport

    init(
        admission: CjguiInternalRuntimeExecutionAdmissionReport
    ) {
        this.admission = admission
    }
}

// 内部 runtime dry-run execution plan:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 future execution 会采用哪个 candidate 的 dry-run plan summary。
// - cycleRequestCandidate 只是 dry-run trace value, 不会被本层执行。

struct CjguiInternalRuntimeDryRunExecutionPlan {
    let cycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let isExecutionAllowed: Bool
    let shouldDeferExecution: Bool
    let shouldReportExecutionBlocked: Bool

    init(
        cycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        isExecutionAllowed: Bool,
        shouldDeferExecution: Bool,
        shouldReportExecutionBlocked: Bool
    ) {
        this.cycleRequestCandidate = cycleRequestCandidate
        this.isExecutionAllowed = isExecutionAllowed
        this.shouldDeferExecution = shouldDeferExecution
        this.shouldReportExecutionBlocked = shouldReportExecutionBlocked
    }
}

// 内部 runtime execution attempt request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 dry-run execution plan。
// - 它不读取 admission / replay outcome 或 lower-level facts。

struct CjguiInternalRuntimeExecutionAttemptRequest {
    let plan: CjguiInternalRuntimeDryRunExecutionPlan

    init(
        plan: CjguiInternalRuntimeDryRunExecutionPlan
    ) {
        this.plan = plan
    }
}

// 内部 runtime execution attempt report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示一次 internal cycle candidate attempt 的脱水 summary。
// - blocked / deferred path 不持有 cycle result, 避免为填充 result 而执行 candidate。

struct CjguiInternalRuntimeExecutionAttemptReport {
    let request: CjguiInternalRuntimeExecutionAttemptRequest
    let cycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let didAttemptExecution: Bool
    let didExecuteCycleCandidate: Bool
    let didProduceCycleProgress: Bool
    let shouldDeferExecutionAttempt: Bool
    let shouldReportExecutionAttemptBlocked: Bool

    init(
        request: CjguiInternalRuntimeExecutionAttemptRequest,
        cycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        didAttemptExecution: Bool,
        didExecuteCycleCandidate: Bool,
        didProduceCycleProgress: Bool,
        shouldDeferExecutionAttempt: Bool,
        shouldReportExecutionAttemptBlocked: Bool
    ) {
        this.request = request
        this.cycleRequestCandidate = cycleRequestCandidate
        this.didAttemptExecution = didAttemptExecution
        this.didExecuteCycleCandidate = didExecuteCycleCandidate
        this.didProduceCycleProgress = didProduceCycleProgress
        this.shouldDeferExecutionAttempt = shouldDeferExecutionAttempt
        this.shouldReportExecutionAttemptBlocked = shouldReportExecutionAttemptBlocked
    }
}

// 内部 runtime execution convergence report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它直接消费 execution attempt report, 不新增 request wrapper。
// - 它只把一次 attempt 收敛为 converged / deferred / blocked summary。

struct CjguiInternalRuntimeExecutionConvergenceReport {
    let attempt: CjguiInternalRuntimeExecutionAttemptReport
    let didConvergeExecution: Bool
    let shouldDeferConvergence: Bool
    let shouldReportConvergenceBlocked: Bool
    let didObserveExecutionProgress: Bool

    init(
        attempt: CjguiInternalRuntimeExecutionAttemptReport,
        didConvergeExecution: Bool,
        shouldDeferConvergence: Bool,
        shouldReportConvergenceBlocked: Bool,
        didObserveExecutionProgress: Bool
    ) {
        this.attempt = attempt
        this.didConvergeExecution = didConvergeExecution
        this.shouldDeferConvergence = shouldDeferConvergence
        this.shouldReportConvergenceBlocked = shouldReportConvergenceBlocked
        this.didObserveExecutionProgress = didObserveExecutionProgress
    }
}

// 内部 runtime execution commit candidate:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只消费 execution convergence report, 不新增 request wrapper。
// - 它只是 commit-boundary candidate summary, 不是 state commit 或 global store。

struct CjguiInternalRuntimeExecutionCommitCandidate {
    let convergence: CjguiInternalRuntimeExecutionConvergenceReport
    let canCommitExecutionResult: Bool
    let shouldDeferCommitCandidate: Bool
    let shouldReportCommitCandidateBlocked: Bool
    let didObserveCommitCandidateProgress: Bool

    init(
        convergence: CjguiInternalRuntimeExecutionConvergenceReport,
        canCommitExecutionResult: Bool,
        shouldDeferCommitCandidate: Bool,
        shouldReportCommitCandidateBlocked: Bool,
        didObserveCommitCandidateProgress: Bool
    ) {
        this.convergence = convergence
        this.canCommitExecutionResult = canCommitExecutionResult
        this.shouldDeferCommitCandidate = shouldDeferCommitCandidate
        this.shouldReportCommitCandidateBlocked = shouldReportCommitCandidateBlocked
        this.didObserveCommitCandidateProgress = didObserveCommitCandidateProgress
    }
}

// 内部 runtime execution commit readiness:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只消费 execution commit candidate, 不新增 request wrapper。
// - 它只是 commit-boundary readiness summary, 不是 state commit 或 global store。

struct CjguiInternalRuntimeExecutionCommitReadiness {
    let candidate: CjguiInternalRuntimeExecutionCommitCandidate
    let canEnterCommitBoundary: Bool
    let shouldDeferCommitReadiness: Bool
    let shouldReportCommitReadinessBlocked: Bool
    let didObserveCommitReadinessProgress: Bool

    init(
        candidate: CjguiInternalRuntimeExecutionCommitCandidate,
        canEnterCommitBoundary: Bool,
        shouldDeferCommitReadiness: Bool,
        shouldReportCommitReadinessBlocked: Bool,
        didObserveCommitReadinessProgress: Bool
    ) {
        this.candidate = candidate
        this.canEnterCommitBoundary = canEnterCommitBoundary
        this.shouldDeferCommitReadiness = shouldDeferCommitReadiness
        this.shouldReportCommitReadinessBlocked = shouldReportCommitReadinessBlocked
        this.didObserveCommitReadinessProgress = didObserveCommitReadinessProgress
    }
}

// 内部 runtime execution commit record:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只消费 execution commit readiness, 不新增 request wrapper。
// - 它是 value-style committed execution record, 不是 global state commit。

struct CjguiInternalRuntimeExecutionCommitRecord {
    let readiness: CjguiInternalRuntimeExecutionCommitReadiness
    let didCommitExecutionResult: Bool
    let shouldDeferExecutionCommit: Bool
    let shouldReportExecutionCommitBlocked: Bool
    let didPreserveExecutionProgress: Bool

    init(
        readiness: CjguiInternalRuntimeExecutionCommitReadiness,
        didCommitExecutionResult: Bool,
        shouldDeferExecutionCommit: Bool,
        shouldReportExecutionCommitBlocked: Bool,
        didPreserveExecutionProgress: Bool
    ) {
        this.readiness = readiness
        this.didCommitExecutionResult = didCommitExecutionResult
        this.shouldDeferExecutionCommit = shouldDeferExecutionCommit
        this.shouldReportExecutionCommitBlocked = shouldReportExecutionCommitBlocked
        this.didPreserveExecutionProgress = didPreserveExecutionProgress
    }
}

// 内部 runtime execution commit finalization:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只消费 execution commit record, 不新增 request wrapper。
// - 它是后续 runtime boundary 可消费的 finalization summary, 不是 global store。

struct CjguiInternalRuntimeExecutionCommitFinalization {
    let record: CjguiInternalRuntimeExecutionCommitRecord
    let isExecutionCommitFinalized: Bool
    let shouldDeferExecutionFinalization: Bool
    let shouldReportExecutionFinalizationBlocked: Bool
    let didFinalizeExecutionProgress: Bool

    init(
        record: CjguiInternalRuntimeExecutionCommitRecord,
        isExecutionCommitFinalized: Bool,
        shouldDeferExecutionFinalization: Bool,
        shouldReportExecutionFinalizationBlocked: Bool,
        didFinalizeExecutionProgress: Bool
    ) {
        this.record = record
        this.isExecutionCommitFinalized = isExecutionCommitFinalized
        this.shouldDeferExecutionFinalization = shouldDeferExecutionFinalization
        this.shouldReportExecutionFinalizationBlocked = shouldReportExecutionFinalizationBlocked
        this.didFinalizeExecutionProgress = didFinalizeExecutionProgress
    }
}

// 内部 runtime execution state integration:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它把 execution commit finalization 接回 existing committed-state / feedback tail。
// - 它不执行新的 cycle, 不写 runtime global state, 不公开 state。

struct CjguiInternalRuntimeExecutionStateIntegration {
    let finalization: CjguiInternalRuntimeExecutionCommitFinalization
    let committedState: CjguiInternalRuntimeCommittedStateStoreDraft
    let feedback: CjguiInternalRuntimeCycleFeedbackDraft
    let didIntegrateExecutionCommit: Bool
    let shouldDeferExecutionStateIntegration: Bool
    let shouldReportExecutionStateIntegrationBlocked: Bool

    init(
        finalization: CjguiInternalRuntimeExecutionCommitFinalization,
        committedState: CjguiInternalRuntimeCommittedStateStoreDraft,
        feedback: CjguiInternalRuntimeCycleFeedbackDraft,
        didIntegrateExecutionCommit: Bool,
        shouldDeferExecutionStateIntegration: Bool,
        shouldReportExecutionStateIntegrationBlocked: Bool
    ) {
        this.finalization = finalization
        this.committedState = committedState
        this.feedback = feedback
        this.didIntegrateExecutionCommit = didIntegrateExecutionCommit
        this.shouldDeferExecutionStateIntegration = shouldDeferExecutionStateIntegration
        this.shouldReportExecutionStateIntegrationBlocked = shouldReportExecutionStateIntegrationBlocked
    }
}

// 内部 runtime execution-state loop closure:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只消费 execution state integration, 并归拢 next internal cycle request candidate。
// - 它不执行 next cycle, 不写 runtime global state, 不公开 state。

struct CjguiInternalRuntimeExecutionStateLoopClosure {
    let integration: CjguiInternalRuntimeExecutionStateIntegration
    let cycleFeedback: CjguiInternalRuntimeCycleFeedbackDraft
    let nextCycleRequest: CjguiInternalRuntimeCycleRequest
    let didCloseExecutionStateLoop: Bool
    let shouldDeferExecutionStateLoopClosure: Bool
    let shouldReportExecutionStateLoopClosureBlocked: Bool

    init(
        integration: CjguiInternalRuntimeExecutionStateIntegration,
        cycleFeedback: CjguiInternalRuntimeCycleFeedbackDraft,
        nextCycleRequest: CjguiInternalRuntimeCycleRequest,
        didCloseExecutionStateLoop: Bool,
        shouldDeferExecutionStateLoopClosure: Bool,
        shouldReportExecutionStateLoopClosureBlocked: Bool
    ) {
        this.integration = integration
        this.cycleFeedback = cycleFeedback
        this.nextCycleRequest = nextCycleRequest
        this.didCloseExecutionStateLoop = didCloseExecutionStateLoop
        this.shouldDeferExecutionStateLoopClosure = shouldDeferExecutionStateLoopClosure
        this.shouldReportExecutionStateLoopClosureBlocked = shouldReportExecutionStateLoopClosureBlocked
    }
}

// 内部 runtime state store version:
// - 这是 value-style internal marker, 不是 global mutable version counter。
// - 默认 version 为 0; open transition 只返回 value + 1 的新值。

func cjguiInternalBuildRuntimeExecutionAdmissionRequest(
    outcome: CjguiInternalRuntimeReplayOutcomeReport
): CjguiInternalRuntimeExecutionAdmissionRequest {
    return CjguiInternalRuntimeExecutionAdmissionRequest(outcome)
}

func cjguiInternalEvaluateRuntimeExecutionAdmission(
    request: CjguiInternalRuntimeExecutionAdmissionRequest
): CjguiInternalRuntimeExecutionAdmissionReport {
    let outcome = request.outcome
    let didAdmitExecution = outcome.didAcceptReplay &&
        outcome.shouldDeferReplay == false &&
        outcome.shouldReportReplayBlocked == false
    return CjguiInternalRuntimeExecutionAdmissionReport(
        outcome.cycleRequestCandidate,
        didAdmitExecution,
        outcome.shouldDeferReplay,
        outcome.shouldReportReplayBlocked
    )
}

func cjguiInternalExecuteRuntimeExecutionAdmissionDraft(
    outcome: CjguiInternalRuntimeReplayOutcomeReport
): CjguiInternalRuntimeExecutionAdmissionReport {
    let request = cjguiInternalBuildRuntimeExecutionAdmissionRequest(outcome)
    return cjguiInternalEvaluateRuntimeExecutionAdmission(request)
}

func cjguiInternalExecuteDefaultRuntimeExecutionAdmissionDraft(
): CjguiInternalRuntimeExecutionAdmissionReport {
    let outcome = cjguiInternalExecuteDefaultRuntimeReplayOutcomeDraft()
    return cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
}

// Legacy diagnostics runtime dry-run execution plan draft:
// - 它只消费 RuntimeExecutionAdmissionReport, 不越级读取 replay outcome 或 lower-level facts。
// - cycle request candidate 只作为 dry-run trace 从 admission report 投影, 不会被本层执行。
// - 它不调用 cjguiInternalExecuteRuntimeCycle, 不执行 runtime step, 不写 runtime global state。
// - 新 default tail endpoint 是 RuntimeExecutionStateLoopClosure; 本段仅保留 legacy trace。

func cjguiInternalBuildRuntimeDryRunExecutionPlanRequest(
    admission: CjguiInternalRuntimeExecutionAdmissionReport
): CjguiInternalRuntimeDryRunExecutionPlanRequest {
    return CjguiInternalRuntimeDryRunExecutionPlanRequest(admission)
}

func cjguiInternalEvaluateRuntimeDryRunExecutionPlan(
    request: CjguiInternalRuntimeDryRunExecutionPlanRequest
): CjguiInternalRuntimeDryRunExecutionPlan {
    let admission = request.admission
    let isExecutionAllowed = admission.didAdmitExecution &&
        admission.shouldDeferExecution == false &&
        admission.shouldReportExecutionBlocked == false
    return CjguiInternalRuntimeDryRunExecutionPlan(
        admission.cycleRequestCandidate,
        isExecutionAllowed,
        admission.shouldDeferExecution,
        admission.shouldReportExecutionBlocked
    )
}

func cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(
    admission: CjguiInternalRuntimeExecutionAdmissionReport
): CjguiInternalRuntimeDryRunExecutionPlan {
    let request = cjguiInternalBuildRuntimeDryRunExecutionPlanRequest(admission)
    return cjguiInternalEvaluateRuntimeDryRunExecutionPlan(request)
}

func cjguiInternalExecuteDefaultRuntimeDryRunExecutionPlanDraft(
): CjguiInternalRuntimeDryRunExecutionPlan {
    let admission = cjguiInternalExecuteDefaultRuntimeExecutionAdmissionDraft()
    return cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
}

// 内部 runtime execution attempt draft:
// - 它只消费 RuntimeDryRunExecutionPlan, 不越级读取 admission / replay 或 lower-level facts。
// - allowed path 最多执行一个 internal cycle candidate。
// - blocked / deferred path 不执行 candidate。
// - 它不执行 loop, 不写 runtime global state, 不创建 global mutable singleton。

func cjguiInternalBuildRuntimeExecutionAttemptRequest(
    plan: CjguiInternalRuntimeDryRunExecutionPlan
): CjguiInternalRuntimeExecutionAttemptRequest {
    return CjguiInternalRuntimeExecutionAttemptRequest(plan)
}

func cjguiInternalEvaluateRuntimeExecutionAttempt(
    request: CjguiInternalRuntimeExecutionAttemptRequest
): CjguiInternalRuntimeExecutionAttemptReport {
    let plan = request.plan
    let canAttempt = plan.isExecutionAllowed &&
        plan.shouldDeferExecution == false &&
        plan.shouldReportExecutionBlocked == false
    if (canAttempt) {
        let cycle = cjguiInternalExecuteRuntimeCycle(plan.cycleRequestCandidate)
        return CjguiInternalRuntimeExecutionAttemptReport(
            request,
            plan.cycleRequestCandidate,
            true,
            true,
            cycle.didProduceProgress,
            false,
            false
        )
    }

    let shouldReportBlocked = plan.shouldReportExecutionBlocked ||
        plan.shouldDeferExecution == false
    return CjguiInternalRuntimeExecutionAttemptReport(
        request,
        plan.cycleRequestCandidate,
        false,
        false,
        false,
        plan.shouldDeferExecution,
        shouldReportBlocked
    )
}

func cjguiInternalExecuteRuntimeExecutionAttemptDraft(
    plan: CjguiInternalRuntimeDryRunExecutionPlan
): CjguiInternalRuntimeExecutionAttemptReport {
    let request = cjguiInternalBuildRuntimeExecutionAttemptRequest(plan)
    return cjguiInternalEvaluateRuntimeExecutionAttempt(request)
}

func cjguiInternalExecuteDefaultRuntimeExecutionAttemptDraft(
): CjguiInternalRuntimeExecutionAttemptReport {
    let plan = cjguiInternalExecuteDefaultRuntimeDryRunExecutionPlanDraft()
    return cjguiInternalExecuteRuntimeExecutionAttemptDraft(plan)
}

// 内部 runtime execution convergence:
// - 它只消费 RuntimeExecutionAttemptReport, 不越级读取 dry-run / admission / replay facts。
// - 它不再次执行 candidate, 不调用 cjguiInternalExecuteRuntimeCycle。
// - 异常 flag 组合 fail closed 为 blocked。

func cjguiInternalBuildRuntimeExecutionConvergenceReport(
    attempt: CjguiInternalRuntimeExecutionAttemptReport
): CjguiInternalRuntimeExecutionConvergenceReport {
    let hasExecutionMarker = attempt.didAttemptExecution ||
        attempt.didExecuteCycleCandidate ||
        attempt.didProduceCycleProgress
    let hasBlockingMarker = attempt.shouldDeferExecutionAttempt ||
        attempt.shouldReportExecutionAttemptBlocked
    let didCompleteExecution = attempt.didAttemptExecution &&
        attempt.didExecuteCycleCandidate &&
        attempt.didProduceCycleProgress
    let didConverge = didCompleteExecution && hasBlockingMarker == false
    let shouldDefer = hasExecutionMarker == false &&
        attempt.shouldDeferExecutionAttempt &&
        attempt.shouldReportExecutionAttemptBlocked == false
    let shouldBlock = didConverge == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionConvergenceReport(
        attempt,
        didConverge,
        shouldDefer,
        shouldBlock,
        didConverge
    )
}

func cjguiInternalExecuteDefaultRuntimeExecutionConvergenceDraft(
): CjguiInternalRuntimeExecutionConvergenceReport {
    let attempt = cjguiInternalExecuteDefaultRuntimeExecutionAttemptDraft()
    return cjguiInternalBuildRuntimeExecutionConvergenceReport(attempt)
}

// 内部 runtime execution commit candidate:
// - 它只消费 RuntimeExecutionConvergenceReport。
// - 它不再次执行 candidate, 不调用 cjguiInternalExecuteRuntimeCycle。
// - 异常 convergence flag 组合 fail closed 为 blocked。

func cjguiInternalBuildRuntimeExecutionCommitCandidate(
    convergence: CjguiInternalRuntimeExecutionConvergenceReport
): CjguiInternalRuntimeExecutionCommitCandidate {
    let hasBlockingMarker = convergence.shouldDeferConvergence ||
        convergence.shouldReportConvergenceBlocked
    let canCommit = convergence.didConvergeExecution &&
        hasBlockingMarker == false &&
        convergence.didObserveExecutionProgress
    let shouldDefer = convergence.didConvergeExecution == false &&
        convergence.shouldDeferConvergence &&
        convergence.shouldReportConvergenceBlocked == false &&
        convergence.didObserveExecutionProgress == false
    let shouldBlock = canCommit == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionCommitCandidate(
        convergence,
        canCommit,
        shouldDefer,
        shouldBlock,
        canCommit
    )
}

func cjguiInternalExecuteDefaultRuntimeExecutionCommitCandidateDraft(
): CjguiInternalRuntimeExecutionCommitCandidate {
    let convergence = cjguiInternalExecuteDefaultRuntimeExecutionConvergenceDraft()
    return cjguiInternalBuildRuntimeExecutionCommitCandidate(convergence)
}

// 内部 runtime execution commit readiness:
// - 它只消费 RuntimeExecutionCommitCandidate。
// - 它不再次执行 candidate, 不调用 cjguiInternalExecuteRuntimeCycle。
// - 异常 candidate flag 组合 fail closed 为 blocked。

func cjguiInternalBuildRuntimeExecutionCommitReadiness(
    candidate: CjguiInternalRuntimeExecutionCommitCandidate
): CjguiInternalRuntimeExecutionCommitReadiness {
    let hasBlockingMarker = candidate.shouldDeferCommitCandidate ||
        candidate.shouldReportCommitCandidateBlocked
    let canEnter = candidate.canCommitExecutionResult &&
        hasBlockingMarker == false &&
        candidate.didObserveCommitCandidateProgress
    let shouldDefer = candidate.canCommitExecutionResult == false &&
        candidate.shouldDeferCommitCandidate &&
        candidate.shouldReportCommitCandidateBlocked == false &&
        candidate.didObserveCommitCandidateProgress == false
    let shouldBlock = canEnter == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionCommitReadiness(
        candidate,
        canEnter,
        shouldDefer,
        shouldBlock,
        canEnter
    )
}

func cjguiInternalExecuteDefaultRuntimeExecutionCommitReadinessDraft(
): CjguiInternalRuntimeExecutionCommitReadiness {
    let candidate = cjguiInternalExecuteDefaultRuntimeExecutionCommitCandidateDraft()
    return cjguiInternalBuildRuntimeExecutionCommitReadiness(candidate)
}

// 内部 runtime execution commit record:
// - 它只消费 RuntimeExecutionCommitReadiness。
// - 它不再次执行 candidate, 不调用 cjguiInternalExecuteRuntimeCycle。
// - 异常 readiness flag 组合 fail closed 为 blocked。

func cjguiInternalBuildRuntimeExecutionCommitRecord(
    readiness: CjguiInternalRuntimeExecutionCommitReadiness
): CjguiInternalRuntimeExecutionCommitRecord {
    let hasBlockingMarker = readiness.shouldDeferCommitReadiness ||
        readiness.shouldReportCommitReadinessBlocked
    let didCommit = readiness.canEnterCommitBoundary &&
        hasBlockingMarker == false &&
        readiness.didObserveCommitReadinessProgress
    let shouldDefer = readiness.canEnterCommitBoundary == false &&
        readiness.shouldDeferCommitReadiness &&
        readiness.shouldReportCommitReadinessBlocked == false &&
        readiness.didObserveCommitReadinessProgress == false
    let shouldBlock = didCommit == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionCommitRecord(
        readiness,
        didCommit,
        shouldDefer,
        shouldBlock,
        didCommit
    )
}

// 内部 runtime execution commit finalization:
// - 它只消费 RuntimeExecutionCommitRecord。
// - 它不执行 runtime step, 不写 runtime global state。
// - 异常 record flag 组合 fail closed 为 blocked。

func cjguiInternalFinalizeRuntimeExecutionCommit(
    record: CjguiInternalRuntimeExecutionCommitRecord
): CjguiInternalRuntimeExecutionCommitFinalization {
    let hasBlockingMarker = record.shouldDeferExecutionCommit ||
        record.shouldReportExecutionCommitBlocked
    let isFinalized = record.didCommitExecutionResult &&
        hasBlockingMarker == false &&
        record.didPreserveExecutionProgress
    let shouldDefer = record.didCommitExecutionResult == false &&
        record.shouldDeferExecutionCommit &&
        record.shouldReportExecutionCommitBlocked == false &&
        record.didPreserveExecutionProgress == false
    let shouldBlock = isFinalized == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionCommitFinalization(
        record,
        isFinalized,
        shouldDefer,
        shouldBlock,
        isFinalized
    )
}

func cjguiInternalExecuteDefaultRuntimeExecutionCommitBoundaryDraft(
): CjguiInternalRuntimeExecutionCommitFinalization {
    let readiness = cjguiInternalExecuteDefaultRuntimeExecutionCommitReadinessDraft()
    let record = cjguiInternalBuildRuntimeExecutionCommitRecord(readiness)
    return cjguiInternalFinalizeRuntimeExecutionCommit(record)
}

// 内部 runtime execution state integration:
// - 它只消费 RuntimeExecutionCommitFinalization 与 existing committed-state store draft。
// - feedback 由 existing committed-state tail 生成, 不执行 cycle / step。
// - 异常 finalization / committed-state / feedback flag 组合 fail closed 为 blocked。

func cjguiInternalIntegrateRuntimeExecutionCommitFinalization(
    finalization: CjguiInternalRuntimeExecutionCommitFinalization,
    committedState: CjguiInternalRuntimeCommittedStateStoreDraft
): CjguiInternalRuntimeExecutionStateIntegration {
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(committedState)
    let finalizationReady = finalization.isExecutionCommitFinalized &&
        finalization.shouldDeferExecutionFinalization == false &&
        finalization.shouldReportExecutionFinalizationBlocked == false &&
        finalization.didFinalizeExecutionProgress
    let finalizationDeferred = finalization.isExecutionCommitFinalized == false &&
        finalization.shouldDeferExecutionFinalization &&
        finalization.shouldReportExecutionFinalizationBlocked == false &&
        finalization.didFinalizeExecutionProgress == false
    let finalizationBlocked = finalization.shouldReportExecutionFinalizationBlocked ||
        (finalization.isExecutionCommitFinalized && finalization.shouldDeferExecutionFinalization) ||
        (finalization.didFinalizeExecutionProgress && finalization.isExecutionCommitFinalized == false)
    let committedReady = committedState.didCommitRuntimeState &&
        committedState.shouldDeferRuntimeStateCommit == false &&
        committedState.shouldReportRuntimeStateCommitBlocked == false
    let committedDeferred = committedState.didCommitRuntimeState == false &&
        committedState.shouldDeferRuntimeStateCommit &&
        committedState.shouldReportRuntimeStateCommitBlocked == false
    let committedBlocked = committedState.shouldReportRuntimeStateCommitBlocked ||
        (committedState.didCommitRuntimeState && committedState.shouldDeferRuntimeStateCommit)
    let feedbackReady = feedback.didPrepareCycleFeedback &&
        feedback.shouldDeferCycleFeedback == false &&
        feedback.shouldReportCycleFeedbackBlocked == false &&
        cjguiInternalRuntimeCycleFeedbackStateCandidatesReady(feedback)
    let feedbackDeferred = feedback.didPrepareCycleFeedback == false &&
        feedback.shouldDeferCycleFeedback &&
        feedback.shouldReportCycleFeedbackBlocked == false
    let feedbackBlocked = feedback.shouldReportCycleFeedbackBlocked ||
        (feedback.didPrepareCycleFeedback && feedback.shouldDeferCycleFeedback)
    let didIntegrate = finalizationReady && committedReady && feedbackReady
    let shouldDefer = didIntegrate == false &&
        finalizationBlocked == false &&
        committedBlocked == false &&
        feedbackBlocked == false &&
        (finalizationDeferred || committedDeferred || feedbackDeferred)
    let shouldBlock = didIntegrate == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionStateIntegration(
        finalization,
        committedState,
        feedback,
        didIntegrate,
        shouldDefer,
        shouldBlock
    )
}

func cjguiInternalExecuteDefaultRuntimeExecutionStateIntegrationDraft(
): CjguiInternalRuntimeExecutionStateIntegration {
    let finalization = cjguiInternalExecuteDefaultRuntimeExecutionCommitBoundaryDraft()
    let committedState = cjguiInternalExecuteDefaultRuntimeCommittedStateStoreDraft()
    return cjguiInternalIntegrateRuntimeExecutionCommitFinalization(
        finalization,
        committedState
    )
}

// 内部 runtime execution-state loop closure:
// - 它只消费 RuntimeExecutionStateIntegration。
// - next-cycle request candidate 由 integration.feedback 通过 shared helper 构造。
// - 它不执行 candidate, 不调用 cjguiInternalExecuteRuntimeCycle, 不写 global state。
// - 异常 integration / feedback flag 组合 fail closed 为 blocked。

func cjguiInternalCloseRuntimeExecutionStateLoop(
    integration: CjguiInternalRuntimeExecutionStateIntegration
): CjguiInternalRuntimeExecutionStateLoopClosure {
    let feedback = integration.feedback
    let nextCycleRequest = cjguiInternalBuildRuntimeNextCycleRequestCandidateFromFeedback(feedback)
    let integrationReady = integration.didIntegrateExecutionCommit &&
        integration.shouldDeferExecutionStateIntegration == false &&
        integration.shouldReportExecutionStateIntegrationBlocked == false
    let integrationDeferred = integration.didIntegrateExecutionCommit == false &&
        integration.shouldDeferExecutionStateIntegration &&
        integration.shouldReportExecutionStateIntegrationBlocked == false
    let integrationBlocked = integration.shouldReportExecutionStateIntegrationBlocked ||
        (integration.didIntegrateExecutionCommit &&
            integration.shouldDeferExecutionStateIntegration)
    let feedbackReady = feedback.didPrepareCycleFeedback &&
        feedback.shouldDeferCycleFeedback == false &&
        feedback.shouldReportCycleFeedbackBlocked == false &&
        cjguiInternalRuntimeCycleFeedbackStateCandidatesReady(feedback)
    let feedbackDeferred = feedback.didPrepareCycleFeedback == false &&
        feedback.shouldDeferCycleFeedback &&
        feedback.shouldReportCycleFeedbackBlocked == false
    let feedbackBlocked = feedback.shouldReportCycleFeedbackBlocked ||
        (feedback.didPrepareCycleFeedback && feedback.shouldDeferCycleFeedback)
    let didClose = integrationReady &&
        feedbackReady &&
        cjguiInternalRuntimeCycleRequestCandidateReady(nextCycleRequest)
    let shouldDefer = didClose == false &&
        integrationBlocked == false &&
        feedbackBlocked == false &&
        (integrationDeferred || feedbackDeferred)
    let shouldBlock = didClose == false && shouldDefer == false
    return CjguiInternalRuntimeExecutionStateLoopClosure(
        integration,
        feedback,
        nextCycleRequest,
        didClose,
        shouldDefer,
        shouldBlock
    )
}

func cjguiInternalExecuteDefaultRuntimeExecutionStateLoopClosureDraft(
): CjguiInternalRuntimeExecutionStateLoopClosure {
    let integration = cjguiInternalExecuteDefaultRuntimeExecutionStateIntegrationDraft()
    return cjguiInternalCloseRuntimeExecutionStateLoop(integration)
}

func cjguiInternalExecuteDefaultRuntimeTailDraft(
): CjguiInternalRuntimeExecutionStateLoopClosure {
    return cjguiInternalExecuteDefaultRuntimeExecutionStateLoopClosureDraft()
}

// 内部 runtime state store transition boundary:
// - 它只消费 value-style previous snapshot 与 execution-state loop closure。
// - open path 生成新 snapshot 与 version marker; blocked / deferred path 保留 previous。
// - 它不写 runtime global state, 不公开 state, 不执行 cycle / step。
