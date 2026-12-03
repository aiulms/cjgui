package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class CandidateBasisFixtureController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 0 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9789, "basis-fixture", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

private class ProjectionBeginReentryParticipant <: CjguiComposableUiSceneRefreshParticipant {
    let startup: CjguiWindowStartupProgress
    let registry: CjguiComposableUiIdentityRegistry
    var rollbacks: Int64 = 0
    var seenPhase = ""
    var seenReason = ""
    init(startup: CjguiWindowStartupProgress, registry: CjguiComposableUiIdentityRegistry) {
        this.startup = startup; this.registry = registry
    }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> { return ArrayList() }
    public func commitSceneRefresh(): Unit {}
    public func rollbackSceneRefresh(): Unit {}
    public func rollbackSceneRefresh(reason: String): Unit {
        rollbacks += 1
        seenPhase = startup.phase
        seenReason = reason
        registry.rollbackCandidate()
        let _ = registry.beginCandidate()
    }
}

private class ProjectionReentryController <: CjguiComposableUiController &
    CjguiComposableUiBusinessOwnerRevisionProvider & CjguiComposableUiCandidateSelectionProvider {
    let startup: CjguiWindowStartupProgress
    let turns: CjguiWindowOwnerTurns
    let replacement: CjguiOwnerTurnBudget
    var order = ""
    var phaseInRevision = ""
    var phaseInBuild = ""
    var phaseInSelection = ""
    var sawReplacement = false
    var failBuild = false
    init(startup: CjguiWindowStartupProgress, turns: CjguiWindowOwnerTurns, replacement: CjguiOwnerTurnBudget) {
        this.startup = startup; this.turns = turns; this.replacement = replacement
    }
    public func uiSceneVersion(): Int64 { return 1 }
    public func uiBusinessOwnerRevision(): Int64 {
        order += "revision;"
        phaseInRevision = startup.phase
        turns.attachExplicit(replacement)
        return 7
    }
    public func buildUi(): CjguiComposableUiNode {
        order += "build;"
        phaseInBuild = startup.phase
        sawReplacement = match (turns.budget) { case Some(value) => refEq(value, replacement); case None => false }
        if (failBuild) { throw Exception("projection-test") }
        return cjguiComposableVertical(9790, "projection-test", CjguiComposableUiStyle())
    }
    public func candidateSelectionProjection(): ?CjguiComposableUiCandidateSelectionProjection {
        order += "selection;"
        phaseInSelection = startup.phase
        return None
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func projectionDeclarationKeepsCallbackPhaseAndLiveBudgetWithoutWindow(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let refresh = CjguiWindowRefreshState()
    let focus = CjguiWindowFocusState()
    let views = CjguiWindowViewState(1)
    let startup = CjguiWindowStartupProgress()
    let basisController = CandidateBasisFixtureController()
    let basis = CjguiWindowCandidateBasis(basisController, 1, lifetime, scenes, binding, refresh, focus, views,
        CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), CjguiWindowLayoutPreparation(),
        basis, CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false))
    let first = CjguiOwnerTurnBudget()
    let replacement = CjguiOwnerTurnBudget()
    turns.attachExplicit(first)
    let controller = ProjectionReentryController(startup, turns, replacement)
    let registry = CjguiComposableUiIdentityRegistry()
    let declaration = CjguiWindowProjectionDeclaration(controller, startup, turns,
        CjguiWindowSelectionPaintState(), CjguiWindowDiagnostics(), CjguiWindowPassMetrics(), registry)
    let (revision, _, root, selection, rejection) = declaration.build()
    @Assert(revision, 7)
    @Assert(selection.isSome(), true)
    @Assert(rejection.isNone(), true)
    @Assert(controller.order, "revision;build;selection;")
    @Assert(controller.phaseInRevision, "controller_build")
    @Assert(controller.phaseInBuild, "controller_build")
    @Assert(controller.phaseInSelection, "controller_build")
    @Assert(controller.sawReplacement, true)
    @Assert(registry.beginCandidate(), true)
    @Assert(declaration.resolve(root), "")
    @Assert(startup.phase, "identity_resolve")
    registry.rollbackCandidate()
    controller.failBuild = true
    var threw = false
    try { let _ = declaration.build() } catch (_: Exception) { threw = true }
    @Assert(threw, true)
    @Assert(startup.phase, "controller_build")
    let participant = ProjectionBeginReentryParticipant(startup, registry)
    @Assert(registry.beginCandidate(), true)
    let beginResult = declaration.begin(Some(participant))
    let afterRollback = match (beginResult) {
        case CjguiProjectionBeginResult.IdentityRefused(issue) => issue
        case _ => "unexpected"
    }
    @Assert(participant.rollbacks, 1)
    @Assert(participant.seenPhase, "identity_begin")
    @Assert(participant.seenReason, "identity_candidate_already_open")
    @Assert(afterRollback, "")
}
