package cjgui

struct CjguiInternalLifecycleOwnerHandoffRequest {
    let lifecycleWorkReport: CjguiInternalLifecycleWorkDraftReport

    init(
        lifecycleWorkReport: CjguiInternalLifecycleWorkDraftReport
    ) {
        this.lifecycleWorkReport = lifecycleWorkReport
    }
}

// 内部 lifecycle owner handoff report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 app/window owner-facing handoff drafts 已生成。
// - 它不执行 app/window lifecycle work, 不修改 app/window state。

struct CjguiInternalLifecycleOwnerHandoffReport {
    let request: CjguiInternalLifecycleOwnerHandoffRequest
    let appDraft: CjguiInternalAppLifecycleWorkHandoffDraft
    let windowDraft: CjguiInternalWindowLifecycleWorkHandoffDraft
    let didBuildOwnerHandoff: Bool

    init(
        request: CjguiInternalLifecycleOwnerHandoffRequest,
        appDraft: CjguiInternalAppLifecycleWorkHandoffDraft,
        windowDraft: CjguiInternalWindowLifecycleWorkHandoffDraft,
        didBuildOwnerHandoff: Bool
    ) {
        this.request = request
        this.appDraft = appDraft
        this.windowDraft = windowDraft
        this.didBuildOwnerHandoff = didBuildOwnerHandoff
    }
}

// 内部 lifecycle mutation readiness request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 owner handoff report。
// - runtime_state.cj 在这里仅作为 cross-owner readiness routing owner。
// - 它不拥有 app/window lifecycle mutation semantics。

struct CjguiInternalLifecycleMutationReadinessRequest {
    let ownerHandoffReport: CjguiInternalLifecycleOwnerHandoffReport

    init(
        ownerHandoffReport: CjguiInternalLifecycleOwnerHandoffReport
    ) {
        this.ownerHandoffReport = ownerHandoffReport
    }
}

// 内部 lifecycle mutation readiness report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 app/window mutation readiness summary。
// - canMutateLifecycleOwners 不是真实 mutation execution。
// - 它不执行 lifecycle mutation, 不修改 app/window state。

struct CjguiInternalLifecycleMutationReadinessReport {
    let request: CjguiInternalLifecycleMutationReadinessRequest
    let appReadiness: CjguiInternalAppLifecycleMutationReadinessDraft
    let windowReadiness: CjguiInternalWindowLifecycleMutationReadinessDraft
    let canMutateLifecycleOwners: Bool
    let shouldDeferLifecycleMutation: Bool
    let shouldReportLifecycleMutationBlocked: Bool
    let didBuildMutationReadiness: Bool

    init(
        request: CjguiInternalLifecycleMutationReadinessRequest,
        appReadiness: CjguiInternalAppLifecycleMutationReadinessDraft,
        windowReadiness: CjguiInternalWindowLifecycleMutationReadinessDraft,
        canMutateLifecycleOwners: Bool,
        shouldDeferLifecycleMutation: Bool,
        shouldReportLifecycleMutationBlocked: Bool,
        didBuildMutationReadiness: Bool
    ) {
        this.request = request
        this.appReadiness = appReadiness
        this.windowReadiness = windowReadiness
        this.canMutateLifecycleOwners = canMutateLifecycleOwners
        this.shouldDeferLifecycleMutation = shouldDeferLifecycleMutation
        this.shouldReportLifecycleMutationBlocked = shouldReportLifecycleMutationBlocked
        this.didBuildMutationReadiness = didBuildMutationReadiness
    }
}

// 内部 lifecycle mutation plan request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 mutation readiness report。
// - runtime_state.cj 在这里仅作为 cross-owner mutation plan routing owner。
// - 它不拥有 app/window lifecycle mutation semantics。

struct CjguiInternalLifecycleMutationPlanRequest {
    let readinessReport: CjguiInternalLifecycleMutationReadinessReport

    init(
        readinessReport: CjguiInternalLifecycleMutationReadinessReport
    ) {
        this.readinessReport = readinessReport
    }
}

