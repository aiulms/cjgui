package cjgui

import std.collection.*

enum CjguiStaticCandidateBuildResult {
    | BasisChanged
    | CapacityRefused
    | Prepared(CjguiComposableUiStaticLayoutPreparation)
}

/// Freezes an already admitted static candidate exactly once.
class CjguiWindowStaticCandidateBuilder {
    private let layout: CjguiWindowLayoutPreparation
    private let basis: CjguiWindowCandidateBasis
    private let registry: CjguiComposableUiIdentityRegistry
    private let commands: CjguiWindowCommandState
    private let views: CjguiWindowViewState
    private let scenes: CjguiWindowScenePublication
    private let lifetime: CjguiWindowNativeLifetime
    private let measurerState: CjguiWindowTextMeasurerState
    private let observer: CjguiWindowCandidateObserver
    private let refresh: CjguiWindowRefreshState

    init(layout: CjguiWindowLayoutPreparation, basis: CjguiWindowCandidateBasis,
        registry: CjguiComposableUiIdentityRegistry, commands: CjguiWindowCommandState,
        views: CjguiWindowViewState, scenes: CjguiWindowScenePublication, lifetime: CjguiWindowNativeLifetime,
        measurerState: CjguiWindowTextMeasurerState, observer: CjguiWindowCandidateObserver,
        refresh: CjguiWindowRefreshState) {
        this.layout = layout; this.basis = basis; this.registry = registry; this.commands = commands
        this.views = views; this.scenes = scenes; this.lifetime = lifetime; this.measurerState = measurerState
        this.observer = observer; this.refresh = refresh
    }

    func prepare(preparedRoot: (Int64, ?CjguiInstalledSelectionCompletion, CjguiComposableUiNode,
            ?CjguiCandidateSelectionDeclaration, ?CjguiSelectionGeometryRequest),
        frozen: (Int64, UInt64, ?Int64, (Int64, Int64, Int64), ?CjguiTextSelectionTicket),
        participant: ?CjguiComposableUiSceneRefreshParticipant, viewport: InternalRendererViewportResult,
        declaredVersion: Int64, candidateVersion: Int64, background: (String, UInt32),
        scrollLayout: ?(Int64, Int64), budget: CjguiOwnerTurnBudget): CjguiStaticCandidateBuildResult {
        let (ownerRevision, selectionPaint, root, candidateSelection, selectionObservation) = preparedRoot
        let reuseDeclarationCheck = !layout.staticTreeHasDynamicMaterialization()
        if (!basis.staticBuildBasisMatches(declaredVersion, ownerRevision, frozen)) {
            return CjguiStaticCandidateBuildResult.BasisChanged
        }
        cjguiFreezePreparedLayoutInputs(root, Int64(viewport.width), Int64(viewport.height), registry)
        let frozenCommands = ArrayList<CjguiComposableUiCommand>()
        if (let Some(value) <- participant) {
            for (command in value.candidateSceneCommands()) { frozenCommands.add(command) }
        } else {
            for (commandIndex in 0..commands.acceptedCount()) {
                let binding = commands.acceptedAt(commandIndex)
                frozenCommands.add(binding.declaration)
            }
        }
        if (frozenCommands.size > 1024 || !budget.retainPreparedOwner(lifetime.sessionToken)) {
            return CjguiStaticCandidateBuildResult.CapacityRefused
        }
        let viewportBases = ArrayList<CjguiStaticLayoutViewportBasis>()
        views.collectStaticLayoutViewportBases(root, viewportBases)
        let candidate = CjguiComposableUiStaticLayoutPreparation(participant, root,
            scenes.input.version, declaredVersion, ownerRevision, viewport, candidateVersion,
            background[0], background[1], frozenCommands, frozen[0], lifetime.sessionToken, frozen[1], frozen[3],
            frozen[4], viewportBases, CjguiPreparedStaticTextMeasurer(measurerState.current, budget),
            selectionPaint: selectionPaint, candidateSelection: candidateSelection, selectionObservation: selectionObservation,
            preparationDependency: frozen[2], scrollLayout: scrollLayout, reuseDeclarationCheck: reuseDeclarationCheck)
        layout.retainStaticLayout(candidate)
        observer.recordCandidateLifecycle("create", "layout_preparation")
        refresh.recordReason("refresh_preparing_measurements")
        refresh.retain()
        return CjguiStaticCandidateBuildResult.Prepared(candidate)
    }
}
