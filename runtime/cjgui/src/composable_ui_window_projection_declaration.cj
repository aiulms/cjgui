package cjgui

import std.time.*
import std.collection.*

enum CjguiProjectionBeginResult {
    | Ready
    | ParticipantRefused
    | IdentityRefused(String)
}

/// Builds the declaration and resolves its identities in the current refresh.
/// Transaction rollback and promotion remain with the window.
class CjguiWindowProjectionDeclaration {
    private let controller: CjguiComposableUiController
    private let startup: CjguiWindowStartupProgress
    private let turns: CjguiWindowOwnerTurns
    private let selectionPaint: CjguiWindowSelectionPaintState
    private let diagnostics: CjguiWindowDiagnostics
    private let passMetrics: CjguiWindowPassMetrics
    private let registry: CjguiComposableUiIdentityRegistry

    init(controller: CjguiComposableUiController, startup: CjguiWindowStartupProgress,
        turns: CjguiWindowOwnerTurns, selectionPaint: CjguiWindowSelectionPaintState,
        diagnostics: CjguiWindowDiagnostics, passMetrics: CjguiWindowPassMetrics,
        registry: CjguiComposableUiIdentityRegistry) {
        this.controller = controller; this.startup = startup; this.turns = turns
        this.selectionPaint = selectionPaint; this.diagnostics = diagnostics
        this.passMetrics = passMetrics; this.registry = registry
    }

    private func timerStart(): ?MonoTime {
        if (!diagnostics.timingEnabled()) { return None }
        return Some(MonoTime.now())
    }

    private func elapsedNanoseconds(started: ?MonoTime): Int64 {
        if (let Some(begin) <- started) {
            let elapsed = (MonoTime.now() - begin).toNanoseconds()
            return if (elapsed < 0) { 0 } else { elapsed }
        }
        return -1
    }

    func build(): (Int64, ?CjguiInstalledSelectionCompletion, CjguiComposableUiNode,
        ?CjguiCandidateSelectionDeclaration, ?CjguiComposableUiEffectRejection) {
        let started = timerStart()
        let span = turns.beginOwnerTracePhase(60u32)
        startup.recordPhase("controller_build")
        let revision = if (let Some(provider) <- (controller as CjguiComposableUiBusinessOwnerRevisionProvider)) {
            provider.uiBusinessOwnerRevision()
        } else { -1 }
        let paint = selectionPaint.transferForCandidate()
        let root = controller.buildUi()
        let selection: ?CjguiCandidateSelectionDeclaration =
            if (let Some(provider) <- (controller as CjguiComposableUiCandidateSelectionProvider)) {
                Some(CjguiCandidateSelectionDeclaration(provider.candidateSelectionProjection()))
            } else { None }
        turns.endOwnerTracePhase(60u32, span)
        let timingSpan = turns.beginOwnerTracePhase(86u32)
        let elapsed = elapsedNanoseconds(started)
        diagnostics.recordBuildNanoseconds(elapsed)
        passMetrics.recordBuildPass(if (elapsed >= 0) { elapsed / 1000000 } else { -1 })
        turns.endOwnerTracePhase(86u32, timingSpan)
        let effectSpan = turns.beginOwnerTracePhase(87u32)
        let rejection = candidateEffectRejection(root)
        turns.endOwnerTracePhase(87u32, effectSpan)
        return (revision, paint, root, selection, rejection)
    }

    func resolve(root: CjguiComposableUiNode): String {
        let started = timerStart()
        let span = turns.beginOwnerTracePhase(61u32)
        startup.recordPhase("identity_resolve")
        let issue = registry.resolveCandidate(root)
        turns.endOwnerTracePhase(61u32, span)
        diagnostics.recordIdentityResolutionNanoseconds(elapsedNanoseconds(started))
        return issue
    }
    func begin(participant: ?CjguiComposableUiSceneRefreshParticipant): CjguiProjectionBeginResult {
        if (let Some(value) <- participant) {
            startup.recordPhase("participant_begin")
            if (!value.beginSceneRefresh()) { return CjguiProjectionBeginResult.ParticipantRefused }
        }
        startup.recordPhase("identity_begin")
        if (!registry.beginCandidate()) {
            if (let Some(value) <- participant) { value.rollbackSceneRefresh(registry.lastIssue()) }
            registry.rollbackCandidate()
            return CjguiProjectionBeginResult.IdentityRefused(registry.lastIssue())
        }
        return CjguiProjectionBeginResult.Ready
    }

    func validateAndReplace(root: CjguiComposableUiNode,
        participant: ?CjguiComposableUiSceneRefreshParticipant, views: CjguiWindowViewState,
        cloneStarted: ?MonoTime): ?String {
        startup.recordPhase("view_state_ownership")
        let ownershipIssue = views.validateCandidateViewStateOwnership(root)
        if (ownershipIssue.size > 0) {
            views.discardStagedViewStateOwnership()
            if (let Some(value) <- participant) { value.rollbackSceneRefresh(ownershipIssue) }
            registry.rollbackCandidate()
            return Some(ownershipIssue)
        }
        startup.recordPhase("identity_replace_root")
        let issue = registry.replaceCandidateRoot(root)
        diagnostics.recordCandidateCloneNanoseconds(elapsedNanoseconds(cloneStarted))
        if (issue.size > 0) {
            if (let Some(value) <- participant) { value.rollbackSceneRefresh(issue) }
            registry.rollbackCandidate()
            return Some(issue)
        }
        return None
    }

