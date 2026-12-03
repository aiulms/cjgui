package cjgui

/// The current capture, origin dispatch and continuation already froze this
/// choice, native lifetime and accepted scenes; the live capture must match.
func captureContinuityHoldsFrozenChoice(live: CjguiMacTextCaptureFacts,
    origin: CjguiMacTextPointerSelectionDispatch,
    prior: CjguiMacTextPointerContinuation, expected: CjguiSourceSelectionSnapshot,
    completed: CjguiInstalledSelectionCompletion, targetScene: Int64,
    generation: UInt64, coordinate: UInt64, anchor: Int64, focus: Int64): Bool {
    return generation == live.nativeGeneration && coordinate == live.coordinateGeneration &&
        cjguiSameSourceChoice(origin.previousChoice, expected) &&
        cjguiSameSourceChoice(expected, prior.completed.sourceSelection) &&
        cjguiSameSourceChoice(expected, completed.sourceSelection) &&
        prior.completed.transferId == completed.transferId && anchor == expected.anchorByte &&
        focus == expected.focusByte &&
        live.containsScene(completed.targetSceneVersion) && live.containsScene(targetScene)
}

/// This path requires the frozen scroll offset and extents as well as the same bounds.
func captureContinuityKeepsFrozenGeometry(node: CjguiComposableUiLayoutNode,
    live: CjguiMacTextCaptureFacts): Bool {
    if (!CjguiComposableUiProjectionComparison.sameRect(node.bounds, live.node.bounds) ||
        !CjguiComposableUiProjectionComparison.sameRect(node.clip, live.node.clip)) { return false }
    let scroll = match (live.scroll) {
        case Some(value) => value; case None => return true
    }
    return scroll.binding.viewport.acceptedOffset() == scroll.offset &&
        scroll.binding.viewport.contentExtent() == scroll.contentExtent &&
        scroll.binding.viewport.viewportExtent() == scroll.viewportExtent
}

/// Identity of the unchanged-capture native receipt. Cached managed completion
/// metadata alone cannot authorize the reuse: every field must still describe
/// this transfer, owner versions, source range and installed target.
func captureContinuityMatchesReceipt(actual: CjguiInternalInstalledRangeReceipt,
    completed: CjguiInstalledSelectionCompletion, expected: CjguiSourceSelectionSnapshot,
    proxyStart16: Int64, proxyEnd16: Int64): Bool {
    return actual.rendererSessionGeneration == completed.rendererSessionGeneration &&
        actual.windowInstanceToken == completed.windowInstanceToken &&
        actual.bindingEpoch == completed.targetBindingEpoch &&
        actual.contextEpoch == UInt64(completed.sourceContextEpoch) &&
        actual.acceptedVersion == expected.version && actual.ownerVersion == expected.version &&
        actual.mirrorRevision == UInt64(completed.semantic.mirrorRevision) &&
        actual.sourceStartByte == UInt64(completed.sourceStartByte) &&
        actual.sourceEndByte == UInt64(completed.sourceEndByte) &&
        actual.installedSceneVersion == UInt64(completed.targetSceneVersion) &&
        actual.nodeId == UInt64(completed.targetNodeId) && actual.resourceId == completed.targetResourceId &&
        actual.proxyGeneration == completed.targetProxyGeneration &&
        actual.selectionRevision == completed.targetSelectionRevision &&
        Int64(actual.actualSelectionStart16) == proxyStart16 &&
        Int64(actual.actualSelectionEnd16) == proxyEnd16
}
