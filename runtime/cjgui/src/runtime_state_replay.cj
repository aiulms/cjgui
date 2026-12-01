package cjgui

struct CjguiInternalRuntimeCycleReplayRequest {
    let handoff: CjguiInternalRuntimeCycleHandoffDraft

    init(
        handoff: CjguiInternalRuntimeCycleHandoffDraft
    ) {
        this.handoff = handoff
    }
}

// 内部 runtime cycle replay draft:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 handoff 后 cycle request candidate 的 replay readiness summary。
// - 它不是 candidate execution、runtime step、event loop、scheduler 或 global state write。

struct CjguiInternalRuntimeCycleReplayDraft {
    let cycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let isReplayReady: Bool
    let shouldDeferReplay: Bool
    let shouldReportReplayBlocked: Bool

    init(
        cycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        isReplayReady: Bool,
        shouldDeferReplay: Bool,
        shouldReportReplayBlocked: Bool
    ) {
        this.cycleRequestCandidate = cycleRequestCandidate
        this.isReplayReady = isReplayReady
        this.shouldDeferReplay = shouldDeferReplay
        this.shouldReportReplayBlocked = shouldReportReplayBlocked
    }
}

// 内部 runtime replay outcome request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime cycle replay draft。
// - 它不执行 replay candidate, 不执行 runtime cycle / step, 不写 runtime global state。

struct CjguiInternalRuntimeReplayOutcomeRequest {
    let replay: CjguiInternalRuntimeCycleReplayDraft

    init(
        replay: CjguiInternalRuntimeCycleReplayDraft
    ) {
        this.replay = replay
    }
}

// 内部 runtime replay outcome report:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只表示 replay readiness 的 value-style accepted / deferred / blocked summary。
// - cycleRequestCandidate 只是 trace value, 不会被本层执行。

struct CjguiInternalRuntimeReplayOutcomeReport {
    let cycleRequestCandidate: CjguiInternalRuntimeCycleRequest
    let didAcceptReplay: Bool
    let shouldDeferReplay: Bool
    let shouldReportReplayBlocked: Bool

    init(
        cycleRequestCandidate: CjguiInternalRuntimeCycleRequest,
        didAcceptReplay: Bool,
        shouldDeferReplay: Bool,
        shouldReportReplayBlocked: Bool
    ) {
        this.cycleRequestCandidate = cycleRequestCandidate
        this.didAcceptReplay = didAcceptReplay
        this.shouldDeferReplay = shouldDeferReplay
        this.shouldReportReplayBlocked = shouldReportReplayBlocked
    }
}

// 内部 runtime execution admission request:
// - 这是普通顶层 struct, 使用默认 internal 可见性。
// - 它只包装 runtime replay outcome report。
// - 它不执行 cycle request candidate, 不执行 runtime cycle / step。

func cjguiInternalBuildRuntimeCycleHandoffRequest(
    nextCycle: CjguiInternalRuntimeNextCycleRequestDraft
): CjguiInternalRuntimeCycleHandoffRequest {
    return CjguiInternalRuntimeCycleHandoffRequest(nextCycle)
}

func cjguiInternalEvaluateRuntimeCycleHandoff(
    request: CjguiInternalRuntimeCycleHandoffRequest
): CjguiInternalRuntimeCycleHandoffDraft {
    let nextCycle = request.nextCycle
    let shouldPrepare = nextCycle.didPrepareNextCycleRequest &&
        nextCycle.shouldDeferNextCycleRequest == false &&
        nextCycle.shouldReportNextCycleRequestBlocked == false
    return CjguiInternalRuntimeCycleHandoffDraft(
        nextCycle.nextCycleRequestCandidate,
        shouldPrepare,
        nextCycle.shouldDeferNextCycleRequest,
        nextCycle.shouldReportNextCycleRequestBlocked
    )
}

func cjguiInternalExecuteRuntimeCycleHandoffDraft(
    nextCycle: CjguiInternalRuntimeNextCycleRequestDraft
): CjguiInternalRuntimeCycleHandoffDraft {
    let request = cjguiInternalBuildRuntimeCycleHandoffRequest(nextCycle)
    return cjguiInternalEvaluateRuntimeCycleHandoff(request)
}

func cjguiInternalExecuteDefaultRuntimeCycleHandoffDraft(
): CjguiInternalRuntimeCycleHandoffDraft {
    let nextCycle = cjguiInternalExecuteDefaultRuntimeNextCycleRequestDraft()
    return cjguiInternalExecuteRuntimeCycleHandoffDraft(nextCycle)
}

