package cjgui

func cjguiInternalLifecycleStateMutationOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleStateMutationDraft()
    if (report.didBuildLifecycleMutationResult == false) {
        return false
    }
    if (report.appResult.didMutateAppLifecycle == false) {
        return false
    }
    if (report.windowResult.didMutateWindowLifecycle == false) {
        return false
    }
    if (report.didMutateLifecycleOwners == false) {
        return false
    }
    if (report.shouldDeferLifecycleMutation) {
        return false
    }
    if (report.shouldReportLifecycleMutationBlocked) {
        return false
    }
    if (report.appResult.shouldDeferAppLifecycleMutation) {
        return false
    }
    if (report.windowResult.shouldDeferWindowLifecycleMutation) {
        return false
    }
    if (report.appResult.shouldReportAppLifecycleMutationBlocked) {
        return false
    }
    if (report.windowResult.shouldReportWindowLifecycleMutationBlocked) {
        return false
    }
    if ((report.appResult.previousState.isStateMachineActive == report.request.appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appResult.previousState.hasLifecyclePhase == report.request.appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appResult.previousState.hasObservedPlatformReady == report.request.appState.hasObservedPlatformReady) == false) {
        return false
    }
    if (report.appResult.nextState.isStateMachineActive == false) {
        return false
    }
    if (report.appResult.nextState.hasLifecyclePhase == false) {
        return false
    }
    if ((report.appResult.nextState.hasObservedPlatformReady == report.request.appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowResult.previousState.hasWindowState == report.request.windowState.hasWindowState) == false) {
        return false
    }
    if ((report.windowResult.previousState.hasObservedPlatformReady == report.request.windowState.hasObservedPlatformReady) == false) {
        return false
    }
    if (report.windowResult.nextState.hasWindowState == false) {
        return false
    }
    return report.windowResult.nextState.hasObservedPlatformReady == report.request.windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleStateMutationRuntimeBlockedSanity(): Bool {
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
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleStateMutationDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (report.didBuildLifecycleMutationResult == false) {
        return false
    }
    if (report.appResult.didMutateAppLifecycle) {
        return false
    }
    if (report.windowResult.didMutateWindowLifecycle) {
        return false
    }
    if (report.didMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    if (report.shouldReportLifecycleMutationBlocked == false) {
        return false
    }
    if (report.appResult.shouldDeferAppLifecycleMutation == false) {
        return false
    }
    if (report.windowResult.shouldDeferWindowLifecycleMutation == false) {
        return false
    }
    if (report.appResult.shouldReportAppLifecycleMutationBlocked == false) {
        return false
    }
    if (report.windowResult.shouldReportWindowLifecycleMutationBlocked == false) {
        return false
    }
    if ((report.appResult.nextState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appResult.nextState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appResult.nextState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowResult.nextState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowResult.nextState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleStateMutationInputBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleStateMutationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (report.didBuildLifecycleMutationResult == false) {
        return false
    }
    if (report.appResult.didMutateAppLifecycle) {
        return false
    }
    if (report.windowResult.didMutateWindowLifecycle) {
        return false
    }
    if (report.didMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    if (report.shouldReportLifecycleMutationBlocked == false) {
        return false
    }
    if ((report.appResult.nextState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appResult.nextState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appResult.nextState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowResult.nextState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowResult.nextState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleStateMutationShutdownBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleStateMutationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        appState,
        windowState
    )
    if (report.didBuildLifecycleMutationResult == false) {
        return false
    }
    if (report.appResult.didMutateAppLifecycle) {
        return false
    }
    if (report.windowResult.didMutateWindowLifecycle) {
        return false
    }
    if (report.didMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    if (report.shouldReportLifecycleMutationBlocked == false) {
        return false
    }
    if ((report.appResult.nextState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appResult.nextState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appResult.nextState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowResult.nextState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowResult.nextState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleStateMutationCancellationBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleStateMutationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        appState,
        windowState
    )
    if (report.didBuildLifecycleMutationResult == false) {
        return false
    }
    if (report.appResult.didMutateAppLifecycle) {
        return false
    }
    if (report.windowResult.didMutateWindowLifecycle) {
        return false
    }
    if (report.didMutateLifecycleOwners) {
        return false
    }
    if (report.shouldDeferLifecycleMutation == false) {
        return false
    }
    if (report.shouldReportLifecycleMutationBlocked == false) {
        return false
    }
    if ((report.appResult.nextState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appResult.nextState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appResult.nextState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowResult.nextState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowResult.nextState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleStateMutationOutcomeOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleStateMutationOutcomeDraft()
    if (report.didMutateAppLifecycle == false) {
        return false
    }
    if (report.didMutateWindowLifecycle == false) {
        return false
    }
    if (cjguiInternalLifecycleStateMutationOutcomeDidMutateBothOwners(report) == false) {
        return false
    }
    if (report.didPreserveBlockedLifecycleState == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked == false
}

func cjguiInternalLifecycleStateMutationOutcomeRuntimeBlockedSanity(): Bool {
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
    let report = cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    if (report.didMutateAppLifecycle) {
        return false
    }
    if (report.didMutateWindowLifecycle) {
        return false
    }
    if (cjguiInternalLifecycleStateMutationOutcomeDidMutateBothOwners(report)) {
        return false
    }
    if (report.didPreserveBlockedLifecycleState == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleStateMutationOutcomeInputBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    if (report.didMutateAppLifecycle) {
        return false
    }
    if (report.didMutateWindowLifecycle) {
        return false
    }
    if (cjguiInternalLifecycleStateMutationOutcomeDidMutateBothOwners(report)) {
        return false
    }
    if (report.didPreserveBlockedLifecycleState == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleStateMutationOutcomeShutdownBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    if (report.didMutateAppLifecycle) {
        return false
    }
    if (report.didMutateWindowLifecycle) {
        return false
    }
    if (cjguiInternalLifecycleStateMutationOutcomeDidMutateBothOwners(report)) {
        return false
    }
    if (report.didPreserveBlockedLifecycleState == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleStateMutationOutcomeCancellationBlockedSanity(): Bool {
    let report = cjguiInternalExecuteLifecycleStateMutationOutcomeDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    if (report.didMutateAppLifecycle) {
        return false
    }
    if (report.didMutateWindowLifecycle) {
        return false
    }
    if (cjguiInternalLifecycleStateMutationOutcomeDidMutateBothOwners(report)) {
        return false
    }
    if (report.didPreserveBlockedLifecycleState == false) {
        return false
    }
    return report.shouldReportLifecycleMutationBlocked
}

func cjguiInternalLifecycleMutatedStatePublicationOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultLifecycleMutatedStatePublicationDraft()
    if (report.didBuildPublicationDraft == false) {
        return false
    }
    if (report.shouldPublishAppState == false) {
        return false
    }
    if (report.shouldPublishWindowState == false) {
        return false
    }
    if (report.shouldDeferPublication) {
        return false
    }
    if (report.shouldReportPublicationBlocked) {
        return false
    }
    if (report.appState.isStateMachineActive == false) {
        return false
    }
    if (report.appState.hasLifecyclePhase == false) {
        return false
    }
    return report.windowState.hasWindowState
}

func cjguiInternalLifecycleMutatedStatePublicationRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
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
    let report = cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (report.didBuildPublicationDraft == false) {
        return false
    }
    if (report.shouldPublishAppState) {
        return false
    }
    if (report.shouldPublishWindowState) {
        return false
    }
    if (report.shouldDeferPublication == false) {
        return false
    }
    if (report.shouldReportPublicationBlocked == false) {
        return false
    }
    if ((report.appState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleMutatedStatePublicationInputBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (report.didBuildPublicationDraft == false) {
        return false
    }
    if (report.shouldPublishAppState) {
        return false
    }
    if (report.shouldPublishWindowState) {
        return false
    }
    if (report.shouldDeferPublication == false) {
        return false
    }
    if (report.shouldReportPublicationBlocked == false) {
        return false
    }
    if ((report.appState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleMutatedStatePublicationShutdownBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        appState,
        windowState
    )
    if (report.didBuildPublicationDraft == false) {
        return false
    }
    if (report.shouldPublishAppState) {
        return false
    }
    if (report.shouldPublishWindowState) {
        return false
    }
    if (report.shouldDeferPublication == false) {
        return false
    }
    if (report.shouldReportPublicationBlocked == false) {
        return false
    }
    if ((report.appState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalLifecycleMutatedStatePublicationCancellationBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        appState,
        windowState
    )
    if (report.didBuildPublicationDraft == false) {
        return false
    }
    if (report.shouldPublishAppState) {
        return false
    }
    if (report.shouldPublishWindowState) {
        return false
    }
    if (report.shouldDeferPublication == false) {
        return false
    }
    if (report.shouldReportPublicationBlocked == false) {
        return false
    }
    if ((report.appState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.appState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.appState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.windowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.windowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateCarryForwardOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultRuntimeStateCarryForwardDraft()
    if (report.shouldCarryForwardAppState == false) {
        return false
    }
    if (report.shouldCarryForwardWindowState == false) {
        return false
    }
    if (report.shouldDeferCarryForward) {
        return false
    }
    if (report.shouldReportCarryForwardBlocked) {
        return false
    }
    if (report.nextAppStateCandidate.isStateMachineActive == false) {
        return false
    }
    if (report.nextAppStateCandidate.hasLifecyclePhase == false) {
        return false
    }
    return report.nextWindowStateCandidate.hasWindowState
}

func cjguiInternalRuntimeStateCarryForwardRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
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
    let report = cjguiInternalExecuteRuntimeStateCarryForwardDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (report.shouldCarryForwardAppState) {
        return false
    }
    if (report.shouldCarryForwardWindowState) {
        return false
    }
    if (report.shouldDeferCarryForward == false) {
        return false
    }
    if (report.shouldReportCarryForwardBlocked == false) {
        return false
    }
    if ((report.nextAppStateCandidate.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.nextWindowStateCandidate.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.nextWindowStateCandidate.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateCarryForwardInputBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteRuntimeStateCarryForwardDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (report.shouldCarryForwardAppState) {
        return false
    }
    if (report.shouldCarryForwardWindowState) {
        return false
    }
    if (report.shouldDeferCarryForward == false) {
        return false
    }
    if (report.shouldReportCarryForwardBlocked == false) {
        return false
    }
    if ((report.nextAppStateCandidate.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.nextWindowStateCandidate.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.nextWindowStateCandidate.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateCarryForwardShutdownBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteRuntimeStateCarryForwardDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        appState,
        windowState
    )
    if (report.shouldCarryForwardAppState) {
        return false
    }
    if (report.shouldCarryForwardWindowState) {
        return false
    }
    if (report.shouldDeferCarryForward == false) {
        return false
    }
    if (report.shouldReportCarryForwardBlocked == false) {
        return false
    }
    if ((report.nextAppStateCandidate.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.nextWindowStateCandidate.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.nextWindowStateCandidate.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateCarryForwardCancellationBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let report = cjguiInternalExecuteRuntimeStateCarryForwardDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        appState,
        windowState
    )
    if (report.shouldCarryForwardAppState) {
        return false
    }
    if (report.shouldCarryForwardWindowState) {
        return false
    }
    if (report.shouldDeferCarryForward == false) {
        return false
    }
    if (report.shouldReportCarryForwardBlocked == false) {
        return false
    }
    if ((report.nextAppStateCandidate.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((report.nextAppStateCandidate.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((report.nextWindowStateCandidate.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return report.nextWindowStateCandidate.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeCarriedStateContainerOpenSanity(): Bool {
    let container = cjguiInternalExecuteDefaultRuntimeCarriedStateContainerDraft()
    if (container.didCarryAppState == false) {
        return false
    }
    if (container.didCarryWindowState == false) {
        return false
    }
    if (container.shouldDeferCarriedState) {
        return false
    }
    if (container.shouldReportCarriedStateBlocked) {
        return false
    }
    if (container.carriedAppState.isStateMachineActive == false) {
        return false
    }
    if (container.carriedAppState.hasLifecyclePhase == false) {
        return false
    }
    return container.carriedWindowState.hasWindowState
}

func cjguiInternalRuntimeCarriedStateContainerRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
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
    let container = cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (container.didCarryAppState) {
        return false
    }
    if (container.didCarryWindowState) {
        return false
    }
    if (container.shouldDeferCarriedState == false) {
        return false
    }
    if (container.shouldReportCarriedStateBlocked == false) {
        return false
    }
    if ((container.carriedAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((container.carriedAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((container.carriedAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((container.carriedWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return container.carriedWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeCarriedStateContainerInputBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let container = cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (container.didCarryAppState) {
        return false
    }
    if (container.didCarryWindowState) {
        return false
    }
    if (container.shouldDeferCarriedState == false) {
        return false
    }
    if (container.shouldReportCarriedStateBlocked == false) {
        return false
    }
    if ((container.carriedAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((container.carriedAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((container.carriedAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((container.carriedWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return container.carriedWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeCarriedStateContainerShutdownBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let container = cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        appState,
        windowState
    )
    if (container.didCarryAppState) {
        return false
    }
    if (container.didCarryWindowState) {
        return false
    }
    if (container.shouldDeferCarriedState == false) {
        return false
    }
    if (container.shouldReportCarriedStateBlocked == false) {
        return false
    }
    if ((container.carriedAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((container.carriedAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((container.carriedAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((container.carriedWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return container.carriedWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeCarriedStateContainerCancellationBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let container = cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        appState,
        windowState
    )
    if (container.didCarryAppState) {
        return false
    }
    if (container.didCarryWindowState) {
        return false
    }
    if (container.shouldDeferCarriedState == false) {
        return false
    }
    if (container.shouldReportCarriedStateBlocked == false) {
        return false
    }
    if ((container.carriedAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((container.carriedAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((container.carriedAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((container.carriedWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return container.carriedWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateHolderOpenSanity(): Bool {
    let holder = cjguiInternalExecuteDefaultRuntimeStateHolderDraft()
    if (holder.didHoldRuntimeState == false) {
        return false
    }
    if (holder.shouldDeferRuntimeStateHold) {
        return false
    }
    if (holder.shouldReportRuntimeStateHoldBlocked) {
        return false
    }
    if (holder.heldAppState.isStateMachineActive == false) {
        return false
    }
    if (holder.heldAppState.hasLifecyclePhase == false) {
        return false
    }
    return holder.heldWindowState.hasWindowState
}

func cjguiInternalRuntimeStateHolderRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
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
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        driverRequest,
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (holder.didHoldRuntimeState) {
        return false
    }
    if (holder.shouldDeferRuntimeStateHold == false) {
        return false
    }
    if (holder.shouldReportRuntimeStateHoldBlocked == false) {
        return false
    }
    if ((holder.heldAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((holder.heldAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((holder.heldAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((holder.heldWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return holder.heldWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateHolderInputBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        appState,
        windowState
    )
    if (holder.didHoldRuntimeState) {
        return false
    }
    if (holder.shouldDeferRuntimeStateHold == false) {
        return false
    }
    if (holder.shouldReportRuntimeStateHoldBlocked == false) {
        return false
    }
    if ((holder.heldAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((holder.heldAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((holder.heldAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((holder.heldWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return holder.heldWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateHolderShutdownBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        appState,
        windowState
    )
    if (holder.didHoldRuntimeState) {
        return false
    }
    if (holder.shouldDeferRuntimeStateHold == false) {
        return false
    }
    if (holder.shouldReportRuntimeStateHoldBlocked == false) {
        return false
    }
    if ((holder.heldAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((holder.heldAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((holder.heldAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((holder.heldWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return holder.heldWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeStateHolderCancellationBlockedSanity(): Bool {
    let appState = CjguiInternalAppLifecycleState(false, false, true)
    let windowState = CjguiInternalWindowLifecycleState(false, true)
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        appState,
        windowState
    )
    if (holder.didHoldRuntimeState) {
        return false
    }
    if (holder.shouldDeferRuntimeStateHold == false) {
        return false
    }
    if (holder.shouldReportRuntimeStateHoldBlocked == false) {
        return false
    }
    if ((holder.heldAppState.isStateMachineActive == appState.isStateMachineActive) == false) {
        return false
    }
    if ((holder.heldAppState.hasLifecyclePhase == appState.hasLifecyclePhase) == false) {
        return false
    }
    if ((holder.heldAppState.hasObservedPlatformReady == appState.hasObservedPlatformReady) == false) {
        return false
    }
    if ((holder.heldWindowState.hasWindowState == windowState.hasWindowState) == false) {
        return false
    }
    return holder.heldWindowState.hasObservedPlatformReady == windowState.hasObservedPlatformReady
}

func cjguiInternalRuntimeCommittedStateStoreOpenSanity(): Bool {
    let draft = cjguiInternalExecuteDefaultRuntimeCommittedStateStoreDraft()
    if (draft.didCommitRuntimeState == false) {
        return false
    }
    if (draft.shouldDeferRuntimeStateCommit) {
        return false
    }
    if (draft.shouldReportRuntimeStateCommitBlocked) {
        return false
    }
    if (draft.committedAppState.isStateMachineActive == false) {
        return false
    }
    if (draft.committedAppState.hasLifecyclePhase == false) {
        return false
    }
    return draft.committedWindowState.hasWindowState
}

func cjguiInternalRuntimeCommittedStateStoreRuntimeBlockedSanity(): Bool {
    let root = cjguiInternalBuildRuntimeRootState()
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        CjguiInternalRuntimeDriverRequest(
            CjguiInternalRuntimeCommandPipelineRequest(
                CjguiInternalRuntimeCycleRequest(
                    CjguiInternalRuntimeRootState(
                        root.bootstrap,
                        false
                    ),
                    cjguiInternalDefaultRuntimeStepInput(),
                    cjguiInternalDefaultRuntimeStepPolicy()
                )
            )
        ),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let draft = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    if (draft.didCommitRuntimeState) {
        return false
    }
    if (draft.shouldDeferRuntimeStateCommit == false) {
        return false
    }
    return draft.shouldReportRuntimeStateCommitBlocked
}

func cjguiInternalRuntimeCommittedStateStoreInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let draft = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    if (draft.didCommitRuntimeState) {
        return false
    }
    if (draft.shouldDeferRuntimeStateCommit == false) {
        return false
    }
    return draft.shouldReportRuntimeStateCommitBlocked
}

func cjguiInternalRuntimeCommittedStateStoreShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let draft = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    if (draft.didCommitRuntimeState) {
        return false
    }
    if (draft.shouldDeferRuntimeStateCommit == false) {
        return false
    }
    return draft.shouldReportRuntimeStateCommitBlocked
}

func cjguiInternalRuntimeCommittedStateStoreCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let draft = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    if (draft.didCommitRuntimeState) {
        return false
    }
    if (draft.shouldDeferRuntimeStateCommit == false) {
        return false
    }
    return draft.shouldReportRuntimeStateCommitBlocked
}
