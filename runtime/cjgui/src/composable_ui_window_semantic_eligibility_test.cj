package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class SemanticEligibilityController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode { return cjguiComposableVertical(1, "semantic", CjguiComposableUiStyle()) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

@Test
func semanticEligibilityRequiresCurrentResourcesBackgroundAndOwnerWithoutWindow(): Unit {
    let controller = SemanticEligibilityController()
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let binding = CjguiWindowTextBinding()
    let focus = CjguiWindowFocusState()
    let views = CjguiWindowViewState(1)
    let basis = CjguiWindowCandidateBasis(controller, 1, lifetime, scenes, binding, CjguiWindowRefreshState(),
        focus, views, CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let revisions = CjguiWindowProjectionRevisions()
    let eligibility = CjguiWindowSemanticEligibility(revisions, scenes, CjguiWindowDiagnostics(),
        CjguiWindowCandidateSelectionState(), CjguiWindowSelectionGeometryState(), basis,
        CjguiWindowSelectionTransfer(), binding, CjguiWindowInstalledSource(), CjguiWindowBackgroundState(),
        CjguiWindowDataTransferState())
    let rect = CjguiComposableUiRect(0, 0, 100, 30)
    let field = cjguiComposableTextInput(901, "semantic-field", "Text", "abc", 901, CjguiComposableUiStyle())
    let node = CjguiComposableUiLayoutNode(field, rect, rect)
    let scene = CjguiComposableUiScene(1, rect, ArrayList<CjguiComposableUiLayoutNode>([node]))
    scenes.publishRendered(controller.buildUi(), scene)
    scenes.setFixtureInput(scene)
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64)
    let changedResource = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 1u64)
    let transfers = ArrayList<CjguiComposableUiDataTransferBinding>()
    @Assert(eligibility.allows(scene, viewport, -1, None, None, CjguiWindowBackgroundPolicy.OPAQUE, 2u32, transfers), true)
    @Assert(eligibility.allows(scene, changedResource, -1, None, None, CjguiWindowBackgroundPolicy.OPAQUE, 2u32, transfers), false)
    @Assert(eligibility.allows(scene, viewport, -1, None, None, CjguiWindowBackgroundPolicy.OPAQUE, 1u32, transfers), false)
    let _ = focus.project(node, None)
    @Assert(eligibility.allows(scene, viewport, 42, None, None, CjguiWindowBackgroundPolicy.OPAQUE, 2u32, transfers), false)
}
