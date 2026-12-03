package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private let HOVER_REENTRY_NODE_A: Int64 = 7301
private let HOVER_REENTRY_NODE_B: Int64 = 7302

private class HoverReentryController <: CjguiComposableUiController {
    private var windowValue: ?CjguiComposableUiWindow = None
    var callbackNodes = ArrayList<Int64>()
    var callbackKinds = ArrayList<Int64>()
    var sawAInstalledBeforeCallback = false
    var sawBInstalledDuringReentry = false
    var retainedBWhenOuterCallbackReturned = false
    var sawNoHoverBeforeBLeaveCallback = false

    func bindWindow(window: CjguiComposableUiWindow): Unit { windowValue = Some(window) }

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(7300, "hover-reentry-root", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        callbackNodes.add(event.node.nodeId)
        callbackKinds.add(event.eventKind)
        let window = windowValue.getOrThrow()
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_HOVER_ENTER && event.node.nodeId == HOVER_REENTRY_NODE_A) {
            sawAInstalledBeforeCallback = window.interactionProbe().testHoveredInteractionNodeId() == HOVER_REENTRY_NODE_A
            let nestedApplied = window.interactionProbe().testApplyInteractionIntent(43u32, HOVER_REENTRY_NODE_B)
            sawBInstalledDuringReentry = nestedApplied &&
                window.interactionProbe().testHoveredInteractionNodeId() == HOVER_REENTRY_NODE_B
            retainedBWhenOuterCallbackReturned = window.interactionProbe().testHoveredInteractionNodeId() == HOVER_REENTRY_NODE_B
        } else if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_HOVER_ENTER &&
            event.node.nodeId == HOVER_REENTRY_NODE_B) {
            sawBInstalledDuringReentry = window.interactionProbe().testHoveredInteractionNodeId() == HOVER_REENTRY_NODE_B
        } else if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_HOVER_LEAVE &&
            event.node.nodeId == HOVER_REENTRY_NODE_B) {
            sawNoHoverBeforeBLeaveCallback = window.interactionProbe().testHoveredInteractionNodeId() == -1
        }
        return CjguiComposableUiDispatchResult(true)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func hoverReentryScene(): CjguiComposableUiScene {
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let style = CjguiComposableUiStyle(fixedWidth: 100, fixedHeight: 30)
    let nodeA = cjguiComposableButton(HOVER_REENTRY_NODE_A, "hover-help-a", "A", "NOOP", 1, style,
        semanticHelp: "Help A")
    let nodeB = cjguiComposableButton(HOVER_REENTRY_NODE_B, "hover-help-b", "B", "NOOP", 2, style,
        semanticHelp: "Help B")
    return CjguiComposableUiScene(1, bounds,
        ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(nodeA, bounds, bounds),
            CjguiComposableUiLayoutNode(nodeB, bounds, bounds)
        ]))
}

@Test
func hoverHelpReentryKeepsNewestNodeAndPairsOnlyItsLeave(): Unit {
    let controller = HoverReentryController()
    let window = CjguiComposableUiWindow(controller)
    controller.bindWindow(window)
    let scene = hoverReentryScene()

    @Assert(window.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, HOVER_REENTRY_NODE_A), true)
    @Assert(controller.sawAInstalledBeforeCallback, true)
    @Assert(controller.sawBInstalledDuringReentry, true)
    @Assert(controller.retainedBWhenOuterCallbackReturned, true)
    @Assert(window.interactionProbe().testHoveredInteractionNodeId(), HOVER_REENTRY_NODE_B)
    @Assert(controller.callbackNodes.size, 2)
    @Assert(controller.callbackNodes[0], HOVER_REENTRY_NODE_A)
    @Assert(controller.callbackNodes[1], HOVER_REENTRY_NODE_B)

    // Re-entering the same interaction slot is silent. Leaving A cannot clear
    // B or notify the consumer; B is cleared before its matching leave callback.
    @Assert(window.interactionProbe().testApplyInteractionIntent(43u32, HOVER_REENTRY_NODE_B), true)
    @Assert(controller.callbackNodes.size, 2)
    @Assert(window.interactionProbe().testApplyInteractionIntent(44u32, HOVER_REENTRY_NODE_A), true)
    @Assert(window.interactionProbe().testHoveredInteractionNodeId(), HOVER_REENTRY_NODE_B)
    @Assert(controller.callbackNodes.size, 2)
    @Assert(window.interactionProbe().testApplyInteractionIntent(44u32, HOVER_REENTRY_NODE_B), true)
    @Assert(controller.sawNoHoverBeforeBLeaveCallback, true)
    @Assert(controller.callbackNodes.size, 3)
    @Assert(controller.callbackNodes[2], HOVER_REENTRY_NODE_B)
    @Assert(controller.callbackKinds[2], CJGUI_COMPOSABLE_UI_EVENT_HOVER_LEAVE)
    @Assert(window.interactionProbe().testHoveredInteractionNodeId(), -1)
}

@Test
func hoverHelpRefreshSurvivesTargetRetirementAndIsConsumedOnce(): Unit {
    let state = CjguiWindowHoverState()
    let scene = hoverReentryScene()
    let node = scene.nodeForId(HOVER_REENTRY_NODE_A)
    @Assert(state.enter(node), true)
    @Assert(state.takeHelpRefresh(), false)
    state.noteAppliedHelp()
    state.noteAppliedHelp()
    let empty = CjguiComposableUiScene(2, scene.viewport, ArrayList<CjguiComposableUiLayoutNode>())
    state.reconcileAcceptedScene(empty)
    @Assert(state.node.nodeId, -1)
    @Assert(state.takeHelpRefresh(), true)
    @Assert(state.takeHelpRefresh(), false)
}
