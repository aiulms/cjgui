package cjgui

func cjguiInternalRuntimeRootStateReadySanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    return root.isRuntimeReady
}

// 内部 runtime step:
// - 这是普通顶层函数, 使用默认 internal 可见性。
// - 它只读取 root readiness Bool 并返回脱水 step result。
// - 它原样保留输入 state, 不新增 runtime behavior。
// - 它不实现 app run、event loop、callback binding、queue / drain、
//   window create 或 shutdown。
// - 它不改变 root state shape、bootstrap behavior、projection、coordination、
//   constructor shape、public runtime API 或 public C ABI。

func cjguiInternalRuntimeStepReadySanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let step = cjguiInternalRuntimeStep(root)
    return step.didAdvance
}

func cjguiInternalRuntimeStepInputPolicyReadySanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let step = cjguiInternalRuntimeStepWithInput(
        root,
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    return step.didAdvance
}

func cjguiInternalRuntimeStepInputPolicyNotReadyBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let notReadyRoot = CjguiInternalRuntimeRootState(
        root.bootstrap,
        false
    )
    let decision = cjguiInternalDecideRuntimeStep(
        notReadyRoot,
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    if (decision.shouldAdvance) {
        return false
    }
    if (decision.isBlockedByInput) {
        return false
    }
    return decision.isBlockedByRuntimeNotReady
}

func cjguiInternalRuntimeStepInputPolicyInputBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let decision = cjguiInternalDecideRuntimeStep(
        root,
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    if (decision.shouldAdvance) {
        return false
    }
    if (decision.isBlockedByRuntimeNotReady) {
        return false
    }
    return decision.isBlockedByInput
}

func cjguiInternalRuntimeStepReadyOutcomeSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let step = cjguiInternalRuntimeStep(root)
    if (step.didAdvance == false) {
        return false
    }
    if (step.isBlocked) {
        return false
    }
    if (step.isBlockedByRuntimeNotReady) {
        return false
    }
    return step.isBlockedByInput == false
}

func cjguiInternalRuntimeStepBlockedOutcomeSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let notReadyRoot = CjguiInternalRuntimeRootState(
        root.bootstrap,
        false
    )
    let simpleBlocked = cjguiInternalRuntimeStep(notReadyRoot)
    if (simpleBlocked.didAdvance) {
        return false
    }
    if (simpleBlocked.isBlocked == false) {
        return false
    }
    if (simpleBlocked.isBlockedByRuntimeNotReady == false) {
        return false
    }
    if (simpleBlocked.isBlockedByInput) {
        return false
    }

    let inputBlocked = cjguiInternalRuntimeStepWithInput(
        root,
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    if (inputBlocked.didAdvance) {
        return false
    }
    if (inputBlocked.isBlocked == false) {
        return false
    }
    if (inputBlocked.isBlockedByRuntimeNotReady) {
        return false
    }
    return inputBlocked.isBlockedByInput
}

func cjguiInternalRuntimeCycleReadySanity(): Bool {
    let result = cjguiInternalExecuteRuntimeCycle(
        cjguiInternalDefaultRuntimeCycleRequest()
    )
    if (result.decision.shouldAdvance == false) {
        return false
    }
    if (result.step.didAdvance == false) {
        return false
    }
    if (result.didProduceProgress == false) {
        return false
    }
    if (result.step.isBlocked) {
        return false
    }
    if (result.decision.isBlockedByRuntimeNotReady) {
        return false
    }
    if (result.decision.isBlockedByInput) {
        return false
    }
    if (result.step.isBlockedByRuntimeNotReady) {
        return false
    }
    return result.step.isBlockedByInput == false
}

func cjguiInternalRuntimeCycleNotReadyBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let request = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let result = cjguiInternalExecuteRuntimeCycle(request)
    if (result.decision.shouldAdvance) {
        return false
    }
    if (result.step.didAdvance) {
        return false
    }
    if (result.didProduceProgress) {
        return false
    }
    if (result.step.isBlocked == false) {
        return false
    }
    if (result.decision.isBlockedByRuntimeNotReady == false) {
        return false
    }
    if (result.step.isBlockedByRuntimeNotReady == false) {
        return false
    }
    if (result.decision.isBlockedByInput) {
        return false
    }
    return result.step.isBlockedByInput == false
}