// 内部 lifecycle mutation plan report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 app/window mutation plan summary。
// - shouldPlanLifecycleMutation 不是真实 mutation execution。
// - 它不执行 lifecycle mutation, 不修改 app/window state。

struct CjguiInternalLifecycleMutationPlanReport {
    let request: CjguiInternalLifecycleMutationPlanRequest
    let appPlan: CjguiInternalAppLifecycleMutationPlanDraft
    let windowPlan: CjguiInternalWindowLifecycleMutationPlanDraft
    let shouldPlanLifecycleMutation: Bool
    let shouldDeferLifecycleMutationPlan: Bool
    let shouldReportLifecycleMutationPlanBlocked: Bool
    let didBuildMutationPlan: Bool

    init(
        request: CjguiInternalLifecycleMutationPlanRequest,
        appPlan: CjguiInternalAppLifecycleMutationPlanDraft,
        windowPlan: CjguiInternalWindowLifecycleMutationPlanDraft,
        shouldPlanLifecycleMutation: Bool,
        shouldDeferLifecycleMutationPlan: Bool,
        shouldReportLifecycleMutationPlanBlocked: Bool,
        didBuildMutationPlan: Bool
    ) {
        this.request = request
        this.appPlan = appPlan
        this.windowPlan = windowPlan
        this.shouldPlanLifecycleMutation = shouldPlanLifecycleMutation
        this.shouldDeferLifecycleMutationPlan = shouldDeferLifecycleMutationPlan
        this.shouldReportLifecycleMutationPlanBlocked = shouldReportLifecycleMutationPlanBlocked
        this.didBuildMutationPlan = didBuildMutationPlan
    }
}

// 内部 lifecycle mutation commit gate request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 mutation plan report。
// - runtime_state.cj 在这里仅作为 cross-owner commit gate summary owner。
// - 它不拥有 app/window lifecycle mutation semantics。

struct CjguiInternalLifecycleMutationCommitGateRequest {
    let planReport: CjguiInternalLifecycleMutationPlanReport

    init(
        planReport: CjguiInternalLifecycleMutationPlanReport
    ) {
        this.planReport = planReport
    }
}

// 内部 lifecycle mutation commit gate report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 app/window mutation commit gate summary。
// - both-owner commit entry 可由 app/window owner facts 推导。
// - 它不执行 lifecycle mutation, 不 commit state, 不修改 app/window state。

struct CjguiInternalLifecycleMutationCommitGateReport {
    let request: CjguiInternalLifecycleMutationCommitGateRequest
    let appCommitGate: CjguiInternalAppLifecycleMutationCommitGateDraft
    let windowCommitGate: CjguiInternalWindowLifecycleMutationCommitGateDraft
    let shouldDeferLifecycleMutationCommit: Bool
    let shouldReportLifecycleMutationCommitBlocked: Bool

    init(
        request: CjguiInternalLifecycleMutationCommitGateRequest,
        appCommitGate: CjguiInternalAppLifecycleMutationCommitGateDraft,
        windowCommitGate: CjguiInternalWindowLifecycleMutationCommitGateDraft,
        shouldDeferLifecycleMutationCommit: Bool,
        shouldReportLifecycleMutationCommitBlocked: Bool
    ) {
        this.request = request
        this.appCommitGate = appCommitGate
        this.windowCommitGate = windowCommitGate
        this.shouldDeferLifecycleMutationCommit = shouldDeferLifecycleMutationCommit
        this.shouldReportLifecycleMutationCommitBlocked = shouldReportLifecycleMutationCommitBlocked
    }
}

// 内部 lifecycle mutation apply request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 mutation commit gate report。
// - runtime_state.cj 在这里仅作为 cross-owner apply summary owner。
// - 它不拥有 app/window lifecycle mutation semantics。

struct CjguiInternalLifecycleMutationApplyRequest {
    let commitGateReport: CjguiInternalLifecycleMutationCommitGateReport

    init(
        commitGateReport: CjguiInternalLifecycleMutationCommitGateReport
    ) {
        this.commitGateReport = commitGateReport
    }
}

