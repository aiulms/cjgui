// Wave 13B-D1: the rule-set group tree is bound to ONE persistent viewport.
//
// The fixed-row virtual list used to be composed without a viewport, and its
// wheel route turned each packet into a direction-only `scrollByViewport`
// jump while advancing the panel revision. These regression tests pin the
// replacement contract:
//   * fractional forward/backward wheel motion keeps the exact pixel offset
//     on the persistent bound viewport instead of snapping to a row stride;
//   * a gesture-end packet is not a scroll step and mutates nothing;
//   * the top/bottom edge clamps and leaves the packet unconsumed so an
//     enclosing viewport can receive the remainder;
//   * keyboard navigation publishes its reveal through that same viewport;
//   * group expansion/collapse reprojects rows and re-clamps the viewport;
//   * scrolling never changes selection or advances a business revision.
//
// Everything here is a pure headless projection/layout check; no live GUI
// window is created.
package cjgui_rule_set_window_app

import cjgui.*
import cjgui_rule_set_application.*
import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private func wave13TreeWheelCreate(domain: CjguiRuleSetEditingDomain, count: Int64,
    enabled: Bool, prefix: String): Bool {
    var index: Int64 = 1
    while (index <= count) {
        let label = if (enabled) { "启用${index}" } else { "停用${index}" }
        if (!domain.createRecordFromHuman(label, enabled, 7, "-", "${prefix}-${index}").applied) {
            return false
        }
        index += 1
    }
    return true
}

/// A placeholder list source used only to carry the tree list node id into an
/// event. It is never laid out and owns no business data.
private class Wave13TreeWheelPlaceholderSource <: CjguiComposableUiVirtualListSource {
    public func itemCount(): Int64 { return 0 }
    public func itemAt(index: Int64): CjguiComposableUiVirtualListItem {
        return CjguiComposableUiVirtualListItem.missing()
    }
    public func indexForKey(key: String): Int64 { return -1 }
    public func buildRow(item: CjguiComposableUiVirtualListItem, isSelected: Bool,
        isFocused: Bool): CjguiComposableUiNode {
        return cjguiComposableText(1, "wave13-tree-wheel-row", "", CjguiComposableUiStyle())
    }
}

private func wave13TreeWheelListEventNode(): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 300, 240)
    return CjguiComposableUiLayoutNode(
        cjguiComposableVirtualList(CJGUI_RULE_SET_TREE_LIST_NODE_ID, "rule-tree-list", 700008,
            Wave13TreeWheelPlaceholderSource(), CjguiComposableUiVirtualListState(), 30, 4, 6,
            CjguiComposableUiStyle(fixedHeight: 240)),
        bounds, bounds)
}

private func wave13TreeWheelActionNode(action: String, resourceId: Int64): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 300, 26)
    return CjguiComposableUiLayoutNode(
        cjguiComposableButton(2, "wave13-tree-wheel-action", "action", action, resourceId,
            CjguiComposableUiStyle(fixedHeight: 26)),
        bounds, bounds)
}

/// Builds the panel section, runs the same identity candidate transaction the
/// window runs, accepts the scene and PROMOTES the viewports it staged. This is
/// the headless equivalent of one accepted window frame: without the promotion
/// a bound viewport would keep zero extents and every scroll assertion would be
/// vacuous.
private func wave13TreeWheelScene(panel: CjguiRuleSetTreePanel, theme: CjguiComposableUiTheme,
    registry: CjguiComposableUiIdentityRegistry, sceneVersion: Int64): ?CjguiComposableUiScene {
    let root = cjguiComposableVertical(9700, "wave13-tree-wheel-root", CjguiComposableUiStyle())
    root.add(panel.buildSection(theme, theme.body))
    if (!registry.beginCandidate()) {
        return None
    }
    if (registry.resolveCandidate(root) != "") {
        return None
    }
    if (registry.replaceCandidateRoot(root) != "") {
        return None
    }
    let result = CjguiComposableUiLayoutEngine.layoutWithMetrics(root,
        CjguiComposableUiRect(0, 0, 900, 620), sceneVersion, CjguiComposableUiFallbackTextMeasurer(),
        identityRegistry: Some(registry))
    if (!result.scene.isValid()) {
        return None
    }
    if (!registry.prepareCandidate()) {
        return None
    }
    registry.commitCandidate()
    for (viewport in result.viewports) {
        viewport.commitStagedExtents()
    }
    return Some(result.scene)
}

