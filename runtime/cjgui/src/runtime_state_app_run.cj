package cjgui

struct CjguiInternalRuntimeRunIntent {
    let report: CjguiInternalRuntimeDriverReport
    let mayRequestRuntimeRun: Bool
    let shouldContinueInternalCycles: Bool
    let shouldSurfaceBlockedReport: Bool
    let didObserveInternalProgress: Bool

    init(
        report: CjguiInternalRuntimeDriverReport,
        mayRequestRuntimeRun: Bool,
        shouldContinueInternalCycles: Bool,
        shouldSurfaceBlockedReport: Bool,
        didObserveInternalProgress: Bool
    ) {
        this.report = report
        this.mayRequestRuntimeRun = mayRequestRuntimeRun
        this.shouldContinueInternalCycles = shouldContinueInternalCycles
        this.shouldSurfaceBlockedReport = shouldSurfaceBlockedReport
        this.didObserveInternalProgress = didObserveInternalProgress
    }
}

// 内部 runtime run request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只把 run intent 包装为 internal run request summary。
// - isRequestAllowed 只来自 intent.mayRequestRuntimeRun。
// - 它不是 public run() 调用、event loop start、platform callback
//   或 queue item。

struct CjguiInternalRuntimeRunRequest {
    let intent: CjguiInternalRuntimeRunIntent
    let isRequestAllowed: Bool

    init(
        intent: CjguiInternalRuntimeRunIntent,
        isRequestAllowed: Bool
    ) {
        this.intent = intent
        this.isRequestAllowed = isRequestAllowed
    }
}

// 内部 runtime run request report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 internal request evaluation summary。
// - 它不启动 runtime, 不循环, 不调用平台。

struct CjguiInternalRuntimeRunRequestReport {
    let request: CjguiInternalRuntimeRunRequest
    let didAcceptRequest: Bool
    let shouldDeferRequest: Bool
    let shouldSurfaceBlockedReport: Bool
    let didObserveInternalProgress: Bool

    init(
        request: CjguiInternalRuntimeRunRequest,
        didAcceptRequest: Bool,
        shouldDeferRequest: Bool,
        shouldSurfaceBlockedReport: Bool,
        didObserveInternalProgress: Bool
    ) {
        this.request = request
        this.didAcceptRequest = didAcceptRequest
        this.shouldDeferRequest = shouldDeferRequest
        this.shouldSurfaceBlockedReport = shouldSurfaceBlockedReport
        this.didObserveInternalProgress = didObserveInternalProgress
    }
}

// 内部 runtime shutdown intent:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 shutdown / cancellation 的脱水 intent summary。
// - 它不表示真实 app shutdown、event loop stop、queue drain 或
//   platform close callback。

struct CjguiInternalRuntimeShutdownIntent {
    let shouldRequestShutdown: Bool
    let shouldRequestCancellation: Bool

    init(
        shouldRequestShutdown: Bool,
        shouldRequestCancellation: Bool
    ) {
        this.shouldRequestShutdown = shouldRequestShutdown
        this.shouldRequestCancellation = shouldRequestCancellation
    }
}

// 内部 runtime shutdown request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只把 shutdown intent 包装为 internal request summary。
// - 它不执行 shutdown, 不取消 task, 不消费 queue。

struct CjguiInternalRuntimeShutdownRequest {
    let intent: CjguiInternalRuntimeShutdownIntent
    let isShutdownRequested: Bool
    let isCancellationRequested: Bool

    init(
        intent: CjguiInternalRuntimeShutdownIntent,
        isShutdownRequested: Bool,
        isCancellationRequested: Bool
    ) {
        this.intent = intent
        this.isShutdownRequested = isShutdownRequested
        this.isCancellationRequested = isCancellationRequested
    }
}

// 内部 runtime shutdown report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 shutdown/cancel request 对 run request 的内部影响。
// - 它不是真实 error system, 不执行 shutdown 或 cancellation。

struct CjguiInternalRuntimeShutdownReport {
    let request: CjguiInternalRuntimeShutdownRequest
    let shouldDeferRunRequest: Bool
    let shouldEnterShutdownPath: Bool
    let shouldEnterCancellationPath: Bool

