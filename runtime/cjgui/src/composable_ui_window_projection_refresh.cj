package cjgui

import std.env.*

/// Requests a fresh projection after synchronous candidate cancellation and
/// records the live request alongside the other projection gate diagnostics.
class CjguiWindowProjectionRefresh {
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