private func wave13TreeWheelJoined(keys: ArrayList<String>): String {
    let builder = StringBuilder()
    for (key in keys) {
        builder.append(key)
        builder.append(",")
    }
    return builder.toString()
}

@Test
func Wave13TreeWheelFractionalForwardAndBackwardStayPixelExact(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(wave13TreeWheelCreate(domain, 40, true, "wave13-wheel-frac-e"), true)
    @Assert(wave13TreeWheelCreate(domain, 2, false, "wave13-wheel-frac-d"), true)
    let panel = CjguiRuleSetTreePanel(domain)
    let theme = CjguiComposableUiTheme.paperLight()
    let registry = CjguiComposableUiIdentityRegistry()
    @Assert(panel.projection.setExpanded("group-enabled", true), true)
    let first = wave13TreeWheelScene(panel, theme, registry, 1)
    @Assert(first.isSome(), true)
    let viewport = panel.viewport
    @Assert(panel.projection.rowCount(), 42)
    @Assert(viewport.contentExtent() > viewport.viewportExtent(), true)
    @Assert(viewport.acceptedOffset(), 0)
    let revisionBefore = panel.viewRevision()
    let stateBefore = panel.listState.scrollOffset()

    // A precise wheel frame is a pixel displacement. 13 is deliberately inside
    // the fixed 34px row stride: it must survive as 13, never a row jump.
    @Assert(viewport.scrollBy(13), true)
    @Assert(viewport.offset(), 13)
    let generationAfterForward = viewport.requestGeneration()
    let wheelNode = wave13TreeWheelListEventNode()
    // The window already applied this precise frame to the bound viewport; the
    // event still carries the legacy direction text and the original delta.
    let forwardDelta = CjguiComposableUiWheelDelta(0.0, -13.0, true, 4, 0)
    let forwardPacket = CjguiComposableUiEvent(wheelNode, 30, "next", 0, 0, 1,
        wheelDelta: Some(forwardDelta), frameworkScrollApplied: true)
    @Assert(panel.handleTreeEvent(forwardPacket).didApply, false)
    // A pure bound-viewport scroll is NOT a business change: no revision, no
    // second application of the delta, and no direction-only
    // `scrollByViewport` side effect on the list state.
    @Assert(panel.viewRevision(), revisionBefore)
    @Assert(panel.listState.scrollOffset(), stateBefore)
    @Assert(viewport.offset(), 13)
    @Assert(viewport.requestGeneration(), generationAfterForward)

    let second = wave13TreeWheelScene(panel, theme, registry, 2)
    @Assert(second.isSome(), true)
    @Assert(viewport.acceptedOffset(), 13)
    @Assert(panel.listState.scrollOffset(), 13)
    // Still inside the first row: fractional scrolling did not clamp to 0 or
    // jump to the next row.
    @Assert(panel.listState.materializedStart(), 0)

    // Backward fractional motion is symmetric and equally exact.
    @Assert(viewport.scrollBy(-9), true)
    @Assert(viewport.offset(), 4)
    let backwardDelta = CjguiComposableUiWheelDelta(0.0, 9.0, true, 4, 0)
    let backwardPacket = CjguiComposableUiEvent(wheelNode, 30, "previous", 0, 0, 2,
        wheelDelta: Some(backwardDelta), frameworkScrollApplied: true)
    @Assert(panel.handleTreeEvent(backwardPacket).didApply, false)
    @Assert(viewport.offset(), 4)
    let third = wave13TreeWheelScene(panel, theme, registry, 3)
    @Assert(third.isSome(), true)
    @Assert(viewport.acceptedOffset(), 4)
    @Assert(panel.listState.scrollOffset(), 4)
    @Assert(panel.viewRevision(), revisionBefore)
}