// 内部 lifecycle mutation apply report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 app/window mutation apply intent summary。
// - both-owner apply intent 可由 app/window owner facts 推导。
// - 它不执行 lifecycle mutation, 不 apply state, 不修改 app/window state。

struct CjguiInternalLifecycleMutationApplyReport {
    let request: CjguiInternalLifecycleMutationApplyRequest
    let appApply: CjguiInternalAppLifecycleMutationApplyDraft
    let windowApply: CjguiInternalWindowLifecycleMutationApplyDraft
    let shouldDeferLifecycleMutationApply: Bool
    let shouldReportLifecycleMutationApplyBlocked: Bool

    init(
        request: CjguiInternalLifecycleMutationApplyRequest,
        appApply: CjguiInternalAppLifecycleMutationApplyDraft,
        windowApply: CjguiInternalWindowLifecycleMutationApplyDraft,
        shouldDeferLifecycleMutationApply: Bool,
        shouldReportLifecycleMutationApplyBlocked: Bool
    ) {
        this.request = request
        this.appApply = appApply
        this.windowApply = windowApply
        this.shouldDeferLifecycleMutationApply = shouldDeferLifecycleMutationApply
        this.shouldReportLifecycleMutationApplyBlocked = shouldReportLifecycleMutationApplyBlocked
    }
}

// 内部 lifecycle state mutation request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 mutation apply report 与先前 app/window lifecycle state。
// - runtime_state.cj 只负责 cross-owner result summary。
// - 它不拥有 app/window lifecycle state mutation semantics。

struct CjguiInternalLifecycleStateMutationRequest {
    let applyReport: CjguiInternalLifecycleMutationApplyReport
    let appState: CjguiInternalAppLifecycleState
    let windowState: CjguiInternalWindowLifecycleState

    init(
        applyReport: CjguiInternalLifecycleMutationApplyReport,
        appState: CjguiInternalAppLifecycleState,
        windowState: CjguiInternalWindowLifecycleState
    ) {
        this.applyReport = applyReport
        this.appState = appState
        this.windowState = windowState
    }
}

// 内部 lifecycle state mutation report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只汇总 app/window owner-local immutable-copy mutation result。
// - didMutateLifecycleOwners 不代表 public lifecycle result 或 platform behavior。
// - 它不执行 platform callback, 不 touch queue, 不启动 event loop。

struct CjguiInternalLifecycleStateMutationReport {
    let request: CjguiInternalLifecycleStateMutationRequest
    let appResult: CjguiInternalAppLifecycleMutationResult
    let windowResult: CjguiInternalWindowLifecycleMutationResult
    let didMutateLifecycleOwners: Bool
    let shouldDeferLifecycleMutation: Bool
    let shouldReportLifecycleMutationBlocked: Bool
    let didBuildLifecycleMutationResult: Bool

    init(
        request: CjguiInternalLifecycleStateMutationRequest,
        appResult: CjguiInternalAppLifecycleMutationResult,
        windowResult: CjguiInternalWindowLifecycleMutationResult,
        didMutateLifecycleOwners: Bool,
        shouldDeferLifecycleMutation: Bool,
        shouldReportLifecycleMutationBlocked: Bool,
        didBuildLifecycleMutationResult: Bool
    ) {
        this.request = request
        this.appResult = appResult
        this.windowResult = windowResult
        this.didMutateLifecycleOwners = didMutateLifecycleOwners
        this.shouldDeferLifecycleMutation = shouldDeferLifecycleMutation
        this.shouldReportLifecycleMutationBlocked = shouldReportLifecycleMutationBlocked
        this.didBuildLifecycleMutationResult = didBuildLifecycleMutationResult
    }
}

// 内部 lifecycle state mutation outcome request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 already-produced lifecycle state mutation report。
// - 它不拥有 app/window lifecycle mutation semantics, 不执行 mutation。

struct CjguiInternalLifecycleStateMutationOutcomeRequest {
    let mutationReport: CjguiInternalLifecycleStateMutationReport

    init(
        mutationReport: CjguiInternalLifecycleStateMutationReport
    ) {
        this.mutationReport = mutationReport
    }
}

