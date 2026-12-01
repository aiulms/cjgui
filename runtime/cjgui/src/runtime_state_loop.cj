package cjgui

struct CjguiInternalRunLoopDraftRequest {
    let dispatchReport: CjguiInternalAppRunDispatchReport

    init(
        dispatchReport: CjguiInternalAppRunDispatchReport
    ) {
        this.dispatchReport = dispatchReport
    }
}

// 内部 run loop draft intent:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 loop-intent 脱水 summary。
// - shouldEnterLoopDraft 不是真实 event loop, 本 struct 不启动 loop。

struct CjguiInternalRunLoopDraftIntent {
    let shouldEnterLoopDraft: Bool
    let shouldDeferLoopDraft: Bool
    let shouldReportLoopBlocked: Bool
    let shouldRequestFutureBoundary: Bool

    init(
        shouldEnterLoopDraft: Bool,
        shouldDeferLoopDraft: Bool,
        shouldReportLoopBlocked: Bool,
        shouldRequestFutureBoundary: Bool
    ) {
        this.shouldEnterLoopDraft = shouldEnterLoopDraft
        this.shouldDeferLoopDraft = shouldDeferLoopDraft
        this.shouldReportLoopBlocked = shouldReportLoopBlocked
        this.shouldRequestFutureBoundary = shouldRequestFutureBoundary
    }
}

// 内部 run loop draft report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 loop draft 已构建。
// - didBuildLoopDraft 只表示 internal loop-intent planning completed。

struct CjguiInternalRunLoopDraftReport {
    let request: CjguiInternalRunLoopDraftRequest
    let intent: CjguiInternalRunLoopDraftIntent
    let didBuildLoopDraft: Bool

    init(
        request: CjguiInternalRunLoopDraftRequest,
        intent: CjguiInternalRunLoopDraftIntent,
        didBuildLoopDraft: Bool
    ) {
        this.request = request
        this.intent = intent
        this.didBuildLoopDraft = didBuildLoopDraft
    }
}

// 内部 single loop iteration draft request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 RunLoopDraft report。
// - 它不是 real loop iteration request、queue item、platform callback 或
//   scheduler task。

struct CjguiInternalLoopIterationDraftRequest {
    let loopDraftReport: CjguiInternalRunLoopDraftReport

    init(
        loopDraftReport: CjguiInternalRunLoopDraftReport
    ) {
        this.loopDraftReport = loopDraftReport
    }
}

// 内部 single loop iteration draft intent:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 single iteration intent 脱水 summary。
// - shouldAttemptIteration 不是真实 loop iteration, 本 struct 不执行 iteration。

struct CjguiInternalLoopIterationDraftIntent {
    let shouldAttemptIteration: Bool
    let shouldDeferIteration: Bool
    let shouldReportIterationBlocked: Bool
    let shouldRequestFutureBoundary: Bool

    init(
        shouldAttemptIteration: Bool,
        shouldDeferIteration: Bool,
        shouldReportIterationBlocked: Bool,
        shouldRequestFutureBoundary: Bool
    ) {
        this.shouldAttemptIteration = shouldAttemptIteration
        this.shouldDeferIteration = shouldDeferIteration
        this.shouldReportIterationBlocked = shouldReportIterationBlocked
        this.shouldRequestFutureBoundary = shouldRequestFutureBoundary
    }
}

// 内部 single loop iteration draft report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 single iteration draft 已构建。
// - didBuildIterationDraft 只表示 internal iteration planning completed。

struct CjguiInternalLoopIterationDraftReport {
    let request: CjguiInternalLoopIterationDraftRequest
    let intent: CjguiInternalLoopIterationDraftIntent
    let didBuildIterationDraft: Bool

    init(
        request: CjguiInternalLoopIterationDraftRequest,
        intent: CjguiInternalLoopIterationDraftIntent,
        didBuildIterationDraft: Bool
    ) {
        this.request = request
        this.intent = intent
        this.didBuildIterationDraft = didBuildIterationDraft
    }
}

// 内部 iteration work packet draft request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 LoopIterationDraft report。
// - 它不是 queue item、work execution request、platform callback 或
//   input / layout / render task。

