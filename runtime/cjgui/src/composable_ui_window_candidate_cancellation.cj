package cjgui

/// Cancels unaccepted projection work at its original synchronous boundary.
class CjguiWindowCandidateCancellation {
    private let lifetime: CjguiWindowNativeLifetime
    private let outcome: CjguiWindowNativeOutcome
    private let startup: CjguiWindowStartupProgress
    private let turns: CjguiWindowOwnerTurns
    private let observer: CjguiWindowCandidateObserver
    private let preparation: CjguiWindowPreparationState
    private let layout: CjguiWindowLayoutPreparation
    private let rollback: CjguiWindowCandidateRollback
    private let refresh: CjguiWindowRefreshState
    private let restoration: CjguiWindowSelectionRestoreLifecycle
    private let focusRegistration: CjguiWindowFocusRegistration

    init(lifetime: CjguiWindowNativeLifetime, outcome: CjguiWindowNativeOutcome,
        startup: CjguiWindowStartupProgress, turns: CjguiWindowOwnerTurns, observer: CjguiWindowCandidateObserver,
        preparation: CjguiWindowPreparationState, layout: CjguiWindowLayoutPreparation,
        rollback: CjguiWindowCandidateRollback, refresh: CjguiWindowRefreshState,
        restoration: CjguiWindowSelectionRestoreLifecycle, focusRegistration: CjguiWindowFocusRegistration) {
        this.lifetime = lifetime; this.outcome = outcome; this.startup = startup; this.turns = turns
        this.observer = observer; this.preparation = preparation; this.layout = layout; this.rollback = rollback
        this.refresh = refresh; this.restoration = restoration; this.focusRegistration = focusRegistration
    }

    func requestRefresh(reason: String): Bool {
        cancel(reason)
        if (lifetime.isOpen) { refresh.requestRefresh(); return true }
        return false
    }

    func cancel(reason: String): Unit {
        observer.recordCandidateLifecycle("cancel", reason)
        cjguiOwnerTraceBoundary(lifetime.sessionToken, 0u64, 169u32, 0u32, 163u32, 0u64, UInt64.Max)
        if (let Some(candidate) <- layout.staticLayout()) { rollback.cancelStatic(candidate, reason) }
        let candidate = match (preparation.nativeCandidate()) { case Some(value) => value; case None => return }
        observer.traceFallbackCandidate(12u32, outcome.status, candidate, 0u64)
        // Rollback can reenter, so clear this exact slot first.
        preparation.releaseNativeCandidate()
        var nativeCancelled = true
        if (let Some(budget) <- turns.budget) { budget.releasePreparedOwner(candidate.session) }
        if (candidate.packet.ownedProtocolUsed) {
            candidate.packet.cancelNativeWithOutcome(candidate, outcome)
        } else if (candidate.packet.nativeBegun) {
            let status = internalRendererCancelComposablePreparation(candidate.session, candidate.preparationId)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                nativeCancelled = false
                outcome.recordStatus(status)
                startup.recordPhase("prepare_cancel_native_${reason}")
            }
            candidate.packet.retireNativeAdmission()
        }
        if (candidate.sceneBatchConfigured && !candidate.nativeStaged &&
            lifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && lifetime.isOpen) {
            let status = internalRendererDiscardComposableSceneCandidate(candidate.session)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                nativeCancelled = false
                outcome.recordStatus(status)
                startup.recordPhase("scene_batch_cancel_${reason}")
                observer.recordCandidateLifecycle("cancel", "scene_batch_discard_failed", failure: true)
            }
        }
        if (candidate.nativeStaged && !candidate.packet.ownedProtocolUsed) {
            let status = internalRendererCancelComposableDrawable(candidate.session, candidate.preparationId)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                nativeCancelled = false
                outcome.recordStatus(status)
                startup.recordPhase("drawable_cancel_${reason}")
                observer.recordCandidateLifecycle("cancel", "drawable_cancel_failed", failure: true)
            }
        }
        if (let Some(intent) <- candidate.modalReturn) {
            restoration.cancelCandidateModal(intent, reason, nativeCancelled, focusRegistration)
        }
        rollback.cancelNative(candidate, reason)
        turns.traceOwnerPhase("prepare_cancel_${reason}", turns.ownerPhaseStarted())
    }

    // A nonzero result must enter the existing rejection path immediately.
    func cancelSubmitted(candidate: CjguiComposableUiPreparedCandidate, reason: String): ?Int32 {
        observer.traceSubmittedCancellation(candidate, reason)
        outcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
        if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) {
            candidate.packet.cancelNativeWithOutcome(candidate, outcome)
        }
        let status = outcome.status
        if (status != CJGUI_INTERNAL_RENDERER_OK) { return Some(status) }
        if (lifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && lifetime.isOpen) {
            let discarded = internalRendererDiscardComposableSceneCandidate(lifetime.sessionToken)
            if (discarded != CJGUI_INTERNAL_RENDERER_OK) { return Some(discarded) }
        }
        if (let Some(value) <- candidate.selectionTransfer) {
            if (!restoration.abortCandidateTransfer(value.context.candidate.transferId)) {
                return Some(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
            }
        }
        rollback.cancelSubmitted(candidate, reason)
        outcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
        outcome.recordFailure("none")
        refresh.recordReason("none")
        refresh.retain()
        turns.traceOwnerPhase("prepare_cancel_${reason}", turns.ownerPhaseStarted())
        return None
    }
}
