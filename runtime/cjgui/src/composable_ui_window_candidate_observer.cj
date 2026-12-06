package cjgui

import std.env.*

/// Candidate diagnostic streams read the live transaction only when enabled.
class CjguiWindowCandidateObserver {
    private let controller: CjguiComposableUiController
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let startup: CjguiWindowStartupProgress
    private let ownerTurns: CjguiWindowOwnerTurns
    private let candidateBasis: CjguiWindowCandidateBasis
    private let preparation: CjguiWindowPreparationState
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let scenes: CjguiWindowScenePublication
    private let refreshState: CjguiWindowRefreshState
    private let textBinding: CjguiWindowTextBinding
    private let projectedFocus: CjguiWindowFocusState
    private let pointerInput: CjguiWindowPointerInput
    private let scrollState: CjguiWindowScrollState
    private let candidateFailureTrace: CjguiWindowCandidateFailureTrace
    private let preparationCorrelation: CjguiWindowPreparationCorrelation
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let preparationHandoffTraceEnabled: Bool

    init(controller: CjguiComposableUiController, nativeLifetime: CjguiWindowNativeLifetime,
        nativeOutcome: CjguiWindowNativeOutcome, startup: CjguiWindowStartupProgress, ownerTurns: CjguiWindowOwnerTurns,
        candidateBasis: CjguiWindowCandidateBasis, preparation: CjguiWindowPreparationState,
        layoutPreparation: CjguiWindowLayoutPreparation, scenes: CjguiWindowScenePublication,
        refreshState: CjguiWindowRefreshState, textBinding: CjguiWindowTextBinding,
        projectedFocus: CjguiWindowFocusState, pointerInput: CjguiWindowPointerInput,
        scrollState: CjguiWindowScrollState, candidateFailureTrace: CjguiWindowCandidateFailureTrace,
        preparationCorrelation: CjguiWindowPreparationCorrelation, textSelectionTransfer: CjguiWindowSelectionTransfer,
        ownerHandoff: CjguiWindowOwnerHandoff, preparationHandoffTraceEnabled: Bool) {
        this.controller = controller; this.nativeLifetime = nativeLifetime; this.nativeOutcome = nativeOutcome
        this.startup = startup; this.ownerTurns = ownerTurns; this.candidateBasis = candidateBasis
        this.preparation = preparation; this.layoutPreparation = layoutPreparation; this.scenes = scenes
        this.refreshState = refreshState; this.textBinding = textBinding; this.projectedFocus = projectedFocus
        this.pointerInput = pointerInput; this.scrollState = scrollState; this.candidateFailureTrace = candidateFailureTrace
        this.preparationCorrelation = preparationCorrelation; this.textSelectionTransfer = textSelectionTransfer
        this.ownerHandoff = ownerHandoff; this.preparationHandoffTraceEnabled = preparationHandoffTraceEnabled
    }

    private func currentBusinessOwnerRevision(): Int64 {
        if (let Some(provider) <- (controller as CjguiComposableUiBusinessOwnerRevisionProvider)) {
            return provider.uiBusinessOwnerRevision()
        }
        return -1
    }

    func logInternalRefreshFailure(): Unit {
        getStdOut().writeln("CJGUI_REFRESH_INTERNAL_ERROR startup_phase=${startup.phase} " +
            "prepared=${preparation.nativeCandidate().isSome()} static=${layoutPreparation.staticLayout().isSome()}")
    }

    func recordSelectionInstallation(completed: CjguiInstalledSelectionCompletion,
        selected: CjguiSourceSelectionSnapshot): Unit {
        // Diagnostic arming consumes only this actual common completion. It
        // never requests a choice or supplies authority to the input path.
        if (preparationCorrelation.shouldArmSelection() && pointerInput.activeTextCapture().isSome() &&
            selected.anchorByte != selected.focusByte) {
            preparationCorrelation.armSelection(completed.transferId, completed.targetNodeId)
            ownerTurns.recordPreparationCorrelation("selection:${completed.transferId}",
                "turn=${ownerTurns.ownerTraceTurnIdentity()} phase=selection_installed transfer=${completed.transferId} " +
                    "owner_version=${selected.version} owner_revision=${selected.revision} " +
                    "source=${selected.anchorByte}:${selected.focusByte} target=${completed.targetNodeId} " +
                    "scene=${completed.targetSceneVersion} binding=${completed.targetBindingEpoch}")
        }
    }