    init(
        request: CjguiInternalRuntimeShutdownRequest,
        shouldDeferRunRequest: Bool,
        shouldEnterShutdownPath: Bool,
        shouldEnterCancellationPath: Bool
    ) {
        this.request = request
        this.shouldDeferRunRequest = shouldDeferRunRequest
        this.shouldEnterShutdownPath = shouldEnterShutdownPath
        this.shouldEnterCancellationPath = shouldEnterCancellationPath
    }
}

// 内部 run boundary request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只聚合 internal run request report 与 shutdown/cancellation report。
// - 它不表示 public run() request、event loop request 或 platform callback。

struct CjguiInternalRunBoundaryRequest {
    let runRequestReport: CjguiInternalRuntimeRunRequestReport
    let shutdownReport: CjguiInternalRuntimeShutdownReport

    init(
        runRequestReport: CjguiInternalRuntimeRunRequestReport,
        shutdownReport: CjguiInternalRuntimeShutdownReport
    ) {
        this.runRequestReport = runRequestReport
        this.shutdownReport = shutdownReport
    }
}

// 内部 run boundary report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 internal run boundary readiness summary。
// - 它不执行 run, 不启动 loop, 不触发 shutdown。

struct CjguiInternalRunBoundaryReport {
    let request: CjguiInternalRunBoundaryRequest
    let isBoundaryOpen: Bool
    let isBoundaryDeferred: Bool
    let isBoundaryBlocked: Bool
    let isBlockedByRunRequest: Bool
    let isBlockedByShutdown: Bool
    let isBlockedByCancellation: Bool

    init(
        request: CjguiInternalRunBoundaryRequest,
        isBoundaryOpen: Bool,
        isBoundaryDeferred: Bool,
        isBoundaryBlocked: Bool,
        isBlockedByRunRequest: Bool,
        isBlockedByShutdown: Bool,
        isBlockedByCancellation: Bool
    ) {
        this.request = request
        this.isBoundaryOpen = isBoundaryOpen
        this.isBoundaryDeferred = isBoundaryDeferred
        this.isBoundaryBlocked = isBoundaryBlocked
        this.isBlockedByRunRequest = isBlockedByRunRequest
        this.isBlockedByShutdown = isBlockedByShutdown
        this.isBlockedByCancellation = isBlockedByCancellation
    }
}

// 内部 app run surface state:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只从 run boundary report 投影 app-run surface facts。
// - 它不表示真实 app running 状态、event loop active 或 platform app object。

struct CjguiInternalAppRunState {
    let boundaryReport: CjguiInternalRunBoundaryReport
    let isAppRunAllowed: Bool
    let isAppRunDeferred: Bool
    let isAppRunBlocked: Bool

    init(
        boundaryReport: CjguiInternalRunBoundaryReport,
        isAppRunAllowed: Bool,
        isAppRunDeferred: Bool,
        isAppRunBlocked: Bool
    ) {
        this.boundaryReport = boundaryReport
        this.isAppRunAllowed = isAppRunAllowed
        this.isAppRunDeferred = isAppRunDeferred
        this.isAppRunBlocked = isAppRunBlocked
    }
}

// 内部 app run request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 internal run boundary report。
// - 它不是 public run() request, 也不是 platform run request。

struct CjguiInternalAppRunRequest {
    let boundaryReport: CjguiInternalRunBoundaryReport

    init(
        boundaryReport: CjguiInternalRunBoundaryReport
    ) {
        this.boundaryReport = boundaryReport
    }
}

// 内部 app run report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 internal app run surface evaluation summary。
// - 它不执行 run, 不启动 loop, 不调用平台。

struct CjguiInternalAppRunReport {
    let request: CjguiInternalAppRunRequest
    let state: CjguiInternalAppRunState
    let didAcceptAppRun: Bool
    let shouldDeferAppRun: Bool
    let shouldReportAppRunBlocked: Bool

    init(
        request: CjguiInternalAppRunRequest,
        state: CjguiInternalAppRunState,
        didAcceptAppRun: Bool,
        shouldDeferAppRun: Bool,
        shouldReportAppRunBlocked: Bool
    ) {
        this.request = request
        this.state = state
        this.didAcceptAppRun = didAcceptAppRun
        this.shouldDeferAppRun = shouldDeferAppRun
        this.shouldReportAppRunBlocked = shouldReportAppRunBlocked
    }
}

