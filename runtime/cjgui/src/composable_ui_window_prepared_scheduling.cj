package cjgui

import std.env.*
import std.collection.*

enum CjguiWindowPreparedAction {
    | Wait
    | Rebuild
    | Submit
}

enum CjguiWindowPreparedStep {
    | Resolve(CjguiWindowPreparedAction)
    | Advance(CjguiOwnerTurnBudget)
}

/// Short scene handoffs remain under the existing owner wall deadline.
class CjguiWindowShortPreparation {
    static func admits(nodes: ArrayList<CjguiComposableUiLayoutNode>): Bool {
        if (!internalRendererUsesOwnedPreparationOperations() || nodes.size > 192) { return false }
        var textBytes = 0
        for (node in nodes) {
            if (node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
                node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE ||
                node.nodeKind == CJGUI_COMPOSABLE_UI_VECTOR_GRAPHIC ||
                node.nodeKind == CJGUI_COMPOSABLE_UI_LAYER_BACKDROP ||
                node.value.size > 512 || node.label.size > 512) { return false }
            textBytes += node.value.size + node.label.size
            if (textBytes > 8192) { return false }
        }
        return true
    }

    static func inputAllowsProgress(session: UInt64): Bool {
        let gate = internalRendererOwnerPumpClaimRefreshDemand(session, true)
        return gate != 1u32 && gate != 2u32
    }

    static func waitForHandoff(candidate: CjguiComposableUiPreparedCandidate, budget: CjguiOwnerTurnBudget,
        revision: UInt64): Bool {
        if (revision == 0u64 || budget.remainingSchedulingMicroseconds() < 2500 ||
            !inputAllowsProgress(candidate.session)) { return false }
        let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
        let deadline = min(budget.schedulingDeadlineNs(), now + 750000u64)
        let _ = cjguiWaitSchedulingWork(revision, deadline)
        return cjguiSchedulingWorkRevision() != revision && budget.remainingSchedulingMicroseconds() >= 2000 &&
            inputAllowsProgress(candidate.session)
    }
}

/// Advances exactly the retained candidate admitted by this owner turn. Pending work
/// keeps its slot until the same budget can also admit submission.
class CjguiWindowPreparedScheduling {
    private let candidateBasis: CjguiWindowCandidateBasis
    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let candidateObserver: CjguiWindowCandidateObserver
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let eventSchedule: CjguiWindowEventSchedule
    private let ownerTurns: CjguiWindowOwnerTurns
    private let sceneNodeWriter: CjguiWindowSceneNodeWriter
    private let preparation: CjguiWindowPreparationState
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome

    init(candidateBasis: CjguiWindowCandidateBasis, candidateCancellation: CjguiWindowCandidateCancellation,
        candidateObserver: CjguiWindowCandidateObserver, projectionRefresh: CjguiWindowProjectionRefresh,
        eventSchedule: CjguiWindowEventSchedule, ownerTurns: CjguiWindowOwnerTurns,
        sceneNodeWriter: CjguiWindowSceneNodeWriter, preparation: CjguiWindowPreparationState,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome) {
        this.candidateBasis = candidateBasis
        this.candidateCancellation = candidateCancellation
        this.candidateObserver = candidateObserver
        this.projectionRefresh = projectionRefresh
        this.eventSchedule = eventSchedule
        this.ownerTurns = ownerTurns
        this.sceneNodeWriter = sceneNodeWriter
        this.preparation = preparation
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
    }

    func admitsStaticCandidate(candidate: CjguiComposableUiStaticLayoutPreparation, viewport: InternalRendererViewportResult,
        declaredVersion: Int64): Bool {
        projectionRefresh.traceGate("static_layout")
        if (!candidateBasis.staticLayoutBasisMatches(candidate, viewport, declaredVersion)) {
            candidateObserver.recordCandidateLifecycle("invalidate", candidateBasis.staticLayoutBasisChangeReason(candidate, viewport, declaredVersion))
            candidateCancellation.cancel("static_layout_basis_changed")
            return false
        }
        return true
    }