struct CjguiInternalIterationWorkPacketDraftRequest {
    let iterationReport: CjguiInternalLoopIterationDraftReport

    init(
        iterationReport: CjguiInternalLoopIterationDraftReport
    ) {
        this.iterationReport = iterationReport
    }
}

// 内部 iteration work packet draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 single iteration 可能涉及的 internal work-category summary。
// - shouldProcessLifecycleWork 不是真实 lifecycle execution。
// - 本 struct 不执行 runtime work、input processing、layout 或 render。

struct CjguiInternalIterationWorkPacketDraft {
    let shouldPrepareRuntimeWork: Bool
    let shouldProcessLifecycleWork: Bool
    let shouldPrepareFutureBoundaryWork: Bool
    let shouldDeferWork: Bool
    let shouldReportBlockedWork: Bool

    init(
        shouldPrepareRuntimeWork: Bool,
        shouldProcessLifecycleWork: Bool,
        shouldPrepareFutureBoundaryWork: Bool,
        shouldDeferWork: Bool,
        shouldReportBlockedWork: Bool
    ) {
        this.shouldPrepareRuntimeWork = shouldPrepareRuntimeWork
        this.shouldProcessLifecycleWork = shouldProcessLifecycleWork
        this.shouldPrepareFutureBoundaryWork = shouldPrepareFutureBoundaryWork
        this.shouldDeferWork = shouldDeferWork
        this.shouldReportBlockedWork = shouldReportBlockedWork
    }
}

// 内部 iteration work packet draft report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 work packet draft 已构建。
// - didBuildWorkPacket 只表示 internal packet planning completed。

struct CjguiInternalIterationWorkPacketDraftReport {
    let request: CjguiInternalIterationWorkPacketDraftRequest
    let packet: CjguiInternalIterationWorkPacketDraft
    let didBuildWorkPacket: Bool

    init(
        request: CjguiInternalIterationWorkPacketDraftRequest,
        packet: CjguiInternalIterationWorkPacketDraft,
        didBuildWorkPacket: Bool
    ) {
        this.request = request
        this.packet = packet
        this.didBuildWorkPacket = didBuildWorkPacket
    }
}

// 内部 lifecycle work draft request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 IterationWorkPacketDraft report。
// - 它不是 lifecycle execution request、app/window state mutation request、
//   platform callback 或 queue item。

struct CjguiInternalLifecycleWorkDraftRequest {
    let workPacketReport: CjguiInternalIterationWorkPacketDraftReport

    init(
        workPacketReport: CjguiInternalIterationWorkPacketDraftReport
    ) {
        this.workPacketReport = workPacketReport
    }
}

// 内部 lifecycle work draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 lifecycle-work summary。
// - shouldProcessLifecycleWork 不是真实 lifecycle execution。
// - 本 struct 不修改 app/window state, 不调用 platform。

struct CjguiInternalLifecycleWorkDraft {
    let shouldProcessLifecycleWork: Bool
    let shouldDeferLifecycleWork: Bool
    let shouldReportLifecycleBlocked: Bool
    let shouldPrepareFutureBoundaryAfterLifecycle: Bool

    init(
        shouldProcessLifecycleWork: Bool,
        shouldDeferLifecycleWork: Bool,
        shouldReportLifecycleBlocked: Bool,
        shouldPrepareFutureBoundaryAfterLifecycle: Bool
    ) {
        this.shouldProcessLifecycleWork = shouldProcessLifecycleWork
        this.shouldDeferLifecycleWork = shouldDeferLifecycleWork
        this.shouldReportLifecycleBlocked = shouldReportLifecycleBlocked
        this.shouldPrepareFutureBoundaryAfterLifecycle = shouldPrepareFutureBoundaryAfterLifecycle
    }
}

// 内部 lifecycle work draft report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表达 lifecycle work draft 已构建。
// - didBuildLifecycleWorkDraft 只表示 internal planning completed。

struct CjguiInternalLifecycleWorkDraftReport {
    let request: CjguiInternalLifecycleWorkDraftRequest
    let draft: CjguiInternalLifecycleWorkDraft
    let didBuildLifecycleWorkDraft: Bool