    func traceSelectionInstallation(completed: CjguiInstalledSelectionCompletion,
        selected: CjguiSourceSelectionSnapshot): Unit {
        if (getVariable("CJGUI_OWNER_RETURN_SOURCE_TRACE") == Some("1")) {
            cjguiTraceSelectionOwnerReturn(ownerTurns.ownerTraceTurnIdentity(), nativeLifetime.sessionToken, completed, selected)
        }
        cjguiTraceInstalledSelectionReceipt(completed, selected)
    }

    func finishPreparationCorrelation(scene: CjguiComposableUiScene, frame: Int64): Unit {
        if (!preparationCorrelation.matchesAcceptedBody(scene)) { return }
        let currentTransfer = match (textSelectionTransfer.active()) {
            case Some(value) => if (value.active) { value.candidate.transferId } else { 0u64 }
            case None => 0u64
        }
        ownerTurns.recordPreparationCorrelation("promote:${scene.version}",
            preparationCorrelation.promoteDetails(scene.version, frame, refreshState.epoch, currentTransfer))
        preparationCorrelation.finish(nativeLifetime.sessionToken, scene.version, frame)
    }

    func armOwnerCandidateFailureTrace(handoff: CjguiOwnerSelectionHandoff,
        selected: CjguiSourceSelectionSnapshot): Unit {
        if (!candidateFailureTrace.arm(handoff.identity)) { return }
        let operation = "operation=owner_after handoff=${handoff.identity} " +
            "before=${handoff.before.version} after=${selected.version} choice_revision=${selected.revision} " +
            "source=${selected.anchorByte}:${selected.focusByte} operation_start_ns=${ownerTurns.ownerPhaseStarted()}"
        candidateFailureTrace.beginOperation(operation, nativeLifetime.sessionToken)
        recordCandidateLifecycle("owner_after_sealed", "original_result_choice")
    }

    func recordCandidateLifecycle(phase: String, reason: String,
        failure!: Bool = false): Unit {
        if (!candidateFailureTrace.isActive() && !preparationCorrelation.isOpen()) { return }
        var basis = "candidate=none"
        var progress = "candidate=none"
        if (let Some(value) <- preparation.nativeCandidate()) {
            basis = "candidate=${value.preparationId} scene=${value.paintScene.version} " +
                "previous=${value.previousScene.version}:${scenes.input.version} " +
                "declared=${value.declaredVersion}:${controller.uiSceneVersion()} dependency=${value.preparationDependency}:${candidateBasis.currentPreparationDependency()} " +
                "owner=${value.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                "request=${value.requestEpoch}:${value.viewportDemandEpoch}:${refreshState.epoch} " +
                "binding=${value.bindingEpoch}:${textBinding.nativeEpoch} " +
                "focus=${value.focus[0]},${value.focus[1]},${value.focus[2]}:" +
                "${projectedFocus.nodeId},${projectedFocus.resourceId},${projectedFocus.nodeKind} " +
                "cursor=${value.packet.nextLocalNode()}:${value.packet.nextNativeNode()} " +
                "native=${value.packet.nativeBegun} ready=${value.packet.ready}"
            progress = basis
        } else if (let Some(value) <- layoutPreparation.staticLayout()) {
            basis = "layout=${value.attemptId} scene=${value.candidateVersion} " +
                "previous=${value.previousNativeSceneVersion}:${scenes.input.version} " +
                "declared=${value.declaredVersion}:${controller.uiSceneVersion()} dependency=${value.preparationDependency}:${candidateBasis.currentPreparationDependency()} " +
                "owner=${value.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                "request=${value.requestEpoch}:${refreshState.epoch} " +
                "binding=${value.bindingEpoch}:${textBinding.nativeEpoch} " +
                "focus=${value.focus[0]},${value.focus[1]},${value.focus[2]}:" +
                "${projectedFocus.nodeId},${projectedFocus.resourceId},${projectedFocus.nodeKind} " +
                value.diagnosticProgress(true)
            progress = "layout=${value.attemptId} scene=${value.candidateVersion} " +
                "declared=${value.declaredVersion}:${controller.uiSceneVersion()} dependency=${value.preparationDependency}:${candidateBasis.currentPreparationDependency()} " +
                "owner=${value.businessOwnerRevision}:${currentBusinessOwnerRevision()} " +
                "request=${value.requestEpoch}:${refreshState.epoch} binding=${value.bindingEpoch}:${textBinding.nativeEpoch} " +
                value.diagnosticProgress(false)
        }
        var gesture = 0u64
        if (let Some(value) <- pointerInput.activeTextCapture()) { gesture = value.gestureEpoch }
        var scroll = ""
        for (bindingIndex in 0..scrollState.acceptedScrollBindingCount()) {
            let record = scrollState.acceptedBindingAt(bindingIndex)
            if (scroll.size >= 512) { break }
            let value = record.viewport
            scroll += " viewport=${value.viewStateIdentity()}:${value.requestGeneration()}:" +
                "${value.acceptedRequestGeneration()}:${value.offset()}:${value.acceptedOffset()}"
        }
        let remaining = if (let Some(value) <- ownerTurns.budget) { value.remainingMicroseconds() } else { -1 }
        let record = "CJGUI_CANDIDATE_LIFECYCLE session=${nativeLifetime.sessionToken} ${candidateFailureTrace.operationDetails()} turn=${ownerTurns.ownerTraceTurnIdentity()} " +
            "gesture=${gesture} phase=${phase} reason=${reason} native_status=${nativeOutcome.status} startup=${startup.phase} " +
            "refresh=${refreshState.requested} budget_us=${remaining} ${basis}${scroll}"
        ownerTurns.recordPreparationCorrelation("${phase}:${reason}:${progress}",
            "turn=${ownerTurns.ownerTraceTurnIdentity()} phase=${phase} reason=${reason} startup=${startup.phase} " +
                "gesture=${gesture} refresh=${refreshState.requested} budget_us=${remaining} ${basis}${scroll}")
        if (candidateFailureTrace.append(record, failure)) {
            candidateFailureTrace.exportFirstFailure(nativeLifetime.sessionToken, phase, reason)
        }
    }