    func prepare(participant: ?CjguiComposableUiSceneRefreshParticipant): Bool {
        if (let Some(value) <- participant) {
            let started = timerStart()
            startup.recordPhase("participant_prepare")
            let prepared = value.prepareSceneRefresh()
            diagnostics.recordParticipantPreparationNanoseconds(elapsedNanoseconds(started))
            return prepared
        }
        diagnostics.recordParticipantPreparationNanoseconds(if (diagnostics.timingEnabled()) { 0 } else { -1 })
        return true
    }


    /// Captures the original refresh basis before beginning workload accounting.
    func openAttempt(viewport: InternalRendererViewportResult, refresh: CjguiWindowRefreshState,
        binding: CjguiWindowTextBinding, basis: CjguiWindowCandidateBasis, focus: CjguiWindowFocusState,
        layout: CjguiWindowLayoutPreparation, revisions: CjguiWindowProjectionRevisions,
        measurer: CjguiWindowTextMeasurerState, lifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication): (?CjguiComposableUiSceneRefreshParticipant,
            (Int64, UInt64, ?Int64, (Int64, Int64, Int64), ?CjguiTextSelectionTicket)) {
        let participant = controller as CjguiComposableUiSceneRefreshParticipant
        let requestEpoch = refresh.epoch
        let bindingEpoch = binding.nativeEpoch
        let dependency = basis.currentPreparationDependency()
        let frozenFocus = (focus.nodeId, focus.resourceId, focus.nodeKind)
        let selection = basis.staticLayoutSelectionBasis()
        let frozenBasis = (requestEpoch, bindingEpoch, dependency, frozenFocus, selection)
        diagnostics.beginLayoutCandidate()
        diagnostics.beginWorkloadAttempt(lifetime, turns, scenes, passMetrics)
        if (viewport.resizeVersion != revisions.acceptedResizeVersion) { layout.resetCache() }
        measurer.current.useMeasurementEnvironment(viewport.resizeVersion)
        return (participant, frozenBasis)
    }

    func buildValidated(participant: ?CjguiComposableUiSceneRefreshParticipant,
        failure: CjguiWindowProjectionFailure): ?(Int64, ?CjguiInstalledSelectionCompletion,
            CjguiComposableUiNode, ?CjguiCandidateSelectionDeclaration) {
        match (this.begin(participant)) {
            case CjguiProjectionBeginResult.Ready => ()
            case CjguiProjectionBeginResult.ParticipantRefused =>
                let _ = failure.noteRefreshFailure(CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
                return None
            case CjguiProjectionBeginResult.IdentityRefused(issue) =>
                let _ = failure.noteIdentityRefreshFailure(issue)
                return None
        }
        let (ownerRevision, paint, declaredRoot, selection, rejection) = this.build()
        if (let Some(value) <- rejection) {
            let _ = failure.noteEffectCandidateFailure(value, participant)
            return None
        }
        let issue = this.resolve(declaredRoot)
        if (issue.size > 0) {
            if (let Some(value) <- participant) { value.rollbackSceneRefresh(issue) }
            registry.rollbackCandidate()
            let _ = failure.noteIdentityRefreshFailure(issue)
            return None
        }
        return Some((ownerRevision, paint, declaredRoot, selection))
    }


    func prepareLayoutBasis(root: CjguiComposableUiNode, participant: ?CjguiComposableUiSceneRefreshParticipant,
        layout: CjguiWindowLayoutPreparation, paint: CjguiWindowInteractionPaint, failure: CjguiWindowProjectionFailure,
        appearance: CjguiWindowPlatformAppearance, revisions: CjguiWindowProjectionRevisions):
        ?(String, UInt32, Int64, ?(Int64, Int64)) {
        let emittedMinimum = ArrayList<Int64>([0])
        layout.collectKnownEmittedNodeMinimum(root, 0, emittedMinimum)
        if (emittedMinimum[0] > 1024) {
            startup.recordPhase("scene_node_capacity")
            let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                reason: "scene_node_count_invalid")
            return None
        }
        paint.closeRebaseCandidate()
        var background = CjguiWindowBackgroundPolicy.OPAQUE
        if (let Some(provider) <- (controller as CjguiComposableUiWindowBackgroundProvider)) {
            background = provider.candidateWindowBackground()
        }
        if (!CjguiWindowBackgroundPolicy.isValidToken(background)) {
            let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                reason: "window_background_invalid")
            return None
        }
        let scheme = if (appearance.deliveredColorSchemeToken() == CJGUI_COMPOSABLE_UI_PLATFORM_COLOR_SCHEME_LIGHT) {
            1u32
        } else { 2u32 }
        let version = revisions.candidateVersion()
        let scrollLayout: ?(Int64, Int64) = match (participant) {
            case Some(value) => value.candidateScrollContentLayout()
            case None => None
        }
        return Some((background, scheme, version, scrollLayout))
    }

}
