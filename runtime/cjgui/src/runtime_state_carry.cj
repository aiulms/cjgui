package cjgui

struct CjguiInternalRuntimeStateCarryForwardRequest {
    let publicationReport: CjguiInternalLifecycleMutatedStatePublicationReport

    init(
        publicationReport: CjguiInternalLifecycleMutatedStatePublicationReport
    ) {
        this.publicationReport = publicationReport
    }
}

// 内部 runtime state carry-forward report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示下一轮 internal runtime cycle 的 state candidate summary。
// - 它不是 committed runtime state store, 不写入 runtime global state。

struct CjguiInternalRuntimeStateCarryForwardReport {
    let request: CjguiInternalRuntimeStateCarryForwardRequest
    let nextAppStateCandidate: CjguiInternalAppLifecycleState
    let nextWindowStateCandidate: CjguiInternalWindowLifecycleState
    let shouldCarryForwardAppState: Bool
    let shouldCarryForwardWindowState: Bool
    let shouldDeferCarryForward: Bool
    let shouldReportCarryForwardBlocked: Bool

    init(
        request: CjguiInternalRuntimeStateCarryForwardRequest,
        nextAppStateCandidate: CjguiInternalAppLifecycleState,
        nextWindowStateCandidate: CjguiInternalWindowLifecycleState,
        shouldCarryForwardAppState: Bool,
        shouldCarryForwardWindowState: Bool,
        shouldDeferCarryForward: Bool,
        shouldReportCarryForwardBlocked: Bool
    ) {
        this.request = request
        this.nextAppStateCandidate = nextAppStateCandidate
        this.nextWindowStateCandidate = nextWindowStateCandidate
        this.shouldCarryForwardAppState = shouldCarryForwardAppState
        this.shouldCarryForwardWindowState = shouldCarryForwardWindowState
        this.shouldDeferCarryForward = shouldDeferCarryForward
        this.shouldReportCarryForwardBlocked = shouldReportCarryForwardBlocked
    }
}

// 内部 runtime carried state container request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 carry-forward report。
// - 它不拥有 app/window mutation semantics, 不执行 mutation, 不写 runtime global state。

struct CjguiInternalRuntimeCarriedStateContainerRequest {
    let carryForwardReport: CjguiInternalRuntimeStateCarryForwardReport

    init(
        carryForwardReport: CjguiInternalRuntimeStateCarryForwardReport
    ) {
        this.carryForwardReport = carryForwardReport
    }
}

// 内部 runtime carried state container draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示下一轮 internal runtime cycle 可携带的 state container draft。
// - 它不是 committed runtime state store, 不写入 runtime global state。

struct CjguiInternalRuntimeCarriedStateContainer {
    let carriedAppState: CjguiInternalAppLifecycleState
    let carriedWindowState: CjguiInternalWindowLifecycleState
    let didCarryAppState: Bool
    let didCarryWindowState: Bool
    let shouldDeferCarriedState: Bool
    let shouldReportCarriedStateBlocked: Bool

    init(
        carriedAppState: CjguiInternalAppLifecycleState,
        carriedWindowState: CjguiInternalWindowLifecycleState,
        didCarryAppState: Bool,
        didCarryWindowState: Bool,
        shouldDeferCarriedState: Bool,
        shouldReportCarriedStateBlocked: Bool
    ) {
        this.carriedAppState = carriedAppState
        this.carriedWindowState = carriedWindowState
        this.didCarryAppState = didCarryAppState
        this.didCarryWindowState = didCarryWindowState
        this.shouldDeferCarriedState = shouldDeferCarriedState
        this.shouldReportCarriedStateBlocked = shouldReportCarriedStateBlocked
    }
}

// 内部 runtime state holder request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 carried state container。
// - 它不拥有 app/window mutation semantics, 不执行 mutation, 不写 runtime global state。

struct CjguiInternalRuntimeStateHolderRequest {
    let container: CjguiInternalRuntimeCarriedStateContainer

    init(
        container: CjguiInternalRuntimeCarriedStateContainer
    ) {
        this.container = container
    }
}