    func traceFallbackCandidate(stage: UInt32, status: Int32,
        candidate: CjguiComposableUiPreparedCandidate, transfer: UInt64, extra!: UInt64 = 0u64): Unit {
        cjguiCandidateTraceFallbackCandidate(stage, status, candidate, transfer, extra,
            preparationHandoffTraceEnabled, ownerHandoff.current(), nativeLifetime.sessionToken)
    }

    func traceFallbackReject(status: Int32, reason: String,
        transfer: ?CjguiCandidateSelectionTransfer): Unit {
        cjguiCandidateTraceFallbackReject(status, reason, transfer, preparationHandoffTraceEnabled,
            ownerHandoff.current(), nativeLifetime.sessionToken, scenes.input.version, refreshState.epoch,
            textBinding.nativeEpoch)
    }

    func traceFallbackAccepted(scene: Int64, base: Int64, request: Int64,
        transfer: ?CjguiCandidateSelectionTransfer): Unit {
        cjguiCandidateTraceFallbackAccepted(scene, base, request, transfer,
            preparationHandoffTraceEnabled, ownerHandoff.current(), nativeLifetime.sessionToken, textBinding.nativeEpoch)
    }
    func traceSubmittedCancellation(candidate: CjguiComposableUiPreparedCandidate, reason: String): Unit {
        if (preparationHandoffTraceEnabled) {
            let reasonCode = if (reason == "drawable_basis_superseded") { 1u64 }
                else if (reason == "native_source_superseded") { 2u64 }
                else if (reason == "drawable_unavailable") { 3u64 } else { 0u64 }
            traceFallbackCandidate(22u32, nativeOutcome.status, candidate, 0u64, extra: reasonCode)
        }
        ownerTurns.recordPreparationCorrelation("submitted_cancel:${candidate.preparationId}",
            "turn=${ownerTurns.ownerTraceTurnIdentity()} phase=submitted_cancel reason=${reason} " +
                "candidate=${candidate.preparationId} scene=${candidate.paintScene.version} status=${nativeOutcome.status}")
    }

    func handoffTraceEnabled(): Bool { return preparationHandoffTraceEnabled }

    func traceDrawableOperation(candidate: CjguiComposableUiPreparedCandidate,
        result: CjguiPreparationOperationResult): Unit {
        if (!preparationHandoffTraceEnabled) { return }
        let facts = UInt64(result.state) | (UInt64(result.stop) << 8) | (UInt64(result.prefix) << 16)
        traceFallbackCandidate(21u32, result.status, candidate, 0u64, extra: facts)
    }

}
