package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class SceneBatchHeadlessController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9980, "batch-headless", CjguiComposableUiStyle())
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
func sceneBatchUsesLiveOwnersAndRejectsInvalidSessionWithoutWindow(): Unit {
    let controller = SceneBatchHeadlessController()
    let lifetime = CjguiWindowNativeLifetime()
    let scenes = CjguiWindowScenePublication()
    let focus = CjguiWindowFocusState()
    let binding = CjguiWindowTextBinding()
    let semanticBindings = CjguiWindowSemanticBindings()
    let outcome = CjguiWindowNativeOutcome()
    let startup = CjguiWindowStartupProgress()
    let writer = CjguiWindowSceneNodeWriter(lifetime, 1, scenes, focus, CjguiWindowProjectionRevisions(),
        CjguiWindowLocalTextState(), controller, binding, CjguiWindowProxyRecovery(), semanticBindings,
        CjguiWindowComposition(), outcome)
    let root = controller.buildUi()
    let bounds = CjguiComposableUiRect(0, 0, 100, 30)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>([CjguiComposableUiLayoutNode(root, bounds, bounds)])
    let scene = CjguiComposableUiScene(1, bounds, nodes)
    let candidate = CjguiComposableUiPreparedCandidate(None, root, scene, scenes.input, 1, 0,
        InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 100u32, 30u32, 0u64, 0u64),
        ArrayList<CjguiComposableUiCommand>(), ArrayList<CjguiComposableUiDataTransferBinding>(), "opaque", 0u32,
        0, lifetime.sessionToken, 0u64, (-1, -1, -1), nodes, ArrayList<CjguiComposableUiLayoutNode>(),
        CjguiComposableUiNativeInputScopeTable(), None, ArrayList<CjguiStaticLayoutViewportBasis>())
    @Assert(candidate.staging.needsNodes(nodes.size), true)
    let (status, reason) = candidate.staging.sendNext(candidate, writer, 16, false, false, 1, None,
        lifetime, focus, semanticBindings, startup, outcome, false)
    @Assert(status != CJGUI_INTERNAL_RENDERER_OK, true)
    @Assert(outcome.status, status)
    @Assert(reason, "translation_native_stage_failed")
    @Assert(startup.phase, "native_scene_batch")
    @Assert(candidate.staging.needsNodes(nodes.size), true)
    @Assert(lifetime.isOpen, false)
}