// 内部 runtime state holder draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 value-style internal state holder summary。
// - 它不是 committed runtime state store, 也不是 global mutable singleton。

struct CjguiInternalRuntimeStateHolderDraft {
    let heldAppState: CjguiInternalAppLifecycleState
    let heldWindowState: CjguiInternalWindowLifecycleState
    let didHoldRuntimeState: Bool
    let shouldDeferRuntimeStateHold: Bool
    let shouldReportRuntimeStateHoldBlocked: Bool

    init(
        heldAppState: CjguiInternalAppLifecycleState,
        heldWindowState: CjguiInternalWindowLifecycleState,
        didHoldRuntimeState: Bool,
        shouldDeferRuntimeStateHold: Bool,
        shouldReportRuntimeStateHoldBlocked: Bool
    ) {
        this.heldAppState = heldAppState
        this.heldWindowState = heldWindowState
        this.didHoldRuntimeState = didHoldRuntimeState
        this.shouldDeferRuntimeStateHold = shouldDeferRuntimeStateHold
        this.shouldReportRuntimeStateHoldBlocked = shouldReportRuntimeStateHoldBlocked
    }
}

// 内部 runtime committed state store request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime state holder draft。
// - 它不拥有 app/window mutation semantics, 不执行 mutation, 不写 runtime global state。

struct CjguiInternalRuntimeCommittedStateStoreRequest {
    let holder: CjguiInternalRuntimeStateHolderDraft

    init(
        holder: CjguiInternalRuntimeStateHolderDraft
    ) {
        this.holder = holder
    }
}

// 内部 runtime committed state store draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 value-style internal committed state summary。
// - 它不是 runtime global state store, 也不是 global mutable singleton。

struct CjguiInternalRuntimeCommittedStateStoreDraft {
    let committedAppState: CjguiInternalAppLifecycleState
    let committedWindowState: CjguiInternalWindowLifecycleState
    let didCommitRuntimeState: Bool
    let shouldDeferRuntimeStateCommit: Bool
    let shouldReportRuntimeStateCommitBlocked: Bool

    init(
        committedAppState: CjguiInternalAppLifecycleState,
        committedWindowState: CjguiInternalWindowLifecycleState,
        didCommitRuntimeState: Bool,
        shouldDeferRuntimeStateCommit: Bool,
        shouldReportRuntimeStateCommitBlocked: Bool
    ) {
        this.committedAppState = committedAppState
        this.committedWindowState = committedWindowState
        this.didCommitRuntimeState = didCommitRuntimeState
        this.shouldDeferRuntimeStateCommit = shouldDeferRuntimeStateCommit
        this.shouldReportRuntimeStateCommitBlocked = shouldReportRuntimeStateCommitBlocked
    }
}

// 内部 runtime cycle feedback request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 committed state store draft。
// - 它不执行下一轮 cycle, 不写 runtime global state, 不公开 state。

struct CjguiInternalRuntimeCycleFeedbackRequest {
    let store: CjguiInternalRuntimeCommittedStateStoreDraft

    init(
        store: CjguiInternalRuntimeCommittedStateStoreDraft
    ) {
        this.store = store
    }
}

// 内部 runtime cycle feedback draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 value-style next-cycle feedback candidate summary。
// - 它不是 event loop、scheduler、global state store 或 next-cycle execution。

struct CjguiInternalRuntimeCycleFeedbackDraft {
    let nextCycleAppStateCandidate: CjguiInternalAppLifecycleState
    let nextCycleWindowStateCandidate: CjguiInternalWindowLifecycleState
    let didPrepareCycleFeedback: Bool
    let shouldDeferCycleFeedback: Bool
    let shouldReportCycleFeedbackBlocked: Bool

