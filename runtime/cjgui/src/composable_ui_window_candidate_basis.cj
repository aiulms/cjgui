package cjgui

import std.collection.*

/// Reads live window-owned state at each candidate admission boundary.
class CjguiWindowCandidateBasis {
    func traceWheelAdmission(candidate: CjguiComposableUiPreparedCandidate, eventSchedule: CjguiWindowEventSchedule,
        requests: CjguiWindowWheelBatch): Unit {
        println("CJGUI_VIEWPORT_HANDOFF phase=admission preparation=${candidate.preparationId} " +
            "ui=${candidate.declaredVersion}:${controller.uiSceneVersion()} " +
            "owner=${candidate.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
            "demand=${candidate.viewportDemandEpoch}:${refreshState.epoch} " +
            "binding=${candidate.bindingEpoch}:${textBinding.nativeEpoch} " +
            "focus=${candidate.focus == (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)} " +
            "selection=${this.staticLayoutSelectionMatches(candidate.selectionBasis)} " +
            "session=${textBinding.session.isSome()} ticket=${candidate.selectionBasis.isSome()} " +
            "idle=${this.staticLayoutMovementIdle()} deferred_paint=${eventSchedule.hasPaint} requests=${requests.requestCount()}")
    }

    func matchesWheelSource(candidate: CjguiComposableUiPreparedCandidate): Bool {
        return candidate.session == lifetime.sessionToken && candidate.previousScene.version == scenes.input.version &&
            this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, controller.uiSceneVersion()) &&
            candidate.businessOwnerRevision == currentBusinessOwnerRevision() &&
            candidate.viewportDemandEpoch == refreshState.epoch &&
            candidate.bindingEpoch == textBinding.nativeEpoch &&
            candidate.focus == (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind) &&
            (textBinding.session.isNone() || candidate.selectionBasis.isSome())
    }

    func retainedCandidateChanged(candidate: CjguiComposableUiPreparedCandidate,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): Bool {
        return candidate.session != lifetime.sessionToken || candidate.previousScene.version != scenes.input.version ||
            !this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion) ||
            candidate.businessOwnerRevision != currentBusinessOwnerRevision() ||
            (candidate.requestEpoch != refreshState.epoch && candidate.viewportDemandEpoch != refreshState.epoch) ||
            candidate.bindingEpoch != textBinding.nativeEpoch ||
            candidate.focus != (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind) ||
            candidate.viewport.resizeVersion != viewport.resizeVersion ||
            candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion ||
            !this.preparedSelectionAndViewportBasisMatches(candidate)
    }

    func matchesProxyRecovery(candidate: CjguiComposableUiPreparedCandidate, declared: Int64): Bool {
        return candidate.session == lifetime.sessionToken && candidate.previousScene.version == scenes.input.version &&
            this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declared) &&
            candidate.businessOwnerRevision == currentBusinessOwnerRevision() &&
            (candidate.requestEpoch == refreshState.epoch || candidate.viewportDemandEpoch == refreshState.epoch) &&
            candidate.bindingEpoch == textBinding.nativeEpoch &&
            candidate.focus == (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind) &&
            this.preparedSelectionAndViewportBasisMatches(candidate)
    }

    private let controller: CjguiComposableUiController
    private let instanceToken: Int64
    private let lifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding
    private let refreshState: CjguiWindowRefreshState
    private let projectedFocus: CjguiWindowFocusState
    private let viewState: CjguiWindowViewState
    private let animationDriver: CjguiComposableUiAnimationDriver
    private let interactionPaint: CjguiWindowInteractionPaint
    private let scrollState: CjguiWindowScrollState

    init(controller: CjguiComposableUiController, instanceToken: Int64, lifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding,
        refreshState: CjguiWindowRefreshState, projectedFocus: CjguiWindowFocusState,
        viewState: CjguiWindowViewState, animationDriver: CjguiComposableUiAnimationDriver,
        interactionPaint: CjguiWindowInteractionPaint, scrollState: CjguiWindowScrollState) {
        this.controller = controller; this.instanceToken = instanceToken; this.lifetime = lifetime
        this.scenes = scenes; this.textBinding = textBinding; this.refreshState = refreshState
        this.projectedFocus = projectedFocus; this.viewState = viewState; this.animationDriver = animationDriver
        this.interactionPaint = interactionPaint; this.scrollState = scrollState
    }

    private func currentBusinessOwnerRevision(): Int64 {
        if (let Some(provider) <- (controller as CjguiComposableUiBusinessOwnerRevisionProvider)) {
            return provider.uiBusinessOwnerRevision()
        }
        return -1
    }

    func traceStaticLayoutAdmissionRefusal(reason: String, node: Int64, depth: Int64, nodes: Int64,
        bytes: Int64, turns: CjguiWindowOwnerTurns): Unit {
        println("CJGUI_STATIC_LAYOUT_ADMISSION_REFUSED session=${lifetime.sessionToken} " +
            "turn=${turns.ownerTraceTurnIdentity()} scene=${scenes.input.version} reason=${reason} " +
            "node=${node} depth=${depth} nodes=${nodes} bytes=${bytes} " +
            "animation=${animationDriver.hasActive()} presentation=${animationDriver.hasPendingPresentation()} " +
            "origin_rebases=${interactionPaint.rebaseCount()} activities=${scrollState.hasActiveWindowActivities()} " +
            "capacity=16 first_for_reason=true")
    }

    func semanticOwnerNeedsNative(revisions: CjguiWindowProjectionRevisions, candidateRevision: Int64): Bool {
        return projectedFocus.nodeId >= 0 && cjguiOwnerRevisionRequiresNativeTextReconcile(
            revisions.acceptedOwnerRevision, candidateRevision, scenes.input.nodeForId(projectedFocus.nodeId),
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    func semanticFocusNeedsNative(paintScene: CjguiComposableUiScene): Bool {
        return projectedFocus.nodeId >= 0 && cjguiFocusedTextBindingRequiresNativeReconcile(
            scenes.input.nodeForId(projectedFocus.nodeId), paintScene.nodeForId(projectedFocus.nodeId),
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)
    }

    func semanticTailAllows(paintScene: CjguiComposableUiScene, matchesScene: Bool, matchesSelection: Bool,
        ownerNeedsNative: Bool, focusNeedsNative: Bool, selectionNeedsNative: Bool,
        background: CjguiWindowBackgroundState, backgroundToken: String, backgroundScheme: UInt32,
        dataTransfers: CjguiWindowDataTransferState, bindings: ArrayList<CjguiComposableUiDataTransferBinding>): Bool {
        return !background.recoveryRequested() && interactionPaint.rebaseCount() == 0 &&
            !viewState.stagedScrollOriginHandoffPending() && matchesScene && matchesSelection &&
            !ownerNeedsNative && !focusNeedsNative && !selectionNeedsNative &&
            scrollState.candidateWheelBindingsMatchAccepted(paintScene) &&
            backgroundToken == background.acceptedToken() && backgroundScheme == background.acceptedColorScheme() &&
            interactionPaint.stagedInteractionTargetsMatchAccepted(animationDriver) &&
            dataTransfers.matchesAcceptedBindings(bindings)
    }

    func staticBuildBasisMatches(declaredVersion: Int64, ownerRevision: Int64,
        frozen: (Int64, UInt64, ?Int64, (Int64, Int64, Int64), ?CjguiTextSelectionTicket)): Bool {
        let frozenFocus = frozen[3]
        if (!this.preparationDeclarationMatches(declaredVersion, frozen[2], controller.uiSceneVersion()) ||
            ownerRevision != currentBusinessOwnerRevision() || frozen[0] != refreshState.epoch ||
            frozen[1] != textBinding.nativeEpoch ||
            frozenFocus != (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind) ||
            !this.staticLayoutSelectionMatches(frozen[4])) { return false }
        return true
    }

    func staticLayoutSelectionBasis(): ?CjguiTextSelectionTicket {
        if (let Some(session) <- textBinding.session) { return Some(session.freezeSelectionTicket()) }
        return None
    }

    func staticLayoutSelectionMatches(ticket: ?CjguiTextSelectionTicket): Bool {
        if (let Some(frozen) <- ticket) {
            return if (let Some(session) <- textBinding.session) { session.selectionTicketMatches(frozen) } else { false }
        }
        return textBinding.session.isNone()
    }

    func preparedSelectionAndViewportBasisMatches(candidate: CjguiComposableUiPreparedCandidate,
        pendingWheels!: ?Iterable<CjguiWheelViewportRequest> = None): Bool {
        if (let Some(ticket) <- candidate.selectionBasis) {
            if (!staticLayoutSelectionMatches(Some(ticket))) { return false }
        }
        return viewState.preparedViewportBasisMatches(candidate, pendingWheels)
    }

    func staticLayoutMovementIdle(): Bool {
        return !animationDriver.hasActive() && !animationDriver.hasPendingPresentation() &&
            interactionPaint.rebaseCount() == 0 && !scrollState.hasActiveWindowActivities()
    }

    func currentPreparationDependency(): ?Int64 {
        return match (controller as CjguiComposableUiPreparationDependencyProvider) {
            case Some(value) => Some(value.uiPreparationDependencyVersion()); case None => None
        }
    }

    func preparationDeclarationMatches(declared: Int64, dependency: ?Int64, current: Int64): Bool {
        return cjguiRetainedPreparationDeclarationMatches(declared, current, dependency,
            this.currentPreparationDependency())
    }

    func staticLayoutBasisMatches(candidate: CjguiComposableUiStaticLayoutPreparation,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): Bool {
        if (candidate.session != lifetime.sessionToken || candidate.previousNativeSceneVersion != scenes.input.version ||
            !this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion) ||
            candidate.businessOwnerRevision != currentBusinessOwnerRevision() ||
            candidate.requestEpoch != refreshState.epoch || candidate.bindingEpoch != textBinding.nativeEpoch ||
            candidate.focus != (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind) ||
            candidate.viewport.resizeVersion != viewport.resizeVersion ||
            candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion ||
            !staticLayoutSelectionMatches(candidate.selection) || !staticLayoutMovementIdle() ||
            !candidate.frozenRoot.preparedLayoutInputsMatch()) { return false }
        for (basis in candidate.viewports) {
            if (basis.viewport.requestGeneration() != basis.generation || basis.viewport.offset() != basis.offset ||
                (basis.viewport.ownerWindowToken() != instanceToken &&
                    !(basis.viewport.ownerWindowToken() == 0 && CjguiCandidateViewportReservations.matches(
                        basis.viewport.viewStateIdentity(), instanceToken)))) { return false }
        }
        return true
    }

    func staticLayoutBasisChangeReason(candidate: CjguiComposableUiStaticLayoutPreparation,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): String {
        if (candidate.session != lifetime.sessionToken) { return "session" }
        if (candidate.previousNativeSceneVersion != scenes.input.version) { return "accepted_scene" }
        if (!this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion)) {
            return if (candidate.preparationDependency.isSome() || this.currentPreparationDependency().isSome()) {
                "preparation_dependency"
            } else { "declared_version" }
        }
        if (candidate.businessOwnerRevision != currentBusinessOwnerRevision()) { return "owner_revision" }
        if (candidate.requestEpoch != refreshState.epoch) { return "request_epoch" }
        if (candidate.bindingEpoch != textBinding.nativeEpoch) { return "binding_epoch" }
        if (candidate.focus != (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)) { return "focus" }
        if (candidate.viewport.resizeVersion != viewport.resizeVersion) { return "resize" }
        if (candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion) { return "resource_completion" }
        if (!staticLayoutSelectionMatches(candidate.selection)) { return "source_selection" }
        if (!staticLayoutMovementIdle()) { return "movement" }
        for (basis in candidate.viewports) {
            if (basis.viewport.requestGeneration() != basis.generation) { return "viewport_request" }
            if (basis.viewport.offset() != basis.offset) { return "viewport_offset" }
            if (basis.viewport.ownerWindowToken() != instanceToken &&
                !(basis.viewport.ownerWindowToken() == 0 && CjguiCandidateViewportReservations.matches(
                    basis.viewport.viewStateIdentity(), instanceToken))) { return "viewport_owner" }
        }
        return "unclassified_basis"
    }

    func preparedCandidateBasisChangeReason(candidate: CjguiComposableUiPreparedCandidate,
        viewport: InternalRendererViewportResult, declaredVersion: Int64): String {
        if (candidate.session != lifetime.sessionToken) { return "session" }
        if (candidate.previousScene.version != scenes.input.version) { return "accepted_scene" }
        if (!this.preparationDeclarationMatches(candidate.declaredVersion, candidate.preparationDependency, declaredVersion)) {
            return if (candidate.preparationDependency.isSome() || this.currentPreparationDependency().isSome()) {
                "preparation_dependency"
            } else { "declared_version" }
        }
        if (candidate.businessOwnerRevision != currentBusinessOwnerRevision()) { return "owner_revision" }
        if (candidate.requestEpoch != refreshState.epoch && candidate.viewportDemandEpoch != refreshState.epoch) { return "request_epoch" }
        if (candidate.bindingEpoch != textBinding.nativeEpoch) { return "binding_epoch" }
        if (candidate.focus != (projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind)) { return "focus" }
        if (candidate.viewport.resizeVersion != viewport.resizeVersion) { return "resize" }
        if (candidate.viewport.resourceCompletionVersion != viewport.resourceCompletionVersion) { return "resource_completion" }
        if (!preparedSelectionAndViewportBasisMatches(candidate)) { return "selection_or_viewport" }
        return "unclassified_basis"
    }
}