@Test
func Wave13TreeWheelGestureEndDoesNotMutateStateOrRevision(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(wave13TreeWheelCreate(domain, 12, true, "wave13-wheel-end-e"), true)
    let panel = CjguiRuleSetTreePanel(domain)
    let theme = CjguiComposableUiTheme.paperLight()
    let registry = CjguiComposableUiIdentityRegistry()
    @Assert(panel.projection.setExpanded("group-enabled", true), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 1).isSome(), true)
    let viewport = panel.viewport
    @Assert(viewport.scrollBy(17), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 2).isSome(), true)
    @Assert(viewport.acceptedOffset(), 17)
    @Assert(panel.listState.scrollOffset(), 17)

    let revisionBefore = panel.viewRevision()
    let selectionVersionBefore = panel.selection.selectionVersion()
    let panelSelectionVersionBefore = panel.selectionVersion()
    let offsetBefore = viewport.offset()
    let generationBefore = viewport.requestGeneration()
    let wheelNode = wave13TreeWheelListEventNode()
    // AppKit ended phase with zero delta: a lifecycle packet, not a step.
    let endedDelta = CjguiComposableUiWheelDelta(0.0, 0.0, true, 8, 0)
    let ended = CjguiComposableUiEvent(wheelNode, 30, "", 0, 0, 2, wheelDelta: Some(endedDelta))
    @Assert(panel.handleTreeEvent(ended).didApply, false)
    @Assert(viewport.offset(), offsetBefore)
    @Assert(viewport.requestGeneration(), generationBefore)
    @Assert(panel.listState.scrollOffset(), offsetBefore)
    @Assert(panel.viewRevision(), revisionBefore)
    @Assert(panel.selection.selectionVersion(), selectionVersionBefore)
    @Assert(panel.selectionVersion(), panelSelectionVersionBefore)

    // A zero-delta begin/stationary packet is also not a scroll.
    let beganDelta = CjguiComposableUiWheelDelta(0.0, 0.0, true, 1, 0)
    let began = CjguiComposableUiEvent(wheelNode, 30, "", 0, 0, 2, wheelDelta: Some(beganDelta))
    @Assert(panel.handleTreeEvent(began).didApply, false)
    @Assert(viewport.offset(), offsetBefore)
    @Assert(panel.viewRevision(), revisionBefore)
}

@Test
func Wave13TreeWheelTopBottomEdgesClampAndHandoffUnconsumed(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(wave13TreeWheelCreate(domain, 30, true, "wave13-wheel-edge-e"), true)
    let panel = CjguiRuleSetTreePanel(domain)
    let theme = CjguiComposableUiTheme.paperLight()
    let registry = CjguiComposableUiIdentityRegistry()
    @Assert(panel.projection.setExpanded("group-enabled", true), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 1).isSome(), true)
    let viewport = panel.viewport
    let revisionBefore = panel.viewRevision()
    let wheelNode = wave13TreeWheelListEventNode()

    // Top edge: the viewport cannot move, and the packet stays unconsumed so an
    // enclosing viewport's handoff can take the remainder.
    @Assert(viewport.scrollBy(-48), false)
    @Assert(viewport.offset(), 0)
    let topPacket = CjguiComposableUiEvent(wheelNode, 30, "previous", 0, 0, 1)
    @Assert(panel.handleTreeEvent(topPacket).didApply, false)
    @Assert(viewport.offset(), 0)

    // Bottom edge: a huge precise delta clamps to the last legal pixel, and a
    // further packet cannot move or become a business change.
    let maximum = viewport.maximumOffset()
    @Assert(maximum > 0, true)
    @Assert(viewport.scrollBy(maximum + 500), true)
    @Assert(viewport.offset(), maximum)
    @Assert(viewport.scrollBy(8), false)
    @Assert(viewport.offset(), maximum)
    let bottomPacket = CjguiComposableUiEvent(wheelNode, 30, "next", 0, 0, 1)
    @Assert(panel.handleTreeEvent(bottomPacket).didApply, false)
    @Assert(viewport.offset(), maximum)
    @Assert(panel.viewRevision(), revisionBefore)
    // The removed direction-only route would have jumped the list state here.
    @Assert(panel.listState.scrollOffset(), 0)
    @Assert(panel.listState.materializedStart(), 0)

    // The next accepted scene adopts the clamped edge and materializes the
    // bottom rows through the same persistent viewport.
    @Assert(wave13TreeWheelScene(panel, theme, registry, 2).isSome(), true)
    @Assert(viewport.acceptedOffset(), maximum)
    @Assert(panel.listState.materializedStart() > 0, true)
    @Assert(panel.listState.materializedEnd(), panel.projection.rowCount())
    @Assert(panel.listState.materializedEnd() - panel.listState.materializedStart() <
        panel.projection.rowCount(), true)
}