    init(
        nextCycleAppStateCandidate: CjguiInternalAppLifecycleState,
        nextCycleWindowStateCandidate: CjguiInternalWindowLifecycleState,
        didPrepareCycleFeedback: Bool,
        shouldDeferCycleFeedback: Bool,
        shouldReportCycleFeedbackBlocked: Bool
    ) {
        this.nextCycleAppStateCandidate = nextCycleAppStateCandidate
        this.nextCycleWindowStateCandidate = nextCycleWindowStateCandidate
        this.didPrepareCycleFeedback = didPrepareCycleFeedback
        this.shouldDeferCycleFeedback = shouldDeferCycleFeedback
        this.shouldReportCycleFeedbackBlocked = shouldReportCycleFeedbackBlocked
    }
}

// 内部 runtime next-cycle request draft request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime cycle feedback draft。
// - 它不执行下一轮 cycle, 不执行 runtime step, 不写 runtime global state。

struct CjguiInternalRuntimeNextCycleRequestDraftRequest {
    let feedback: CjguiInternalRuntimeCycleFeedbackDraft

    init(
        feedback: CjguiInternalRuntimeCycleFeedbackDraft
    ) {
        this.feedback = feedback
    }
}

// 内部 runtime next-cycle request draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 value-style next-cycle request candidate summary。
// - 它不是 event loop、scheduler、global state write 或 next-cycle execution。

struct CjguiInternalRuntimeNextCycleRequestDraft {
    let nextCycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let didPrepareNextCycleRequest: Bool
    let shouldDeferNextCycleRequest: Bool
    let shouldReportNextCycleRequestBlocked: Bool

    init(
        nextCycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        didPrepareNextCycleRequest: Bool,
        shouldDeferNextCycleRequest: Bool,
        shouldReportNextCycleRequestBlocked: Bool
    ) {
        this.nextCycleRequestCandidate = nextCycleRequestCandidate
        this.didPrepareNextCycleRequest = didPrepareNextCycleRequest
        this.shouldDeferNextCycleRequest = shouldDeferNextCycleRequest
        this.shouldReportNextCycleRequestBlocked = shouldReportNextCycleRequestBlocked
    }
}

// 内部 runtime cycle handoff request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime next-cycle request draft。
// - 它不执行 next-cycle request, 不执行 runtime cycle / step, 不写 runtime global state。

struct CjguiInternalRuntimeCycleHandoffRequest {
    let nextCycle: CjguiInternalRuntimeNextCycleRequestDraft

    init(
        nextCycle: CjguiInternalRuntimeNextCycleRequestDraft
    ) {
        this.nextCycle = nextCycle
    }
}

// 内部 runtime cycle handoff draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 prepared next-cycle request candidate 的 value-style handoff summary。
// - 它不是 next-cycle execution、runtime step、event loop、scheduler 或 global state write。

struct CjguiInternalRuntimeCycleHandoffDraft {
    let cycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let didPrepareCycleHandoff: Bool
    let shouldDeferCycleHandoff: Bool
    let shouldReportCycleHandoffBlocked: Bool

    init(
        cycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        didPrepareCycleHandoff: Bool,
        shouldDeferCycleHandoff: Bool,
        shouldReportCycleHandoffBlocked: Bool
    ) {
        this.cycleRequestCandidate = cycleRequestCandidate
        this.didPrepareCycleHandoff = didPrepareCycleHandoff
        this.shouldDeferCycleHandoff = shouldDeferCycleHandoff
        this.shouldReportCycleHandoffBlocked = shouldReportCycleHandoffBlocked
    }
}

// 内部 runtime cycle replay request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime cycle handoff draft。
// - 它不执行 handoff candidate, 不执行 runtime cycle / step, 不写 runtime global state。

struct CjguiInternalRuntimeStateStoreVersion {
    let value: Int64

    init() {
        this.value = 0
    }

    init(value: Int64) {
        this.value = value
    }
}

// 内部 runtime state store snapshot:
// - 这是 value-style internal snapshot, 不是 runtime global state store。
// - app/window state 只作为 internal transition value 保存, 不公开。

struct CjguiInternalRuntimeStateStoreSnapshot {
    let appState: CjguiInternalAppLifecycleState
    let windowState: CjguiInternalWindowLifecycleState
    let version: CjguiInternalRuntimeStateStoreVersion