    func next(candidate: CjguiComposableUiPreparedCandidate, viewport: InternalRendererViewportResult,
        declaredVersion: Int64): CjguiWindowPreparedStep {
        projectionRefresh.traceGate("native_preparation")
        if (candidateBasis.retainedCandidateChanged(candidate, viewport, declaredVersion)) {
            let reason = candidateBasis.preparedCandidateBasisChangeReason(candidate, viewport, declaredVersion)
            if (candidate.viewportDemandEpoch != candidate.requestEpoch &&
                getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                println("CJGUI_VIEWPORT_HANDOFF phase=invalidate preparation=${candidate.preparationId} reason=${reason}")
            }
            candidateObserver.recordCandidateLifecycle("invalidate", reason)
            candidateCancellation.cancel("owner_or_view_changed")
            // Rollback may legitimately advance the participant's UI revision.
            return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Rebuild)
        }
        if (candidate.packet.ready && !sceneNodeWriter.preparedPreserveBasisStillMatches(candidate)) {
            candidateCancellation.cancel("preserve_basis_changed")
            return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Rebuild)
        }
        if (let Some(budget) <- ownerTurns.budget) {
            // Reentry cannot allocate another preparation opportunity. Only
            // the real shared-wait tail may resume a newly ready resource,
            // under the SAME remaining owner allowance and submit reserve.
            if (!budget.isActive()) { return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Wait) }
            if (candidate.preparedTurn == budget.turnIdentity() && !eventSchedule.inSharedWaitTail) { return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Wait) }
            candidate.preparedTurn = budget.turnIdentity()
            if (candidate.sceneBatchConfigured && !candidate.nativeStaged) {
                // Resume the retained scene transfer at its cursor. The
                // native generation, command menu and run declarations
                // were installed on the first turn and must not be rebuilt.
                if (!ownerTurns.ownerBudgetAdmits(candidate.submitReserveMicroseconds(), "scene_batch_submit")) {
                    budget.needsReadyContinuation()
                    candidateObserver.recordCandidateLifecycle("retain", "scene_batch_submit_allowance")
                    return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Wait)
                }
                preparation.releaseNativeCandidate()
                return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Submit)
            }
            return CjguiWindowPreparedStep.Advance(budget)
        }
        preparation.releaseNativeCandidate()
        return CjguiWindowPreparedStep.Resolve(CjguiWindowPreparedAction.Submit)
    }

    func afterAdvance(candidate: CjguiComposableUiPreparedCandidate, budget: CjguiOwnerTurnBudget,
        progress: Int64): CjguiWindowPreparedAction {
        candidateObserver.recordCandidateLifecycle(if (progress == 1) { "ready" } else { "retain" },
            "native_preparation_progress_${progress}")
        if (progress == 0 || progress == 3) { return CjguiWindowPreparedAction.Wait }
        if (candidate.packet.ready && !sceneNodeWriter.preparedPreserveBasisStillMatches(candidate)) {
            candidateCancellation.cancel("preserve_basis_changed")
            return CjguiWindowPreparedAction.Rebuild
        }
        // Ready does not reserve staging/present/accepted publication.
        // They are one indivisible transaction: retain the original
        // preparation until this SAME owner allowance admits its tail.
        // No idle or retry is inserted; hasPreparedWork keeps the host
        // demand active and input is drained against the accepted scene.
        if (candidate.canContinueInTurn() &&
            (nativeLifetime.closeStopsNewOwnerWork() || !CjguiWindowShortPreparation.inputAllowsProgress(candidate.session))) {
            return CjguiWindowPreparedAction.Wait
        }
        if (!ownerTurns.ownerBudgetAdmits(candidate.submitReserveMicroseconds(), "prepared_submit")) {
            budget.needsReadyContinuation()
            candidateObserver.recordCandidateLifecycle("retain", "ready_submit_allowance")
            return CjguiWindowPreparedAction.Wait
        }
        preparation.releaseNativeCandidate()
        budget.releasePreparedOwner(nativeLifetime.sessionToken)
        if (candidate.packet.syncFallback) {
            candidateObserver.traceFallbackCandidate(2u32, nativeOutcome.status, candidate, 0u64)
        }
        return CjguiWindowPreparedAction.Submit
    }
}
