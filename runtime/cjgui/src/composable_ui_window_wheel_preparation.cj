package cjgui

import std.env.*

/// Decides whether a paced native preparation still serves this wheel request.
/// A reversal can replace the pending picture only while it owns no input transaction.
class CjguiWindowWheelPreparation {
    private let preparation: CjguiWindowPreparationState
    private let layoutPreparation: CjguiWindowLayoutPreparation
    private let candidateBasis: CjguiWindowCandidateBasis
    private let sceneNodeWriter: CjguiWindowSceneNodeWriter
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let scrollState: CjguiWindowScrollState
    private let eventSchedule: CjguiWindowEventSchedule
    private let refreshState: CjguiWindowRefreshState
    private let projectionRefresh: CjguiWindowProjectionRefresh
    private let diagnostics: CjguiWindowDiagnostics
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let presentSettlement: CjguiWindowPresentSettlement
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let controller: CjguiComposableUiController
    private let instanceToken: Int64
    private let traceStages = getVariable("CJGUI_SCROLL_PRIVATE_STAGE_TRACE") == Some("1")
    prop stageTraceEnabled: Bool { get() { return traceStages } }

    init(preparation: CjguiWindowPreparationState, layoutPreparation: CjguiWindowLayoutPreparation,
        candidateBasis: CjguiWindowCandidateBasis, sceneNodeWriter: CjguiWindowSceneNodeWriter,
        nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        scrollState: CjguiWindowScrollState, eventSchedule: CjguiWindowEventSchedule,
        refreshState: CjguiWindowRefreshState, projectionRefresh: CjguiWindowProjectionRefresh,
        diagnostics: CjguiWindowDiagnostics, inputLinkTrace: CjguiWindowInputLinkTracer,
        presentSettlement: CjguiWindowPresentSettlement, selectionRestoration: CjguiWindowSelectionRestoreLifecycle,
        controller: CjguiComposableUiController, instanceToken: Int64) {
        this.preparation = preparation
        this.layoutPreparation = layoutPreparation
        this.candidateBasis = candidateBasis
        this.sceneNodeWriter = sceneNodeWriter
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.scrollState = scrollState
        this.eventSchedule = eventSchedule
        this.refreshState = refreshState
        this.projectionRefresh = projectionRefresh
        this.diagnostics = diagnostics
        this.inputLinkTrace = inputLinkTrace
        this.presentSettlement = presentSettlement
        this.selectionRestoration = selectionRestoration
        this.controller = controller
        this.instanceToken = instanceToken
    }

    private func traceInputLink(stage: String, details: String): Unit {
        inputLinkTrace.trace(stage, details, nativeLifetime.sessionToken)
    }

