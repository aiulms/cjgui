package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.time.*

/// Test-only snapshot of one successful native scene submission.
///
/// It exists so a bounded latency probe can attribute the exact submission that
/// carried a value to the host's monotonic clock, using the SAME window state the
/// window really committed. It exposes no native handle and is not a business
/// result; a normal consumer never needs it.
public class CjguiComposableUiNativeSubmissionSnapshot {
    public let time: MonoTime
    public let acceptedSceneVersion: Int64
    public let submittedSceneVersion: Int64
    public let submissionCount: Int64

    public init(time: MonoTime, acceptedSceneVersion: Int64, submittedSceneVersion: Int64, submissionCount: Int64) {
        this.time = time
        this.acceptedSceneVersion = acceptedSceneVersion
        this.submittedSceneVersion = submittedSceneVersion
        this.submissionCount = submissionCount
    }
}

public class CjguiComposableUiWindowPumpResult {
    public let isOpen: Bool
    public let didApplyHumanAction: Bool
    public let nativeStatus: Int32
    public let displayedSceneVersion: Int64
    public init(isOpen: Bool, didApplyHumanAction: Bool, nativeStatus: Int32, displayedSceneVersion: Int64) {
        this.isOpen = isOpen
        this.didApplyHumanAction = didApplyHumanAction
        this.nativeStatus = nativeStatus
        this.displayedSceneVersion = displayedSceneVersion
    }
}

/// One ordinary application-loop turn. It records only scheduling facts for
/// the caller; all controller, native and domain state remains with its
/// established owner.
public class CjguiComposableUiWindowTurnResult {
    public let externalActionCount: Int64
    public let eventWaitBudgetMs: UInt32
    public let elapsedBeforeEventWaitMs: Int64
    public let windowPumpResult: CjguiComposableUiWindowPumpResult

    public init(
        externalActionCount: Int64,
        eventWaitBudgetMs: UInt32,
        elapsedBeforeEventWaitMs: Int64,
        windowPumpResult: CjguiComposableUiWindowPumpResult
    ) {
        this.externalActionCount = externalActionCount
        this.eventWaitBudgetMs = eventWaitBudgetMs
        this.elapsedBeforeEventWaitMs = elapsedBeforeEventWaitMs
        this.windowPumpResult = windowPumpResult
    }
}

/// Stateless owner-side pacing for normal composable windows. It performs no
/// background scheduling and never splits an already-started domain action:
/// the wall-clock budget is checked only between complete external actions,
/// then the remaining time belongs to AppKit's bounded native event wait.
public class CjguiComposableUiWindowTurnScheduler {
    public static func pumpWithoutExternal(
        window: CjguiComposableUiWindow,
        turnBudgetMs!: UInt32 = 16u32,
        maximumIdleWaitMs!: UInt32 = 16u32
    ): CjguiComposableUiWindowTurnResult {
        return pumpWithoutExternalInRound(window, turnBudgetMs, maximumIdleWaitMs, false)
    }

    static func pumpWithoutExternalInRound(window: CjguiComposableUiWindow, turnBudgetMs: UInt32, maximumIdleWaitMs: UInt32, frameworkOwnsTurn: Bool): CjguiComposableUiWindowTurnResult {
        let started = MonoTime.now()
        let revision = cjguiSchedulingWorkRevision()
        let _ = window.refreshIfNeeded()
        return finishTurn(window, started, 0, turnBudgetMs, maximumIdleWaitMs, revision, frameworkOwnsTurn)
    }

    public static func pumpWithExternal(
        window: CjguiComposableUiWindow,
        connection: CjguiSharedOperationExternalConnection,
        maximumExternalActions!: UInt32 = 16u32,
        turnBudgetMs!: UInt32 = 16u32,
        maximumIdleWaitMs!: UInt32 = 16u32
    ): CjguiComposableUiWindowTurnResult {
        return pumpWithExternalInRound(window, connection, maximumExternalActions, turnBudgetMs, maximumIdleWaitMs, false)
    }

    static func pumpWithExternalInRound(window: CjguiComposableUiWindow, connection: CjguiSharedOperationExternalConnection, maximumExternalActions: UInt32, turnBudgetMs: UInt32, maximumIdleWaitMs: UInt32, frameworkOwnsTurn: Bool): CjguiComposableUiWindowTurnResult {
        if (cjguiCommonSchedulingEnabled()) { connection.ensureOwnerWorkNotifier(cjguiNotifySchedulingWork) }
        let started = MonoTime.now()
        let revision = cjguiSchedulingWorkRevision()
        let _ = window.serviceReadyRetainedCandidateBeforeInput()
        var externalActionCount: Int64 = 0
        while (externalActionCount < Int64(maximumExternalActions)) {
            // Do not start another action after the turn budget is consumed;
            // a claimed action remains whole and retains its normal owner.
            if (externalActionCount > 0 && (elapsedMs(started) >= Int64(turnBudgetMs) ||
                if (let Some(budget) <- window.attachedOwnerTurnBudget()) { !budget.admitsAnotherExternalAction() } else { false })) {
                break
            }
            let clockBefore = connection.requestDiagnosticClockAnchor()
            if (clockBefore >= 0) { cjguiOwnerTraceBoundary(0u64, 0u64, 515u32, 0u32, 0u32, UInt64(clockBefore), UInt64.Max) }
            let served = connection.pump(0u32)
            let clockAfter = connection.requestDiagnosticClockAnchor()
            if (clockAfter >= 0) { cjguiOwnerTraceBoundary(0u64, 0u64, 516u32, 0u32, 0u32, UInt64(clockAfter), UInt64.Max) }
            if (!served) { break }
            externalActionCount += 1
        }
        let refreshClockBefore = connection.requestDiagnosticClockAnchor()
        if (refreshClockBefore >= 0) { cjguiOwnerTraceBoundary(0u64, 0u64, 517u32, 0u32, 0u32, UInt64(refreshClockBefore), UInt64.Max) }
        if (connection.consumeWindowRefreshRequest()) { window.requestRefresh() }
        let refreshClockAfter = connection.requestDiagnosticClockAnchor()
        if (refreshClockAfter >= 0) { cjguiOwnerTraceBoundary(0u64, 0u64, 518u32, 0u32, 0u32, UInt64(refreshClockAfter), UInt64.Max) }
        let _ = window.refreshIfNeeded()
        return finishTurn(window, started, externalActionCount, turnBudgetMs, maximumIdleWaitMs, revision, frameworkOwnsTurn)
    }

