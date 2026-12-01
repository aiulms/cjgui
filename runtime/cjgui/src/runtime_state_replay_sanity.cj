package cjgui

func cjguiInternalRuntimeCycleFeedbackOpenSanity(): Bool {
    let draft = cjguiInternalExecuteDefaultRuntimeCycleFeedbackDraft()
    if (draft.didPrepareCycleFeedback == false) {
        return false
    }
    if (draft.shouldDeferCycleFeedback) {
        return false
    }
    if (draft.shouldReportCycleFeedbackBlocked) {
        return false
    }
    return cjguiInternalRuntimeCycleFeedbackStateCandidatesReady(draft)
}

func cjguiInternalRuntimeCycleFeedbackRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let draft = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    if (draft.didPrepareCycleFeedback) {
        return false
    }
    if (draft.shouldDeferCycleFeedback == false) {
        return false
    }
    return draft.shouldReportCycleFeedbackBlocked
}

func cjguiInternalRuntimeCycleFeedbackInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let draft = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    if (draft.didPrepareCycleFeedback) {
        return false
    }
    if (draft.shouldDeferCycleFeedback == false) {
        return false
    }
    return draft.shouldReportCycleFeedbackBlocked
}

func cjguiInternalRuntimeCycleFeedbackShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let draft = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    if (draft.didPrepareCycleFeedback) {
        return false
    }
    if (draft.shouldDeferCycleFeedback == false) {
        return false
    }
    return draft.shouldReportCycleFeedbackBlocked
}

func cjguiInternalRuntimeCycleFeedbackCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let draft = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    if (draft.didPrepareCycleFeedback) {
        return false
    }
    if (draft.shouldDeferCycleFeedback == false) {
        return false
    }
    return draft.shouldReportCycleFeedbackBlocked
}

func cjguiInternalRuntimeNextCycleRequestOpenSanity(): Bool {
    let draft = cjguiInternalExecuteDefaultRuntimeNextCycleRequestDraft()
    if (draft.didPrepareNextCycleRequest == false) {
        return false
    }
    if (draft.shouldDeferNextCycleRequest) {
        return false
    }
    if (draft.shouldReportNextCycleRequestBlocked) {
        return false
    }
    return cjguiInternalRuntimeCycleRequestCandidateReady(
        draft.nextCycleRequestCandidate
    )
}

func cjguiInternalRuntimeNextCycleRequestRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let draft = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    if (draft.didPrepareNextCycleRequest) {
        return false
    }
    if (draft.shouldDeferNextCycleRequest == false) {
        return false
    }
    if (draft.nextCycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportNextCycleRequestBlocked
}

func cjguiInternalRuntimeNextCycleRequestInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let draft = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    if (draft.didPrepareNextCycleRequest) {
        return false
    }
    if (draft.shouldDeferNextCycleRequest == false) {
        return false
    }
    if (draft.nextCycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportNextCycleRequestBlocked
}

func cjguiInternalRuntimeNextCycleRequestShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let draft = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    if (draft.didPrepareNextCycleRequest) {
        return false
    }
    if (draft.shouldDeferNextCycleRequest == false) {
        return false
    }
    if (draft.nextCycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportNextCycleRequestBlocked
}

func cjguiInternalRuntimeNextCycleRequestCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let draft = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    if (draft.didPrepareNextCycleRequest) {
        return false
    }
    if (draft.shouldDeferNextCycleRequest == false) {
        return false
    }
    if (draft.nextCycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportNextCycleRequestBlocked
}

func cjguiInternalRuntimeCycleHandoffOpenSanity(): Bool {
    let draft = cjguiInternalExecuteDefaultRuntimeCycleHandoffDraft()
    if (draft.didPrepareCycleHandoff == false) {
        return false
    }
    if (draft.shouldDeferCycleHandoff) {
        return false
    }
    if (draft.shouldReportCycleHandoffBlocked) {
        return false
    }
    return cjguiInternalRuntimeCycleRequestCandidateReady(
        draft.cycleRequestCandidate
    )
}

func cjguiInternalRuntimeCycleHandoffRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let draft = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    if (draft.didPrepareCycleHandoff) {
        return false
    }
    if (draft.shouldDeferCycleHandoff == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportCycleHandoffBlocked
}

func cjguiInternalRuntimeCycleHandoffInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let draft = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    if (draft.didPrepareCycleHandoff) {
        return false
    }
    if (draft.shouldDeferCycleHandoff == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportCycleHandoffBlocked
}

func cjguiInternalRuntimeCycleHandoffShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let draft = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    if (draft.didPrepareCycleHandoff) {
        return false
    }
    if (draft.shouldDeferCycleHandoff == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportCycleHandoffBlocked
}

func cjguiInternalRuntimeCycleHandoffCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let draft = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    if (draft.didPrepareCycleHandoff) {
        return false
    }
    if (draft.shouldDeferCycleHandoff == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportCycleHandoffBlocked
}

func cjguiInternalRuntimeCycleReplayRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let draft = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    if (draft.isReplayReady) {
        return false
    }
    if (draft.shouldDeferReplay == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportReplayBlocked
}

func cjguiInternalRuntimeCycleReplayInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let draft = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    if (draft.isReplayReady) {
        return false
    }
    if (draft.shouldDeferReplay == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportReplayBlocked
}

func cjguiInternalRuntimeCycleReplayShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let draft = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    if (draft.isReplayReady) {
        return false
    }
    if (draft.shouldDeferReplay == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportReplayBlocked
}

func cjguiInternalRuntimeCycleReplayCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let draft = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    if (draft.isReplayReady) {
        return false
    }
    if (draft.shouldDeferReplay == false) {
        return false
    }
    if (draft.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return draft.shouldReportReplayBlocked
}

func cjguiInternalRuntimeReplayOutcomeRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let report = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    if (report.didAcceptReplay) {
        return false
    }
    if (report.shouldDeferReplay == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportReplayBlocked
}

func cjguiInternalRuntimeReplayOutcomeInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let report = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    if (report.didAcceptReplay) {
        return false
    }
    if (report.shouldDeferReplay == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportReplayBlocked
}

func cjguiInternalRuntimeReplayOutcomeShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let report = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    if (report.didAcceptReplay) {
        return false
    }
    if (report.shouldDeferReplay == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportReplayBlocked
}

func cjguiInternalRuntimeReplayOutcomeCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let report = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    if (report.didAcceptReplay) {
        return false
    }
    if (report.shouldDeferReplay == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportReplayBlocked
}

func cjguiInternalRuntimeExecutionAdmissionRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let report = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    if (report.didAdmitExecution) {
        return false
    }
    if (report.shouldDeferExecution == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeExecutionAdmissionInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let report = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    if (report.didAdmitExecution) {
        return false
    }
    if (report.shouldDeferExecution == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeExecutionAdmissionShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let report = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    if (report.didAdmitExecution) {
        return false
    }
    if (report.shouldDeferExecution == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeExecutionAdmissionCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let report = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    if (report.didAdmitExecution) {
        return false
    }
    if (report.shouldDeferExecution == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeDryRunExecutionPlanRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    if (plan.isExecutionAllowed) {
        return false
    }
    if (plan.shouldDeferExecution == false) {
        return false
    }
    if (plan.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return plan.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeDryRunExecutionPlanInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    if (plan.isExecutionAllowed) {
        return false
    }
    if (plan.shouldDeferExecution == false) {
        return false
    }
    if (plan.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return plan.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeDryRunExecutionPlanShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    if (plan.isExecutionAllowed) {
        return false
    }
    if (plan.shouldDeferExecution == false) {
        return false
    }
    if (plan.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return plan.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeDryRunExecutionPlanCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    if (plan.isExecutionAllowed) {
        return false
    }
    if (plan.shouldDeferExecution == false) {
        return false
    }
    if (plan.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return plan.shouldReportExecutionBlocked
}

func cjguiInternalRuntimeExecutionAttemptOpenSanity(): Bool {
    let report = cjguiInternalExecuteDefaultRuntimeExecutionAttemptDraft()
    if (report.didAttemptExecution == false) {
        return false
    }
    if (report.didExecuteCycleCandidate == false) {
        return false
    }
    if (report.didProduceCycleProgress == false) {
        return false
    }
    if (report.shouldDeferExecutionAttempt) {
        return false
    }
    if (report.shouldReportExecutionAttemptBlocked) {
        return false
    }
    return cjguiInternalRuntimeCycleRequestCandidateReady(
        report.cycleRequestCandidate
    )
}

func cjguiInternalRuntimeExecutionAttemptRuntimeBlockedSanity(): Bool {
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
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    let report = cjguiInternalExecuteRuntimeExecutionAttemptDraft(plan)
    if (report.didAttemptExecution) {
        return false
    }
    if (report.didExecuteCycleCandidate) {
        return false
    }
    if (report.didProduceCycleProgress) {
        return false
    }
    if (report.shouldDeferExecutionAttempt == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionAttemptBlocked
}

func cjguiInternalRuntimeExecutionAttemptInputBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        CjguiInternalRuntimeDriverInput(false, false),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    let report = cjguiInternalExecuteRuntimeExecutionAttemptDraft(plan)
    if (report.didAttemptExecution) {
        return false
    }
    if (report.didExecuteCycleCandidate) {
        return false
    }
    if (report.didProduceCycleProgress) {
        return false
    }
    if (report.shouldDeferExecutionAttempt == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionAttemptBlocked
}

func cjguiInternalRuntimeExecutionAttemptShutdownBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(true, false),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    let report = cjguiInternalExecuteRuntimeExecutionAttemptDraft(plan)
    if (report.didAttemptExecution) {
        return false
    }
    if (report.didExecuteCycleCandidate) {
        return false
    }
    if (report.didProduceCycleProgress) {
        return false
    }
    if (report.shouldDeferExecutionAttempt == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionAttemptBlocked
}

func cjguiInternalRuntimeExecutionAttemptCancellationBlockedSanity(): Bool {
    let holder = cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalBuildRuntimeShutdownIntent(false, true),
        CjguiInternalAppLifecycleState(false, false, true),
        CjguiInternalWindowLifecycleState(false, true)
    )
    let store = cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
    let feedback = cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
    let nextCycle = cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
    let handoff = cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
    let replay = cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
    let outcome = cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
    let admission = cjguiInternalExecuteRuntimeExecutionAdmissionDraft(outcome)
    let plan = cjguiInternalExecuteRuntimeDryRunExecutionPlanDraft(admission)
    let report = cjguiInternalExecuteRuntimeExecutionAttemptDraft(plan)
    if (report.didAttemptExecution) {
        return false
    }
    if (report.didExecuteCycleCandidate) {
        return false
    }
    if (report.didProduceCycleProgress) {
        return false
    }
    if (report.shouldDeferExecutionAttempt == false) {
        return false
    }
    if (report.cycleRequestCandidate.state.isRuntimeReady) {
        return false
    }
    return report.shouldReportExecutionAttemptBlocked
}
