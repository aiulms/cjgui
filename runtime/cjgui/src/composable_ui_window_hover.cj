package cjgui

/// Hover belongs to an accepted visual slot. A handled help event leaves one
/// refresh for the input pump, independent of the current hovered node.
class CjguiWindowHoverState {
    private var hoveredNode = CjguiComposableUiLayoutNode.missing()
    private var helpRefreshOwed = false

    prop node: CjguiComposableUiLayoutNode { get() { return hoveredNode } }

    func enter(resolved: CjguiComposableUiLayoutNode): Bool {
        let previous = hoveredNode
        hoveredNode = resolved
        return resolved.semanticHelp.size > 0 && !cjguiSameInteractionSlot(previous, resolved)
    }

    func leave(resolved: CjguiComposableUiLayoutNode): (Bool, CjguiComposableUiLayoutNode) {
        let leaving = hoveredNode
        if (!cjguiSameInteractionSlot(leaving, resolved)) { return (false, leaving) }
        clearNode()
        return (leaving.semanticHelp.size > 0, leaving)
    }

    func noteAppliedHelp(): Unit { helpRefreshOwed = true }

    func takeHelpRefresh(): Bool {
        if (!helpRefreshOwed) { return false }
        helpRefreshOwed = false
        return true
    }

    func clearNode(): Unit { hoveredNode = CjguiComposableUiLayoutNode.missing() }

    func reconcileAcceptedScene(scene: CjguiComposableUiScene): Unit {
        let accepted = scene.nodeForId(hoveredNode.nodeId)
        if (!cjguiSameInteractionSlot(accepted, hoveredNode) || !accepted.isEnabled) { clearNode() }
    }
}