    init(
        request: CjguiInternalLifecycleWorkDraftRequest,
        draft: CjguiInternalLifecycleWorkDraft,
        didBuildLifecycleWorkDraft: Bool
    ) {
        this.request = request
        this.draft = draft
        this.didBuildLifecycleWorkDraft = didBuildLifecycleWorkDraft
    }
}

// 内部 lifecycle owner handoff request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime-level LifecycleWorkDraft report。
// - runtime_state.cj 在这里仅作为 cross-owner routing owner。
// - 它不拥有 app/window lifecycle semantics。

func cjguiInternalBuildRunLoopDraftRequest(
    dispatchReport: CjguiInternalAppRunDispatchReport
): CjguiInternalRunLoopDraftRequest {
    return CjguiInternalRunLoopDraftRequest(dispatchReport)
}

func cjguiInternalBuildRunLoopDraftIntent(
    request: CjguiInternalRunLoopDraftRequest
): CjguiInternalRunLoopDraftIntent {
    let summary = request.dispatchReport.summary
    return CjguiInternalRunLoopDraftIntent(
        summary.shouldDispatchRunLoopDraft,
        summary.shouldDispatchDeferredNotice,
        summary.shouldDispatchBlockedNotice,
        summary.shouldDispatchFutureBoundaryRequest
    )
}

func cjguiInternalEvaluateRunLoopDraft(
    request: CjguiInternalRunLoopDraftRequest
): CjguiInternalRunLoopDraftReport {
    let intent = cjguiInternalBuildRunLoopDraftIntent(request)
    return CjguiInternalRunLoopDraftReport(
        request,
        intent,
        true
    )
}

func cjguiInternalExecuteRunLoopDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalRunLoopDraftReport {
    let dispatchReport = cjguiInternalExecuteAppRunDispatchDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildRunLoopDraftRequest(
        dispatchReport
    )
    return cjguiInternalEvaluateRunLoopDraft(request)
}

