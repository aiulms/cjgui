package cjgui

/// The accepted focus target and its native proxy selection, in UTF-16.
class CjguiWindowFocusState {
    private var target: (Int64, Int64, Int64) = (-1, -1, -1)
    private var selection: (Int64, Int64) = (0, 0)

    prop nodeId: Int64 { get() { return target[0] } }
    prop resourceId: Int64 { get() { return target[1] } }
    prop nodeKind: Int64 { get() { return target[2] } }
    prop selectionStart: Int64 { get() { return selection[0] } }
    prop selectionEnd: Int64 { get() { return selection[1] } }

    func hasIdentity(): Bool { return nodeId >= 0 || resourceId >= 0 || nodeKind >= 0 }

    func project(node: CjguiComposableUiLayoutNode, installedRange: ?(Int64, Int64)): Bool {
        let changed = nodeId != node.nodeId || resourceId != node.resourceId || nodeKind != node.nodeKind
        target = (node.nodeId, node.resourceId, node.nodeKind)
        if (!changed) { return false }
        let caret = if (cjguiEditableTextFocusKind(node.nodeKind)) {
            cjguiSelectionUtf16Length(node.value)
        } else { 0 }
        selection = installedRange ?? (caret, caret)
        return true
    }

    func rememberInteraction(node: CjguiComposableUiLayoutNode, eventKind: Int64, start: Int64, end: Int64): Unit {
        if (eventKind == 27 || eventKind == 28 || eventKind == 29 || eventKind == 31 || eventKind == 33) {
            target = (node.nodeId, node.resourceId, node.nodeKind)
        }
        if (eventKind == 28 || eventKind == 31 || eventKind == 33) {
            let clampedStart = if (start < 0) { 0 } else { start }
            let clampedEnd = if (end < clampedStart) { clampedStart } else { end }
            selection = (clampedStart, clampedEnd)
        }
    }

    func recordSelection(start: Int64, end: Int64): Unit { selection = (start, end) }

    func clear(): Unit {
        target = (-1, -1, -1)
        selection = (0, 0)
    }

    // The existing bookmark fixtures set only a node id before their own query.
    func setFixtureNodeId(id: Int64): Unit { target = (id, target[1], target[2]) }
}