    init(
        appState: CjguiInternalAppLifecycleState,
        windowState: CjguiInternalWindowLifecycleState,
        version: CjguiInternalRuntimeStateStoreVersion
    ) {
        this.appState = appState
        this.windowState = windowState
        this.version = version
    }
}

// 内部 runtime state store transition:
// - 它只表达 previous -> next 的 value-style transition summary。
// - 它不写 process-wide runtime global state, 不创建 global mutable singleton。
// - blocked / deferred path 保留 previous snapshot。

struct CjguiInternalRuntimeStateStoreTransition {
    let previous: CjguiInternalRuntimeStateStoreSnapshot
    let next: CjguiInternalRuntimeStateStoreSnapshot
    let loopClosure: CjguiInternalRuntimeExecutionStateLoopClosure
    let didTransitionRuntimeStateStore: Bool
    let shouldDeferRuntimeStateStoreTransition: Bool
    let shouldReportRuntimeStateStoreTransitionBlocked: Bool

    init(
        previous: CjguiInternalRuntimeStateStoreSnapshot,
        next: CjguiInternalRuntimeStateStoreSnapshot,
        loopClosure: CjguiInternalRuntimeExecutionStateLoopClosure,
        didTransitionRuntimeStateStore: Bool,
        shouldDeferRuntimeStateStoreTransition: Bool,
        shouldReportRuntimeStateStoreTransitionBlocked: Bool
    ) {
        this.previous = previous
        this.next = next
        this.loopClosure = loopClosure
        this.didTransitionRuntimeStateStore = didTransitionRuntimeStateStore
        this.shouldDeferRuntimeStateStoreTransition = shouldDeferRuntimeStateStoreTransition
        this.shouldReportRuntimeStateStoreTransitionBlocked = shouldReportRuntimeStateStoreTransitionBlocked
    }
}

// 内部 input intent source:
// - 这是脱水 source facts, 不是 platform event source object。
// - platformOrigin 只是 value marker, 不保存 native handle / pointer / callback。

func cjguiInternalBuildRuntimeStateCarryForwardRequest(
    publicationReport: CjguiInternalLifecycleMutatedStatePublicationReport
): CjguiInternalRuntimeStateCarryForwardRequest {
    return CjguiInternalRuntimeStateCarryForwardRequest(publicationReport)
}

func cjguiInternalEvaluateRuntimeStateCarryForward(
    request: CjguiInternalRuntimeStateCarryForwardRequest
): CjguiInternalRuntimeStateCarryForwardReport {
    let publication = request.publicationReport
    return CjguiInternalRuntimeStateCarryForwardReport(
        request,
        publication.appState,
        publication.windowState,
        publication.shouldPublishAppState,
        publication.shouldPublishWindowState,
        publication.shouldDeferPublication,
        publication.shouldReportPublicationBlocked
    )
}

func cjguiInternalExecuteRuntimeStateCarryForwardDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalRuntimeStateCarryForwardReport {
    let publicationReport = cjguiInternalExecuteLifecycleMutatedStatePublicationDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent,
        appState,
        windowState
    )
    let request = cjguiInternalBuildRuntimeStateCarryForwardRequest(
        publicationReport
    )
    return cjguiInternalEvaluateRuntimeStateCarryForward(request)
}

func cjguiInternalExecuteDefaultRuntimeStateCarryForwardDraft(
): CjguiInternalRuntimeStateCarryForwardReport {
    return cjguiInternalExecuteRuntimeStateCarryForwardDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(),
        CjguiInternalWindowLifecycleState()
    )
}

// 内部 runtime carried state container draft:
// - 它只消费 CarryForwardReport, 不越级读取 PublicationReport 或 lower-level facts。
// - carried state 只来自 carry-forward report 的 app/window candidates。
// - 它不执行新的 mutation, 不公开 state, 不写 runtime global state。

func cjguiInternalBuildRuntimeCarriedStateContainerRequest(
    carryForwardReport: CjguiInternalRuntimeStateCarryForwardReport
): CjguiInternalRuntimeCarriedStateContainerRequest {
    return CjguiInternalRuntimeCarriedStateContainerRequest(
        carryForwardReport
    )
}