@Test
func Wave13TreeWheelKeyboardRevealMovesBoundViewport(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(wave13TreeWheelCreate(domain, 40, true, "wave13-wheel-reveal-e"), true)
    let panel = CjguiRuleSetTreePanel(domain)
    let theme = CjguiComposableUiTheme.paperLight()
    let registry = CjguiComposableUiIdentityRegistry()
    @Assert(panel.projection.setExpanded("group-enabled", true), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 1).isSome(), true)
    let viewport = panel.viewport
    @Assert(viewport.maximumOffset() > 0, true)
    let wheelNode = wave13TreeWheelListEventNode()

    // End moves focus to the last visible row; the reveal is published to the
    // bound viewport immediately (clamped to the accepted bottom edge).
    let ended = panel.handleTreeEvent(CjguiComposableUiEvent(wheelNode, 35, "end", 0, 0, 1))
    @Assert(ended.didApply, true)
    @Assert(panel.selection.focus(), "group-disabled")
    @Assert(viewport.offset(), viewport.maximumOffset())
    @Assert(viewport.offset() > 0, true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 2).isSome(), true)
    let focusIndex = panel.projection.indexForKey(panel.selection.focus())
    @Assert(focusIndex >= 0, true)
    @Assert(panel.listState.materializedStart() <= focusIndex, true)
    @Assert(panel.listState.materializedEnd() > focusIndex, true)
    // Reveal did not defeat virtualization.
    @Assert(panel.listState.materializedEnd() - panel.listState.materializedStart() <
        panel.projection.rowCount(), true)
    @Assert(viewport.acceptedOffset(), viewport.maximumOffset())

    // Home reveals the first row through the same viewport, back to the top.
    let home = panel.handleTreeEvent(CjguiComposableUiEvent(wheelNode, 35, "home", 0, 0, 2))
    @Assert(home.didApply, true)
    @Assert(panel.selection.focus(), "group-enabled")
    @Assert(viewport.offset(), 0)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 3).isSome(), true)
    @Assert(viewport.acceptedOffset(), 0)
    @Assert(panel.listState.materializedStart(), 0)
}

@Test
func Wave13TreeWheelGroupExpansionReprojectsAndReclampsViewport(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(wave13TreeWheelCreate(domain, 20, true, "wave13-wheel-expand-e"), true)
    @Assert(wave13TreeWheelCreate(domain, 2, false, "wave13-wheel-expand-d"), true)
    let panel = CjguiRuleSetTreePanel(domain)
    let theme = CjguiComposableUiTheme.paperLight()
    let registry = CjguiComposableUiIdentityRegistry()
    @Assert(wave13TreeWheelScene(panel, theme, registry, 1).isSome(), true)
    let viewport = panel.viewport
    @Assert(panel.projection.rowCount(), 2)
    @Assert(viewport.maximumOffset(), 0)

    // Expand through the same action a human group-row press delivers.
    let toggle = wave13TreeWheelActionNode("TREE_GROUP_TOGGLE", CJGUI_RULE_SET_TREE_GROUP_RESOURCE_BASE + 1)
    let expanded = panel.handleTreeEvent(CjguiComposableUiEvent(toggle, 27, "", 0, 0, 1))
    @Assert(expanded.didApply, true)
    @Assert(panel.projection.rowCount(), 22)
    @Assert(panel.projection.isVisible("record-20"), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 2).isSome(), true)
    @Assert(viewport.contentExtent() > viewport.viewportExtent(), true)
    @Assert(viewport.maximumOffset() > 0, true)
    @Assert(panel.listState.materializedEnd() > 2, true)

    // A middle scroll is carried by the persistent viewport...
    @Assert(viewport.scrollBy(120), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 3).isSome(), true)
    @Assert(viewport.acceptedOffset(), 120)

    // ...and the collapse shrinks the projection: the next accepted solve
    // clamps the SAME viewport instead of leaving blank out-of-range offset.
    let collapse = wave13TreeWheelActionNode("TREE_GROUP_TOGGLE", CJGUI_RULE_SET_TREE_GROUP_RESOURCE_BASE + 1)
    let collapsed = panel.handleTreeEvent(CjguiComposableUiEvent(collapse, 27, "", 0, 0, 3))
    @Assert(collapsed.didApply, true)
    @Assert(panel.projection.rowCount(), 2)
    @Assert(panel.projection.isVisible("record-20"), false)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 4).isSome(), true)
    @Assert(viewport.contentExtent() <= viewport.viewportExtent(), true)
    @Assert(viewport.maximumOffset(), 0)
    @Assert(viewport.acceptedOffset(), 0)
    @Assert(panel.listState.scrollOffset(), 0)
    @Assert(panel.listState.materializedStart(), 0)
    @Assert(panel.listState.materializedEnd(), 2)
}

