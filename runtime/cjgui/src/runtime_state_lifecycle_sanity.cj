package cjgui

func cjguiInternalLifecycleWorkDraftOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleWorkDraft()
    if (report.didBuildLifecycleWorkDraft == false) {
        return false
    }
    if (report.draft.shouldProcessLifecycleWork == false) {
        return false
    }
    if (report.draft.shouldDeferLifecycleWork) {
        return false
    }
    if (report.draft.shouldReportLifecycleBlocked) {
        return false
    }
    return report.draft.shouldPrepareFutureBoundaryAfterLifecycle
}

func cjguiInternalLifecycleWorkDraftRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleWorkDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildLifecycleWorkDraft == false) {
        return false
    }
    if (report.draft.shouldProcessLifecycleWork) {
        return false
    }
    if (report.draft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.draft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.draft.shouldPrepareFutureBoundaryAfterLifecycle == false
}

func cjguiInternalLifecycleWorkDraftInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleWorkDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildLifecycleWorkDraft == false) {
        return false
    }
    if (report.draft.shouldProcessLifecycleWork) {
        return false
    }
    if (report.draft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.draft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.draft.shouldPrepareFutureBoundaryAfterLifecycle == false
}

func cjguiInternalLifecycleWorkDraftShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleWorkDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildLifecycleWorkDraft == false) {
        return false
    }
    if (report.draft.shouldProcessLifecycleWork) {
        return false
    }
    if (report.draft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.draft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.draft.shouldPrepareFutureBoundaryAfterLifecycle == false
}

func cjguiInternalLifecycleWorkDraftCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleWorkDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildLifecycleWorkDraft == false) {
        return false
    }
    if (report.draft.shouldProcessLifecycleWork) {
        return false
    }
    if (report.draft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.draft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.draft.shouldPrepareFutureBoundaryAfterLifecycle == false
}

func cjguiInternalLifecycleOwnerHandoffOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleOwnerHandoffDraft()
    if (report.didBuildOwnerHandoff == false) {
        return false
    }
    if (report.appDraft.shouldAcceptLifecycleWork == false) {
        return false
    }
    if (report.windowDraft.shouldAcceptLifecycleWork == false) {
        return false
    }
    if (report.appDraft.shouldDeferLifecycleWork) {
        return false
    }
    if (report.windowDraft.shouldDeferLifecycleWork) {
        return false
    }
    if (report.appDraft.shouldReportLifecycleBlocked) {
        return false
    }
    return report.windowDraft.shouldReportLifecycleBlocked == false
}

func cjguiInternalLifecycleOwnerHandoffRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleOwnerHandoffDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildOwnerHandoff == false) {
        return false
    }
    if (report.appDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.windowDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.appDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.windowDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.appDraft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.windowDraft.shouldReportLifecycleBlocked
}

func cjguiInternalLifecycleOwnerHandoffInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleOwnerHandoffDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildOwnerHandoff == false) {
        return false
    }
    if (report.appDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.windowDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.appDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.windowDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.appDraft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.windowDraft.shouldReportLifecycleBlocked
}

func cjguiInternalLifecycleOwnerHandoffShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleOwnerHandoffDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildOwnerHandoff == false) {
        return false
    }
    if (report.appDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.windowDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.appDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.windowDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.appDraft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.windowDraft.shouldReportLifecycleBlocked
}

func cjguiInternalLifecycleOwnerHandoffCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleOwnerHandoffDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildOwnerHandoff == false) {
        return false
    }
    if (report.appDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.windowDraft.shouldAcceptLifecycleWork) {
        return false
    }
    if (report.appDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.windowDraft.shouldDeferLifecycleWork == false) {
        return false
    }
    if (report.appDraft.shouldReportLifecycleBlocked == false) {
        return false
    }
    return report.windowDraft.shouldReportLifecycleBlocked
}

func cjguiInternalLifecycleMutationReadinessOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleMutationReadinessDraft()
    if (report.didBuildMutationReadiness == false) {
        return false
    }
    if (report.appReadiness.canMutateAppLifecycle == false) {
        return false
    }
    if (report.windowReadiness.canMutateWindowLifecycle == false) {
        return false
    }
    if (report.canMutateLifecycleOwners == false) {
        return false
    }
    if (report.shouldDeferLifecycleMutation) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked == false
}

func cjguiInternalLifecycleMutationReadinessRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleMutationReadinessDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildMutationReadiness == false) {
        return false
    }
    if (report.appReadiness.canMutateAppLifecycle) {
        return false
    }
    if (report.windowReadiness.canMutateWindowLifecycle) {
        return false
    }
    if (report.canMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleMutationReadinessInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationReadinessDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildMutationReadiness == false) {
        return false
    }
    if (report.appReadiness.canMutateAppLifecycle) {
        return false
    }
    if (report.windowReadiness.canMutateWindowLifecycle) {
        return false
    }
    if (report.canMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleMutationReadinessShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationReadinessDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildMutationReadiness == false) {
        return false
    }
    if (report.appReadiness.canMutateAppLifecycle) {
        return false
    }
    if (report.windowReadiness.canMutateWindowLifecycle) {
        return false
    }
    if (report.canMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleMutationReadinessCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationReadinessDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildMutationReadiness == false) {
        return false
    }
    if (report.appReadiness.canMutateAppLifecycle) {
        return false
    }
    if (report.windowReadiness.canMutateWindowLifecycle) {
        return false
    }
    if (report.canMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleMutationPlanOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleMutationPlanDraft()
    if (report.didBuildMutationPlan == false) {
        return false
    }
    if (report.appPlan.shouldPlanAppLifecycleMutation == false) {
        return false
    }
    if (report.windowPlan.shouldPlanWindowLifecycleMutation == false) {
        return false
    }
    if (report.shouldPlanLifecycleMutation == false) {
        return false
    }
    if (report.shouldDeferLifecycleMutationPlan) {
        return false
    }
    return report.shouldReportLifecycleMutationPlanBlocked == false
}

func cjguiInternalLifecycleMutationPlanRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleMutationPlanDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildMutationPlan == false) {
        return false
    }
    if (report.appPlan.shouldPlanAppLifecycleMutation) {
        return false
    }
    if (report.windowPlan.shouldPlanWindowLifecycleMutation) {
        return false
    }
    if (report.shouldPlanLifecycleMutation) {
        return false
    }
    if (report.shouldDeferLifecycleMutationPlan == false) {
        return false
    }
    return report.shouldReportLifecycleMutationPlanBlocked
}

func cjguiInternalLifecycleMutationPlanInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.didBuildMutationPlan == false) {
        return false
    }
    if (report.appPlan.shouldPlanAppLifecycleMutation) {
        return false
    }
    if (report.windowPlan.shouldPlanWindowLifecycleMutation) {
        return false
    }
    if (report.shouldPlanLifecycleMutation) {
        return false
    }
    if (report.shouldDeferLifecycleMutationPlan == false) {
        return false
    }
    return report.shouldReportLifecycleMutationPlanBlocked
}

func cjguiInternalLifecycleMutationPlanShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.didBuildMutationPlan == false) {
        return false
    }
    if (report.appPlan.shouldPlanAppLifecycleMutation) {
        return false
    }
    if (report.windowPlan.shouldPlanWindowLifecycleMutation) {
        return false
    }
    if (report.shouldPlanLifecycleMutation) {
        return false
    }
    if (report.shouldDeferLifecycleMutationPlan == false) {
        return false
    }
    return report.shouldReportLifecycleMutationPlanBlocked
}

func cjguiInternalLifecycleMutationPlanCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationPlanDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.didBuildMutationPlan == false) {
        return false
    }
    if (report.appPlan.shouldPlanAppLifecycleMutation) {
        return false
    }
    if (report.windowPlan.shouldPlanWindowLifecycleMutation) {
        return false
    }
    if (report.shouldPlanLifecycleMutation) {
        return false
    }
    if (report.shouldDeferLifecycleMutationPlan == false) {
        return false
    }
    return report.shouldReportLifecycleMutationPlanBlocked
}

func cjguiInternalLifecycleMutationCommitGateOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleMutationCommitGateDraft()
    if (report.appCommitGate.canEnterAppLifecycleMutationCommit == false) {
        return false
    }
    if (report.windowCommitGate.canEnterWindowLifecycleMutationCommit == false) {
        return false
    }
    if (cjguiInternalLifecycleMutationCommitGateCanEnterBothOwners(report) == false) {
        return false
    }
    if (report.shouldDeferLifecycleMutationCommit) {
        return false
    }
    return report.shouldReportLifecycleMutationCommitBlocked == false
}

