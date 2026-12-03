package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class ClosingNodeEditController <: CjguiComposableUiController & CjguiComposableUiBusinessOwnerRevisionProvider {
    private let closeWhenEdited: Bool
    var edited = false
    var readsAfterEdit: Int64 = 0
    var ownerReadsAfterEdit: Int64 = 0

    init(closeWhenEdited: Bool) { this.closeWhenEdited = closeWhenEdited }

    public func uiSceneVersion(): Int64 {
        if (edited) { readsAfterEdit += 1 }
        return 17
    }

    public func uiBusinessOwnerRevision(): Int64 {
        if (edited) { ownerReadsAfterEdit += 1 }
        return 8
    }

    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableTextInput(457, "closing-node", "Local", "old", 94, CjguiComposableUiStyle())
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        edited = (event.eventKind == 28 && event.text == "new") || (event.eventKind == 30 && event.text == "next")
        return CjguiComposableUiDispatchResult(edited && event.eventKind == 28, shouldClose: edited && closeWhenEdited)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

private func dispatchClosingNodeIntent(controller: ClosingNodeEditController, declaration: CjguiComposableUiNode,
    kind: UInt32, text: String): CjguiNodeEventDispatchOutcome {
    let window = CjguiComposableUiWindow(controller)
    let box = CjguiComposableUiRect(0, 0, 50, 50)
    let node = CjguiComposableUiLayoutNode(declaration, box, box)
    let scene = CjguiComposableUiScene(17, box, ArrayList<CjguiComposableUiLayoutNode>([node]))
    let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, kind, 0u32, 0u32, 0u32,
        UInt64(node.nodeId), 17u64, node.resourceId, UInt32(node.nodeKind), 0, 0,
        0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0, 0u64,
        0u64, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
    @Assert(window.isOpen(), false)
    return window.nodeInputProbe().testDispatchNodeInputWithoutWindow(scene, event, node, text)
}

@Test
func closingAcceptedNodeEditSkipsLaterOwnerReadsWithoutWindow(): Unit {
    let continuing = ClosingNodeEditController(false)
    let continued = dispatchClosingNodeIntent(continuing, continuing.buildUi(), 28u32, "new")
    @Assert(continuing.edited, true)
    @Assert(continued.shouldClose, false)
    @Assert(continuing.readsAfterEdit > 0, true)
    @Assert(continuing.ownerReadsAfterEdit > 0, true)

    let closing = ClosingNodeEditController(true)
    let terminated = dispatchClosingNodeIntent(closing, closing.buildUi(), 28u32, "new")
    @Assert(closing.edited, true)
    @Assert(terminated.didApply, true)
    @Assert(terminated.shouldClose, true)
    println("CJGUI_CLOSE_NODE_EDIT declaration_reads=${closing.readsAfterEdit} owner_reads=${closing.ownerReadsAfterEdit} " +
        "requires_projection=${terminated.requiresProjection}")
    @Assert(closing.readsAfterEdit, 0)
    @Assert(closing.ownerReadsAfterEdit, 0)
    @Assert(terminated.requiresProjection, false)
}

@Test
func closingWheelKeepsItsAppliedViewportAndSingleOwnerReadWithoutWindow(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    viewport.stageExtents(500, 80, 0)
    viewport.commitStagedExtents()
    let scroll = cjguiComposableScrollArea(458, "closing-wheel", viewport, CjguiComposableUiStyle())
    let controller = ClosingNodeEditController(true)
    let terminated = dispatchClosingNodeIntent(controller, scroll, 30u32, "next")
    @Assert(controller.edited, true)
    @Assert(viewport.offset(), 40)
    @Assert(viewport.acceptedOffset(), 0)
    @Assert(terminated.didApply, true)
    @Assert(terminated.requiresProjection, true)
    @Assert(terminated.shouldClose, true)
    println("CJGUI_CLOSE_NODE_WHEEL declaration_reads=${controller.readsAfterEdit} owner_reads=${controller.ownerReadsAfterEdit} " +
        "requested=${viewport.offset()} accepted=${viewport.acceptedOffset()}")
    @Assert(controller.readsAfterEdit, 1)
    @Assert(controller.ownerReadsAfterEdit, 1)
}