func cjguiInternalRuntimeCycleInputBlockedSanity(): Bool {
    let request = CjguiInternalRuntimeCycleRequest(
        cjguiInternalBuildRuntimeRootState(),
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let result = cjguiInternalExecuteRuntimeCycle(request)
    if (result.decision.shouldAdvance) {
        return false
    }
    if (result.step.didAdvance) {
        return false
    }
    if (result.didProduceProgress) {
        return false
    }
    if (result.step.isBlocked == false) {
        return false
    }
    if (result.decision.isBlockedByRuntimeNotReady) {
        return false
    }
    if (result.step.isBlockedByRuntimeNotReady) {
        return false
    }
    if (result.decision.isBlockedByInput == false) {
        return false
    }
    return result.step.isBlockedByInput
}

func cjguiInternalRuntimeCycleProgressReadySanity(): Bool {
    let result = cjguiInternalExecuteRuntimeCycle(
        cjguiInternalDefaultRuntimeCycleRequest()
    )
    if (result.decision.shouldAdvance == false) {
        return false
    }
    if (result.step.didAdvance == false) {
        return false
    }
    if (result.didProduceProgress == false) {
        return false
    }
    return result.step.isBlocked == false
}

func cjguiInternalRuntimeCycleProgressBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let notReadyRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let notReadyResult = cjguiInternalExecuteRuntimeCycle(notReadyRequest)
    if (notReadyResult.didProduceProgress) {
        return false
    }
    if (notReadyResult.step.didAdvance) {
        return false
    }
    if (notReadyResult.step.isBlocked == false) {
        return false
    }

    let inputBlockedRequest = CjguiInternalRuntimeCycleRequest(
        root,
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let inputBlockedResult = cjguiInternalExecuteRuntimeCycle(
        inputBlockedRequest
    )
    if (inputBlockedResult.didProduceProgress) {
        return false
    }
    if (inputBlockedResult.step.didAdvance) {
        return false
    }
    return inputBlockedResult.step.isBlocked
}

func cjguiInternalRuntimeCommandDraftReadySanity(): Bool {
    let draft = cjguiInternalExecuteRuntimeCycleDraftCommand(
        cjguiInternalDefaultRuntimeCycleRequest()
    )
    if (draft.didObserveProgress == false) {
        return false
    }
    if (draft.shouldRequestNextCycle == false) {
        return false
    }
    return draft.shouldReportBlocked == false
}

func cjguiInternalRuntimeCommandDraftNotReadyBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let request = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let draft = cjguiInternalExecuteRuntimeCycleDraftCommand(request)
    if (draft.didObserveProgress) {
        return false
    }
    if (draft.shouldRequestNextCycle) {
        return false
    }
    return draft.shouldReportBlocked
}

