package cjgui

import std.collection.*

/// Validates the just-computed layout while all of its facts still belong to this attempt.
class CjguiWindowLayoutScenePreparation {
    private let views: CjguiWindowViewState
    private let metrics: CjguiWindowPassMetrics
    private let diagnostics: CjguiWindowDiagnostics
    private let stage: CjguiWindowInteractionStage
    private let paint: CjguiWindowInteractionPaint
    private let animations: CjguiComposableUiAnimationDriver
    private let measurer: CjguiWindowTextMeasurerState
    private let startup: CjguiWindowStartupProgress
    private let failure: CjguiWindowProjectionFailure
    private let scenes: CjguiWindowScenePublication
    private let press: CjguiWindowPressState
    private let bindings: CjguiWindowSemanticBindings

    init(views: CjguiWindowViewState, metrics: CjguiWindowPassMetrics, diagnostics: CjguiWindowDiagnostics,
        stage: CjguiWindowInteractionStage, paint: CjguiWindowInteractionPaint,
        animations: CjguiComposableUiAnimationDriver, measurer: CjguiWindowTextMeasurerState,
        startup: CjguiWindowStartupProgress, failure: CjguiWindowProjectionFailure,
        scenes: CjguiWindowScenePublication, press: CjguiWindowPressState, bindings: CjguiWindowSemanticBindings) {
        this.views = views; this.metrics = metrics; this.diagnostics = diagnostics; this.stage = stage
        this.paint = paint; this.animations = animations; this.measurer = measurer; this.startup = startup
        this.failure = failure; this.scenes = scenes; this.press = press; this.bindings = bindings
    }

    func prepare(root: CjguiComposableUiNode, result: CjguiComposableUiLayoutResult,
        participant: ?CjguiComposableUiSceneRefreshParticipant): ?(CjguiComposableUiScene, CjguiComposableUiScene, ArrayList<CjguiComposableUiLayoutNode>) {
        let scene = result.scene
        if (diagnostics.sceneWriteTraceEnabled()) {
            diagnostics.traceTabsCandidateScene("layout", scene, scenes.input, press, bindings)
        }
        views.stageLayoutFacts(result.viewports, result.splitTracks)
        metrics.recordLayoutCandidate(result.metrics)
        if (let Some(reason) <- diagnostics.noteLayoutCandidate(scene)) {
            let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR, reason: reason)
            return None
        }
        let selectionBackgroundVersion = if (scene.hasSelectionBackground) {
            internalRendererSelectionBackgroundVersion()
        } else { 0u32 }
        if ((scene.hasSelectionBackground && selectionBackgroundVersion != 1u32 && selectionBackgroundVersion != 2u32) ||
            (scene.hasPlatformSelectionBackground && selectionBackgroundVersion != 2u32)) {
            let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED,
                reason: "selection_background_backend_unsupported")
            return None
        }
        let candidateModal = if (let Some(layer) <- cjguiTopModalFocusLayer(root)) { layer.layerId() } else { "" }
        let paintScene = stage.resolveScene(scene, candidateModalLayerId: Some(candidateModal))
        if (diagnostics.sceneWriteTraceEnabled()) {
            diagnostics.traceTabsCandidateScene("paint", paintScene, scenes.input, press, bindings)
        }
        if (!paint.positionTargetGeometryAllowedInScene(scene, animations, "", None, false, originRebased: true) ||
            !paintScene.isValid()) {
            let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                reason: "invalid_target_geometry")
            return None
        }
        startup.recordPhase("text_measurement")
        if (measurer.current.measurementStatus() != CJGUI_INTERNAL_RENDERER_OK) {
            let _ = failure.rejectParticipantCandidate(participant, measurer.current.measurementStatus())
            return None
        }
        let nodes = paintScene.nodes()
        diagnostics.recordCandidateNodeCount(nodes.size)
        if (nodes.size == 0 || nodes.size > 1024) {
            let _ = failure.rejectParticipantCandidate(participant, CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR,
                reason: "scene_node_count_invalid")
            return None
        }
        return Some((scene, paintScene, nodes))
    }
}