func cjguiInternalEvaluateRuntimeCarriedStateContainer(
    request: CjguiInternalRuntimeCarriedStateContainerRequest
): CjguiInternalRuntimeCarriedStateContainer {
    let carryForward = request.carryForwardReport
    return CjguiInternalRuntimeCarriedStateContainer(
        carryForward.nextAppStateCandidate,
        carryForward.nextWindowStateCandidate,
        carryForward.shouldCarryForwardAppState,
        carryForward.shouldCarryForwardWindowState,
        carryForward.shouldDeferCarryForward,
        carryForward.shouldReportCarryForwardBlocked
    )
}

func cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalRuntimeCarriedStateContainer {
    let carryForwardReport = cjguiInternalExecuteRuntimeStateCarryForwardDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent,
        appState,
        windowState
    )
    let request = cjguiInternalBuildRuntimeCarriedStateContainerRequest(
        carryForwardReport
    )
    return cjguiInternalEvaluateRuntimeCarriedStateContainer(request)
}

func cjguiInternalExecuteDefaultRuntimeCarriedStateContainerDraft(
): CjguiInternalRuntimeCarriedStateContainer {
    return cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(),
        CjguiInternalWindowLifecycleState()
    )
}

// 内部 runtime state holder draft:
// - 它只消费 CarriedStateContainer, 不越级读取 CarryForwardReport 或 lower-level facts。
// - held state 只来自 carried state container 的 app/window state。
// - 它不执行新的 mutation, 不公开 state, 不写 runtime global state。

func cjguiInternalBuildRuntimeStateHolderRequest(
    container: CjguiInternalRuntimeCarriedStateContainer
): CjguiInternalRuntimeStateHolderRequest {
    return CjguiInternalRuntimeStateHolderRequest(container)
}

func cjguiInternalEvaluateRuntimeStateHolder(
    request: CjguiInternalRuntimeStateHolderRequest
): CjguiInternalRuntimeStateHolderDraft {
    let container = request.container
    return CjguiInternalRuntimeStateHolderDraft(
        container.carriedAppState,
        container.carriedWindowState,
        container.didCarryAppState && container.didCarryWindowState,
        container.shouldDeferCarriedState,
        container.shouldReportCarriedStateBlocked
    )
}

func cjguiInternalExecuteRuntimeStateHolderDraft(
    driverRequest: CjguiInternalRuntimeDriverRequest,
    driverInput: CjguiInternalRuntimeDriverInput,
    driverPolicy: CjguiInternalRuntimeDriverPolicy,
    shutdownIntent: CjguiInternalRuntimeShutdownIntent,
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState
): CjguiInternalRuntimeStateHolderDraft {
    let container = cjguiInternalExecuteRuntimeCarriedStateContainerDraft(
        driverRequest,
        driverInput,
        driverPolicy,
        shutdownIntent,
        appState,
        windowState
    )
    let request = cjguiInternalBuildRuntimeStateHolderRequest(container)
    return cjguiInternalEvaluateRuntimeStateHolder(request)
}

func cjguiInternalExecuteDefaultRuntimeStateHolderDraft(
): CjguiInternalRuntimeStateHolderDraft {
    return cjguiInternalExecuteRuntimeStateHolderDraft(
        cjguiInternalDefaultRuntimeDriverRequest(),
        cjguiInternalDefaultRuntimeDriverInput(),
        cjguiInternalDefaultRuntimeDriverPolicy(),
        cjguiInternalDefaultRuntimeShutdownIntent(),
        CjguiInternalAppLifecycleState(),
        CjguiInternalWindowLifecycleState()
    )
}

// 内部 runtime committed state store draft:
// - 它只消费 StateHolderDraft, 不越级读取 CarriedStateContainer 或 lower-level facts。
// - committed state 只来自 holder 的 held app/window state。
// - 它不执行新的 mutation, 不公开 state, 不写 runtime global state。