// 内部 lifecycle state mutation outcome report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 mutation outcome / verification summary。
// - 它不表示 public lifecycle result, 不执行任何新的 mutation。

struct CjguiInternalLifecycleStateMutationOutcomeReport {
    let request: CjguiInternalLifecycleStateMutationOutcomeRequest
    let didMutateAppLifecycle: Bool
    let didMutateWindowLifecycle: Bool
    let didPreserveBlockedLifecycleState: Bool
    let shouldReportLifecycleMutationBlocked: Bool

    init(
        request: CjguiInternalLifecycleStateMutationOutcomeRequest,
        didMutateAppLifecycle: Bool,
        didMutateWindowLifecycle: Bool,
        didPreserveBlockedLifecycleState: Bool,
        shouldReportLifecycleMutationBlocked: Bool
    ) {
        this.request = request
        this.didMutateAppLifecycle = didMutateAppLifecycle
        this.didMutateWindowLifecycle = didMutateWindowLifecycle
        this.didPreserveBlockedLifecycleState = didPreserveBlockedLifecycleState
        this.shouldReportLifecycleMutationBlocked = shouldReportLifecycleMutationBlocked
    }
}

// 内部 lifecycle mutated state publication request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 mutation outcome report。
// - 它不拥有 app/window mutation semantics, 不执行 mutation, 不公开 state。

struct CjguiInternalLifecycleMutatedStatePublicationRequest {
    let outcomeReport: CjguiInternalLifecycleStateMutationOutcomeReport

    init(
        outcomeReport: CjguiInternalLifecycleStateMutationOutcomeReport
    ) {
        this.outcomeReport = outcomeReport
    }
}

// 内部 lifecycle mutated state publication report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 already-produced nextState 是否可作为后续 internal runtime 输入。
// - 它不表示 public state publication, 不写入 runtime global state。

struct CjguiInternalLifecycleMutatedStatePublicationReport {
    let request: CjguiInternalLifecycleMutatedStatePublicationRequest
    let appState: CjguiInternalAppLifecycleState
    let windowState: CjguiInternalWindowLifecycleState
    let shouldPublishAppState: Bool
    let shouldPublishWindowState: Bool
    let shouldDeferPublication: Bool
    let shouldReportPublicationBlocked: Bool
    let didBuildPublicationDraft: Bool

    init(
        request: CjguiInternalLifecycleMutatedStatePublicationRequest,
        appState: CjguiInternalAppLifecycleState,
        windowState: CjguiInternalWindowLifecycleState,
        shouldPublishAppState: Bool,
        shouldPublishWindowState: Bool,
        shouldDeferPublication: Bool,
        shouldReportPublicationBlocked: Bool,
        didBuildPublicationDraft: Bool
    ) {
        this.request = request
        this.appState = appState
        this.windowState = windowState
        this.shouldPublishAppState = shouldPublishAppState
        this.shouldPublishWindowState = shouldPublishWindowState
        this.shouldDeferPublication = shouldDeferPublication
        this.shouldReportPublicationBlocked = shouldReportPublicationBlocked
        this.didBuildPublicationDraft = didBuildPublicationDraft
    }
}

// 内部 runtime state carry-forward request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 mutated state publication report。
// - 它不拥有 app/window mutation semantics, 不执行 mutation, 不写 runtime global state。

func cjguiInternalBuildLifecycleOwnerHandoffRequest(
    lifecycleWorkReport: CjguiInternalLifecycleWorkDraftReport
): CjguiInternalLifecycleOwnerHandoffRequest {
    return CjguiInternalLifecycleOwnerHandoffRequest(lifecycleWorkReport)
}

func cjguiInternalEvaluateLifecycleOwnerHandoff(
    request: CjguiInternalLifecycleOwnerHandoffRequest
): CjguiInternalLifecycleOwnerHandoffReport {
    let draft = request.lifecycleWorkReport.draft
    let appDraft = cjguiInternalBuildAppLifecycleWorkHandoffDraft(
        draft.shouldProcessLifecycleWork,
        draft.shouldDeferLifecycleWork,
        draft.shouldReportLifecycleBlocked
    )
    let windowDraft = cjguiInternalBuildWindowLifecycleWorkHandoffDraft(
        draft.shouldProcessLifecycleWork,
        draft.shouldDeferLifecycleWork,
        draft.shouldReportLifecycleBlocked
    )
    return CjguiInternalLifecycleOwnerHandoffReport(
        request,
        appDraft,
        windowDraft,
        true
    )
}