// 内部 app run controller request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 AppRun surface report。
// - 它不是 public run request、event loop task、platform callback 或 queue item。

struct CjguiInternalAppRunControllerRequest {
    let appRunReport: CjguiInternalAppRunReport

    init(
        appRunReport: CjguiInternalAppRunReport
    ) {
        this.appRunReport = appRunReport
    }
}

// 内部 app run controller decision:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只从 AppRun report 派生 internal next-action summary。
// - 它不执行 accepted / deferred / blocked action, 也不是 scheduler decision。

struct CjguiInternalAppRunControllerDecision {
    let shouldEnterAcceptedPath: Bool
    let shouldEnterDeferredPath: Bool
    let shouldEnterBlockedPath: Bool
    let shouldRequestFutureRunBoundary: Bool

    init(
        shouldEnterAcceptedPath: Bool,
        shouldEnterDeferredPath: Bool,
        shouldEnterBlockedPath: Bool,
        shouldRequestFutureRunBoundary: Bool
    ) {
        this.shouldEnterAcceptedPath = shouldEnterAcceptedPath
        this.shouldEnterDeferredPath = shouldEnterDeferredPath
        this.shouldEnterBlockedPath = shouldEnterBlockedPath
        this.shouldRequestFutureRunBoundary = shouldRequestFutureRunBoundary
    }
}

// 内部 app run controller report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 controller draft evaluation summary。
// - didEvaluateController 只表示 internal evaluation completed, 不表示 run loop started。

struct CjguiInternalAppRunControllerReport {
    let request: CjguiInternalAppRunControllerRequest
    let decision: CjguiInternalAppRunControllerDecision
    let didEvaluateController: Bool

    init(
        request: CjguiInternalAppRunControllerRequest,
        decision: CjguiInternalAppRunControllerDecision,
        didEvaluateController: Bool
    ) {
        this.request = request
        this.decision = decision
        this.didEvaluateController = didEvaluateController
    }
}

// 内部 app run execution plan request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 AppRun controller report。
// - 它不是 public run request、event loop task、platform callback 或 queue item。

struct CjguiInternalAppRunExecutionPlanRequest {
    let controllerReport: CjguiInternalAppRunControllerReport

    init(
        controllerReport: CjguiInternalAppRunControllerReport
    ) {
        this.controllerReport = controllerReport
    }
}

// 内部 app run execution plan:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 future execution phases 的脱水 internal plan。
// - shouldEnterRunLoopDraft 不是真实 event loop, 本 struct 不执行任何阶段。

struct CjguiInternalAppRunExecutionPlan {
    let shouldPrepareRuntime: Bool
    let shouldEnterRunLoopDraft: Bool
    let shouldDeferExecution: Bool
    let shouldReportBlockedExecution: Bool
    let shouldRequestFutureBoundary: Bool

    init(
        shouldPrepareRuntime: Bool,
        shouldEnterRunLoopDraft: Bool,
        shouldDeferExecution: Bool,
        shouldReportBlockedExecution: Bool,
        shouldRequestFutureBoundary: Bool
    ) {
        this.shouldPrepareRuntime = shouldPrepareRuntime
        this.shouldEnterRunLoopDraft = shouldEnterRunLoopDraft
        this.shouldDeferExecution = shouldDeferExecution
        this.shouldReportBlockedExecution = shouldReportBlockedExecution
        this.shouldRequestFutureBoundary = shouldRequestFutureBoundary
    }
}

// 内部 app run execution plan report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 plan draft 已构建。
// - didBuildPlan 只表示 internal planning completed, 不表示 plan 已执行。

struct CjguiInternalAppRunExecutionPlanReport {
    let request: CjguiInternalAppRunExecutionPlanRequest
    let plan: CjguiInternalAppRunExecutionPlan
    let didBuildPlan: Bool

    init(
        request: CjguiInternalAppRunExecutionPlanRequest,
        plan: CjguiInternalAppRunExecutionPlan,
        didBuildPlan: Bool
    ) {
        this.request = request
        this.plan = plan
        this.didBuildPlan = didBuildPlan
    }
}

