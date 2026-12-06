package cjgui

import std.env.*

enum CjguiCandidateConfigurationResult {
    | Ready
    | Rejected(Int32)
    | Superseded
}

/// Configures one native candidate through its prepared-graph promotion.
class CjguiWindowCandidateConfiguration {
    private let lifetime: CjguiWindowNativeLifetime
    private let startup: CjguiWindowStartupProgress
    private let outcome: CjguiWindowNativeOutcome
    private let turns: CjguiWindowOwnerTurns
    private let commands: CjguiWindowCommandState
    private let diagnostics: CjguiWindowDiagnostics
    private let observer: CjguiWindowCandidateObserver
    private let composition: CjguiWindowComposition
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding

    init(lifetime: CjguiWindowNativeLifetime, startup: CjguiWindowStartupProgress,
        outcome: CjguiWindowNativeOutcome, turns: CjguiWindowOwnerTurns, commands: CjguiWindowCommandState,
        diagnostics: CjguiWindowDiagnostics, observer: CjguiWindowCandidateObserver,
        composition: CjguiWindowComposition, scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding) {
        this.lifetime = lifetime; this.startup = startup; this.outcome = outcome; this.turns = turns
        this.commands = commands; this.diagnostics = diagnostics; this.observer = observer
        this.composition = composition; this.scenes = scenes; this.textBinding = textBinding
    }

    private func cancelIfOwned(candidate: CjguiComposableUiPreparedCandidate): Unit {
        if (candidate.packet.ownedProtocolUsed || candidate.packet.nativeBegun) {
            candidate.packet.cancelNativeWithOutcome(candidate, outcome)
        }
    }

    // Only a stale prepared promotion uses the supersession path; ordinary
    // failures retain the caller's rejection path and failure timer.
    func configure(candidate: CjguiComposableUiPreparedCandidate): CjguiCandidateConfigurationResult {
        let root = candidate.root
        let scene = candidate.paintScene
        let nodes = candidate.packet.sceneNodes
        let declarations = candidate.commands
        let scopes = candidate.packet.inputScopes
        let revision = candidate.businessOwnerRevision
        startup.recordPhase("native_menu")
        if (candidate.packet.commandMenuReady) {
            candidate.packet.stagePendingMenuBindings(commands)
            outcome.recordStatus(CJGUI_INTERNAL_RENDERER_OK)
        } else {
            outcome.recordStatus(commands.stageNativeCommandMenu(declarations, UInt64(scene.version), scopes,
                scene, true, revision))
        }
        if (candidate.packet.syncFallback) { observer.traceFallbackCandidate(18u32, outcome.status, candidate, 0u64) }
        if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
            cancelIfOwned(candidate)
            return CjguiCandidateConfigurationResult.Rejected(outcome.status)
        }
        startup.recordPhase("native_prepare")
        outcome.recordStatus(internalRendererConfigureComposableScene(lifetime.sessionToken, UInt64(scene.version),
            UInt32(nodes.size)))
        if (candidate.packet.syncFallback) { observer.traceFallbackCandidate(4u32, outcome.status, candidate, 0u64) }
        if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
            cancelIfOwned(candidate)
            return CjguiCandidateConfigurationResult.Rejected(outcome.status)
        }
        let runSpan = turns.beginOwnerTracePhase(108u32, request: candidate.preparationId)
        let runStatus = try {
            if (candidate.packet.ready && candidate.packet.nativeBegun) {
                candidate.packet.installRunDeclarations(lifetime.sessionToken, UInt64(scene.version))
            } else {
                internalRendererInstallComposableTextRuns(lifetime.sessionToken, root, UInt64(scene.version))
            }
        } finally { turns.endOwnerTracePhase(108u32, runSpan, request: candidate.preparationId) }
        if (runStatus != CJGUI_INTERNAL_RENDERER_OK) {
            cancelIfOwned(candidate)
            return CjguiCandidateConfigurationResult.Rejected(runStatus)
        }
        if (candidate.packet.ready && candidate.packet.nativeBegun) {
            cjguiCandidateTracePreparedScenePacket(candidate, diagnostics.sceneWriteTraceEnabled())
            startup.recordPhase("native_promote_prepared")
            outcome.recordStatus(internalRendererPromoteComposablePreparation(lifetime.sessionToken,
                candidate.preparationId))
            if (outcome.status == CJGUI_INTERNAL_RENDERER_SCENE_STALE) { return CjguiCandidateConfigurationResult.Superseded }
            if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) {
                cancelIfOwned(candidate)
                return CjguiCandidateConfigurationResult.Rejected(outcome.status)
            }
            candidate.packet.retireNativeAdmission()
            candidate.staging.beginNodeWrites(nodes.size)
            for (index in 0..candidate.packet.preparedNodeCount()) {
                let packetNode = candidate.packet.preparedNode(index)
                if (packetNode.shouldPrepare && packetNode.hasDisruptionIntent) {
                    composition.prepareReplacement(packetNode.node, lifetime, scenes, textBinding)
                }
            }
        } else { candidate.staging.beginNodeWrites(0) }
        candidate.staging.completeConfiguration()
        return CjguiCandidateConfigurationResult.Ready
    }
    func stageBindings(candidate: CjguiComposableUiPreparedCandidate,
        transfers: CjguiWindowDataTransferState): Int32 {
        startup.recordPhase("native_data_transfer")
        outcome.recordStatus(transfers.stageNative(lifetime.sessionToken, candidate.transfers, candidate.paintScene.version))
        if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) { return outcome.status }
        startup.recordPhase("native_window_background")
        outcome.recordStatus(internalRendererStageWindowBackground(lifetime.sessionToken,
            UInt64(candidate.paintScene.version),
            if (candidate.backgroundToken == CjguiWindowBackgroundPolicy.SYSTEM_CONTENT_AREA) { 1u32 } else { 0u32 },
            candidate.backgroundColorScheme))
        if (outcome.status != CJGUI_INTERNAL_RENDERER_OK) { return outcome.status }
        candidate.staging.completeStaging()
        observer.traceFallbackCandidate(8u32, outcome.status, candidate, 0u64)
        return outcome.status
    }

    func reserveDrawable(candidate: CjguiComposableUiPreparedCandidate, useOwnedPreparation: Bool): (Int32, Bool) {
        if (useOwnedPreparation) {
            if (candidate.packet.canUsePrefetchedDrawable() &&
                internalRendererRetainedCandidateDrawableReady(lifetime.sessionToken, candidate.preparationId,
                    UInt64(candidate.paintScene.version))) { return (CJGUI_INTERNAL_RENDERER_OK, true) }
            let data = CjguiPreparationOperationData(10u32)
            data.values[0] = UInt64(candidate.paintScene.version)
            let result = candidate.packet.stepOperation(candidate, turns.budget.getOrThrow(), data)
            if (observer.handoffTraceEnabled()) { observer.traceDrawableOperation(candidate, result) }
            if (result.status != CJGUI_INTERNAL_RENDERER_OK && getVariable("CJGUI_PREPARE_FAILURE_TRACE").isSome()) {
                println("CJGUI_DRAWABLE_PREPARATION_OPERATION status=${result.status} " +
                    "state=${result.state} stop=${result.stop} prefix=${result.prefix}")
            }
            return (result.status, result.state == 2u32 && result.stop != 2u32 && result.prefix == 1u32)
        }
        return internalRendererReserveComposableDrawable(lifetime.sessionToken, candidate.preparationId,
            UInt64(candidate.paintScene.version))
    }

}