func cjguiInternalExecuteLifecycleOwnerHandoffDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLifecycleOwnerHandoffReport {
    let lifecycleWorkReport = cjguiInternalExecuteLifecycleWorkDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleOwnerHandoffRequest(
        lifecycleWorkReport
    )
    return cjguiInternalEvaluateLifecycleOwnerHandoff(request)
}

func cjguiInternalExecuteDefaultLifecycleOwnerHandoffDraft(
): CjguiInternalLifecycleOwnerHandoffReport {
    return cjguiInternalExecuteLifecycleOwnerHandoffDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle mutation readiness cross-owner summary:
// - 它只消费 OwnerHandoffReport, 不越级读取 LifecycleWorkDraft 或 lower-level facts。
// - app/window mutation readiness facts 由各自 lifecycle owner module 构建。
// - runtime_state.cj 只负责 cross-owner summary, 不执行 lifecycle mutation。

func cjguiInternalBuildLifecycleMutationReadinessRequest(
    ownerHandoffReport: CjguiInternalLifecycleOwnerHandoffReport
): CjguiInternalLifecycleMutationReadinessRequest {
    return CjguiInternalLifecycleMutationReadinessRequest(ownerHandoffReport)
}

func cjguiInternalEvaluateLifecycleMutationReadiness(
    request: CjguiInternalLifecycleMutationReadinessRequest
): CjguiInternalLifecycleMutationReadinessReport {
    let appReadiness = cjguiInternalBuildAppLifecycleMutationReadinessDraft(
        request.ownerHandoffReport.appDraft
    )
    let windowReadiness = cjguiInternalBuildWindowLifecycleMutationReadinessDraft(
        request.ownerHandoffReport.windowDraft
    )
    return CjguiInternalLifecycleMutationReadinessReport(
        request,
        appReadiness,
        windowReadiness,
        appReadiness.canMutateAppLifecycle && windowReadiness.canMutateWindowLifecycle,
        appReadiness.shouldDeferAppLifecycleMutation || windowReadiness.shouldDeferWindowLifecycleMutation,
        appReadiness.shouldReportAppLifecycleMutationBlocked || windowReadiness.shouldReportWindowLifecycleMutationBlocked,
        true
    )
}

func cjguiInternalExecuteLifecycleMutationReadinessDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLifecycleMutationReadinessReport {
    let ownerHandoffReport = cjguiInternalExecuteLifecycleOwnerHandoffDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleMutationReadinessRequest(
        ownerHandoffReport
    )
    return cjguiInternalEvaluateLifecycleMutationReadiness(request)
}

func cjguiInternalExecuteDefaultLifecycleMutationReadinessDraft(
): CjguiInternalLifecycleMutationReadinessReport {
    return cjguiInternalExecuteLifecycleMutationReadinessDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle mutation plan cross-owner summary:
// - 它只消费 MutationReadinessReport, 不越级读取 OwnerHandoffReport 或 lower-level facts。
// - app/window mutation plan facts 由各自 lifecycle owner module 构建。
// - runtime_state.cj 只负责 cross-owner summary, 不执行 lifecycle mutation。

func cjguiInternalBuildLifecycleMutationPlanRequest(
    readinessReport: CjguiInternalLifecycleMutationReadinessReport
): CjguiInternalLifecycleMutationPlanRequest {
    return CjguiInternalLifecycleMutationPlanRequest(readinessReport)
}

func cjguiInternalEvaluateLifecycleMutationPlan(
    request: CjguiInternalLifecycleMutationPlanRequest
): CjguiInternalLifecycleMutationPlanReport {
    let appPlan = cjguiInternalBuildAppLifecycleMutationPlanDraft(
        request.readinessReport.appReadiness
    )
    let windowPlan = cjguiInternalBuildWindowLifecycleMutationPlanDraft(
        request.readinessReport.windowReadiness
    )
    return CjguiInternalLifecycleMutationPlanReport(
        request,
        appPlan,
        windowPlan,
        appPlan.shouldPlanAppLifecycleMutation && windowPlan.shouldPlanWindowLifecycleMutation,
        appPlan.shouldDeferAppLifecycleMutationPlan || windowPlan.shouldDeferWindowLifecycleMutationPlan,
        appPlan.shouldReportAppLifecycleMutationPlanBlocked || windowPlan.shouldReportWindowLifecycleMutationPlanBlocked,
        true
    )
}

func cjguiInternalExecuteLifecycleMutationPlanDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLifecycleMutationPlanReport {
    let readinessReport = cjguiInternalExecuteLifecycleMutationReadinessDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleMutationPlanRequest(
        readinessReport
    )
    return cjguiInternalEvaluateLifecycleMutationPlan(request)
}

func cjguiInternalExecuteDefaultLifecycleMutationPlanDraft(
): CjguiInternalLifecycleMutationPlanReport {
    return cjguiInternalExecuteLifecycleMutationPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle mutation commit gate cross-owner summary:
// - 它只消费 MutationPlanReport, 不越级读取 MutationReadinessReport 或 lower-level facts。
// - app/window mutation commit gate facts 由各自 lifecycle owner module 构建。
// - runtime_state.cj 只负责 cross-owner summary, 不执行 lifecycle mutation 或 commit。

func cjguiInternalBuildLifecycleMutationCommitGateRequest(
    planReport: CjguiInternalLifecycleMutationPlanReport
): CjguiInternalLifecycleMutationCommitGateRequest {
    return CjguiInternalLifecycleMutationCommitGateRequest(planReport)
}

func cjguiInternalEvaluateLifecycleMutationCommitGate(
    request: CjguiInternalLifecycleMutationCommitGateRequest
): CjguiInternalLifecycleMutationCommitGateReport {
    let appCommitGate = cjguiInternalBuildAppLifecycleMutationCommitGateDraft(
        request.planReport.appPlan
    )
    let windowCommitGate = cjguiInternalBuildWindowLifecycleMutationCommitGateDraft(
        request.planReport.windowPlan
    )
    return CjguiInternalLifecycleMutationCommitGateReport(
        request,
        appCommitGate,
        windowCommitGate,
        appCommitGate.shouldDeferAppLifecycleMutationCommit || windowCommitGate.shouldDeferWindowLifecycleMutationCommit,
        appCommitGate.shouldReportAppLifecycleMutationCommitBlocked || windowCommitGate.shouldReportWindowLifecycleMutationCommitBlocked
    )
}

func cjguiInternalLifecycleMutationCommitGateCanEnterBothOwners(
    report: CjguiInternalLifecycleMutationCommitGateReport
): Bool {
    return report.appCommitGate.canEnterAppLifecycleMutationCommit && report.windowCommitGate.canEnterWindowLifecycleMutationCommit
}

func cjguiInternalExecuteLifecycleMutationCommitGateDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLifecycleMutationCommitGateReport {
    let planReport = cjguiInternalExecuteLifecycleMutationPlanDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleMutationCommitGateRequest(
        planReport
    )
    return cjguiInternalEvaluateLifecycleMutationCommitGate(request)
}

func cjguiInternalExecuteDefaultLifecycleMutationCommitGateDraft(
): CjguiInternalLifecycleMutationCommitGateReport {
    return cjguiInternalExecuteLifecycleMutationCommitGateDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle mutation apply cross-owner summary:
// - 它只消费 CommitGateReport, 不越级读取 MutationPlanReport 或 lower-level facts。
// - app/window mutation apply facts 由各自 lifecycle owner module 构建。
// - runtime_state.cj 只负责 cross-owner summary, 不执行 lifecycle mutation 或 apply state。

func cjguiInternalBuildLifecycleMutationApplyRequest(
    commitGateReport: CjguiInternalLifecycleMutationCommitGateReport
): CjguiInternalLifecycleMutationApplyRequest {
    return CjguiInternalLifecycleMutationApplyRequest(commitGateReport)
}

func cjguiInternalEvaluateLifecycleMutationApply(
    request: CjguiInternalLifecycleMutationApplyRequest
): CjguiInternalLifecycleMutationApplyReport {
    let appApply = cjguiInternalBuildAppLifecycleMutationApplyDraft(
        request.commitGateReport.appCommitGate
    )
    let windowApply = cjguiInternalBuildWindowLifecycleMutationApplyDraft(
        request.commitGateReport.windowCommitGate
    )
    return CjguiInternalLifecycleMutationApplyReport(
        request,
        appApply,
        windowApply,
        appApply.shouldDeferAppLifecycleMutationApply || windowApply.shouldDeferWindowLifecycleMutationApply,
        appApply.shouldReportAppLifecycleMutationApplyBlocked || windowApply.shouldReportWindowLifecycleMutationApplyBlocked
    )
}

func cjguiInternalLifecycleMutationApplyShouldApplyBothOwners(
    report: CjguiInternalLifecycleMutationApplyReport
): Bool {
    return report.appApply.shouldApplyAppLifecycleMutation && report.windowApply.shouldApplyWindowLifecycleMutation
}

func cjguiInternalExecuteLifecycleMutationApplyDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLifecycleMutationApplyReport {
    let commitGateReport = cjguiInternalExecuteLifecycleMutationCommitGateDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleMutationApplyRequest(
        commitGateReport
    )
    return cjguiInternalEvaluateLifecycleMutationApply(request)
}

func cjguiInternalExecuteDefaultLifecycleMutationApplyDraft(
): CjguiInternalLifecycleMutationApplyReport {
    return cjguiInternalExecuteLifecycleMutationApplyDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle state mutation cross-owner summary:
// - 它只消费 ApplyReport 与先前 app/window state。
// - app/window state copy transition 分别由 lifecycle owner modules 执行。
// - runtime_state.cj 不拥有 app/window mutation semantics, 不做 in-place mutation。

func cjguiInternalBuildLifecycleStateMutationRequest(
    applyReport: CjguiInternalLifecycleMutationApplyReport,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalLifecycleStateMutationRequest {
    return CjguiInternalLifecycleStateMutationRequest(
        applyReport,
        appState,
        windowState
    )
}

func cjguiInternalEvaluateLifecycleStateMutation(
    request: CjguiInternalLifecycleStateMutationRequest
): CjguiInternalLifecycleStateMutationReport {
    let appResult = cjguiInternalApplyAppLifecycleMutationDraft(
        request.appState,
        request.applyReport.appApply
    )
    let windowResult = cjguiInternalApplyWindowLifecycleMutationDraft(
        request.windowState,
        request.applyReport.windowApply
    )
    return CjguiInternalLifecycleStateMutationReport(
        request,
        appResult,
        windowResult,
        appResult.didMutateAppLifecycle && windowResult.didMutateWindowLifecycle,
        appResult.shouldDeferAppLifecycleMutation || windowResult.shouldDeferWindowLifecycleMutation,
        appResult.shouldReportAppLifecycleMutationBlocked || windowResult.shouldReportWindowLifecycleMutationBlocked,
        true
    )
}

func cjguiInternalExecuteLifecycleStateMutationDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalLifecycleStateMutationReport {
    let applyReport = cjguiInternalExecuteLifecycleMutationApplyDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleStateMutationRequest(
        applyReport,
        appState,
        windowState
    )
    return cjguiInternalEvaluateLifecycleStateMutation(request)
}

func cjguiInternalExecuteDefaultLifecycleStateMutationDraft(
): CjguiInternalLifecycleStateMutationReport {
    return cjguiInternalExecuteLifecycleStateMutationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(),
        CjguiInternalWindowLifecycleState()
    )
}

// 内部 lifecycle state mutation outcome draft:
// - 它只消费 StateMutationReport, 不越级读取 ApplyReport 或 lower-level facts。
// - 它只聚合 / 验证 already-produced owner mutation results。
// - 它不执行新的 mutation, 不修改 app/window state。

func cjguiInternalBuildLifecycleStateMutationOutcomeRequest(
    mutationReport: CjguiInternalLifecycleStateMutationReport
): CjguiInternalLifecycleStateMutationOutcomeRequest {
    return CjguiInternalLifecycleStateMutationOutcomeRequest(mutationReport)
}

func cjguiInternalEvaluateLifecycleStateMutationOutcome(
    request: CjguiInternalLifecycleStateMutationOutcomeRequest
): CjguiInternalLifecycleStateMutationOutcomeReport {
    let appDidMutate = request.mutationReport.appResult.didMutateAppLifecycle
    let windowDidMutate = request.mutationReport.windowResult.didMutateWindowLifecycle
    let shouldReportBlocked = request.mutationReport.shouldReportLifecycleMutationBlocked
    let didPreserveBlockedState = shouldReportBlocked == false || (appDidMutate == false && windowDidMutate == false)
    return CjguiInternalLifecycleStateMutationOutcomeReport(
        request,
        appDidMutate,
        windowDidMutate,
        didPreserveBlockedState,
        shouldReportBlocked
    )
}

func cjguiInternalLifecycleStateMutationOutcomeDidMutateBothOwners(
    report: CjguiInternalLifecycleStateMutationOutcomeReport
): Bool {
    return report.didMutateAppLifecycle && report.didMutateWindowLifecycle
}

func cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalLifecycleStateMutationOutcomeReport {
    let mutationReport = cjguiInternalExecuteLifecycleStateMutationDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent,
        appState,
        windowState
    )
    let request = cjguiInternalBuildLifecycleStateMutationOutcomeRequest(
        mutationReport
    )
    return cjguiInternalEvaluateLifecycleStateMutationOutcome(request)
}

func cjguiInternalExecuteDefaultLifecycleStateMutationOutcomeDraft(
): CjguiInternalLifecycleStateMutationOutcomeReport {
    return cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(),
        CjguiInternalWindowLifecycleState()
    )
}

// 内部 lifecycle mutated state publication draft:
// - 它只消费 OutcomeReport, 不越级读取 ApplyReport 或 lower-level facts。
// - app/window state 只来自 already-produced owner mutation result nextState。
// - 它不执行新的 mutation, 不修改 app/window state, 不公开 state。

func cjguiInternalBuildLifecycleMutatedStatePublicationRequest(
    outcomeReport: CjguiInternalLifecycleStateMutationOutcomeReport
): CjguiInternalLifecycleMutatedStatePublicationRequest {
    return CjguiInternalLifecycleMutatedStatePublicationRequest(outcomeReport)
}

func cjguiInternalEvaluateLifecycleMutatedStatePublication(
    request: CjguiInternalLifecycleMutatedStatePublicationRequest
): CjguiInternalLifecycleMutatedStatePublicationReport {
    let outcome = request.outcomeReport
    return CjguiInternalLifecycleMutatedStatePublicationReport(
        request,
        outcome.request.mutationReport.appResult.nextState,
        outcome.request.mutationReport.windowResult.nextState,
        outcome.didMutateAppLifecycle,
        outcome.didMutateWindowLifecycle,
        outcome.shouldReportLifecycleMutationBlocked,
        outcome.shouldReportLifecycleMutationBlocked,
        true
    )
}

func cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalLifecycleMutatedStatePublicationReport {
    let outcomeReport = cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent,
        appState,
        windowState
    )
    let request = cjguiInternalBuildLifecycleMutatedStatePublicationRequest(
        outcomeReport
    )
    return cjguiInternalEvaluateLifecycleMutatedStatePublication(request)
}

func cjguiInternalExecuteDefaultLifecycleMutatedStatePublicationDraft(
): CjguiInternalLifecycleMutatedStatePublicationReport {
    return cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(),
        CjguiInternalWindowLifecycleState()
    )
}

// 内部 runtime state carry-forward draft:
// - 它只消费 PublicationReport, 不越级读取 OutcomeReport 或 lower-level facts。
// - candidate state 只来自 publication report 的 app/window state。
// - 它不执行新的 mutation, 不公开 state, 不写 runtime global state。
