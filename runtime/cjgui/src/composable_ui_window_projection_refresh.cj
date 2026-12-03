package cjgui

import std.env.*

/// Requests a fresh projection after synchronous candidate cancellation and
/// records the live request alongside the other projection gate diagnostics.
class CjguiWindowProjectionRefresh {
    func acceptedOwnerIsCurrent(): Bool {
        return projectionRevisions.acceptedUiVersion == controller.uiSceneVersion() &&
            projectionRevisions.acceptedOwnerRevision == cjguiCurrentBusinessOwnerRevision(controller)
    }

    func traceRefusedProxyRecovery(proxyRecovery: CjguiWindowProxyRecovery, textBinding: CjguiWindowTextBinding,
        phase: String, receiptEpoch!: Int64 = -1,
        receiptMirror!: Int64 = -1, sourceVersion!: Int64 = -1): Unit {
        if (!proxyRecovery.beginTrace()) { return }
        let candidate = match (preparation.nativeCandidate()) { case Some(value) => value.preparationId; case None => 0u64 }
        println("CJGUI_REFUSED_PROXY_RECOVERY phase=${phase} attempt=${proxyRecovery.attemptCount()} " +
            "scene=${scenes.input.version} ui=${projectionRevisions.acceptedUiVersion}:${controller.uiSceneVersion()} " +
            "owner=${projectionRevisions.acceptedOwnerRevision}:${cjguiCurrentBusinessOwnerRevision(controller)} " +
            "node=${proxyRecovery.targetIdentity()[0]}:${proxyRecovery.targetIdentity()[1]}:${proxyRecovery.targetIdentity()[2]} " +
            "binding=${proxyRecovery.bindingEpoch()}:${textBinding.nativeEpoch} request=${refreshState.epoch} " +
            "candidate=${candidate} static=${layoutPreparation.staticLayout().isSome()} pending_present=${presentSettlement.hasPending()} " +
            "receipt=${receiptEpoch}:${receiptMirror} source=${sourceVersion}")
        getStdOut().flush()
    }

    func requestForProxyRecovery(proxyRecovery: CjguiWindowProxyRecovery, textBinding: CjguiWindowTextBinding,
        candidateBasis: CjguiWindowCandidateBasis): Unit {
        let declared = controller.uiSceneVersion()
        if (let Some(candidate) <- layoutPreparation.staticLayout()) {
            if (candidateBasis.staticLayoutBasisMatches(candidate, candidate.viewport, declared)) {
                this.traceRefusedProxyRecovery(proxyRecovery, textBinding, "wait_static_layout")
                return
            }
        }
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            if (candidateBasis.matchesProxyRecovery(candidate, declared)) {
                this.traceRefusedProxyRecovery(proxyRecovery, textBinding, "wait_prepared_candidate")
                return
            }
        }
        if (refreshState.requested && layoutPreparation.staticLayout().isNone() && preparation.nativeCandidate().isNone()) {
            this.traceRefusedProxyRecovery(proxyRecovery, textBinding, "wait_requested_refresh")
            return
        }
        this.traceRefusedProxyRecovery(proxyRecovery, textBinding, "request_refresh")
        this.request()
    }

    private let candidateCancellation: CjguiWindowCandidateCancellation
    private let controller: CjguiComposableUiController
    private let diagnostics: CjguiWindowDiagnostics
    private let refreshState: CjguiWindowRefreshState
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let scenes: CjguiWindowScenePublication
    private let eventSchedule: CjguiWindowEventSchedule
    private let presentSettlement: CjguiWindowPresentSettlement
    private let preparation: CjguiWindowPreparationState
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let nativeOutcome: CjguiWindowNativeOutcome

    init(candidateCancellation: CjguiWindowCandidateCancellation, controller: CjguiComposableUiController,
        diagnostics: CjguiWindowDiagnostics, refreshState: CjguiWindowRefreshState,
        projectionRevisions: CjguiWindowProjectionRevisions, scenes: CjguiWindowScenePublication,
        eventSchedule: CjguiWindowEventSchedule, presentSettlement: CjguiWindowPresentSettlement,
        preparation: CjguiWindowPreparationState, layoutPreparation: CjguiWindowLayoutPreparation,
        selectionRestore: CjguiWindowSelectionRestoreState, nativeOutcome: CjguiWindowNativeOutcome) {
        this.candidateCancellation = candidateCancellation
        this.controller = controller
        this.diagnostics = diagnostics
        this.refreshState = refreshState
        this.projectionRevisions = projectionRevisions
        this.scenes = scenes
        this.eventSchedule = eventSchedule
        this.presentSettlement = presentSettlement
        this.preparation = preparation
        this.layoutPreparation = layoutPreparation
        this.selectionRestore = selectionRestore
        this.nativeOutcome = nativeOutcome
    }

    func request(reason!: String = "request_changed"): Unit {
        if (candidateCancellation.requestRefresh(reason)) {
            this.traceGate("request")
        }
    }

    func traceGate(reason: String): Unit {
        if (getVariable("CJGUI_PROJECTION_GATE_TRACE").isNone() || !diagnostics.hasProjectionGateTraceCapacity()) { return }
        var restore: Int64 = -1; var requestBytes: Int64 = -1; var acceptedBytes: Int64 = -1
        var requestVersion: Int64 = -1
        if (let Some(request) <- selectionRestore.pending()) {
            restore = request.id; requestBytes = request.value.size
            requestVersion = request.semantic.sourceVersion
            acceptedBytes = scenes.input.nodeForId(request.nodeId).value.size
        }
        let state = "reason=${reason} dirty=${refreshState.requested} epoch=${refreshState.epoch} " +
            "ui=${controller.uiSceneVersion()} accepted_ui=${projectionRevisions.acceptedUiVersion} " +
            "attempted_ui=${projectionRevisions.attemptedUiVersion} scene=${scenes.input.version} " +
            "deferred=${eventSchedule.hasEvents} pending_present=${presentSettlement.hasPending()} " +
            "prepared=${preparation.nativeCandidate().isSome()} static=${layoutPreparation.staticLayout().isSome()} " +
            "restore=${restore} request_version=${requestVersion} request_bytes=${requestBytes} " +
            "accepted_bytes=${acceptedBytes} failure=${nativeOutcome.failure}"
        diagnostics.traceProjectionGateIfChanged(reason, state)
    }
}