func cjguiInternalLifecycleMutationCommitGateRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleMutationCommitGateDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.appCommitGate.canEnterAppLifecycleMutationCommit) {
        return false
    }
    if (report.windowCommitGate.canEnterWindowLifecycleMutationCommit) {
        return false
    }
    if (cjguiInternalLifecycleMutationCommitGateCanEnterBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationCommit == false) {
        return false
    }
    return report.shouldReportLifecycleMutationCommitBlocked
}

func cjguiInternalLifecycleMutationCommitGateInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationCommitGateDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.appCommitGate.canEnterAppLifecycleMutationCommit) {
        return false
    }
    if (report.windowCommitGate.canEnterWindowLifecycleMutationCommit) {
        return false
    }
    if (cjguiInternalLifecycleMutationCommitGateCanEnterBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationCommit == false) {
        return false
    }
    return report.shouldReportLifecycleMutationCommitBlocked
}

func cjguiInternalLifecycleMutationCommitGateShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationCommitGateDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.appCommitGate.canEnterAppLifecycleMutationCommit) {
        return false
    }
    if (report.windowCommitGate.canEnterWindowLifecycleMutationCommit) {
        return false
    }
    if (cjguiInternalLifecycleMutationCommitGateCanEnterBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationCommit == false) {
        return false
    }
    return report.shouldReportLifecycleMutationCommitBlocked
}

func cjguiInternalLifecycleMutationCommitGateCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationCommitGateDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.appCommitGate.canEnterAppLifecycleMutationCommit) {
        return false
    }
    if (report.windowCommitGate.canEnterWindowLifecycleMutationCommit) {
        return false
    }
    if (cjguiInternalLifecycleMutationCommitGateCanEnterBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationCommit == false) {
        return false
    }
    return report.shouldReportLifecycleMutationCommitBlocked
}

func cjguiInternalLifecycleMutationApplyOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleMutationApplyDraft()
    if (report.appApply.shouldApplyAppLifecycleMutation == false) {
        return false
    }
    if (report.windowApply.shouldApplyWindowLifecycleMutation == false) {
        return false
    }
    if (cjguiInternalLifecycleMutationApplyShouldApplyBothOwners(report) == false) {
        return false
    }
    if (report.shouldDeferLifecycleMutationApply) {
        return false
    }
    return report.shouldReportLifecycleMutationApplyBlocked == false
}

func cjguiInternalLifecycleMutationApplyRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleMutationApplyDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.appApply.shouldApplyAppLifecycleMutation) {
        return false
    }
    if (report.windowApply.shouldApplyWindowLifecycleMutation) {
        return false
    }
    if (cjguiInternalLifecycleMutationApplyShouldApplyBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationApply == false) {
        return false
    }
    return report.shouldReportLifecycleMutationApplyBlocked
}

func cjguiInternalLifecycleMutationApplyInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationApplyDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent()
    )
    if (report.appApply.shouldApplyAppLifecycleMutation) {
        return false
    }
    if (report.windowApply.shouldApplyWindowLifecycleMutation) {
        return false
    }
    if (cjguiInternalLifecycleMutationApplyShouldApplyBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationApply == false) {
        return false
    }
    return report.shouldReportLifecycleMutationApplyBlocked
}

func cjguiInternalLifecycleMutationApplyShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationApplyDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false)
    )
    if (report.appApply.shouldApplyAppLifecycleMutation) {
        return false
    }
    if (report.windowApply.shouldApplyWindowLifecycleMutation) {
        return false
    }
    if (cjguiInternalLifecycleMutationApplyShouldApplyBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationApply == false) {
        return false
    }
    return report.shouldReportLifecycleMutationApplyBlocked
}

func cjguiInternalLifecycleMutationApplyCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleMutationApplyDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true)
    )
    if (report.appApply.shouldApplyAppLifecycleMutation) {
        return false
    }
    if (report.windowApply.shouldApplyWindowLifecycleMutation) {
        return false
    }
    if (cjguiInternalLifecycleMutationApplyShouldApplyBothOwners(report)) {
        return false
    }
    if (report.shouldDeferLifecycleMutationApply == false) {
        return false
    }
    return report.shouldReportLifecycleMutationApplyBlocked
}