    func requestAfterDrain(wheelBatch: CjguiWindowWheelBatch, requiresInteractionPaint: Bool,
        textBinding: CjguiWindowTextBinding): Unit {
        if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
            println("CJGUI_VIEWPORT_HANDOFF phase=batch only_wheel=${wheelBatch.isWheelOnly()} " +
                "wheel_count=${wheelBatch.inputCount()} requests=${wheelBatch.requestCount()} " +
                "paint=${requiresInteractionPaint} prepared=${preparation.nativeCandidate().isSome()} " +
                "static=${layoutPreparation.staticLayout().isSome()}")
        }
        if (wheelBatch.usesViewportRefresh(requiresInteractionPaint)) {
            this.requestViewportRefresh(wheelBatch)
            if (scrollState.wheelEndContinuationEnabled() && nativeLifetime.isOpen) {
                scrollState.rememberWheelEndRefreshBasis(wheelBatch, refreshState.epoch, controller, textBinding.nativeEpoch)
            }
        } else {
            projectionRefresh.request(reason: "request_changed")
        }
    }

    func requestViewportRefresh(requests: CjguiWindowWheelBatch): Unit {
        if (let Some(candidate) <- preparation.nativeCandidate()) {
            if (traceStages && requests.requestCount() == 1) {
                let latest = requests.requestAt(0).after
                let viewport = latest.viewport
                traceInputLink("scroll_candidate_stage", "preparation=${candidate.preparationId} " +
                    "scene=${candidate.paintScene.version} base=${candidate.previousScene.version} " +
                    "viewport=${viewport.viewStateIdentity()} requested=${latest.offset} " +
                    "projected=${viewport.projectedOffset()} accepted=${viewport.acceptedOffset()} " +
                    "generation=${latest.generation} request_epoch=${refreshState.epoch} " +
                    "kind=${candidate.packet.operationKind()} nonce=${candidate.packet.operationNonce()} " +
                    "owned=${candidate.packet.ownedProtocolUsed} begun=${candidate.packet.nativeBegun} " +
                    "prelude=${candidate.packet.preludeProgress()} local=${candidate.packet.nextLocalNode()} " +
                    "native=${candidate.packet.nextNativeNode()} ready=${candidate.packet.ready} " +
                    "staged=${candidate.nativeStaged} configured=${candidate.sceneBatchConfigured}")
            }
            if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                candidateBasis.traceWheelAdmission(candidate, eventSchedule, requests)
            }
            if (candidateBasis.matchesWheelSource(candidate) &&
                candidateBasis.staticLayoutSelectionMatches(candidate.selectionBasis) && candidateBasis.staticLayoutMovementIdle() &&
                !eventSchedule.hasPaint && requests.requestCount() > 0) {
                if (let Some(nextBases) <- scrollState.continueViewportDemand(candidate.viewportDemandBases,
                    requests, instanceToken)) {
                    for (request in requests) {
                        if (shouldReplacePreparedWheel(candidate, request)) {
                            let target = request.after
                            traceInputLink("wheel_reversal_replace", "preparation=${candidate.preparationId} " +
                                "scene=${candidate.paintScene.version} viewport=${target.viewport.viewStateIdentity()} " +
                                "accepted=${target.viewport.acceptedOffset()} projected=${target.viewport.projectedOffset()} " +
                                "requested=${target.offset} request_generation=${target.generation}")
                            projectionRefresh.request(reason: "wheel_reversed")
                            return
                        }
                    }
                    refreshState.retainViewportRefresh()
                    candidate.adoptViewportDemand(refreshState.epoch, nextBases)
                    if (getVariable("CJGUI_VIEWPORT_HANDOFF_TRACE").isSome()) {
                        println("CJGUI_PREPARE_TRACE preparation=${candidate.preparationId} status=retain_viewport " +
                            "original_epoch=${candidate.requestEpoch} demand_epoch=${refreshState.epoch}")
                    }
                    return
                }
            }
        }
        projectionRefresh.request(reason: "request_changed")
    }

    private func shouldReplacePreparedWheel(candidate: CjguiComposableUiPreparedCandidate,
        request: CjguiWheelViewportRequest): Bool {
        let viewport = request.after.viewport
        let requested = request.after.offset
        if (requested == request.before.offset || request.after.generation != viewport.requestGeneration() ||
            presentSettlement.hasPending() || selectionRestoration.candidateOwnsInput(candidate) ||
            viewport.originStagePending() || viewport.stagedOriginNavigation() || viewport.pendingOriginAnchor().isSome()) {
            return false
        }
        let accepted = viewport.acceptedOffset()
        let projected = viewport.projectedOffset()
        if (requested < request.before.offset) {
            return projected > accepted && projected > requested
        }
        return projected < accepted && projected < requested
    }

    func canRetainPreparationForFrameworkWheel(event: InternalRendererPumpResult,
        requests: Iterable<CjguiWheelViewportRequest>): Bool {
        if (event.eventKind != 30u32 || event.gestureEpoch != 0u64 || layoutPreparation.staticLayout().isSome()) { return false }
        let candidate = match (preparation.nativeCandidate()) { case Some(value) => value; case None => return false }
        if (!candidateBasis.matchesWheelSource(candidate) ||
            !candidateBasis.preparedSelectionAndViewportBasisMatches(candidate, pendingWheels: Some(requests)) || !candidateBasis.staticLayoutMovementIdle() ||
            (candidate.packet.ready && !sceneNodeWriter.preparedPreserveBasisStillMatches(candidate))) { return false }
        let wheel = cjguiParseWheelDelta(internalRendererFormEventText(nativeLifetime.sessionToken))
        if (wheel.isNone()) { return false }
        let node = scrollState.resolveAcceptedWheelTarget(event, true, scenes.input, diagnostics.sceneWriteTraceEnabled())
        if (node.nodeId != Int64(event.nodeId)) { return false }
        if (let Some(consumer) <- (controller as CjguiComposableUiWheelDeltaConsumer)) {
            if (consumer.consumesWheelDelta(node)) { return false }
        }
        if (let Some(viewport) <- node.scrollViewport) {
            if (viewport.ownerWindowToken() != instanceToken) { return false }
            for (basis in candidate.viewportDemandBases) {
                if (basis.viewport.viewStateIdentity() == viewport.viewStateIdentity()) { return true }
            }
        }
        return false
    }
}