// 内部 app run dispatch request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 AppRun execution plan report。
// - 它不是 queue item、event loop task、platform callback 或 public run request。

struct CjguiInternalAppRunDispatchRequest {
    let planReport: CjguiInternalAppRunExecutionPlanReport

    init(
        planReport: CjguiInternalAppRunExecutionPlanReport
    ) {
        this.planReport = planReport
    }
}

// 内部 app run dispatch summary:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 dispatch-facing 脱水 summary。
// - shouldDispatchRunLoopDraft 不是真实 event loop, 本 struct 不执行 dispatch。

struct CjguiInternalAppRunDispatchSummary {
    let shouldDispatchPrepareRuntime: Bool
    let shouldDispatchRunLoopDraft: Bool
    let shouldDispatchDeferredNotice: Bool
    let shouldDispatchBlockedNotice: Bool
    let shouldDispatchFutureBoundaryRequest: Bool

    init(
        shouldDispatchPrepareRuntime: Bool,
        shouldDispatchRunLoopDraft: Bool,
        shouldDispatchDeferredNotice: Bool,
        shouldDispatchBlockedNotice: Bool,
        shouldDispatchFutureBoundaryRequest: Bool
    ) {
        this.shouldDispatchPrepareRuntime = shouldDispatchPrepareRuntime
        this.shouldDispatchRunLoopDraft = shouldDispatchRunLoopDraft
        this.shouldDispatchDeferredNotice = shouldDispatchDeferredNotice
        this.shouldDispatchBlockedNotice = shouldDispatchBlockedNotice
        this.shouldDispatchFutureBoundaryRequest = shouldDispatchFutureBoundaryRequest
    }
}

// 内部 app run dispatch report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 dispatch summary 已构建。
// - didBuildDispatchSummary 只表示 internal dispatch planning completed。

struct CjguiInternalAppRunDispatchReport {
    let request: CjguiInternalAppRunDispatchRequest
    let summary: CjguiInternalAppRunDispatchSummary
    let didBuildDispatchSummary: Bool

    init(
        request: CjguiInternalAppRunDispatchRequest,
        summary: CjguiInternalAppRunDispatchSummary,
        didBuildDispatchSummary: Bool
    ) {
        this.request = request
        this.summary = summary
        this.didBuildDispatchSummary = didBuildDispatchSummary
    }
}

// 内部 run loop draft request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 AppRun dispatch report。
// - 它不是 real event loop request、queue item、platform callback 或 scheduler task。

func cjguiInternalBuildRuntimeRunIntent(
    report: CjguiInternalRuntimeDriverReport
): CjguiInternalRuntimeRunIntent {
    return CjguiInternalRuntimeRunIntent(
        report,
        report.isReadyForNextInternalPass,
        report.shouldRequestNextCycle,
        report.shouldReportBlocked,
        report.didObserveProgress
    )
}

func cjguiInternalExecuteRuntimeRunIntentDraft(
    request: CjguiInternalRuntimeDriverRequest,
    input: CjguiInternalRuntimeDriverInput,
    policy: CjguiInternalRuntimeDriverPolicy
): CjguiInternalRuntimeRunIntent {
    let report = cjguiInternalExecuteRuntimeDriverPassReport(
        request,
        input,
        policy
    )
    return cjguiInternalBuildRuntimeRunIntent(report)
}

func cjguiInternalExecuteDefaultRuntimeRunIntentDraft(
): CjguiInternalRuntimeRunIntent {
    return cjguiInternalExecuteRuntimeRunIntentDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
}

// 内部 runtime run request builder:
// - 它只把 run intent 包装为 request summary。
// - isRequestAllowed 等价于 intent.mayRequestRuntimeRun。
// - 它不实现 run(), 不启动 event loop, 不消费 queue。

func cjguiInternalBuildRuntimeRunRequest(
    intent: CjguiInternalRuntimeRunIntent
): CjguiInternalRuntimeRunRequest {
    return CjguiInternalRuntimeRunRequest(
        intent,
        intent.mayRequestRuntimeRun
    )
}