@Test
func Wave13TreeWheelScrollKeepsSelectionAndBusinessRevisionStable(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(wave13TreeWheelCreate(domain, 40, true, "wave13-wheel-select-e"), true)
    let panel = CjguiRuleSetTreePanel(domain)
    let theme = CjguiComposableUiTheme.paperLight()
    let registry = CjguiComposableUiIdentityRegistry()
    @Assert(panel.projection.setExpanded("group-enabled", true), true)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 1).isSome(), true)
    let click = wave13TreeWheelActionNode("TREE_ROW_TOGGLE", 1)
    let clicked = panel.handleTreeEvent(CjguiComposableUiEvent(click, 27, "", 0, 0, 1))
    @Assert(clicked.didApply, true)
    @Assert(panel.selection.isSelected("record-1"), true)
    let selectedBefore = wave13TreeWheelJoined(panel.selection.selectedKeysInOrder())
    let selectionVersionBefore = panel.selection.selectionVersion()
    let panelSelectionVersionBefore = panel.selectionVersion()
    let revisionBefore = panel.viewRevision()
    let domainVersionBefore = domain.version()
    let appliedBefore = domain.appliedCollectionRevision()

    let viewport = panel.viewport
    let wheelNode = wave13TreeWheelListEventNode()
    // Scroll and no-op wheel packets are not selection transactions and not
    // business edits: nothing below may advance any revision.
    @Assert(panel.handleTreeEvent(CjguiComposableUiEvent(wheelNode, 30, "next", 0, 0, 1)).didApply, false)
    @Assert(viewport.scrollBy(57), true)
    @Assert(panel.handleTreeEvent(CjguiComposableUiEvent(wheelNode, 30, "previous", 0, 0, 1)).didApply, false)
    let endedDelta = CjguiComposableUiWheelDelta(0.0, 0.0, true, 8, 8)
    let ended = CjguiComposableUiEvent(wheelNode, 30, "", 0, 0, 1, wheelDelta: Some(endedDelta))
    @Assert(panel.handleTreeEvent(ended).didApply, false)
    @Assert(wave13TreeWheelScene(panel, theme, registry, 2).isSome(), true)
    @Assert(viewport.acceptedOffset(), 57)

    @Assert(panel.selection.isSelected("record-1"), true)
    @Assert(wave13TreeWheelJoined(panel.selection.selectedKeysInOrder()), selectedBefore)
    @Assert(panel.selection.selectionVersion(), selectionVersionBefore)
    @Assert(panel.selectionVersion(), panelSelectionVersionBefore)
    @Assert(panel.viewRevision(), revisionBefore)
    @Assert(domain.version(), domainVersionBefore)
    @Assert(domain.appliedCollectionRevision(), appliedBefore)
    // The projection sync is a no-op after pure scrolling.
    @Assert(panel.syncWithData(), false)
}