// Legacy diagnostics runtime cycle replay draft:
// - 它只消费 CycleHandoffDraft, 不越级读取 next-cycle request / feedback 或 lower-level facts。
// - cycle request candidate 只来自 handoff draft, 不会被本层执行。
// - 它不调用 cjguiInternalExecuteRuntimeCycle, 不执行 runtime step, 不写 runtime global state。
// - 新 default tail endpoint 是 RuntimeExecutionStateLoopClosure; 本段仅保留 legacy trace。

func cjguiInternalBuildRuntimeCycleReplayRequest(
    handoff: CjguiInternalRuntimeCycleHandoffDraft
): CjguiInternalRuntimeCycleReplayRequest {
    return CjguiInternalRuntimeCycleReplayRequest(handoff)
}

func cjguiInternalEvaluateRuntimeCycleReplay(
    request: CjguiInternalRuntimeCycleReplayRequest
): CjguiInternalRuntimeCycleReplayDraft {
    let handoff = request.handoff
    let isReplayReady = handoff.didPrepareCycleHandoff &&
        handoff.shouldDeferCycleHandoff == false &&
        handoff.shouldReportCycleHandoffBlocked == false
    return CjguiInternalRuntimeCycleReplayDraft(
        handoff.cycleRequestCandidate,
        isReplayReady,
        handoff.shouldDeferCycleHandoff,
        handoff.shouldReportCycleHandoffBlocked
    )
}

func cjguiInternalExecuteRuntimeCycleReplayDraft(
    handoff: CjguiInternalRuntimeCycleHandoffDraft
): CjguiInternalRuntimeCycleReplayDraft {
    let request = cjguiInternalBuildRuntimeCycleReplayRequest(handoff)
    return cjguiInternalEvaluateRuntimeCycleReplay(request)
}

func cjguiInternalExecuteDefaultRuntimeCycleReplayDraft(
): CjguiInternalRuntimeCycleReplayDraft {
    let handoff = cjguiInternalExecuteDefaultRuntimeCycleHandoffDraft()
    return cjguiInternalExecuteRuntimeCycleReplayDraft(handoff)
}

// Legacy diagnostics runtime replay outcome draft:
// - 它只消费 CycleReplayDraft, 不越级读取 handoff / next-cycle request 或 lower-level facts。
// - cycle request candidate 只作为 trace 从 replay draft 投影, 不会被本层执行。
// - 它不调用 cjguiInternalExecuteRuntimeCycle, 不执行 runtime step, 不写 runtime global state。
// - 新 default tail endpoint 是 RuntimeExecutionStateLoopClosure; 本段仅保留 legacy trace。

func cjguiInternalBuildRuntimeReplayOutcomeRequest(
    replay: CjguiInternalRuntimeCycleReplayDraft
): CjguiInternalRuntimeReplayOutcomeRequest {
    return CjguiInternalRuntimeReplayOutcomeRequest(replay)
}

func cjguiInternalEvaluateRuntimeReplayOutcome(
    request: CjguiInternalRuntimeReplayOutcomeRequest
): CjguiInternalRuntimeReplayOutcomeReport {
    let replay = request.replay
    let didAcceptReplay = replay.isReplayReady &&
        replay.shouldDeferReplay == false &&
        replay.shouldReportReplayBlocked == false
    return CjguiInternalRuntimeReplayOutcomeReport(
        replay.cycleRequestCandidate,
        didAcceptReplay,
        replay.shouldDeferReplay,
        replay.shouldReportReplayBlocked
    )
}

func cjguiInternalExecuteRuntimeReplayOutcomeDraft(
    replay: CjguiInternalRuntimeCycleReplayDraft
): CjguiInternalRuntimeReplayOutcomeReport {
    let request = cjguiInternalBuildRuntimeReplayOutcomeRequest(replay)
    return cjguiInternalEvaluateRuntimeReplayOutcome(request)
}

func cjguiInternalExecuteDefaultRuntimeReplayOutcomeDraft(
): CjguiInternalRuntimeReplayOutcomeReport {
    let replay = cjguiInternalExecuteDefaultRuntimeCycleReplayDraft()
    return cjguiInternalExecuteRuntimeReplayOutcomeDraft(replay)
}

// Legacy diagnostics runtime execution admission draft:
// - 它只消费 RuntimeReplayOutcomeReport, 不越级读取 replay / handoff 或 lower-level facts。
// - cycle request candidate 只作为 trace 从 replay outcome 投影, 不会被本层执行。
// - 它不调用 cjguiInternalExecuteRuntimeCycle, 不执行 runtime step, 不写 runtime global state。
// - 新 default tail endpoint 是 RuntimeExecutionStateLoopClosure; 本段仅保留 legacy trace。