func cjguiInternalEvaluateRuntimeRunRequest(
    request: CjguiInternalRuntimeRunRequest
): CjguiInternalRuntimeRunRequestReport {
    if (request.isRequestAllowed) {
        return CjguiInternalRuntimeRunRequestReport(
            request,
            true,
            false,
            request.intent.shouldSurfaceBlockedReport,
            request.intent.didObserveInternalProgress
        )
    }

    return CjguiInternalRuntimeRunRequestReport(
        request,
        false,
        true,
        request.intent.shouldSurfaceBlockedReport,
        request.intent.didObserveInternalProgress
    )
}

func cjguiInternalExecuteRuntimeRunRequestDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    input: CjguiInternalRuntimeDriverInput,
    policy: CjguiInternalRuntimeDriverPolicy
): CjguiInternalRuntimeRunRequestReport {
    let intent = cjguiInternalExecuteRuntimeRunIntentDraft(
        driverRequest,
        input,
        policy
    )
    let request = cjguiInternalBuildRuntimeRunRequest(intent)
    return cjguiInternalEvaluateRuntimeRunRequest(request)
}

func cjguiInternalExecuteDefaultRuntimeRunRequestDraft(
): CjguiInternalRuntimeRunRequestReport {
    return cjguiInternalExecuteRuntimeRunRequestDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
}

func cjguiInternalDefaultRuntimeShutdownIntent(
): CjguiInternalRuntimeShutdownIntent {
    return CjguiInternalRuntimeShutdownIntent(false, false)
}

func cjguiInternalBuildRuntimeShutdownIntent(
    shouldRequestShutdown: Bool,
    shouldRequestCancellation: Bool
): CjguiInternalRuntimeShutdownIntent {
    return CjguiInternalRuntimeShutdownIntent(
        shouldRequestShutdown,
        shouldRequestCancellation
    )
}