func cjguiInternalBuildRuntimeCommittedStateStoreRequest(
    holder: CjguiInternalRuntimeStateHolderDraft
): CjguiInternalRuntimeCommittedStateStoreRequest {
    return CjguiInternalRuntimeCommittedStateStoreRequest(holder)
}

func cjguiInternalEvaluateRuntimeCommittedStateStore(
    request: CjguiInternalRuntimeCommittedStateStoreRequest
): CjguiInternalRuntimeCommittedStateStoreDraft {
    let holder = request.holder
    return CjguiInternalRuntimeCommittedStateStoreDraft(
        holder.heldAppState,
        holder.heldWindowState,
        holder.didHoldRuntimeState,
        holder.shouldDeferRuntimeStateHold,
        holder.shouldReportRuntimeStateHoldBlocked
    )
}

func cjguiInternalExecuteRuntimeCommittedStateStoreDraft(
    holder: CjguiInternalRuntimeStateHolderDraft
): CjguiInternalRuntimeCommittedStateStoreDraft {
    let request = cjguiInternalBuildRuntimeCommittedStateStoreRequest(holder)
    return cjguiInternalEvaluateRuntimeCommittedStateStore(request)
}

func cjguiInternalExecuteDefaultRuntimeCommittedStateStoreDraft(
): CjguiInternalRuntimeCommittedStateStoreDraft {
    let holder = cjguiInternalExecuteDefaultRuntimeStateHolderDraft()
    return cjguiInternalExecuteRuntimeCommittedStateStoreDraft(holder)
}

// 内部 runtime cycle feedback draft:
// - 它只消费 CommittedStateStoreDraft, 不越级读取 StateHolderDraft 或 lower-level facts。
// - next-cycle candidates 只来自 committed store 的 app/window state。
// - 它不执行下一轮 cycle, 不执行新的 mutation, 不写 runtime global state。

func cjguiInternalBuildRuntimeCycleFeedbackRequest(
    store: CjguiInternalRuntimeCommittedStateStoreDraft
): CjguiInternalRuntimeCycleFeedbackRequest {
    return CjguiInternalRuntimeCycleFeedbackRequest(store)
}

func cjguiInternalEvaluateRuntimeCycleFeedback(
    request: CjguiInternalRuntimeCycleFeedbackRequest
): CjguiInternalRuntimeCycleFeedbackDraft {
    let store = request.store
    return CjguiInternalRuntimeCycleFeedbackDraft(
        store.committedAppState,
        store.committedWindowState,
        store.didCommitRuntimeState,
        store.shouldDeferRuntimeStateCommit,
        store.shouldReportRuntimeStateCommitBlocked
    )
}

func cjguiInternalExecuteRuntimeCycleFeedbackDraft(
    store: CjguiInternalRuntimeCommittedStateStoreDraft
): CjguiInternalRuntimeCycleFeedbackDraft {
    let request = cjguiInternalBuildRuntimeCycleFeedbackRequest(store)
    return cjguiInternalEvaluateRuntimeCycleFeedback(request)
}

func cjguiInternalExecuteDefaultRuntimeCycleFeedbackDraft(
): CjguiInternalRuntimeCycleFeedbackDraft {
    let store = cjguiInternalExecuteDefaultRuntimeCommittedStateStoreDraft()
    return cjguiInternalExecuteRuntimeCycleFeedbackDraft(store)
}

func cjguiInternalRuntimeCycleFeedbackStateCandidatesReady(
    feedback: CjguiInternalRuntimeCycleFeedbackDraft
): Bool {
    let appCandidateReady = feedback.nextCycleAppStateCandidate.isStateMachineActive &&
        feedback.nextCycleAppStateCandidate.hasLifecyclePhase
    let windowCandidateReady = feedback.nextCycleWindowStateCandidate.hasWindowState
    return appCandidateReady && windowCandidateReady
}

func cjguiInternalRuntimeCycleRequestCandidateReady(
    candidate: CjguiInternalRuntimeCycleRequest
): Bool {
    if (candidate.state.isRuntimeReady == false) {
        return false
    }
    if (candidate.input.allowsAdvance == false) {
        return false
    }
    return candidate.policy.requiresRuntimeReady
}