func cjguiInternalRuntimeCommandDraftInputBlockedSanity(): Bool {
    let request = CjguiInternalRuntimeCycleRequest(
        cjguiInternalBuildRuntimeRootState(),
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let draft = cjguiInternalExecuteRuntimeCycleDraftCommand(request)
    if (draft.didObserveProgress) {
        return false
    }
    if (draft.shouldRequestNextCycle) {
        return false
    }
    return draft.shouldReportBlocked
}

func cjguiInternalRuntimeCommandPipelineReadySanity(): Bool {
    let result = cjguiInternalExecuteDefaultRuntimeCommandPipeline()
    if (result.didCompletePipeline == false) {
        return false
    }
    if (result.cycle.decision.shouldAdvance == false) {
        return false
    }
    if (result.cycle.didProduceProgress == false) {
        return false
    }
    if (result.draft.didObserveProgress == false) {
        return false
    }
    if (result.draft.shouldRequestNextCycle == false) {
        return false
    }
    return result.draft.shouldReportBlocked == false
}

func cjguiInternalRuntimeCommandPipelineNotReadyBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let result = cjguiInternalExecuteRuntimeCommandPipeline(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    if (result.didCompletePipeline == false) {
        return false
    }
    if (result.cycle.step.isBlocked == false) {
        return false
    }
    if (result.cycle.didProduceProgress) {
        return false
    }
    if (result.draft.didObserveProgress) {
        return false
    }
    if (result.draft.shouldRequestNextCycle) {
        return false
    }
    return result.draft.shouldReportBlocked
}

func cjguiInternalRuntimeCommandPipelineInputBlockedSanity(): Bool {
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        cjguiInternalBuildRuntimeRootState(),
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let result = cjguiInternalExecuteRuntimeCommandPipeline(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    if (result.didCompletePipeline == false) {
        return false
    }
    if (result.cycle.step.isBlocked == false) {
        return false
    }
    if (result.cycle.didProduceProgress) {
        return false
    }
    if (result.draft.didObserveProgress) {
        return false
    }
    if (result.draft.shouldRequestNextCycle) {
        return false
    }
    return result.draft.shouldReportBlocked
}

func cjguiInternalRuntimeDriverReadySanity(): Bool {
    let result = cjguiInternalExecuteDefaultRuntimeDriverPass()
    if (result.didCompleteDriverPass == false) {
        return false
    }
    if (result.pipeline.didCompletePipeline == false) {
        return false
    }
    if (result.pipeline.cycle.decision.shouldAdvance == false) {
        return false
    }
    if (result.pipeline.cycle.didProduceProgress == false) {
        return false
    }
    if (result.didObserveProgress == false) {
        return false
    }
    if (result.shouldRequestNextCycle == false) {
        return false
    }
    return result.shouldReportBlocked == false
}

func cjguiInternalRuntimeDriverNotReadyBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let request = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let result = cjguiInternalExecuteRuntimeDriverPass(request)
    if (result.didCompleteDriverPass == false) {
        return false
    }
    if (result.pipeline.cycle.step.isBlocked == false) {
        return false
    }
    if (result.pipeline.cycle.didProduceProgress) {
        return false
    }
    if (result.didObserveProgress) {
        return false
    }
    if (result.shouldRequestNextCycle) {
        return false
    }
    return result.shouldReportBlocked
}

func cjguiInternalRuntimeDriverInputBlockedSanity(): Bool {
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        cjguiInternalBuildRuntimeRootState(),
        CjguiInternalRuntimeStepInput(false, false),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let request = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let result = cjguiInternalExecuteRuntimeDriverPass(request)
    if (result.didCompleteDriverPass == false) {
        return false
    }
    if (result.pipeline.cycle.step.isBlocked == false) {
        return false
    }
    if (result.pipeline.cycle.didProduceProgress) {
        return false
    }
    if (result.didObserveProgress) {
        return false
    }
    if (result.shouldRequestNextCycle) {
        return false
    }
    return result.shouldReportBlocked
}

func cjguiInternalRuntimeDriverInputPolicyReadySanity(): Bool {
    let result = cjguiInternalExecuteRuntimeDriverPassWithInput(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (result.didCompleteDriverPass == false) {
        return false
    }
    if (result.pipeline.didCompletePipeline == false) {
        return false
    }
    if (result.pipeline.cycle.decision.shouldAdvance == false) {
        return false
    }
    if (result.didObserveProgress == false) {
        return false
    }
    if (result.shouldRequestNextCycle == false) {
        return false
    }
    return result.shouldReportBlocked == false
}

func cjguiInternalRuntimeDriverInputPolicyRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let request = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let decision = cjguiInternalDecideRuntimeDriverPass(
        cycleRequest.state,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (decision.shouldRunPipeline) {
        return false
    }
    if (decision.isBlockedByInput) {
        return false
    }
    if (decision.isBlockedByRuntimeNotReady == false) {
        return false
    }

    let result = cjguiInternalExecuteRuntimeDriverPassWithInput(
        request,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (result.didCompleteDriverPass) {
        return false
    }
    if (result.pipeline.didCompletePipeline) {
        return false
    }
    if (result.pipeline.cycle.step.isBlocked == false) {
        return false
    }
    if (result.pipeline.cycle.decision.isBlockedByRuntimeNotReady == false) {
        return false
    }
    if (result.didObserveProgress) {
        return false
    }
    if (result.shouldRequestNextCycle) {
        return false
    }
    return result.shouldReportBlocked
}

func cjguiInternalRuntimeDriverInputPolicyInputBlockedSanity(): Bool {
    let blockedInput = CjguiInternalRuntimeDriverInput(
        false,
        false
    )
    let request = cjguiInternalDefaultRuntimeDriverRequest()
    let decision = cjguiInternalDecideRuntimeDriverPass(
        request.pipelineRequest.cycleRequest.state,
        blockedInput,
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (decision.shouldRunPipeline) {
        return false
    }
    if (decision.isBlockedByRuntimeNotReady) {
        return false
    }
    if (decision.isBlockedByInput == false) {
        return false
    }

    let result = cjguiInternalExecuteRuntimeDriverPassWithInput(
        request,
        blockedInput,
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (result.didCompleteDriverPass) {
        return false
    }
    if (result.pipeline.didCompletePipeline) {
        return false
    }
    if (result.pipeline.cycle.step.isBlocked == false) {
        return false
    }
    if (result.pipeline.cycle.decision.isBlockedByInput == false) {
        return false
    }
    if (result.didObserveProgress) {
        return false
    }
    if (result.shouldRequestNextCycle) {
        return false
    }
    return result.shouldReportBlocked
}

func cjguiInternalRuntimeDriverReportReadySanity(): Bool {
    let report = cjguiInternalExecuteDefaultRuntimeDriverPassReport()
    if (report.didCompleteDriverPass == false) {
        return false
    }
    if (report.shouldRequestNextCycle == false) {
        return false
    }
    if (report.shouldReportBlocked) {
        return false
    }
    if (report.didObserveProgress == false) {
        return false
    }
    return report.isReadyForNextInternalPass
}

func cjguiInternalRuntimeDriverReportRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let request = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteRuntimeDriverPassReport(
        request,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (report.didCompleteDriverPass) {
        return false
    }
    if (report.shouldRequestNextCycle) {
        return false
    }
    if (report.shouldReportBlocked == false) {
        return false
    }
    if (report.didObserveProgress) {
        return false
    }
    return report.isReadyForNextInternalPass == false
}

func cjguiInternalRuntimeDriverReportInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRuntimeDriverPassReport(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (report.didCompleteDriverPass) {
        return false
    }
    if (report.shouldRequestNextCycle) {
        return false
    }
    if (report.shouldReportBlocked == false) {
        return false
    }
    if (report.didObserveProgress) {
        return false
    }
    return report.isReadyForNextInternalPass == false
}

func cjguiInternalRuntimeRunIntentReadySanity(): Bool {
    let intent = cjguiInternalExecuteDefaultRuntimeRunIntentDraft()
    if (intent.mayRequestRuntimeRun == false) {
        return false
    }
    if (intent.shouldContinueInternalCycles == false) {
        return false
    }
    if (intent.shouldSurfaceBlockedReport) {
        return false
    }
    return intent.didObserveInternalProgress
}

func cjguiInternalRuntimeRunIntentRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let request = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let intent = cjguiInternalExecuteRuntimeRunIntentDraft(
        request,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (intent.mayRequestRuntimeRun) {
        return false
    }
    if (intent.shouldContinueInternalCycles) {
        return false
    }
    if (intent.shouldSurfaceBlockedReport == false) {
        return false
    }
    return intent.didObserveInternalProgress == false
}

func cjguiInternalRuntimeRunIntentInputBlockedSanity(): Bool {
    let intent = cjguiInternalExecuteRuntimeRunIntentDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (intent.mayRequestRuntimeRun) {
        return false
    }
    if (intent.shouldContinueInternalCycles) {
        return false
    }
    if (intent.shouldSurfaceBlockedReport == false) {
        return false
    }
    return intent.didObserveInternalProgress == false
}

func cjguiInternalRuntimeRunRequestReadySanity(): Bool {
    let report = cjguiInternalExecuteDefaultRuntimeRunRequestDraft()
    if (report.didAcceptRequest == false) {
        return false
    }
    if (report.shouldDeferRequest) {
        return false
    }
    if (report.shouldSurfaceBlockedReport) {
        return false
    }
    return report.didObserveInternalProgress
}

func cjguiInternalRuntimeRunRequestRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let request = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteRuntimeRunRequestDraft(
        request,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (report.didAcceptRequest) {
        return false
    }
    if (report.shouldDeferRequest == false) {
        return false
    }
    if (report.shouldSurfaceBlockedReport == false) {
        return false
    }
    return report.didObserveInternalProgress == false
}

func cjguiInternalRuntimeRunRequestInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRuntimeRunRequestDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy()
    )
    if (report.didAcceptRequest) {
        return false
    }
    if (report.shouldDeferRequest == false) {
        return false
    }
    if (report.shouldSurfaceBlockedReport == false) {
        return false
    }
    return report.didObserveInternalProgress == false
}

func cjguiInternalRuntimeShutdownIdleSanity(): Bool {
    let intent = cjguiInternalDefaultRuntimeShutdownIntent()
    let request = cjguiInternalBuildRuntimeShutdownRequest(intent)
    let report = cjguiInternalEvaluateRuntimeShutdownRequest(request)
    if (report.shouldDeferRunRequest) {
        return false
    }
    if (report.shouldEnterShutdownPath) {
        return false
    }
    return report.shouldEnterCancellationPath == false
}

func cjguiInternalRuntimeShutdownRequestedSanity(): Bool {
    let intent = cjguiInternalBuildRuntimeShutdownIntent(true, false)
    let request = cjguiInternalBuildRuntimeShutdownRequest(intent)
    let report = cjguiInternalEvaluateRuntimeShutdownRequest(request)
    if (report.shouldDeferRunRequest == false) {
        return false
    }
    if (report.shouldEnterShutdownPath == false) {
        return false
    }
    return report.shouldEnterCancellationPath == false
}

func cjguiInternalRuntimeCancellationRequestedSanity(): Bool {
    let intent = cjguiInternalBuildRuntimeShutdownIntent(false, true)
    let request = cjguiInternalBuildRuntimeShutdownRequest(intent)
    let report = cjguiInternalEvaluateRuntimeShutdownRequest(request)
    if (report.shouldDeferRunRequest == false) {
        return false
    }
    if (report.shouldEnterShutdownPath) {
        return false
    }
    return report.shouldEnterCancellationPath
}

func cjguiInternalRuntimeShutdownAndCancellationRequestedSanity(): Bool {
    let intent = cjguiInternalBuildRuntimeShutdownIntent(true, true)
    let request = cjguiInternalBuildRuntimeShutdownRequest(intent)
    let report = cjguiInternalEvaluateRuntimeShutdownRequest(request)
    if (report.shouldDeferRunRequest == false) {
        return false
    }
    if (report.shouldEnterShutdownPath == false) {
        return false
    }
    return report.shouldEnterCancellationPath
}

func cjguiInternalRunBoundaryOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultRunBoundaryDraft()
    if (report.isBoundaryOpen == false) {
        return false
    }
    if (report.isBoundaryDeferred) {
        return false
    }
    return report.isBoundaryBlocked == false
}

func cjguiInternalRunBoundaryRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteRunBoundaryDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.isBoundaryOpen) {
        return false
    }
    if (report.isBoundaryDeferred == false) {
        return false
    }
    if (report.isBoundaryBlocked == false) {
        return false
    }
    if (report.isBlockedByShutdown) {
        return false
    }
    if (report.isBlockedByCancellation) {
        return false
    }
    return report.isBlockedByRunRequest
}

func cjguiInternalRunBoundaryInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRunBoundaryDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.isBoundaryOpen) {
        return false
    }
    if (report.isBoundaryDeferred == false) {
        return false
    }
    if (report.isBoundaryBlocked == false) {
        return false
    }
    if (report.isBlockedByShutdown) {
        return false
    }
    if (report.isBlockedByCancellation) {
        return false
    }
    return report.isBlockedByRunRequest
}

func cjguiInternalRunBoundaryShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRunBoundaryDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.isBoundaryOpen) {
        return false
    }
    if (report.isBoundaryDeferred == false) {
        return false
    }
    if (report.isBoundaryBlocked == false) {
        return false
    }
    if (report.isBlockedByRunRequest) {
        return false
    }
    if (report.isBlockedByCancellation) {
        return false
    }
    return report.isBlockedByShutdown
}

func cjguiInternalRunBoundaryCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRunBoundaryDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.isBoundaryOpen) {
        return false
    }
    if (report.isBoundaryDeferred == false) {
        return false
    }
    if (report.isBoundaryBlocked == false) {
        return false
    }
    if (report.isBlockedByRunRequest) {
        return false
    }
    if (report.isBlockedByShutdown) {
        return false
    }
    return report.isBlockedByCancellation
}

func cjguiInternalAppRunSurfaceOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultAppRunSurfaceDraft()
    if (report.didAcceptAppRun == false) {
        return false
    }
    if (report.shouldDeferAppRun) {
        return false
    }
    return report.shouldReportAppRunBlocked == false
}

func cjguiInternalAppRunSurfaceRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteAppRunSurfaceDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didAcceptAppRun) {
        return false
    }
    if (report.shouldDeferAppRun == false) {
        return false
    }
    return report.shouldReportAppRunBlocked
}

func cjguiInternalAppRunSurfaceInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunSurfaceDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didAcceptAppRun) {
        return false
    }
    if (report.shouldDeferAppRun == false) {
        return false
    }
    return report.shouldReportAppRunBlocked
}

func cjguiInternalAppRunSurfaceShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunSurfaceDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didAcceptAppRun) {
        return false
    }
    if (report.shouldDeferAppRun == false) {
        return false
    }
    return report.shouldReportAppRunBlocked
}

func cjguiInternalAppRunSurfaceCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunSurfaceDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didAcceptAppRun) {
        return false
    }
    if (report.shouldDeferAppRun == false) {
        return false
    }
    return report.shouldReportAppRunBlocked
}

func cjguiInternalAppRunControllerOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultAppRunControllerDraft()
    if (report.didEvaluateController == false) {
        return false
    }
    if (report.decision.shouldEnterAcceptedPath == false) {
        return false
    }
    if (report.decision.shouldEnterDeferredPath) {
        return false
    }
    if (report.decision.shouldEnterBlockedPath) {
        return false
    }
    return report.decision.shouldRequestFutureRunBoundary
}

func cjguiInternalAppRunControllerRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteAppRunControllerDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didEvaluateController == false) {
        return false
    }
    if (report.decision.shouldEnterAcceptedPath) {
        return false
    }
    if (report.decision.shouldEnterDeferredPath == false) {
        return false
    }
    if (report.decision.shouldEnterBlockedPath == false) {
        return false
    }
    return report.decision.shouldRequestFutureRunBoundary == false
}

func cjguiInternalAppRunControllerInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunControllerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didEvaluateController == false) {
        return false
    }
    if (report.decision.shouldEnterAcceptedPath) {
        return false
    }
    if (report.decision.shouldEnterDeferredPath == false) {
        return false
    }
    if (report.decision.shouldEnterBlockedPath == false) {
        return false
    }
    return report.decision.shouldRequestFutureRunBoundary == false
}

func cjguiInternalAppRunControllerShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunControllerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didEvaluateController == false) {
        return false
    }
    if (report.decision.shouldEnterAcceptedPath) {
        return false
    }
    if (report.decision.shouldEnterDeferredPath == false) {
        return false
    }
    if (report.decision.shouldEnterBlockedPath == false) {
        return false
    }
    return report.decision.shouldRequestFutureRunBoundary == false
}

func cjguiInternalAppRunControllerCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunControllerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didEvaluateController == false) {
        return false
    }
    if (report.decision.shouldEnterAcceptedPath) {
        return false
    }
    if (report.decision.shouldEnterDeferredPath == false) {
        return false
    }
    if (report.decision.shouldEnterBlockedPath == false) {
        return false
    }
    return report.decision.shouldRequestFutureRunBoundary == false
}

func cjguiInternalAppRunExecutionPlanOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultAppRunExecutionPlanDraft()
    if (report.didBuildPlan == false) {
        return false
    }
    if (report.plan.shouldPrepareRuntime == false) {
        return false
    }
    if (report.plan.shouldEnterRunLoopDraft == false) {
        return false
    }
    if (report.plan.shouldDeferExecution) {
        return false
    }
    if (report.plan.shouldReportBlockedExecution) {
        return false
    }
    return report.plan.shouldRequestFutureBoundary
}

func cjguiInternalAppRunExecutionPlanRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteAppRunExecutionPlanDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildPlan == false) {
        return false
    }
    if (report.plan.shouldPrepareRuntime) {
        return false
    }
    if (report.plan.shouldEnterRunLoopDraft) {
        return false
    }
    if (report.plan.shouldDeferExecution == false) {
        return false
    }
    if (report.plan.shouldReportBlockedExecution == false) {
        return false
    }
    return report.plan.shouldRequestFutureBoundary == false
}

func cjguiInternalAppRunExecutionPlanInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunExecutionPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildPlan == false) {
        return false
    }
    if (report.plan.shouldPrepareRuntime) {
        return false
    }
    if (report.plan.shouldEnterRunLoopDraft) {
        return false
    }
    if (report.plan.shouldDeferExecution == false) {
        return false
    }
    if (report.plan.shouldReportBlockedExecution == false) {
        return false
    }
    return report.plan.shouldRequestFutureBoundary == false
}

func cjguiInternalAppRunExecutionPlanShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunExecutionPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildPlan == false) {
        return false
    }
    if (report.plan.shouldPrepareRuntime) {
        return false
    }
    if (report.plan.shouldEnterRunLoopDraft) {
        return false
    }
    if (report.plan.shouldDeferExecution == false) {
        return false
    }
    if (report.plan.shouldReportBlockedExecution == false) {
        return false
    }
    return report.plan.shouldRequestFutureBoundary == false
}

func cjguiInternalAppRunExecutionPlanCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunExecutionPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildPlan == false) {
        return false
    }
    if (report.plan.shouldPrepareRuntime) {
        return false
    }
    if (report.plan.shouldEnterRunLoopDraft) {
        return false
    }
    if (report.plan.shouldDeferExecution == false) {
        return false
    }
    if (report.plan.shouldReportBlockedExecution == false) {
        return false
    }
    return report.plan.shouldRequestFutureBoundary == false
}

func cjguiInternalAppRunDispatchOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultAppRunDispatchDraft()
    if (report.didBuildDispatchSummary == false) {
        return false
    }
    if (report.summary.shouldDispatchPrepareRuntime == false) {
        return false
    }
    if (report.summary.shouldDispatchRunLoopDraft == false) {
        return false
    }
    if (report.summary.shouldDispatchDeferredNotice) {
        return false
    }
    if (report.summary.shouldDispatchBlockedNotice) {
        return false
    }
    return report.summary.shouldDispatchFutureBoundaryRequest
}

func cjguiInternalAppRunDispatchRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteAppRunDispatchDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildDispatchSummary == false) {
        return false
    }
    if (report.summary.shouldDispatchPrepareRuntime) {
        return false
    }
    if (report.summary.shouldDispatchRunLoopDraft) {
        return false
    }
    if (report.summary.shouldDispatchDeferredNotice == false) {
        return false
    }
    if (report.summary.shouldDispatchBlockedNotice == false) {
        return false
    }
    return report.summary.shouldDispatchFutureBoundaryRequest == false
}

func cjguiInternalAppRunDispatchInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunDispatchDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildDispatchSummary == false) {
        return false
    }
    if (report.summary.shouldDispatchPrepareRuntime) {
        return false
    }
    if (report.summary.shouldDispatchRunLoopDraft) {
        return false
    }
    if (report.summary.shouldDispatchDeferredNotice == false) {
        return false
    }
    if (report.summary.shouldDispatchBlockedNotice == false) {
        return false
    }
    return report.summary.shouldDispatchFutureBoundaryRequest == false
}

func cjguiInternalAppRunDispatchShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunDispatchDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildDispatchSummary == false) {
        return false
    }
    if (report.summary.shouldDispatchPrepareRuntime) {
        return false
    }
    if (report.summary.shouldDispatchRunLoopDraft) {
        return false
    }
    if (report.summary.shouldDispatchDeferredNotice == false) {
        return false
    }
    if (report.summary.shouldDispatchBlockedNotice == false) {
        return false
    }
    return report.summary.shouldDispatchFutureBoundaryRequest == false
}

func cjguiInternalAppRunDispatchCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteAppRunDispatchDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildDispatchSummary == false) {
        return false
    }
    if (report.summary.shouldDispatchPrepareRuntime) {
        return false
    }
    if (report.summary.shouldDispatchRunLoopDraft) {
        return false
    }
    if (report.summary.shouldDispatchDeferredNotice == false) {
        return false
    }
    if (report.summary.shouldDispatchBlockedNotice == false) {
        return false
    }
    return report.summary.shouldDispatchFutureBoundaryRequest == false
}

func cjguiInternalRunLoopDraftOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultRunLoopDraft()
    if (report.didBuildLoopDraft == false) {
        return false
    }
    if (report.intent.shouldEnterLoopDraft == false) {
        return false
    }
    if (report.intent.shouldDeferLoopDraft) {
        return false
    }
    if (report.intent.shouldReportLoopBlocked) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary
}

func cjguiInternalRunLoopDraftRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteRunLoopDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildLoopDraft == false) {
        return false
    }
    if (report.intent.shouldEnterLoopDraft) {
        return false
    }
    if (report.intent.shouldDeferLoopDraft == false) {
        return false
    }
    if (report.intent.shouldReportLoopBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalRunLoopDraftInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRunLoopDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildLoopDraft == false) {
        return false
    }
    if (report.intent.shouldEnterLoopDraft) {
        return false
    }
    if (report.intent.shouldDeferLoopDraft == false) {
        return false
    }
    if (report.intent.shouldReportLoopBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalRunLoopDraftShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRunLoopDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildLoopDraft == false) {
        return false
    }
    if (report.intent.shouldEnterLoopDraft) {
        return false
    }
    if (report.intent.shouldDeferLoopDraft == false) {
        return false
    }
    if (report.intent.shouldReportLoopBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalRunLoopDraftCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteRunLoopDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildLoopDraft == false) {
        return false
    }
    if (report.intent.shouldEnterLoopDraft) {
        return false
    }
    if (report.intent.shouldDeferLoopDraft == false) {
        return false
    }
    if (report.intent.shouldReportLoopBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalLoopIterationDraftOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLoopIterationDraft()
    if (report.didBuildIterationDraft == false) {
        return false
    }
    if (report.intent.shouldAttemptIteration == false) {
        return false
    }
    if (report.intent.shouldDeferIteration) {
        return false
    }
    if (report.intent.shouldReportIterationBlocked) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary
}

func cjguiInternalLoopIterationDraftRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteLoopIterationDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildIterationDraft == false) {
        return false
    }
    if (report.intent.shouldAttemptIteration) {
        return false
    }
    if (report.intent.shouldDeferIteration == false) {
        return false
    }
    if (report.intent.shouldReportIterationBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalLoopIterationDraftInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLoopIterationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildIterationDraft == false) {
        return false
    }
    if (report.intent.shouldAttemptIteration) {
        return false
    }
    if (report.intent.shouldDeferIteration == false) {
        return false
    }
    if (report.intent.shouldReportIterationBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalLoopIterationDraftShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLoopIterationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildIterationDraft == false) {
        return false
    }
    if (report.intent.shouldAttemptIteration) {
        return false
    }
    if (report.intent.shouldDeferIteration == false) {
        return false
    }
    if (report.intent.shouldReportIterationBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalLoopIterationDraftCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLoopIterationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildIterationDraft == false) {
        return false
    }
    if (report.intent.shouldAttemptIteration) {
        return false
    }
    if (report.intent.shouldDeferIteration == false) {
        return false
    }
    if (report.intent.shouldReportIterationBlocked == false) {
        return false
    }
    return report.intent.shouldRequestFutureBoundary == false
}

func cjguiInternalIterationWorkPacketDraftOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultIterationWorkPacketDraft()
    if (report.didBuildWorkPacket == false) {
        return false
    }
    if (report.packet.shouldPrepareRuntimeWork == false) {
        return false
    }
    if (report.packet.shouldProcessLifecycleWork == false) {
        return false
    }
    if (report.packet.shouldPrepareFutureBoundaryWork == false) {
        return false
    }
    if (report.packet.shouldDeferWork) {
        return false
    }
    return report.packet.shouldReportBlockedWork == false
}

func cjguiInternalIterationWorkPacketDraftRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let cycleRequest = CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            false
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
    let driverRequest = CjguiInternalRuntimeDriverRequest(
        CjguiInternalRuntimeCommandPipelineRequest(cycleRequest)
    )
    let report = cjguiInternalExecuteIterationWorkPacketDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildWorkPacket == false) {
        return false
    }
    if (report.packet.shouldPrepareRuntimeWork) {
        return false
    }
    if (report.packet.shouldProcessLifecycleWork) {
        return false
    }
    if (report.packet.shouldPrepareFutureBoundaryWork) {
        return false
    }
    if (report.packet.shouldDeferWork == false) {
        return false
    }
    return report.packet.shouldReportBlockedWork
}

func cjguiInternalIterationWorkPacketDraftInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteIterationWorkPacketDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildWorkPacket == false) {
        return false
    }
    if (report.packet.shouldPrepareRuntimeWork) {
        return false
    }
    if (report.packet.shouldProcessLifecycleWork) {
        return false
    }
    if (report.packet.shouldPrepareFutureBoundaryWork) {
        return false
    }
    if (report.packet.shouldDeferWork == false) {
        return false
    }
    return report.packet.shouldReportBlockedWork
}

func cjguiInternalIterationWorkPacketDraftShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteIterationWorkPacketDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildWorkPacket == false) {
        return false
    }
    if (report.packet.shouldPrepareRuntimeWork) {
        return false
    }
    if (report.packet.shouldProcessLifecycleWork) {
        return false
    }
    if (report.packet.shouldPrepareFutureBoundaryWork) {
        return false
    }
    if (report.packet.shouldDeferWork == false) {
        return false
    }
    return report.packet.shouldReportBlockedWork
}

func cjguiInternalIterationWorkPacketDraftCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteIterationWorkPacketDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildWorkPacket == false) {
        return false
    }
    if (report.packet.shouldPrepareRuntimeWork) {
        return false
    }
    if (report.packet.shouldProcessLifecycleWork) {
        return false
    }
    if (report.packet.shouldPrepareFutureBoundaryWork) {
        return false
    }
    if (report.packet.shouldDeferWork == false) {
        return false
    }
    return report.packet.shouldReportBlockedWork
}