func cjguiInternalBuildRuntimeShutdownRequest(
    intent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalRuntimeShutdownRequest {
    return CjguiInternalRuntimeShutdownRequest(
        intent,
        intent.shouldRequestShutdown,
        intent.shouldRequestCancellation
    )
}

func cjguiInternalEvaluateRuntimeShutdownRequest(
    request: CjguiInternalRuntimeShutdownRequest
): CjguiInternalRuntimeShutdownReport {
    if (request.isShutdownRequested) {
        return CjguiInternalRuntimeShutdownReport(
            request,
            true,
            true,
            request.isCancellationRequested
        )
    }

    if (request.isCancellationRequested) {
        return CjguiInternalRuntimeShutdownReport(
            request,
            true,
            false,
            true
        )
    }

    return CjguiInternalRuntimeShutdownReport(
        request,
        false,
        false,
        false
    )
}

func cjguiInternalBuildRunBoundaryRequest(
    runRequestReport: CjguiInternalRuntimeRunRequestReport,
    shutdownReport: CjguiInternalRuntimeShutdownReport
): CjguiInternalRunBoundaryRequest {
    return CjguiInternalRunBoundaryRequest(
        runRequestReport,
        shutdownReport
    )
}

// 内部 run boundary evaluator:
// - 它只聚合 run request report 与 shutdown report。
// - open path 要求 run request accepted 且 shutdown report 不要求 defer。
// - blocked / deferred 只是 internal summary, 不是真实 error system。

func cjguiInternalEvaluateRunBoundaryRequest(
    request: CjguiInternalRunBoundaryRequest
): CjguiInternalRunBoundaryReport {
    if (request.runRequestReport.didAcceptRequest) {
        if (request.shutdownReport.shouldDeferRunRequest == false) {
            return CjguiInternalRunBoundaryReport(
                request,
                true,
                false,
                false,
                false,
                false,
                false
            )
        }
    }

    if (request.runRequestReport.shouldDeferRequest) {
        return CjguiInternalRunBoundaryReport(
            request,
            false,
            true,
            true,
            true,
            request.shutdownReport.shouldEnterShutdownPath,
            request.shutdownReport.shouldEnterCancellationPath
        )
    }

    if (request.shutdownReport.shouldDeferRunRequest) {
        return CjguiInternalRunBoundaryReport(
            request,
            false,
            true,
            true,
            false,
            request.shutdownReport.shouldEnterShutdownPath,
            request.shutdownReport.shouldEnterCancellationPath
        )
    }

    return CjguiInternalRunBoundaryReport(
        request,
        false,
        false,
        true,
        false,
        request.shutdownReport.shouldEnterShutdownPath,
        request.shutdownReport.shouldEnterCancellationPath
    )
}

func cjguiInternalExecuteRunBoundaryDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalRunBoundaryReport {
    let runRequestReport = cjguiInternalExecuteRuntimeRunRequestDraft(
        driverRequest,
        driverInput,
        driverPolicy
    )
    let shutdownRequest = cjguiInternalBuildRuntimeShutdownRequest(
        shutdownIntent
    )
    let shutdownReport = cjguiInternalEvaluateRuntimeShutdownRequest(
        shutdownRequest
    )
    let request = cjguiInternalBuildRunBoundaryRequest(
        runRequestReport,
        shutdownReport
    )
    return cjguiInternalEvaluateRunBoundaryRequest(request)
}

func cjguiInternalExecuteDefaultRunBoundaryDraft(
): CjguiInternalRunBoundaryReport {
    return cjguiInternalExecuteRunBoundaryDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 app run surface state builder:
// - 它只消费 run boundary report, 不绕过 boundary 读取 lower-level facts。
// - 它不执行 run(), 不启动 event loop, 不消费 queue, 不调用平台。

func cjguiInternalBuildAppRunState(
    boundaryReport: CjguiInternalRunBoundaryReport
): CjguiInternalAppRunState {
    return CjguiInternalAppRunState(
        boundaryReport,
        boundaryReport.isBoundaryOpen,
        boundaryReport.isBoundaryDeferred,
        boundaryReport.isBoundaryBlocked
    )
}

func cjguiInternalBuildAppRunRequest(
    boundaryReport: CjguiInternalRunBoundaryReport
): CjguiInternalAppRunRequest {
    return CjguiInternalAppRunRequest(boundaryReport)
}

func cjguiInternalEvaluateAppRunRequest(
    request: CjguiInternalAppRunRequest
): CjguiInternalAppRunReport {
    let state = cjguiInternalBuildAppRunState(request.boundaryReport)
    return CjguiInternalAppRunReport(
        request,
        state,
        state.isAppRunAllowed,
        state.isAppRunDeferred,
        state.isAppRunBlocked
    )
}

func cjguiInternalExecuteAppRunSurfaceDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalAppRunReport {
    let boundaryReport = cjguiInternalExecuteRunBoundaryDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildAppRunRequest(boundaryReport)
    return cjguiInternalEvaluateAppRunRequest(request)
}

func cjguiInternalExecuteDefaultAppRunSurfaceDraft(
): CjguiInternalAppRunReport {
    return cjguiInternalExecuteAppRunSurfaceDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 app run controller draft:
// - 它只消费 AppRun report, 不越级读取 RunBoundaryReport 或 lower-level facts。
// - 它只派生 next-action summary, 不执行 action、不启动 loop、不调用平台。

func cjguiInternalBuildAppRunControllerRequest(
    appRunReport: CjguiInternalAppRunReport
): CjguiInternalAppRunControllerRequest {
    return CjguiInternalAppRunControllerRequest(appRunReport)
}

func cjguiInternalDecideAppRunController(
    request: CjguiInternalAppRunControllerRequest
): CjguiInternalAppRunControllerDecision {
    let appRunReport = request.appRunReport
    return CjguiInternalAppRunControllerDecision(
        appRunReport.didAcceptAppRun,
        appRunReport.shouldDeferAppRun,
        appRunReport.shouldReportAppRunBlocked,
        appRunReport.didAcceptAppRun
    )
}

func cjguiInternalEvaluateAppRunController(
    request: CjguiInternalAppRunControllerRequest
): CjguiInternalAppRunControllerReport {
    let decision = cjguiInternalDecideAppRunController(request)
    return CjguiInternalAppRunControllerReport(
        request,
        decision,
        true
    )
}

func cjguiInternalExecuteAppRunControllerDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalAppRunControllerReport {
    let appRunReport = cjguiInternalExecuteAppRunSurfaceDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildAppRunControllerRequest(appRunReport)
    return cjguiInternalEvaluateAppRunController(request)
}

func cjguiInternalExecuteDefaultAppRunControllerDraft(
): CjguiInternalAppRunControllerReport {
    return cjguiInternalExecuteAppRunControllerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 app run execution plan draft:
// - 它只消费 AppRun controller report, 不越级读取 AppRunReport / RunBoundaryReport。
// - 它只构建 future execution plan summary, 不执行 plan、不启动 loop、不调用平台。

func cjguiInternalBuildAppRunExecutionPlanRequest(
    controllerReport: CjguiInternalAppRunControllerReport
): CjguiInternalAppRunExecutionPlanRequest {
    return CjguiInternalAppRunExecutionPlanRequest(controllerReport)
}

func cjguiInternalBuildAppRunExecutionPlan(
    request: CjguiInternalAppRunExecutionPlanRequest
): CjguiInternalAppRunExecutionPlan {
    let decision = request.controllerReport.decision
    return CjguiInternalAppRunExecutionPlan(
        decision.shouldEnterAcceptedPath,
        decision.shouldEnterAcceptedPath,
        decision.shouldEnterDeferredPath,
        decision.shouldEnterBlockedPath,
        decision.shouldRequestFutureRunBoundary
    )
}

func cjguiInternalEvaluateAppRunExecutionPlan(
    request: CjguiInternalAppRunExecutionPlanRequest
): CjguiInternalAppRunExecutionPlanReport {
    let plan = cjguiInternalBuildAppRunExecutionPlan(request)
    return CjguiInternalAppRunExecutionPlanReport(
        request,
        plan,
        true
    )
}

func cjguiInternalExecuteAppRunExecutionPlanDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalAppRunExecutionPlanReport {
    let controllerReport = cjguiInternalExecuteAppRunControllerDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildAppRunExecutionPlanRequest(
        controllerReport
    )
    return cjguiInternalEvaluateAppRunExecutionPlan(request)
}

func cjguiInternalExecuteDefaultAppRunExecutionPlanDraft(
): CjguiInternalAppRunExecutionPlanReport {
    return cjguiInternalExecuteAppRunExecutionPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 app run dispatch draft:
// - 它只消费 AppRun execution plan report, 不越级读取 ControllerReport。
// - 它只构建 dispatch summary, 不执行 dispatch、不写 queue、不调用平台。

func cjguiInternalBuildAppRunDispatchRequest(
    planReport: CjguiInternalAppRunExecutionPlanReport
): CjguiInternalAppRunDispatchRequest {
    return CjguiInternalAppRunDispatchRequest(planReport)
}

func cjguiInternalBuildAppRunDispatchSummary(
    request: CjguiInternalAppRunDispatchRequest
): CjguiInternalAppRunDispatchSummary {
    let plan = request.planReport.plan
    return CjguiInternalAppRunDispatchSummary(
        plan.shouldPrepareRuntime,
        plan.shouldEnterRunLoopDraft,
        plan.shouldDeferExecution,
        plan.shouldReportBlockedExecution,
        plan.shouldRequestFutureBoundary
    )
}

func cjguiInternalEvaluateAppRunDispatch(
    request: CjguiInternalAppRunDispatchRequest
): CjguiInternalAppRunDispatchReport {
    let summary = cjguiInternalBuildAppRunDispatchSummary(request)
    return CjguiInternalAppRunDispatchReport(
        request,
        summary,
        true
    )
}

func cjguiInternalExecuteAppRunDispatchDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalAppRunDispatchReport {
    let planReport = cjguiInternalExecuteAppRunExecutionPlanDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildAppRunDispatchRequest(
        planReport
    )
    return cjguiInternalEvaluateAppRunDispatch(request)
}

func cjguiInternalExecuteDefaultAppRunDispatchDraft(
): CjguiInternalAppRunDispatchReport {
    return cjguiInternalExecuteAppRunDispatchDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 run loop draft:
// - 它只消费 AppRun dispatch report, 不越级读取 ExecutionPlanReport。
// - 它只构建 loop-intent summary, 不执行 loop、不写 queue、不调用平台。
