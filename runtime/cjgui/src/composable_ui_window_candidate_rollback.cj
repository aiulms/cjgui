package cjgui

/// Retires one candidate's staged paint, layout and identity transaction.
class CjguiWindowCandidateRollback {
    private let layout: CjguiWindowLayoutPreparation
    private let paint: CjguiWindowInteractionPaint
    private let views: CjguiWindowViewState
    private let registry: CjguiComposableUiIdentityRegistry
    private let diagnostics: CjguiWindowDiagnostics
    private let lifetime: CjguiWindowNativeLifetime
    private let turns: CjguiWindowOwnerTurns
    private let scenes: CjguiWindowScenePublication
    private let metrics: CjguiWindowPassMetrics
    private let refresh: CjguiWindowRefreshState
    private let restoration: CjguiWindowSelectionRestoreLifecycle

    init(layout: CjguiWindowLayoutPreparation, paint: CjguiWindowInteractionPaint,
        views: CjguiWindowViewState, registry: CjguiComposableUiIdentityRegistry,
        diagnostics: CjguiWindowDiagnostics, lifetime: CjguiWindowNativeLifetime, turns: CjguiWindowOwnerTurns,
        scenes: CjguiWindowScenePublication, metrics: CjguiWindowPassMetrics, refresh: CjguiWindowRefreshState,
        restoration: CjguiWindowSelectionRestoreLifecycle) {
        this.layout = layout; this.paint = paint; this.views = views; this.registry = registry
        this.diagnostics = diagnostics; this.lifetime = lifetime; this.turns = turns
        this.scenes = scenes; this.metrics = metrics; this.refresh = refresh; this.restoration = restoration
    }

    func discardStaged(): Unit {
        paint.discardStagedAnimationPaint()
        layout.discardPass()
        views.discardCandidateLayout()
    }

    func discardNativeStage(): Unit {
        if (lifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN && lifetime.isOpen) {
            let _ = internalRendererDiscardComposableSceneCandidate(lifetime.sessionToken)
        }
    }

    func discardRejectedPaint(status: Int32): Unit {
        paint.recordRejectedPosition(scenes.input, nativeStatusReason(status))
        discardNativeStage()
        paint.discardStagedAnimationPaint()
    }

    func discardRefreshPaintAndLayout(): Unit {
        paint.discardStagedAnimationPaint()
        layout.discardPass()
    }

    func rollbackRejectedParticipant(participant: ?CjguiComposableUiSceneRefreshParticipant,
        status: Int32, reason: String): Unit {
        if (let Some(value) <- participant) {
            value.rollbackSceneRefresh(if (reason.size > 0) { reason } else { nativeStatusReason(status) })
        }
        registry.rollbackCandidate()
    }

    func rollbackRejectedEffect(rejection: CjguiComposableUiEffectRejection,
        participant: ?CjguiComposableUiSceneRefreshParticipant): Unit {
        if (let Some(value) <- participant) { value.rollbackSceneRefresh(rejection.reason) }
        registry.rollbackCandidate()
    }

    func finishRejectedAttempt(): Unit {
        diagnostics.finalizeWorkloadAttempt(lifetime.sessionToken, "rejected", -1, -1, turns, scenes, metrics)
    }

    private func finish(participant: ?CjguiComposableUiSceneRefreshParticipant, reason: String): Unit {
        if (let Some(value) <- participant) { value.rollbackSceneRefresh(reason) }
        registry.rollbackCandidate()
        diagnostics.finalizeWorkloadAttempt(lifetime.sessionToken, "cancelled", -1, -1, turns, scenes, metrics)
    }

    func cancelStatic(candidate: CjguiComposableUiStaticLayoutPreparation, reason: String): Unit {
        layout.retire(candidate, turns.budget)
        discardStaged()
        finish(candidate.participant, reason)
        refresh.retain()
    }

    func cancelNative(candidate: CjguiComposableUiPreparedCandidate, reason: String): Unit {
        discardStaged()
        if (let Some(value) <- candidate.selectionTransfer) {
            let _ = restoration.abortCandidateTransfer(value.context.candidate.transferId)
        }
        finish(candidate.participant, reason)
        refresh.retainFor("none")
    }

    func cancelSubmitted(candidate: CjguiComposableUiPreparedCandidate, reason: String): Unit {
        discardStaged()
        finish(candidate.participant, reason)
    }
}