func cjguiInternalRuntimeShouldPrepareNextCycleRequest(
    feedback: CjguiInternalRuntimeCycleFeedbackDraft
): Bool {
    return feedback.didPrepareCycleFeedback &&
        cjguiInternalRuntimeCycleFeedbackStateCandidatesReady(feedback)
}

func cjguiInternalBuildRuntimeNextCycleRequestCandidateFromFeedback(
    feedback: CjguiInternalRuntimeCycleFeedbackDraft
): CjguiInternalRuntimeCycleRequest {
    let shouldPrepare = cjguiInternalRuntimeShouldPrepareNextCycleRequest(feedback)
    let root = cjguiInternalBuildRuntimeRootState()
    return CjguiInternalRuntimeCycleRequest(
        CjguiInternalRuntimeRootState(
            root.bootstrap,
            shouldPrepare
        ),
        cjguiInternalDefaultRuntimeStepInput(),
        cjguiInternalDefaultRuntimeStepPolicy()
    )
}

// 内部 runtime next-cycle request draft:
// - 它只消费 CycleFeedbackDraft, 不越级读取 committed store 或 lower-level facts。
// - cycle request candidate 是 value-style candidate, 不会被本层执行。
// - 当前 root state shape 不承载 app/window state; app/window feedback 只作为
//   request preparation gate, 不公开 state, 不写 runtime global state。

func cjguiInternalBuildRuntimeNextCycleRequestDraftRequest(
    feedback: CjguiInternalRuntimeCycleFeedbackDraft
): CjguiInternalRuntimeNextCycleRequestDraftRequest {
    return CjguiInternalRuntimeNextCycleRequestDraftRequest(feedback)
}

func cjguiInternalEvaluateRuntimeNextCycleRequestDraft(
    request: CjguiInternalRuntimeNextCycleRequestDraftRequest
): CjguiInternalRuntimeNextCycleRequestDraft {
    let feedback = request.feedback
    let shouldPrepare = cjguiInternalRuntimeShouldPrepareNextCycleRequest(feedback)
    let cycleRequest = cjguiInternalBuildRuntimeNextCycleRequestCandidateFromFeedback(feedback)
    return CjguiInternalRuntimeNextCycleRequestDraft(
        cycleRequest,
        shouldPrepare,
        feedback.shouldDeferCycleFeedback,
        feedback.shouldReportCycleFeedbackBlocked
    )
}

func cjguiInternalExecuteRuntimeNextCycleRequestDraft(
    feedback: CjguiInternalRuntimeCycleFeedbackDraft
): CjguiInternalRuntimeNextCycleRequestDraft {
    let request = cjguiInternalBuildRuntimeNextCycleRequestDraftRequest(feedback)
    return cjguiInternalEvaluateRuntimeNextCycleRequestDraft(request)
}

func cjguiInternalExecuteDefaultRuntimeNextCycleRequestDraft(
): CjguiInternalRuntimeNextCycleRequestDraft {
    let feedback = cjguiInternalExecuteDefaultRuntimeCycleFeedbackDraft()
    return cjguiInternalExecuteRuntimeNextCycleRequestDraft(feedback)
}

// 内部 runtime cycle handoff draft:
// - 它只消费 NextCycleRequestDraft, 不越级读取 feedback / store 或 lower-level facts。
// - cycle request candidate 只来自 next-cycle draft, 不会被本层执行。
// - 它不执行 runtime cycle / step, 不写 runtime global state, 不公开 state。

func cjguiInternalBuildRuntimeStateStoreSnapshot(
    appState: CjguiInternalAppLifecycleState,
    windowState: CjguiInternalWindowLifecycleState,
    version: CjguiInternalRuntimeStateStoreVersion
): CjguiInternalRuntimeStateStoreSnapshot {
    return CjguiInternalRuntimeStateStoreSnapshot(
        appState,
        windowState,
        version
    )
}

