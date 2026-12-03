package cjgui

/// Performs presentation-side work for a semantic acceptance without retaining an event or scene.
class CjguiWindowSemanticPresentation {
    private let views: CjguiWindowViewState
    private let pointer: CjguiWindowPointerInput
    private let scenes: CjguiWindowScenePublication
    private let lifetime: CjguiWindowNativeLifetime
    private let effects: CjguiWindowDisplayProgressState
    private let diagnostics: CjguiWindowDiagnostics
    private let appearance: CjguiWindowPlatformAppearance
    private let paint: CjguiWindowInteractionPaint
    private let animations: CjguiComposableUiAnimationDriver

    init(views: CjguiWindowViewState, pointer: CjguiWindowPointerInput, scenes: CjguiWindowScenePublication,
        lifetime: CjguiWindowNativeLifetime, effects: CjguiWindowDisplayProgressState,
        diagnostics: CjguiWindowDiagnostics, appearance: CjguiWindowPlatformAppearance,
        paint: CjguiWindowInteractionPaint, animations: CjguiComposableUiAnimationDriver) {
        this.views = views; this.pointer = pointer; this.scenes = scenes; this.lifetime = lifetime
        this.effects = effects; this.diagnostics = diagnostics; this.appearance = appearance
        this.paint = paint; this.animations = animations
    }

    func publishLayout(root: CjguiComposableUiNode): Unit {
        views.publishAcceptedLayout(root, pointer)
    }

    func prepareAcceptedLayout(root: CjguiComposableUiNode): Unit {
        paint.commitStagedAnimationPaint(animations)
        this.publishLayout(root)
    }

    func finishVisuals(): Unit {
        effects.acceptScene(scenes.rendered.version)
        diagnostics.syncOverlayAfterAcceptance(lifetime.sessionToken, lifetime.isOpen, lifetime.windowIdentity, scenes.rendered)
        appearance.promoteAcceptedAccent(effects.acceptedSceneVersion)
        paint.commitStagedAnimationPaint(animations)
    }

    func commitLayout(layout: CjguiWindowLayoutPreparation, outcome: CjguiWindowNativeOutcome): Unit {
        outcome.recordFailure("none")
        layout.commitPass()
    }

    func finish(feedback: CjguiWindowInputFeedback, schedule: CjguiWindowEventSchedule,
        press: CjguiWindowPressState, bindings: CjguiWindowSemanticBindings,
        failure: CjguiWindowProjectionFailure, turns: CjguiWindowOwnerTurns,
        metrics: CjguiWindowPassMetrics): Unit {
        feedback.reconcilePressLeaseAfterProjection(schedule)
        if (diagnostics.sceneWriteTraceEnabled()) {
            diagnostics.traceTabsCandidateScene("semantic_accepted", scenes.rendered, scenes.input, press, bindings)
        }
        failure.rememberReportedReason("")
        diagnostics.finalizeWorkloadAttempt(lifetime.sessionToken, "accepted", -1, -1, turns, scenes, metrics)
    }
}
