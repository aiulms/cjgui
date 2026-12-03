package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class ReentrantCloseDecisionController <: CjguiComposableUiController &
    CjguiComposableUiBusinessOwnerRevisionProvider {
    var scene: Int64 = 1
    var revision: Int64 = 11
    var closeCalls: Int64 = 0
    var reads = ""

    public func uiSceneVersion(): Int64 {
        reads += "scene=${scene} "
        return scene
    }

    public func uiBusinessOwnerRevision(): Int64 {
        reads += "owner=${revision} "
        return revision
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        closeCalls += 1
        reads += "close "
        scene += 1
        revision += 1
        return CjguiComposableUiDispatchResult(true, shouldClose: closeCalls == 1)
    }

    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(1, "close-decision", CjguiComposableUiStyle())
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
}

@Test
func deferredCloseDecisionUsesTheVersionAfterTheOwnerCallbackWithoutWindow(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    let controller = ReentrantCloseDecisionController()
    let requests = CjguiWindowCloseRequests(controller, lifetime, CjguiWindowNativeOutcome(),
        CjguiWindowRefreshState(), CjguiCloseLifecycleTrace(enabled: false))
    // This test only asks for the managed decision. No native commit is attempted.
    lifetime.publishCreated(41u64)
    let accepted = match (requests.requestFromApplication()) {
        case CjguiWindowCloseDecision.Commit => true
        case _ => false
    }
    @Assert(accepted, true)
    @Assert(controller.reads, "close scene=2 owner=12 ")
    @Assert(requests.recheckDeferredDecision(), false)
    @Assert(controller.closeCalls, 1)
    controller.revision = 20
    @Assert(requests.recheckDeferredDecision(), true)
    @Assert(controller.closeCalls, 2)
    @Assert(requests.recheckDeferredDecision(), false)
    @Assert(controller.closeCalls, 2)
}

@Test
func interactionNodeStagingStopsAtTheManagedBatchLimitWithoutWindow(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    let controller = ReentrantCloseDecisionController()
    let writer = CjguiWindowSceneNodeWriter(lifetime, 8, CjguiWindowScenePublication(),
        CjguiWindowFocusState(), CjguiWindowProjectionRevisions(), CjguiWindowLocalTextState(), controller,
        CjguiWindowTextBinding(), CjguiWindowProxyRecovery(), CjguiWindowSemanticBindings(),
        CjguiWindowComposition(), CjguiWindowNativeOutcome())
    let bounds = CjguiComposableUiRect(0, 0, 200, 30)
    let row = CjguiComposableUiLayoutNode(controller.buildUi(), bounds, bounds)
    let scene = CjguiComposableUiScene(5, bounds, ArrayList<CjguiComposableUiLayoutNode>([row]))
    let geometry = cjguiNativeSceneGeometry(row.nodeId, scene, 0)
    @Assert(geometry.status, CJGUI_INTERNAL_RENDERER_OK)
    let batch = CjguiComposableUiNativeSceneBatch()
    batch.configureChunk(1, 65536, 65536)
    @Assert(batch.chunkNodeFull(), false)
    @Assert(writer.stageNode(row, scene.version, 0, 0u64, 11, false, batch, geometry.value),
        CJGUI_INTERNAL_RENDERER_OK)
    @Assert(batch.chunkNodeFull(), true)
    @Assert(writer.stageNode(row, scene.version, 0, 0u64, 11, false, batch, geometry.value),
        CJGUI_NATIVE_SCENE_BATCH_CHUNK_FULL)
    @Assert(lifetime.isOpen, false)
}

@Test
func invalidNativeSurfaceConfigurationFailsBeforeCreatingAWindow(): Unit {
    let config = CjguiMacosApplicationWindowConfiguration("initial", 0u32, 260u32)
    @Assert(config.isValid(), false)
    let window = CjguiComposableUiWindow(ReentrantCloseDecisionController(), configuration: config)
    let failed = match (window.startWithOutcome()) {
        case StartFailed => true
        case _ => false
    }
    @Assert(failed, true)
    @Assert(window.isOpen(), false)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(window.nativeStatus(), CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR)
    @Assert(window.setWindowTitle("next"), false)
    @Assert(window.windowTitle(), "initial")
}