func cjguiInternalExecuteDefaultRunLoopDraft(
): CjguiInternalRunLoopDraftReport {
    return cjguiInternalExecuteRunLoopDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 single loop iteration draft:
// - 它只消费 RunLoopDraft report, 不越级读取 AppRun dispatch report。
// - 它只构建 single-iteration intent summary, 不执行 loop、iteration、
//   scheduling、queue 或 platform callback。

func cjguiInternalBuildLoopIterationDraftRequest(
    loopDraftReport: CjguiInternalRunLoopDraftReport
): CjguiInternalLoopIterationDraftRequest {
    return CjguiInternalLoopIterationDraftRequest(loopDraftReport)
}

func cjguiInternalBuildLoopIterationDraftIntent(
    request: CjguiInternalLoopIterationDraftRequest
): CjguiInternalLoopIterationDraftIntent {
    let intent = request.loopDraftReport.intent
    return CjguiInternalLoopIterationDraftIntent(
        intent.shouldEnterLoopDraft,
        intent.shouldDeferLoopDraft,
        intent.shouldReportLoopBlocked,
        intent.shouldRequestFutureBoundary
    )
}

func cjguiInternalEvaluateLoopIterationDraft(
    request: CjguiInternalLoopIterationDraftRequest
): CjguiInternalLoopIterationDraftReport {
    let intent = cjguiInternalBuildLoopIterationDraftIntent(request)
    return CjguiInternalLoopIterationDraftReport(
        request,
        intent,
        true
    )
}

func cjguiInternalExecuteLoopIterationDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLoopIterationDraftReport {
    let loopDraftReport = cjguiInternalExecuteRunLoopDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLoopIterationDraftRequest(
        loopDraftReport
    )
    return cjguiInternalEvaluateLoopIterationDraft(request)
}

func cjguiInternalExecuteDefaultLoopIterationDraft(
): CjguiInternalLoopIterationDraftReport {
    return cjguiInternalExecuteLoopIterationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 iteration work packet draft:
// - 它只消费 LoopIterationDraft report, 不越级读取 RunLoopDraft report。
// - 它只构建 work-category summary, 不执行 work、input processing、
//   layout、render、queue 或 platform callback。

func cjguiInternalBuildIterationWorkPacketDraftRequest(
    iterationReport: CjguiInternalLoopIterationDraftReport
): CjguiInternalIterationWorkPacketDraftRequest {
    return CjguiInternalIterationWorkPacketDraftRequest(iterationReport)
}

func cjguiInternalBuildIterationWorkPacketDraft(
    request: CjguiInternalIterationWorkPacketDraftRequest
): CjguiInternalIterationWorkPacketDraft {
    let intent = request.iterationReport.intent
    return CjguiInternalIterationWorkPacketDraft(
        intent.shouldAttemptIteration,
        intent.shouldAttemptIteration,
        intent.shouldRequestFutureBoundary,
        intent.shouldDeferIteration,
        intent.shouldReportIterationBlocked
    )
}

func cjguiInternalEvaluateIterationWorkPacketDraft(
    request: CjguiInternalIterationWorkPacketDraftRequest
): CjguiInternalIterationWorkPacketDraftReport {
    let packet = cjguiInternalBuildIterationWorkPacketDraft(request)
    return CjguiInternalIterationWorkPacketDraftReport(
        request,
        packet,
        true
    )
}

func cjguiInternalExecuteIterationWorkPacketDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalIterationWorkPacketDraftReport {
    let iterationReport = cjguiInternalExecuteLoopIterationDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildIterationWorkPacketDraftRequest(
        iterationReport
    )
    return cjguiInternalEvaluateIterationWorkPacketDraft(request)
}

func cjguiInternalExecuteDefaultIterationWorkPacketDraft(
): CjguiInternalIterationWorkPacketDraftReport {
    return cjguiInternalExecuteIterationWorkPacketDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle work draft:
// - 它只消费 IterationWorkPacketDraft report, 不越级读取 LoopIterationDraft report。
// - 它只构建 lifecycle-work summary, 不执行 app/window lifecycle、
//   state mutation、queue 或 platform callback。

func cjguiInternalBuildLifecycleWorkDraftRequest(
    workPacketReport: CjguiInternalIterationWorkPacketDraftReport
): CjguiInternalLifecycleWorkDraftRequest {
    return CjguiInternalLifecycleWorkDraftRequest(workPacketReport)
}

func cjguiInternalBuildLifecycleWorkDraft(
    request: CjguiInternalLifecycleWorkDraftRequest
): CjguiInternalLifecycleWorkDraft {
    let packet = request.workPacketReport.packet
    return CjguiInternalLifecycleWorkDraft(
        packet.shouldProcessLifecycleWork,
        packet.shouldDeferWork,
        packet.shouldReportBlockedWork,
        packet.shouldPrepareFutureBoundaryWork
    )
}

func cjguiInternalEvaluateLifecycleWorkDraft(
    request: CjguiInternalLifecycleWorkDraftRequest
): CjguiInternalLifecycleWorkDraftReport {
    let draft = cjguiInternalBuildLifecycleWorkDraft(request)
    return CjguiInternalLifecycleWorkDraftReport(
        request,
        draft,
        true
    )
}

func cjguiInternalExecuteLifecycleWorkDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent
): CjguiInternalLifecycleWorkDraftReport {
    let workPacketReport = cjguiInternalExecuteIterationWorkPacketDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent
    )
    let request = cjguiInternalBuildLifecycleWorkDraftRequest(
        workPacketReport
    )
    return cjguiInternalEvaluateLifecycleWorkDraft(request)
}

func cjguiInternalExecuteDefaultLifecycleWorkDraft(
): CjguiInternalLifecycleWorkDraftReport {
    return cjguiInternalExecuteLifecycleWorkDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
}

// 内部 lifecycle owner handoff routing summary:
// - 它只消费 LifecycleWorkDraft report, 不越级读取 work packet 或 lower-level facts。
// - app/window owner-specific facts 由各自 lifecycle owner module 构建。
// - runtime_state.cj 只负责 cross-owner routing, 不执行 lifecycle mutation。