    private static func finishTurn(
        window: CjguiComposableUiWindow,
        started: MonoTime,
        externalActionCount: Int64,
        turnBudgetMs: UInt32,
        maximumIdleWaitMs: UInt32,
        observedRevision: UInt64,
        frameworkOwnsTurn: Bool
    ): CjguiComposableUiWindowTurnResult {
        // Drain before sleeping: work may have arrived before the revision
        // snapshot, or its AppKit ticket may not have been installed yet.
        let immediate = window.pump(0u32)
        let elapsed = elapsedMs(started)
        let availableIdle = if (maximumIdleWaitMs == UInt32.Max) { UInt32.Max }
            else if (elapsed >= Int64(maximumIdleWaitMs)) { 0u32 }
            else { maximumIdleWaitMs - UInt32(elapsed) }
        let waitBudget: UInt32 = if (!immediate.isOpen || immediate.didApplyHumanAction || externalActionCount > 0 ||
            (!frameworkOwnsTurn && window.hasActiveOwnerSchedulingRound()) || elapsed >= Int64(turnBudgetMs)) {
            0u32
        } else {
            window.ownerIdleWaitAllowance(availableIdle, frameworkOwnsTurn: frameworkOwnsTurn)
        }
        if (cjguiCommonSchedulingEnabled() && waitBudget > 0u32) {
            if (frameworkOwnsTurn) {
                if (let Some(budget) <- window.attachedOwnerTurnBudget()) {
                    let _ = budget.finishFrameworkScheduling(waitBudget)
                }
            } else {
                let _ = cjguiWaitIdleSchedulingWork(observedRevision, cjguiIdleSchedulingDeadline(waitBudget))
            }
        }
        let result = if (waitBudget == 0u32) { immediate } else {
            let _ = window.serviceReadyRetainedCandidateBeforeInput(afterSharedWait: true)
            let drained = window.pumpEventsWithoutRefresh(if (cjguiCommonSchedulingEnabled()) { 0u32 } else { min(waitBudget, 16u32) })
            if (drained.isOpen && (drained.didApplyHumanAction || window.hasDeferredEventWork())) {
                let _ = window.refreshAfterDeferredPump(afterSharedWait: true)
            }
            drained
        }
        return CjguiComposableUiWindowTurnResult(
            externalActionCount,
            waitBudget,
            elapsed,
            result
        )
    }

    private static func elapsedMs(started: MonoTime): Int64 {
        return (MonoTime.now() - started).toMilliseconds()
    }
}

// Package-only diagnostic for the real refresh transaction. It exists so
// probes can separate work that has already happened; ordinary consumers keep
// using the stable projection/context APIs and never receive these counters.
class CjguiComposableUiRefreshTiming {
    var buildNanoseconds: Int64
    var identityResolutionNanoseconds: Int64
    var candidateCloneNanoseconds: Int64
    var participantPreparationNanoseconds: Int64
    var layoutNanoseconds: Int64
    var identityCandidatePrepareNanoseconds: Int64
    var commandBindingNanoseconds: Int64
    var sameSceneComparisonNanoseconds: Int64
    var interactionPaintResolutionNanoseconds: Int64
    var interactionPaintComparisonNanoseconds: Int64
    var nativeStageAndSubmitNanoseconds: Int64
    var candidateNodeCount: Int64

    init() {
        this.buildNanoseconds = -1
        this.identityResolutionNanoseconds = -1
        this.candidateCloneNanoseconds = -1
        this.participantPreparationNanoseconds = -1
        this.layoutNanoseconds = -1
        this.identityCandidatePrepareNanoseconds = -1
        this.commandBindingNanoseconds = -1
        this.sameSceneComparisonNanoseconds = -1
        this.interactionPaintResolutionNanoseconds = -1
        this.interactionPaintComparisonNanoseconds = -1
        this.nativeStageAndSubmitNanoseconds = -1
        this.candidateNodeCount = -1
    }
}

/// 启动结果：Ready = 首帧已确认；Preparing = 首帧仍在有界 Cangjie 布局
/// 准备中，native 窗口保持空初始面；AcceptedPending = native 已受理首帧票据
/// （终态未定），宿主继续泵送至收敛；Failed = 真实失败且会话已清理。
public enum CjguiComposableUiWindowStartOutcome {
    | StartReady
    | StartPreparing
    | StartAcceptedPending
    | StartFailed
}