func cjguiInternalAdvanceRuntimeStateStoreVersion(
    version: CjguiInternalRuntimeStateStoreVersion
): CjguiInternalRuntimeStateStoreVersion {
    return CjguiInternalRuntimeStateStoreVersion(version.value + 1)
}

func cjguiInternalBuildRuntimeStateStoreTransition(
    previous: CjguiInternalRuntimeStateStoreSnapshot,
    loopClosure: CjguiInternalRuntimeExecutionStateLoopClosure
): CjguiInternalRuntimeStateStoreTransition {
    let candidateReady = cjguiInternalRuntimeCycleRequestCandidateReady(
        loopClosure.nextCycleRequest
    )
    let feedbackReady = loopClosure.cycleFeedback.didPrepareCycleFeedback &&
        loopClosure.cycleFeedback.shouldDeferCycleFeedback == false &&
        loopClosure.cycleFeedback.shouldReportCycleFeedbackBlocked == false &&
        cjguiInternalRuntimeCycleFeedbackStateCandidatesReady(
            loopClosure.cycleFeedback
        )
    let canTransition = loopClosure.didCloseExecutionStateLoop &&
        loopClosure.shouldDeferExecutionStateLoopClosure == false &&
        loopClosure.shouldReportExecutionStateLoopClosureBlocked == false &&
        candidateReady &&
        feedbackReady
    let shouldDefer = canTransition == false &&
        loopClosure.didCloseExecutionStateLoop == false &&
        loopClosure.shouldDeferExecutionStateLoopClosure &&
        loopClosure.shouldReportExecutionStateLoopClosureBlocked == false
    if (canTransition) {
        let next = cjguiInternalBuildRuntimeStateStoreSnapshot(
            loopClosure.cycleFeedback.nextCycleAppStateCandidate,
            loopClosure.cycleFeedback.nextCycleWindowStateCandidate,
            cjguiInternalAdvanceRuntimeStateStoreVersion(previous.version)
        )
        return CjguiInternalRuntimeStateStoreTransition(
            previous,
            next,
            loopClosure,
            true,
            false,
            false
        )
    }
    return CjguiInternalRuntimeStateStoreTransition(
        previous,
        previous,
        loopClosure,
        false,
        shouldDefer,
        shouldDefer == false
    )
}

func cjguiInternalRuntimeStateStoreTransitionDidOpen(
    transition: CjguiInternalRuntimeStateStoreTransition
): Bool {
    return transition.didTransitionRuntimeStateStore &&
        transition.shouldDeferRuntimeStateStoreTransition == false &&
        transition.shouldReportRuntimeStateStoreTransitionBlocked == false
}

func cjguiInternalRuntimeStateStoreTransitionShouldDefer(
    transition: CjguiInternalRuntimeStateStoreTransition
): Bool {
    return transition.didTransitionRuntimeStateStore == false &&
        transition.shouldDeferRuntimeStateStoreTransition &&
        transition.shouldReportRuntimeStateStoreTransitionBlocked == false
}

func cjguiInternalRuntimeStateStoreTransitionShouldReportBlocked(
    transition: CjguiInternalRuntimeStateStoreTransition
): Bool {
    return transition.didTransitionRuntimeStateStore == false &&
        transition.shouldDeferRuntimeStateStoreTransition == false &&
        transition.shouldReportRuntimeStateStoreTransitionBlocked
}

func cjguiInternalExecuteDefaultRuntimeStateStoreTransitionDraft(
): CjguiInternalRuntimeStateStoreTransition {
    let loopClosure = cjguiInternalExecuteDefaultRuntimeTailDraft()
    let committedState = loopClosure.integration.committedState
    let previous = cjguiInternalBuildRuntimeStateStoreSnapshot(
        committedState.committedAppState,
        committedState.committedWindowState,
        CjguiInternalRuntimeStateStoreVersion()
    )
    return cjguiInternalBuildRuntimeStateStoreTransition(
        previous,
        loopClosure
    )
}

// 内部 input intent boundary:
// - 它只处理脱水 input intent / source / kind facts。
// - 它不接平台事件、不写 queue / event loop / scheduler、不执行 cycle / step。
